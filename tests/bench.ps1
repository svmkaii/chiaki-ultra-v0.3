param([string]$FFmpeg="ffmpeg.exe", [string]$OutDir=(Join-Path $PSScriptRoot ("bench-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))), [switch]$Display)
$ErrorActionPreference="Stop"
$exe = Join-Path (Split-Path -Parent $PSScriptRoot) "portable\chiaki.exe"
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Exécutable absent." }
if (Test-Path -LiteralPath $OutDir) { throw "Choisis un dossier de résultats inexistant." }
$OutDir = (New-Item -ItemType Directory -Path $OutDir).FullName
$ErrorActionPreference='Stop'
$ff=$FFmpeg
foreach ($id in @("avc","hevc","hdr","720")) {
 $codec = if ($id -eq 'avc') { @('-c:v','libx264','-preset','ultrafast','-tune','zerolatency','-threads','4','-f','h264') } else { @('-c:v','libx265','-preset','ultrafast','-tune','zerolatency','-x265-params','pools=4:frame-threads=2:log-level=error:bframes=0','-f','hevc') }
 $size = if ($id -eq '720') {'1280x720'} else {'1920x1080'}
 $hdr = if ($id -eq 'hdr') {@('-pix_fmt','yuv420p10le','-color_primaries','bt2020','-color_trc','smpte2084','-colorspace','bt2020nc')} else {@('-pix_fmt','yuv420p')}
 if ($id -eq "hdr") { $codec[7] = "pools=4:frame-threads=2:log-level=error:bframes=0:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc" }
 & $ff -nostdin -loglevel error -y -f lavfi -i "testsrc2=size=$($size):rate=60" -frames:v 150 @hdr @codec (Join-Path $OutDir "$id.es")
 if ($LASTEXITCODE) {exit $LASTEXITCODE}
}
function Invoke-UltraTest([string]$name) {
    $proc = Start-Process -FilePath $exe -WindowStyle Hidden -ArgumentList @("--ultra-$name", ('"'+$OutDir+'"')) -Wait -PassThru
    if ($proc.ExitCode -ne 0) {throw "Échec de $name ($($proc.ExitCode))"}
}
Invoke-UltraTest bench
if ($Display) {
    $old = $env:CHIAKI_TEST_PRESENT
    try {
        foreach ($mode in 0,1,2,3) {
            $env:CHIAKI_TEST_PRESENT=[string]$mode
            Invoke-UltraTest check
            Copy-Item -LiteralPath (Join-Path $OutDir check.txt) -Destination (Join-Path $OutDir "check$mode.txt")
        }
    } finally { $env:CHIAKI_TEST_PRESENT=$old }
}
Write-Output $OutDir
