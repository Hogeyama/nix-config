{ pkgs, ... }:
{
  time.timeZone = "Asia/Tokyo";

  i18n = {
    defaultLocale = "en_US.UTF-8";
    inputMethod = {
      enable = true;
      type = "fcitx5";
      fcitx5.addons = with pkgs; [ fcitx5-mozc fcitx5-karukan fcitx5-gtk ];
      # GTK_IM_MODULE/QT_IM_MODULE を設定しない。Waylandではtext-inputプロトコル経由で
      # 繋ぐのが推奨で、設定したままだとfcitx5が起動時に外せと通知してくる。
      fcitx5.waylandFrontend = true;
    };
  };

  environment = { };
}
