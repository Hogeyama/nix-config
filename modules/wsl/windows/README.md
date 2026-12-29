# Windows 側の準備

デュアルブートの Windows でも、Pi の wake ページから Claude Remote Control を使えるようにします。NixOS-WSL の sshd が、Windows と同じアドレスで応答します。**まだ実機で試していません。**

1. WSL を使うユーザーで、管理者の PowerShell から実行する。Windows の OpenSSH サーバーが動いていれば止める。

   ```powershell
   powershell -ExecutionPolicy Bypass -File setup.ps1 -Distro NixOS
   ```
2. WSL の `~/nix-config` で `env.nix` を `isWsl = true` にして `nixos-rebuild switch` する。`~/repo` を作り、`claude` にログインする。SSH の鍵と TOTP のシークレットは sops から入る。
3. Windows を再起動し、**ログインしないまま** wake ページに Windows と出るか確かめる。出なければ、ログイン前に WSL が起動していない。

wake ページから電源を切るか OS を切り替えると、保存していない Windows の作業は失われます。
