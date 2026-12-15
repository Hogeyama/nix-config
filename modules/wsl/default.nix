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
}
