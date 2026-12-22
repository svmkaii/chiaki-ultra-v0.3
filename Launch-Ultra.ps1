param([switch]$NoOverflow)
$ErrorActionPreference = 'Stop'
$exe = Join-Path $PSScriptRoot 'portable\chiaki.exe'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Compile Chiaki Ultra avec build.sh avant de lancer.' }
$old = [Environment]::GetEnvironmentVariable('CHIAKI_ENABLE_PENDING_OVERFLOW', 'Process')
try {
    if ($NoOverflow) { $env:CHIAKI_ENABLE_PENDING_OVERFLOW = '0' }
    else { Remove-Item Env:CHIAKI_ENABLE_PENDING_OVERFLOW -ErrorAction SilentlyContinue }
    Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe)
} finally {
    [Environment]::SetEnvironmentVariable('CHIAKI_ENABLE_PENDING_OVERFLOW', $old, 'Process')
}
