# Dot-source for the current PowerShell session. Override AEVOR_TOOLS on other PCs.
if (!$env:AEVOR_TOOLS) { $env:AEVOR_TOOLS = 'E:\Tools\Aevor' }
$env:FLUTTER_ROOT = Join-Path $env:AEVOR_TOOLS 'flutter'
$env:ANDROID_HOME = Join-Path $env:AEVOR_TOOLS 'android'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_AVD_HOME = Join-Path $env:AEVOR_TOOLS 'avd'
$env:Path = "$env:FLUTTER_ROOT\bin;$env:ANDROID_HOME\platform-tools;$env:Path"
