# Windows 側の準備（デュアルブートの Windows で Remote Control）

PC は NixOS と Windows のデュアルブートです。Pi の wake ページは、どちらが起動していても `192.168.11.4:22` に SSH で入ります。

- NixOS が起動しているとき：NixOS の sshd が応答する
- Windows が起動しているとき：NixOS-WSL の sshd が mirrored networking で Windows のアドレスを共有して応答する

`../../networking/claude-rc` は両方で動き、`claude-rc-ctl` の次のコマンドで OS を切り替えます。

| コマンド | NixOS で | Windows（WSL）で |
|---|---|---|
| `list` | `"os": "nixos"` | `"os": "windows"` |
| `switch-os` | `auto-windows` を一度だけ選んで再起動 | `shutdown.exe /r`（既定の NixOS に戻る） |
| `poweroff` | `systemctl poweroff` | `shutdown.exe /s` |

Wake-on-LAN で起動すると、systemd-boot の既定どおりまず NixOS が立ち上がります。

## 手順

1. 管理者の PowerShell で `setup.ps1` を実行する（WSL を使うユーザーで実行すること）。次の設定をまとめて行います。
   - 高速スタートアップを無効にする
   - 有線 NIC の Wake on Magic Packet を有効にする
   - `.wslconfig` に `networkingMode=mirrored` を書く（Windows 11 22H2 以降が必要）
   - Hyper-V ファイアウォールで Pi からの 22 番だけを通す
   - 起動時に WSL を立ち上げるタスクを登録する

   ```powershell
   powershell -ExecutionPolicy Bypass -File setup.ps1 -Distro NixOS
   ```
2. Windows の OpenSSH サーバーを使っているなら止める（22 番が衝突するため）。
3. WSL で `nixos-rebuild switch` を実行する。`env.nix` は `isWsl = true` にしておくこと。
4. WSL 側にも NixOS と同じものを用意する。
   - `~/.google_authenticator`：TOTP のシークレット。NixOS 側からコピーするか、`google-authenticator` で作り直す
   - `~/nix-config` と `~/repo`：Remote Control の作業ディレクトリ
   - `claude` へのログイン
5. Pi に WSL のホスト鍵を登録する。WSL と NixOS ではホスト鍵が違います。
   - WSL で `cat /etc/ssh/ssh_host_ed25519_key.pub` を表示する
   - Pi のユーザーの `~/.ssh/known_hosts` に `192.168.11.4 ssh-ed25519 AAAA…` の形で 1 行追加する
   - Pi で wake ページの `sudo ./install.sh` を実行し直す。両方の鍵が claude-wake に渡ります
6. Windows を再起動し、ログインしないまま Pi から `sudo -u claude-wake ssh … claude-rc-ctl@192.168.11.4 list` を実行して確認する。

## 未確認のこと

- ログイン前に起動したタスク（「ログオンしているかどうかにかかわらず実行」）から WSL が立ち上がるか。立ち上がらない場合は、自動ログインにする方法が代わりになる。
- sshd から起動したプロセスが WSL interop を使えるか。`claude-rc-power` は `/run/WSL/*_interop` を順に試す。
- `shutdown.exe /t 5` は `/f` を含むので、保存していない Windows アプリの作業は失われる。
