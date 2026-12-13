# PC の Claude を起動する Web ページ（raspi）

WireGuard から `http://10.8.0.1:8080/` を開き、PC の電源を入れて Claude Remote Control を起動します。起動には認証アプリの 6 桁コードが要ります。

- Pi 側（このディレクトリ）: `claude-wake` ユーザーで動く Web ページ。`wg0` から届いた接続だけを受け付けます。
- PC 側（`modules/networking/claude-rc`）: `claude-rc-nix-config` と `claude-rc-repo` サービス。PC の起動時には立ち上がりません。

## インストール

Pi で実行します。表示された公開鍵を PC の `modules/networking/claude-rc/claude-wake.pub` に入れて `nixos-rebuild switch` します。

```sh
sudo ./install.sh
```

Remote Control は信頼済みのフォルダでしか起動しません。初めて使うフォルダでは、先に PC の端末で `claude` を一度起動し、信頼するか答えてください。

## 自動終了

すべてのセッションが 2 時間使われなければ終了します。作業が終わった時点か、許可待ちになった時点から数えます。メッセージを送れば数え直します。起動から 12 時間たつと、使用中でも終了します。すぐ止めるには、そのセッションで `sudo systemctl stop claude-rc-nix-config` を頼みます。

## 守れる範囲

- この鍵で PC にできるのは、2 つのサービスの起動だけです。TOTP も必要です。
- 自動終了は消し忘れへの対策です。`hogeyama` はパスワードなしで sudo できるので、乗っ取られたセッションは自動終了を止められます。
- Pi の `hogeyama` も sudo できるので、Pi の Claude が乗っ取られると、このページを書き換えて入力されたコードを盗めます。専用ユーザーでは防げません。

## Pi の Claude をやめる

このページから PC の Claude を起動でき、そこから `ssh raspi` で Pi に入れることを確かめてから、PC のセッションで行います。どれも実行前にユーザーに確認してください。

`ssh raspi` は Claude Code のサンドボックス内では失敗します（`Bad owner or permissions`）。サンドボックスの外で実行してください。

1. Pi の Remote Control を止める: `ssh raspi 'systemctl --user disable --now claude-remote-control'`
2. Pi の `~/.ssh/id_ed25519_pc` と `.pub`、`~/.ssh/config` の `Host pc`、`~/.local/bin/pc-login` を消す。
3. `modules/networking/ssh-from-pi.nix` から `raspi-claude-to-pc` の鍵を外す。TOTP と `Match Address` の設定は、このページが使うので残す。
4. `raspi/deploy.sh`、`claude-remote-control.service`、`pc-login`、`ssh_config` を消す。`raspi/CLAUDE.md` のうち Pi の説明と注意は、PC 側で読まれる場所に移す。
