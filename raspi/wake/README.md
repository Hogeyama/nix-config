# PC の Claude を起動する Web ページ（raspi）

WireGuard から `http://10.8.0.1:8080/` を開き、PC の電源を入れて Claude Remote Control を起動します。起動には認証アプリの 6 桁コードが要ります。2 時間使わないと自動で終了します。

起動中のものはページに一覧で出て、そこから終了もできます。一覧と終了にコードは要りません。

PC は NixOS と Windows のデュアルブートです。電源を入れると NixOS で起動し、ページからもう一方の OS で再起動したり、電源を切ったりできます。これらにもコードは要りません。Windows 側は NixOS-WSL が応答します（`modules/wsl/windows/README.md`）。

スマホの natts アプリも、ここから配ります。natts リポジトリの `android/publish.sh` が `/srv/natts-app` に apk を置き、アプリは新しい版があると更新ボタンを出します。はじめて入れるときは `http://10.8.0.1:8080/natts.apk` を開きます。

PC 側の設定は `modules/networking/claude-rc` にあります。

## インストール

Pi で実行し、表示された公開鍵を `modules/networking/claude-rc/claude-wake.pub` に入れて `nixos-rebuild switch` します。

```sh
sudo ./install.sh
```
