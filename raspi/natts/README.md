# natts

固定 IPv4 を使わずに、外から Pi の WireGuard へつなぐ。本体は `~/repo/natts`。

```sh
raspi/tunnel/deploy.sh                          # UDP 30000 を開ける
raspi/natts/deploy.sh -f wg.example.com -t      # 初回。Cloudflare の API トークンを入力する
raspi/natts/deploy.sh                           # 2 回目以降
```

API トークンは、Cloudflare の管理画面で「ゾーン / DNS / 編集」の権限を付けて作る。
