# v6mig-ipip トンネルの配置（raspi）

Raspberry Pi を v6mig-ipip トンネルの終端にし、LAN の端末の IPv4 を固定 IPv4 から外へ出すための設定です。ツール本体は別リポジトリ（既定では `~/repo/v6mig-ipip`）にあります。Claude Remote Control などの設定は `../deploy.sh` が受け持ち、ここでは扱いません。

```sh
raspi/tunnel/deploy.sh -c ~/repo/v6mig-ipip/v6mig-ipip.conf -w wlan0 raspi   # 初回: 設定ファイルも送る
raspi/tunnel/deploy.sh raspi                # 以降: ツールとファイアウォールだけ更新
raspi/tunnel/deploy.sh -t ~/src/v6mig-ipip raspi   # ツールの場所を指定する
```

SSH 越しに、次のものを配置します。変わったものだけを入れ替えます。

- ツール本体（`/usr/local/bin/v6mig_ipip.py`）
- systemd ユニット
- nftables のファイアウォール設定（`nftables.conf` を `/etc/nftables.conf` に置く）
- IPv4 転送を有効にする sysctl（`sysctl.conf` を `/etc/sysctl.d/90-v6mig-ipip.conf` に置き、すぐ反映する）

更新の扱いは次のとおりです。

- サービスを再起動するのは、ツール、ユニット、設定ファイルのどれかが変わったときだけです。
- ファイアウォールの設定が変わったときは、60 秒後に元に戻るタイマーを仕掛けてから適用します。新しい SSH 接続が通ったらタイマーを止めて保存します。接続が通らなければ、元の規則に戻ります。
- 設定ファイル（`/etc/v6mig-ipip.conf`）は、ID とパスワードが入っているので、`-c` を付けたときだけ送ります。`WAN_IF` は `-w` の値（既定は `wlan0`）に置き換えます。このリポジトリには入れないでください。

## ファイアウォール

`nftables.conf` は、トンネル側から入ってくる通信を、こちらから始めた通信の応答、ICMP、WireGuard（UDP 51820）以外すべて遮断し、LAN（`192.168.11.0/24` とリンクローカル）からの通信はすべて通します。LAN のアドレスやインターフェース名が違う場合は、ファイル冒頭の `define` を書き換えてください。

LAN の端末から Pi に送られてきた IPv4 は、トンネルへ転送します。送信元は Pi の固定 IPv4 に書き換えます（masquerade）。TCP の MSS はトンネルに収まる 1420 に抑えます。IPv6 は転送しません。

WireGuard（`wg0`、`10.8.0.0/24`）のピアは、Pi と LAN に接続できます。ピアからトンネル経由でインターネットへ出る通信は通しません。WireGuard 自体の設定（`wg0.conf` と鍵）は Pi にだけあり、このスクリプトでは配置しません。

## LAN の PC の IPv4 を Pi のトンネル経由にする

この NixOS の PC では `modules/networking/v6mig-gateway.nix` がルートを管理します。Pi が応答する間だけ Pi を向くデフォルトルートを足し、応答しなくなると元に戻すので、手動の設定は要りません。

NetworkManager を使うほかの PC では、Pi（`192.168.11.7`）を向くデフォルトルートを、DHCP で入るもの（metric 100 など）より小さい metric で足します。

```sh
nmcli con mod "Wired connection 1" +ipv4.routes "0.0.0.0/0 192.168.11.7 50"
nmcli con up "Wired connection 1"
ip route get 1.1.1.1          # via 192.168.11.7 になっていれば切り替わっている
curl -4 https://ifconfig.co   # Pi の固定 IPv4 が返る
```

IPv6 と LAN 内の通信、DNS（ルーター宛て）はこれまでどおり直接届きます。この方法では、Pi やトンネルが止まると PC の IPv4 のインターネット接続も止まります。そのときは次で元に戻します。

```sh
nmcli con mod "Wired connection 1" -ipv4.routes "0.0.0.0/0 192.168.11.7 50"
nmcli con up "Wired connection 1"
```
