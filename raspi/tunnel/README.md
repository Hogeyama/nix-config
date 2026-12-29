# v6mig-ipip トンネル（raspi）

LAN の IPv4 を、Pi のトンネルを通して固定 IPv4 から外へ出します。この PC は、Pi が応答する間だけそこを通ります（`modules/networking/v6mig-gateway.nix`）。

```sh
raspi/tunnel/deploy.sh -c ~/repo/v6mig-ipip/v6mig-ipip.conf   # 初回。設定ファイルも送る
raspi/tunnel/deploy.sh                                        # 以降
```

`v6mig-ipip.conf` にはパスワードが入っているので、コミットしないこと。

WireGuard の設定（Pi の `/etc/wireguard/`）は手で置いたものです。控えは `pass` の `raspi/wireguard/` にあります。
