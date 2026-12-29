# Windows の準備

Windows で起動しているときも、wake ページから Claude Remote Control を使えるようにする。

1. Windows の OpenSSH サーバーを止め、管理者の PowerShell で実行する。

   ```powershell
   powershell -ExecutionPolicy Bypass -File setup.ps1
   ```
2. WSL で `env.nix` を `isWsl = true` にして `nixos-rebuild switch` する。`~/repo` を作り、`claude` にログインする。
3. Windows を再起動し、ログインせずに wake ページを開く。PC の OS が Windows と出れば成功。

wake ページで電源オフか OS の切り替えを押すと、Windows は開いているアプリを強制終了する。
