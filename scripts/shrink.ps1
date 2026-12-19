param([ValidateSet('scan','weigh')][string]$Mode = 'scan')
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot)
try {
    $tools = if ($env:AEVOR_TOOLS) { $env:AEVOR_TOOLS } else { 'E:\Tools\Aevor' }
    $prefix = Join-Path $tools 'shrink'
    $cli = Join-Path $prefix 'node_modules\.bin\shrink-anything.cmd'
    if (!(Test-Path $cli)) {
        npm.cmd install --prefix $prefix --ignore-scripts --no-audit --no-fund '@el4cteo/shrink-anything@0.5.5'
        if ($LASTEXITCODE) { throw 'Installation failed' }
    }
    if ($Mode -eq 'scan') { & $cli scan --all }
    else { & $cli weigh dist }
    if ($LASTEXITCODE) { throw 'shrink-anything failed' }
} finally {
    Pop-Location
}
