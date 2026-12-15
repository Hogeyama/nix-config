{ config, env, ... }:
{
  # Claude Remote Control and its power commands, reached from the Raspberry
  # Pi as on the NixOS side. Windows has to be set up too: windows/README.md.
  imports = [
    ../networking/claude-rc
    ../networking/ssh-from-pi.nix
  ];

  wsl = {
    enable = true;
    wslConf.automount.root = "/mnt";
    # NOTE: defaultUserはUID1000を持つ必要がありそう？
    defaultUser = env.user.name;
    startMenuLaunchers = true;
  };
  # WSLがresolv.confを生成するのでresolvconfは無効化する
  networking.resolvconf.enable = !config.wsl.wslConf.network.generateResolvConf;

  # SSH keys come from sops, so their public halves are known before WSL ever
  # boots and the Pi can trust and accept them from the NixOS side:
  # ssh_host_ed25519_key.pub goes in the Pi's known_hosts, id_ed25519.pub in
  # its authorized_keys.
  sops.secrets."wsl/ssh-host-key".sopsFile = ../../secrets/common.yaml;
  sops.secrets."wsl/ssh-user-key" = {
    sopsFile = ../../secrets/common.yaml;
    owner = env.user.name;
  };
  services.openssh.hostKeys = [{
    type = "ed25519";
    path = config.sops.secrets."wsl/ssh-host-key".path;
  }];
  # sops-nix decrypts with the sshd host keys by default, which would now be
  # the key it is meant to decrypt. Keep using the original one: the homewin
  # age key in .sops.yaml is derived from it.
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  programs.ssh.extraConfig = ''
    Host raspi ${config.my.lan.raspi}
      IdentityFile ${config.sops.secrets."wsl/ssh-user-key".path}
  '';
}
