# 固定 IP なしで WireGuard につなぐ（raspi）

natts（別リポジトリ、既定では `~/repo/natts`）を Pi で動かし、家のルーター側の共有 IPv4（DS-Lite）から WireGuard につなげるようにします。

natts は `wlan0` の UDP 30000 で受けたものを、Pi の WireGuard（`127.0.0.1:51820`）へ渡します。外から見えるアドレスとポートは NAT が決めて途中で変わることもあるので、natts が調べて `wg.example.com` の A レコードと TXT レコード（`wg-port=<ポート>`）に書きます。スマホの natts アプリはこれを読んで接続します。公式の WireGuard アプリは TXT を読めません。

```sh
raspi/tunnel/deploy.sh raspi                                       # UDP 30000 を開ける
CF_API_TOKEN=... raspi/natts/deploy.sh -f wg.example.com raspi    # 初回
raspi/natts/deploy.sh raspi                                        # 以降: natts だけ更新
```

トークンには そのドメインの DNS を編集する権限が要ります。Pi の `/etc/natts/env` にだけ置き、このリポジトリには入れないでください。

既定の経路が固定 IP のトンネル（`v6mig-ipip`）を向いていても、natts の待ち受けは `wlan0` に固定しているので影響を受けません。固定 IP の側の WireGuard もそのまま使えます。
