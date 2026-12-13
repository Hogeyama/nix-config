# Claude Remote Control, started on demand from the Raspberry Pi's web page
# (raspi/wake) and stopped from there or once it is no longer used.
#
# Nothing here starts at boot. As hogeyama, the page's SSH key may run only the
# start command below, and ssh-from-pi.nix makes it need a TOTP code as well.
# As claude-rc-ctl it needs no code, but can only list and stop these services.
# Stopping unused services guards against forgetting them, not against a
# hijacked session: hogeyama has passwordless sudo.
{ config, lib, pkgs, ... }:
let
  user = "hogeyama";
  ctlUser = "claude-rc-ctl";
  home = config.users.users.${user}.home;
  piAddress = "192.168.11.7";
  # Public key of claude-wake on the Pi; raspi/wake/install.sh prints it.
  wakeKey = lib.trim (builtins.readFile ./claude-wake.pub);
  dirs = {
    nix-config = "${home}/nix-config";
    repo = "${home}/repo";
  };

  unit = name: "claude-rc-${name}";
  stateDir = name: "/run/${unit name}";
  idle = "${pkgs.python3}/bin/python3 ${./idle.py}";
  stateArgs = lib.concatMapStringsSep " " (n: "${n}=${stateDir n}") (lib.attrNames dirs);

  # Only for these sessions, and in the store, where they cannot change it.
  settings = name: pkgs.writeText "${unit name}-settings.json" (builtins.toJSON {
    hooks = lib.genAttrs [
      "UserPromptSubmit"
      "PreToolUse"
      "PostToolUse"
      "PostToolUseFailure"
      "Notification"
      "Stop"
      "SessionEnd"
    ]
      (_: [{ hooks = [{ type = "command"; command = "${idle} hook ${stateDir name}"; timeout = 10; }]; }]);
  });

  # Prints the URL to open. $SSH_ORIGINAL_COMMAND is only ever compared.
  start = pkgs.writeShellScript "claude-rc-start" ''
    case "''${SSH_ORIGINAL_COMMAND-}" in
      ${lib.concatMapStrings (name: ''
        "start ${name}") unit=${unit name} ;;
      '') (lib.attrNames dirs)}
      *) echo "not allowed" >&2; exit 2 ;;
    esac
    sudo=/run/wrappers/bin/sudo
    systemctl=${config.systemd.package}/bin/systemctl
    $sudo -n $systemctl start "$unit" || { echo "$unit did not start" >&2; exit 1; }
    id=$($systemctl show -P InvocationID "$unit")
    for _ in $(${pkgs.coreutils}/bin/seq 30); do
      url=$($sudo -n ${config.systemd.package}/bin/journalctl -o cat --no-pager _SYSTEMD_INVOCATION_ID="$id" |
        ${pkgs.gnugrep}/bin/grep -oE '^\[[^]]*\] Connected · https://claude\.ai/code[/?][A-Za-z0-9_=?&/-]+' |
        ${pkgs.gnugrep}/bin/grep -oE 'https://.*' | ${pkgs.coreutils}/bin/tail -n 1)
      if [ -n "$url" ]; then echo "$url"; exit 0; fi
      $systemctl -q is-active "$unit" || { echo "$unit stopped; see its journal" >&2; exit 1; }
      ${pkgs.coreutils}/bin/sleep 1
    done
    echo "$unit is running but has not connected yet" >&2
    exit 1
  '';

  # Runs as root through sudo: the state directories are private to hogeyama.
  ctlRoot = pkgs.writeShellScript "claude-rc-ctl-root" ''
    case "$*" in
      list) exec ${idle} list ${stateArgs} ;;
      ${lib.concatMapStrings (name: ''
        "stop ${name}") exec ${config.systemd.package}/bin/systemctl stop ${unit name}.service ;;
      '') (lib.attrNames dirs)}
      *) echo "not allowed" >&2; exit 2 ;;
    esac
  '';
  ctlCommands = [ "list" ] ++ map (name: "stop ${name}") (lib.attrNames dirs);
  # $SSH_ORIGINAL_COMMAND is only ever compared here too.
  ctl = pkgs.writeShellScript "claude-rc-ctl" ''
    case "''${SSH_ORIGINAL_COMMAND-}" in
      ${lib.concatMapStrings (c: ''
        "${c}") exec /run/wrappers/bin/sudo -n ${ctlRoot} ${c} ;;
      '') ctlCommands}
      *) echo "not allowed" >&2; exit 2 ;;
    esac
  '';
in
{
  users.users.${user}.openssh.authorizedKeys.keys = [
    ''restrict,from="${piAddress}",command="${start}" ${wakeKey}''
  ];

  users.users.${ctlUser} = {
    isSystemUser = true;
    group = ctlUser;
    useDefaultShell = true; # sshd runs the forced command with it
    openssh.authorizedKeys.keys = [
      ''restrict,from="${piAddress}",command="${ctl}" ${wakeKey}''
    ];
  };
  users.groups.${ctlUser} = { };
  security.sudo.extraRules = [{
    users = [ ctlUser ];
    commands = map (c: { command = "${ctlRoot} ${c}"; options = [ "NOPASSWD" ]; }) ctlCommands;
  }];

  # sshd uses the first value it finds, so this has to come before the TOTP
  # rule for the Pi's address in ssh-from-pi.nix (mkAfter is order 1500).
  services.openssh.extraConfig = lib.mkOrder 1400 ''
    Match User ${ctlUser}
      KbdInteractiveAuthentication no
      AuthenticationMethods publickey
  '';

  systemd.services = lib.mapAttrs'
    (name: dir: lib.nameValuePair (unit name) {
      description = "Claude Remote Control in ${dir}";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      # A rebuild must not end a session that is doing the rebuild.
      restartIfChanged = false;
      stopIfChanged = false;
      serviceConfig = {
        User = user;
        WorkingDirectory = dir;
        RuntimeDirectory = unit name;
        RuntimeDirectoryMode = "0700";
        ExecStartPre = "${pkgs.coreutils}/bin/touch ${stateDir name}/started";
        # A login shell, for the PATH that the user's tools are on.
        ExecStart = "${pkgs.bash}/bin/bash -lc 'exec claude remote-control --name ${name} --spawn=same-dir --settings ${settings name}'";
        # Whatever the hooks say, never longer than this.
        RuntimeMaxSec = "12h";
      };
    })
    dirs // {
    claude-rc-reap = {
      description = "Stop unused Claude Remote Control services";
      serviceConfig.Type = "oneshot";
      script = ''
        for name in $(${idle} check ${stateArgs}); do
          echo "claude-rc-$name is unused: stopping it"
          systemctl stop "claude-rc-$name"
        done
      '';
    };
  };
  systemd.timers.claude-rc-reap = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnBootSec = "5min"; OnUnitActiveSec = "5min"; };
  };
}
