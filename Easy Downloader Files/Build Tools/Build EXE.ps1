# Builds the two EXE files of Easy Downloader (run it again after changing "Easy Downloader.ps1"):
#   1) Main folder\Easy Downloader.exe  - small launcher for the folder version
#   2) Main folder\Release\EasyDownloader.exe - the one file that users download; it gets its tools by itself
# To publish a new version use "Publish Update.ps1", which runs this and signs the result.
# Uses the C# compiler that comes with Windows (.NET Framework 4) - nothing to install.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore, WindowsBase

$tools   = $PSScriptRoot
$files   = Split-Path $tools -Parent                     # Easy Downloader Files
$main    = Split-Path $files -Parent                     # main folder
$single  = Join-Path $main 'Release'
$csc     = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$ico     = Join-Path $tools 'app.ico'
$work    = Join-Path $env:TEMP ('EasyDownloaderBuild-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $work | Out-Null

# ---------- icon (same look as the window icon) ----------
function New-IconPng([int]$n) {
    $dv = New-Object System.Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $g = New-Object System.Windows.Media.LinearGradientBrush ([System.Windows.Media.Color]::FromRgb(0x5B, 0x7C, 0xFF)), ([System.Windows.Media.Color]::FromRgb(0x8B, 0x5C, 0xF6)), 45
    $dc.DrawRoundedRectangle($g, $null, (New-Object System.Windows.Rect 0, 0, $n, $n), ($n / 4), ($n / 4))
    $ft = [System.Windows.Media.FormattedText]::new([string][char]0xE896, [Globalization.CultureInfo]::InvariantCulture, 'LeftToRight',
        (New-Object System.Windows.Media.Typeface 'Segoe MDL2 Assets'), ($n * 0.53), [System.Windows.Media.Brushes]::White)
    $dc.DrawText($ft, (New-Object System.Windows.Point (($n - $ft.Width) / 2), (($n - $ft.Height) / 2)))
    $dc.Close()
    $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $n, $n, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $ms = New-Object System.IO.MemoryStream
    $enc.Save($ms)
    return , $ms.ToArray()
}
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = @($sizes | ForEach-Object { , (New-IconPng $_) })
$fs = [IO.File]::Create($ico); $bw = New-Object IO.BinaryWriter $fs
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i] % 256
    $bw.Write([byte]$s); $bw.Write([byte]$s); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write($p) }
$bw.Close()

# ---------- source with a build stamp ----------
$version = '1.0.0'; if ([IO.File]::ReadAllText((Join-Path $files 'Easy Downloader.ps1')) -match "(?m)^\`$AppVersion = '([\d.]+)'") { $version = $matches[1] }
$src = Join-Path $work 'Launcher.cs'
$code = [IO.File]::ReadAllText((Join-Path $tools 'Launcher.cs')).Replace('%BUILD%', (Get-Date).ToString('yyyyMMddHHmmss')).Replace('%VERSION%', $version)
[IO.File]::WriteAllText($src, $code, (New-Object System.Text.UTF8Encoding($true)))
$common = @('/nologo', '/target:winexe', '/optimize+', '/codepage:65001', "/win32icon:$ico",
            '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll')

function Invoke-Csc([string[]]$extra, [string]$out) {
    $all = $common + $extra + @("/out:$out", $src)
    & $csc ($all | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
    if ($LASTEXITCODE -ne 0) { throw "Compile failed: $out" }
}

# ---------- 1) launcher for the folder version ----------
Invoke-Csc @() (Join-Path $main 'Easy Downloader.exe')
Write-Host 'OK  Easy Downloader.exe (launcher)'

# ---------- 2) single-file version ----------
$payload = @(
    @('always', 'Easy Downloader.ps1', (Join-Path $files 'Easy Downloader.ps1')),
    @('always', 'Setup Tools.ps1', (Join-Path $files 'Setup Tools.ps1')),
    @('always', 'Batch Scripts/9-01 Tools - Cleanup Downloads.bat', (Join-Path $files 'Batch Scripts\9-01 Tools - Cleanup Downloads.bat'))
)
$res = @()
$n = 0
foreach ($p in $payload) {
    if (-not $p[2]) { Write-Host "skip $($p[1]) (not found)"; continue }
    $gz = Join-Path $work ("p$n.gz"); $n++
    $in = [IO.File]::OpenRead($p[2]); $out = [IO.File]::Create($gz)
    $z = New-Object IO.Compression.GZipStream $out, ([IO.Compression.CompressionLevel]::Optimal)
    $in.CopyTo($z); $z.Close(); $in.Close()
    $res += "/resource:$gz,payload/$($p[0])/$($p[1])"
    Write-Host ("pack {0}  {1:N1} MB -> {2:N1} MB" -f $p[1], ((Get-Item $p[2]).Length / 1MB), ((Get-Item $gz).Length / 1MB))
}
New-Item -ItemType Directory -Force $single | Out-Null
Invoke-Csc $res (Join-Path $single 'EasyDownloader.exe')
Write-Host ("OK  single file: {0} ({1:N1} MB)" -f (Join-Path $single 'EasyDownloader.exe'), ((Get-Item (Join-Path $single 'EasyDownloader.exe')).Length / 1MB))

Remove-Item -Recurse -Force $work
