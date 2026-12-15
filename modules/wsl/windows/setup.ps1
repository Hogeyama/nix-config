# Prepares Windows so that the Raspberry Pi can reach NixOS-WSL and power the PC
# on and off: see README.md. Run it in an administrator PowerShell, as the user
# that WSL belongs to:
#
#   powershell -ExecutionPolicy Bypass -File setup.ps1
#
# Running it again is harmless.
param(
  [string]$Distro = "NixOS",
  [string]$Raspi = "192.168.11.7"
)
$ErrorActionPreference = "Stop"

# Fast Startup only hibernates the kernel: Wake-on-LAN often cannot wake that,
# and NixOS must not touch disks that a hibernated Windows still holds.
Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" HiberbootEnabled 0 -Type DWord
Write-Host "Fast Startup: off"

# Let the wired adapter wake the PC. The names of these settings vary between
# drivers, so this does what it can and says what it could not.
foreach ($nic in Get-NetAdapter -Physical | Where-Object MediaType -eq "802.3") {
  try {
    Set-NetAdapterPowerManagement -Name $nic.Name -WakeOnMagicPacket Enabled
    Write-Host "Wake on magic packet: on for $($nic.Name)"
  } catch {
    Write-Warning "Turn on Wake on Magic Packet for $($nic.Name) in Device Manager: $_"
  }
}

# Mirrored networking puts WSL's sshd on Windows' own address, where the Pi
# already looks for the PC.
$wslconfig = Join-Path $env:USERPROFILE ".wslconfig"
$lines = if (Test-Path $wslconfig) { @(Get-Content $wslconfig) } else { @() }
if ($lines -match '^\s*networkingMode\s*=') {
  $lines = $lines -replace '^\s*networkingMode\s*=.*$', 'networkingMode=mirrored'
} elseif ($lines -match '^\s*\[wsl2\]\s*$') {
  $at = [array]::IndexOf($lines, ($lines -match '^\s*\[wsl2\]\s*$')[0])
  $lines = $lines[0..$at] + 'networkingMode=mirrored' + $lines[($at + 1)..($lines.Count)]
} else {
  $lines += '[wsl2]', 'networkingMode=mirrored'
}
Set-Content $wslconfig ($lines | Where-Object { $_ -ne $null })
Write-Host "$wslconfig`: networkingMode=mirrored"

# Hyper-V's firewall guards WSL in mirrored mode: let in SSH from the Pi only.
$wslCreator = "{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}"
Remove-NetFirewallHyperVRule -Name "claude-rc-ssh" -ErrorAction SilentlyContinue
New-NetFirewallHyperVRule -Name "claude-rc-ssh" -DisplayName "SSH from the Raspberry Pi to WSL" `
  -Direction Inbound -VMCreatorId $wslCreator -Protocol TCP -LocalPorts 22 -RemoteAddresses $Raspi | Out-Null
Write-Host "Hyper-V firewall: SSH from $Raspi allowed"

if (Get-Service sshd -ErrorAction SilentlyContinue | Where-Object Status -eq Running) {
  Write-Warning "Windows' own OpenSSH server is running and holds port 22: stop and disable it."
}

# WSL stops when nothing of Windows' is using it, so keep a process in it from
# boot, before anybody logs in. That needs the user's password.
$credential = Get-Credential -UserName "$env:USERDOMAIN\$env:USERNAME" -Message "Password, to start WSL at boot"
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\wsl.exe" `
  -Argument "-d $Distro --exec /run/current-system/sw/bin/sleep infinity"
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
  -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName "claude-rc WSL" -Action $action -Trigger $trigger -Settings $settings `
  -User $credential.UserName -Password $credential.GetNetworkCredential().Password -RunLevel Limited -Force | Out-Null
Write-Host "Scheduled task 'claude-rc WSL': starts $Distro at boot"

Write-Host "`nDone. Restart Windows, then check from the Pi: ssh claude-rc-ctl@<PC> list"
