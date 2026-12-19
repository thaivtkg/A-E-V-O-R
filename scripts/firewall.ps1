#Requires -RunAsAdministrator
param([string]$Program="$env:LOCALAPPDATA\Programs\Aevor\Aevor.exe",[switch]$Remove)
$ErrorActionPreference='Stop'
if (!$Remove) { $Program=(Resolve-Path -LiteralPath $Program).Path }
foreach ($item in @(@('TCP',47431),@('UDP',5353))) {
    $name="Aevor-LAN-$($item[0])"
    if (Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue) {
        Remove-NetFirewallRule -Name $name
    }
    if (!$Remove) {
        New-NetFirewallRule -Name $name -DisplayName $name -Direction Inbound -Program $Program -Profile Private -RemoteAddress LocalSubnet -Protocol $item[0] -LocalPort $item[1] -Action Allow
    }
}
