# Gets the helper programs of Easy Downloader from their official releases into the "Tools" folder.
# Started by "Easy Downloader.ps1"; nothing to run by hand.
#   -Need  any of: engine,deno,aria2,ffmpeg   (helper programs)
#          check                              (is there a new version of Easy Downloader?)
#          app                                (download it; -Current = the version that is running)
# Every download is checked against its published SHA-256 and test-run before it is used.
# Each version is unpacked in a new folder, so downloads that are running are never disturbed.
param([string]$Root, [string]$Need, [string]$Current = '0.0.0')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$Tools = Join-Path $Root 'Tools'
$X64 = [Environment]::Is64BitOperatingSystem
$EngineRepo = 'https://github.com/yt-dlp/yt-dlp-nightly-builds/releases'
$DenoRepo = 'https://github.com/denoland/deno/releases'
$FfmpegRepo = 'https://github.com/yt-dlp/FFmpeg-Builds/releases'
$AriaRepo = 'https://github.com/aria2/aria2/releases'

function Say([string]$s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }

# https on every hop, also after a redirect
function Open-Url([string]$Url, [long]$From = 0, [switch]$NoFollow) {
    for ($i = 0; $i -lt 8; $i++) {
        if ($Url -notmatch '^https://') { throw "not https: $Url" }
        $r = [Net.HttpWebRequest]::Create($Url)
        $r.UserAgent = 'EasyDownloader'; $r.AllowAutoRedirect = $false; $r.Timeout = 20000; $r.ReadWriteTimeout = 30000
        if ($From -gt 0) { $r.AddRange($From) }
        $resp = $r.GetResponse()
        $code = [int]$resp.StatusCode
        if ($code -lt 300 -or $code -ge 400) { return $resp }
        $next = [Uri]::new([Uri]$Url, $resp.Headers['Location']).AbsoluteUri
        $resp.Close()
        if ($NoFollow) { return $next }
        $Url = $next
    }
    throw 'too many redirects'
}
function Get-LatestTag([string]$Repo) {
    $u = Open-Url "$Repo/latest" -NoFollow
    if ($u -is [string] -and $u -match '/releases/tag/([\w.\-]+)$') { return $matches[1] }
    throw "no release found: $Repo"
}
function Get-Text([string]$Url) {
    $resp = Open-Url $Url
    $sr = New-Object IO.StreamReader $resp.GetResponseStream()
    try { return $sr.ReadToEnd() } finally { $sr.Close(); $resp.Close() }
}
# a dropped connection continues from where it stopped
function Save-Url([string]$Url, [string]$Dest, [string]$Name) {
    for ($try = 1; ; $try++) {
        $resp = $null; $fs = $null
        try {
            $have = 0L; if (Test-Path -LiteralPath $Dest) { $have = (Get-Item -LiteralPath $Dest).Length }
            $resp = Open-Url $Url $have
            if ($have -and [int]$resp.StatusCode -ne 206) { $have = 0L }
            $total = $have + $resp.ContentLength
            $fs = New-Object IO.FileStream $Dest, $(if ($have) { [IO.FileMode]::Append } else { [IO.FileMode]::Create })
            $in = $resp.GetResponseStream(); $buf = New-Object byte[] 262144; $last = -1
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $fs.Write($buf, 0, $n); $have += $n
                $pct = [int][Math]::Floor(100 * $have / [Math]::Max(1, $total))
                if ($pct -ne $last) { $last = $pct; Say "SETUP $Name $pct" }
            }
            if ($resp.ContentLength -ge 0 -and $have -ne $total) { throw 'connection closed early' }
            return
        } catch {
            # 416: what is on disk is longer than the real file, so it is damaged
            if ($_.Exception.ToString() -match '\(416\)') { [IO.File]::Delete($Dest) }
            if ($try -ge 4) { throw }
            Say "retry $try ($Name): $($_.Exception.Message)"
        } finally { if ($fs) { $fs.Close() }; if ($resp) { $resp.Close() } }
        Start-Sleep -Seconds (3 * $try)
    }
}
function Find-Hash([string]$Text, [string]$File) {
    foreach ($l in $Text -split "`r?`n") { if ($l -match '^([0-9a-fA-F]{64})\s+\*?(.+)$' -and $matches[2].Trim() -eq $File) { return $matches[1] } }
    # deno publishes the output of Get-FileHash: "Hash : ABC..."
    if ($Text -match '(?m)^\s*Hash\s*:\s*([0-9a-fA-F]{64})\s*$') { return $matches[1] }
    throw "no checksum for $File"
}
function Test-Hash([string]$File, [string]$Hash) { return ((Test-Path -LiteralPath $File) -and (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -eq $Hash) }
function Remove-Tree([string]$Path) { try { [IO.Directory]::Delete($Path, $true) } catch { } }
function Move-Folder([string]$From, [string]$To) {
    for ($i = 1; ; $i++) {     # an antivirus often holds new files for a moment
        try { [IO.Directory]::Move($From, $To); return } catch { if ($i -ge 6) { throw } }
        Start-Sleep -Milliseconds 700
    }
}

# $Pick: which files of the archive to take ($null = all, with their folders)
function Install-Zip([string]$Name, [string]$Url, [string]$Hash, [string]$Folder, [string]$Pick, [string]$Exe, [string]$VersionArg, [string]$Version) {
    $id = [guid]::NewGuid().ToString('N').Substring(0, 8)
    # named after its checksum: a download that was cut off, even by closing the program, continues next time
    $zip = Join-Path $Tools ".get-$Name-$($Hash.Substring(0, 12)).zip"; $tmp = Join-Path $Tools ".new-$id"
    try {
        if (-not (Test-Hash $zip $Hash)) { Save-Url $Url $zip $Name }
        Say "SETUP $Name install"
        if (-not (Test-Hash $zip $Hash)) { [IO.File]::Delete($zip); throw 'checksum does not match' }
        [void][IO.Directory]::CreateDirectory($tmp)
        $base = [IO.Path]::GetFullPath($tmp) + '\'
        $z = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            foreach ($e in $z.Entries) {
                if (-not $e.Name) { continue }
                if ($Pick) { if ($e.FullName -notmatch $Pick) { continue }; $rel = $e.Name } else { $rel = $e.FullName }
                $out = [IO.Path]::GetFullPath((Join-Path $tmp $rel))
                if (-not $out.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { throw 'bad path in archive' }
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
            }
        } finally { $z.Dispose() }
        foreach ($x in $Exe -split ',') {
            $ver = @(& (Join-Path $tmp $x) $VersionArg)      # all of it: stopping early would end the program with an error
            if ($LASTEXITCODE -ne 0) { throw "$x does not start (code $LASTEXITCODE)" }
            Say "$x : $($ver[0])"
        }
        [IO.File]::WriteAllText((Join-Path $tmp 'version.txt'), $Version)
        $to = Join-Path $Tools $Folder
        if (Test-Path -LiteralPath $to) { $old = Join-Path $Tools ".old-$id"; Move-Folder $to $old; Remove-Tree $old }
        Move-Folder $tmp $to
        try { [IO.File]::Delete($zip) } catch { }
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Tree $tmp }
    }
}

function Install-Engine {
    $tag = Get-LatestTag $EngineRepo
    if (Test-Path -LiteralPath (Join-Path $Tools "yt-dlp-$tag\yt-dlp.exe")) { return $false }
    $file = if ($X64) { 'yt-dlp_win.zip' } else { 'yt-dlp_win_x86.zip' }
    $hash = Find-Hash (Get-Text "$EngineRepo/download/$tag/SHA2-256SUMS") $file
    Install-Zip 'engine' "$EngineRepo/download/$tag/$file" $hash "yt-dlp-$tag" '' 'yt-dlp.exe' '--version' $tag
    # older versions: a folder in use cannot be renamed, so it stays until the next update
    foreach ($d in @(Get-ChildItem -LiteralPath $Tools -Directory | Where-Object { $_.Name -match '^yt-dlp-[\d.]+$' -and $_.Name -ne "yt-dlp-$tag" })) {
        $old = Join-Path $Tools ('.old-' + $d.Name)
        try { [IO.Directory]::Move($d.FullName, $old); Remove-Tree $old } catch { }
    }
    return $true
}
function Install-Deno {
    if (-not $X64) { return $false }
    $tag = Get-LatestTag $DenoRepo
    $v = Join-Path $Tools 'deno\version.txt'
    if ((Test-Path -LiteralPath $v) -and [IO.File]::ReadAllText($v).Trim() -eq $tag) { [IO.File]::SetLastWriteTime($v, (Get-Date)); return $false }
    $file = 'deno-x86_64-pc-windows-msvc.zip'
    $hash = Find-Hash (Get-Text "$DenoRepo/download/$tag/$file.sha256sum") $file
    Install-Zip 'deno' "$DenoRepo/download/$tag/$file" $hash 'deno' '^deno\.exe$' 'deno.exe' '--version' $tag
    return $true
}
function Install-Aria {
    # aria2 publishes no checksum file; these are the ones in Microsoft's winget catalogue
    $bit = '64'; $hash = '67D015301EEF0B612191212D564C5BB0A14B5B9C4796B76454276A4D28D9B288'
    if (-not $X64) { $bit = '32'; $hash = '35F6514CC5DD7E98A87B3C4C2D25A0754B9B063DBE59BC0F22D483464F61E5B6' }
    Install-Zip 'aria2' "$AriaRepo/download/release-1.37.0/aria2-1.37.0-win-${bit}bit-build1.zip" $hash 'aria2' '/aria2c\.exe$' 'aria2c.exe' '--version' '1.37.0'
    return $true
}
function Install-Ffmpeg {
    $file = "ffmpeg-master-latest-win$(if ($X64) { '64' } else { '32' })-gpl-shared.zip"
    $hash = Find-Hash (Get-Text "$FfmpegRepo/download/latest/checksums.sha256") $file
    Install-Zip 'ffmpeg' "$FfmpegRepo/download/latest/$file" $hash 'ffmpeg' '/bin/(ffmpeg\.exe|ffprobe\.exe|[^/]+\.dll)$' 'ffmpeg.exe,ffprobe.exe' '-version' (Get-Date).ToString('yyyy-MM-dd')
    return $true
}

# ---- new versions of Easy Downloader itself ----
# latest.json = { data: base64 of the release details, signature: RSA-SHA256 of them }. Only the developer's private
# key can make the signature, so a changed file or a changed download page is refused.
$AppRepo = 'https://github.com/ahmed0256/easy-downloader/releases'
$AppKey = '<RSAKeyValue><Modulus>lBEfUP0h1kmuGVUUt8zgvazz0+ODhbliPmwgDWchCOyldiDJvy6+moFg87xAG6b2g7iSTwLi9sbwTmohMDmsdOCsVXjvxDLJkMIoLvxauy5bjac11IJaqUGjLj8lAPYMVMPWFqhyNxOwNOvSkQrtrb2ian4tm3wvuU4eHJ5tiPVs/i+iYE58lkjm1rk29elR6yVQkNIuxkVPF+fPBaMdv7KRxr1KeeS3jhrfSHcYrFWp1ZKarC3qqbYZpjxuHCimos8tWRg8GdrU+OwD2EdhwT0PUDFaA8jnqVYO5o73TigI4i02lmz9bS9NFueLQxK57QuKqc7f8GeEY3+cqmFTxZOuYBbA/MOxB/vK9WJfavSC390us1TG8gRcP37p+2ro5fiPhYau5WmzGyk/rcH+tsFNSD1lhPbzp5hCfTxEqde/OVVAO3WY5Jf7uCjhhiAlvmsCq37aJfyrMdDTLT7AczK0QjbxnMWaEDqksyfZuoRpcGUTF3jx6CLhBeVaz/+B</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
function Get-Release {
    $j = Get-Text "$AppRepo/latest/download/latest.json" | ConvertFrom-Json
    $data = [Convert]::FromBase64String($j.data)
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.PersistKeyInCsp = $false; $rsa.FromXmlString($AppKey)
        if (-not $rsa.VerifyData($data, 'SHA256', [Convert]::FromBase64String($j.signature))) { throw 'the signature is not valid' }
    } finally { $rsa.Dispose() }
    $text = [Text.Encoding]::UTF8.GetString($data); $r = $text | ConvertFrom-Json
    if ([string]$r.version -notmatch '^\d+\.\d+\.\d+$' -or [string]$r.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'the release details are not valid' }
    $r | Add-Member -NotePropertyName Text -NotePropertyValue $text
    return $r
}
if ($Need -eq 'check' -or $Need -eq 'app') {
    try {
        $r = Get-Release
        if ($Need -eq 'check') {
            [IO.File]::WriteAllText((Join-Path $Root 'update.json'), $r.Text)
            Say "latest version: $($r.version), this one: $Current"
        } else {
            if ([version]$r.version -le [version]$Current) { throw "no newer version than $Current" }
            $dir = Join-Path $Root 'Update'; [void][IO.Directory]::CreateDirectory($dir)
            $file = Join-Path $dir "EasyDownloader-$($r.version).exe"
            if (-not (Test-Hash $file $r.sha256)) { if (Test-Path -LiteralPath $file) { [IO.File]::Delete($file) }; Save-Url "$AppRepo/download/v$($r.version)/EasyDownloader.exe" $file 'app' }
            if (-not (Test-Hash $file $r.sha256)) { [IO.File]::Delete($file); throw 'checksum does not match' }
            Say "READY $file"
        }
        exit 0
    } catch { Say "ERROR: $Need - $($_.Exception.Message)"; exit 1 }
}

$mutex = New-Object Threading.Mutex $false, 'Local\EasyDownloaderSetup'
try { [void]$mutex.WaitOne(600000) } catch [Threading.AbandonedMutexException] { }
$failed = 0; $new = 0
try {
    [void][IO.Directory]::CreateDirectory($Tools)
    # what an interrupted run left behind
    foreach ($x in @(Get-ChildItem -LiteralPath $Tools -Force | Where-Object { $_.Name -match '^\.(new|old)-' -or ($_.Name -like '.get-*' -and ((Get-Date) - $_.LastWriteTime).TotalDays -gt 7) })) {
        if ($x.PSIsContainer) { Remove-Tree $x.FullName } else { try { $x.Delete() } catch { } }
    }
    foreach ($n in $Need -split ',') {
        try {
            Say "SETUP $n check"
            $r = switch ($n) { 'engine' { Install-Engine } 'deno' { Install-Deno } 'aria2' { Install-Aria } 'ffmpeg' { Install-Ffmpeg } default { $false } }
            if ($r) { $new++ }
            Say "SETUP $n done"
        } catch { $failed++; Say "ERROR: setup $n - $($_.Exception.Message)" }
    }
    if (-not $new -and -not $failed) { Say 'everything is up to date' }
} catch { $failed++; Say "ERROR: setup folder - $($_.Exception.Message)" }
finally { try { $mutex.ReleaseMutex() } catch { } }
exit $(if ($failed) { 1 } else { 0 })
