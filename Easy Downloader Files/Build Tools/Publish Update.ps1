# Publishes a new version of Easy Downloader to GitHub. Start it from "نشر تحديث جديد.bat" in the main folder.
#   1) asks for the version number and what is new   2) builds the EXE   3) signs it   4) pushes it
# GitHub then makes the release by itself (.github\workflows\release.yml) and every user gets the notice within a day.
param([string]$Version, [string]$Notes, [switch]$NoPush)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
$tools = $PSScriptRoot
$files = Split-Path $tools -Parent
$main  = Split-Path $files -Parent
$app   = Join-Path $files 'Easy Downloader.ps1'
$rel   = Join-Path $main 'Release'
$KeyFile = Join-Path $env:USERPROFILE 'Easy Downloader Signing Key\private-key.xml'      # never inside the project
$utf8 = New-Object System.Text.UTF8Encoding($false)
$bom  = New-Object System.Text.UTF8Encoding($true)

function Invoke-Git {
    $ErrorActionPreference = 'Continue'      # git writes its progress to stderr
    & git -C $main @args
    if ($LASTEXITCODE -ne 0) { throw "git $($args[0]) failed" }
}

$code = [IO.File]::ReadAllText($app)
if ($code -notmatch "(?m)^\`$AppVersion = '(\d+\.\d+\.\d+)'") { throw 'AppVersion not found' }
$now = $matches[1]
if (-not (Test-Path -LiteralPath $KeyFile)) { throw "Signing key not found: $KeyFile" }

Write-Host "Current version: $now"
if (-not $Version) { $Version = (Read-Host 'New version (like 4.2.0)').Trim() }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'The version must look like 4.2.0' }
if (-not $NoPush -and @(Invoke-Git tag --list "v$Version").Count) { throw "Version $Version was already published" }
if ([version]$Version -lt [version]$now) { throw "The version must not be older than $now" }
if (-not $Notes) {
    Write-Host 'What is new? One change per line; an empty line ends the list:'
    $l = @(); while ($true) { $x = Read-Host '-'; if (-not $x.Trim()) { break }; $l += $x.Trim() }
    $Notes = $l -join "`n"
}

# ---------- build ----------
$code = [regex]::Replace($code, "(?m)^\`$AppVersion = '[\d.]+'", "`$AppVersion = '$Version'")
[IO.File]::WriteAllText($app, $code, $bom)
$err = $null; [void][Management.Automation.Language.Parser]::ParseFile($app, [ref]$null, [ref]$err)
if ($err.Count) { throw "Easy Downloader.ps1 has an error in line $($err[0].Extent.StartLineNumber): $($err[0].Message)" }
& (Join-Path $tools 'Build EXE.ps1')
$exe = Join-Path $rel 'EasyDownloader.exe'

# ---------- sign ----------
$data = $utf8.GetBytes((ConvertTo-Json -Compress ([ordered]@{
    version = $Version; date = (Get-Date).ToString('yyyy-MM-dd'); sha256 = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash; notes = $Notes })))
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
$pub = New-Object Security.Cryptography.RSACryptoServiceProvider
try {
    $rsa.PersistKeyInCsp = $false; $pub.PersistKeyInCsp = $false
    $rsa.FromXmlString([IO.File]::ReadAllText($KeyFile))
    $sig = $rsa.SignData($data, 'SHA256')
    # the key inside the program must accept it, or no user could ever update
    if ([IO.File]::ReadAllText((Join-Path $files 'Setup Tools.ps1')) -notmatch "\`$AppKey = '([^']+)'") { throw 'AppKey not found' }
    $pub.FromXmlString($matches[1])
    if (-not $pub.VerifyData($data, 'SHA256', $sig)) { throw 'The signing key does not belong to this program' }
} finally { $rsa.Dispose(); $pub.Dispose() }
[IO.File]::WriteAllText((Join-Path $rel 'latest.json'), (ConvertTo-Json ([ordered]@{ data = [Convert]::ToBase64String($data); signature = [Convert]::ToBase64String($sig) })), $utf8)
$list = (@($Notes -split "`n" | Where-Object { $_.Trim() } | ForEach-Object { '- ' + $_.Trim() }) -join "`n")
$how = [IO.File]::ReadAllText((Join-Path $tools 'release-notes.md'))
[IO.File]::WriteAllText((Join-Path $rel 'notes.md'), $how.Replace('%NOTES%', $list), $utf8)
Write-Host "OK  version $Version is built and signed"
if ($NoPush) { return }

# ---------- publish ----------
Invoke-Git add -A
if (@(Invoke-Git status --porcelain).Count) { Invoke-Git commit -q -m "Easy Downloader $Version" }
# the code first, then the tag: sent together, GitHub may miss the tag and make no release
Invoke-Git push -q origin HEAD:main
Start-Sleep -Seconds 5
Invoke-Git tag "v$Version"
Invoke-Git push -q origin "v$Version"

# ---------- is it really out? ----------
if ([IO.File]::ReadAllText((Join-Path $files 'Setup Tools.ps1')) -notmatch "\`$AppRepo = '([^']+)'") { throw 'AppRepo not found' }
$repo = $matches[1]; $mine = [IO.File]::ReadAllText((Join-Path $rel 'latest.json')).Trim()
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Write-Host 'Sent to GitHub, waiting for the release ...'
for ($i = 0; $i -lt 36; $i++) {
    Start-Sleep -Seconds 5
    try {
        $wc = New-Object Net.WebClient; $wc.Encoding = $utf8
        if ($wc.DownloadString("$repo/latest/download/latest.json").Trim() -eq $mine) { Write-Host "OK  version $Version is out: $repo/latest"; return }
    } catch { }
}
Write-Host "The release did not appear yet. Look at $($repo -replace '/releases$', '/actions')"
