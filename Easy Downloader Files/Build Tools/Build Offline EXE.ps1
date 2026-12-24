# Builds the locked / offline single EXE: ..\..\Release Offline\EasyDownloader-Offline.exe
# The program's code is compressed inside the EXE and runs from memory; there is no tie to GitHub,
# and no self-update. The helper tools (yt-dlp, ffmpeg, aria2, deno) still download and update normally.
# Uses the C# compiler that ships with Windows (.NET Framework 4) - nothing to install.
param([string]$OutDir)
$ErrorActionPreference = 'Stop'
$tools  = $PSScriptRoot
$files  = Split-Path $tools -Parent                      # Easy Downloader Files
$main   = Split-Path $files -Parent                       # main folder
if (-not $OutDir) { $OutDir = Join-Path $main 'Release Offline' }
$csc    = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$ico    = Join-Path $tools 'app.ico'
$py     = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $py) { $py = (Get-Command python3 -ErrorAction SilentlyContinue).Source }
if (-not $py) { throw 'Python is needed to build the offline EXE.' }
$work   = Join-Path $env:TEMP ('EasyDownloaderOffline-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $work | Out-Null

try {
    $version = '1.0.0'
    if ([IO.File]::ReadAllText((Join-Path $files 'Easy Downloader.ps1')) -match "(?m)^\`$AppVersion = '([\d.]+)'") { $version = $matches[1] }

    # transform + embed the scripts (see make_offline.py)
    & $py (Join-Path $tools 'make_offline.py') (Join-Path $files 'Easy Downloader.ps1') (Join-Path $files 'Setup Tools.ps1') $work
    if ($LASTEXITCODE -ne 0) { throw 'make_offline.py failed' }
    $gz = Join-Path $work 'app.gz'

    # the embedded code must parse (read as UTF-8, the way the launcher pipes it)
    $err = $null
    $txt = [IO.File]::ReadAllText((Join-Path $work 'main_offline.ps1'), (New-Object System.Text.UTF8Encoding($false)))
    [void][Management.Automation.Language.Parser]::ParseInput($txt, [ref]$null, [ref]$err)
    if ($err.Count) { throw "the offline code has an error in line $($err[0].Extent.StartLineNumber): $($err[0].Message)" }

    $src = Join-Path $work 'LauncherLocked.cs'
    [IO.File]::WriteAllText($src, [IO.File]::ReadAllText((Join-Path $tools 'LauncherLocked.cs')).Replace('%VERSION%', $version), (New-Object System.Text.UTF8Encoding($true)))

    New-Item -ItemType Directory -Force $OutDir | Out-Null
    $exe = Join-Path $OutDir 'EasyDownloader-Offline.exe'
    $all = @('/nologo', '/target:winexe', '/optimize+', '/codepage:65001', "/win32icon:$ico",
             '/r:System.Windows.Forms.dll', "/resource:$gz,app", "/out:$exe", $src)
    & $csc ($all | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
    if ($LASTEXITCODE -ne 0) { throw 'Compile failed' }
    Write-Host ("OK  offline EXE: {0} ({1:N0} KB)" -f $exe, ((Get-Item $exe).Length / 1KB))
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
