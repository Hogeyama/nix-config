# 固定 IPv4 のトンネル

Pi で v6mig-ipip を動かし、LAN の IPv4 を固定 IPv4 から外へ出す。

```sh
raspi/tunnel/deploy.sh
```

`deploy.sh` は、`~/repo/v6mig-ipip` のツールと、sops で復号した `secrets/v6mig-ipip.conf` を Pi に送る。
