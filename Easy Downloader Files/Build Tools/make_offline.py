# Builds the locked/offline variant of the program's scripts:
#   * the code runs from memory (nothing is written to disk as .ps1)
#   * no tie to any GitHub release (self-update is removed)
#   * the helper-tool downloads (yt-dlp, ffmpeg, aria2, deno) keep working
# Reads the normal scripts, writes out\main_offline.ps1 (no BOM) and out\app.gz (gzip of it).
import sys, gzip, base64, os, re
main_src, setup_src, out_dir = sys.argv[1:]
os.makedirs(out_dir, exist_ok=True)
def load(p): return open(p, encoding='utf-8-sig', newline='').read().replace('\r\n', '\n')
main = load(main_src)
setup = load(setup_src)

def rep(s, a, b, n=1):
    c = s.count(a)
    if c != n: raise SystemExit(f'expected {n}, found {c}: {a[:90]!r}')
    return s.replace(a, b)

# ---------- setup: drop the GitHub self-update block, keep the tool downloads ----------
i = setup.index('# ---- new versions of Easy Downloader itself ----')
j = setup.index('$mutex = New-Object Threading.Mutex')
setup = setup[:i] + "# (the offline build has no app self-update)\n\n" + setup[j:]
assert 'github.com/ahmed0256' not in setup and 'AppKey' not in setup and 'Get-Release' not in setup
setup_b64 = base64.b64encode(gzip.compress(setup.encode('utf-8'))).decode('ascii')

# ---------- main ----------
main = rep(main,
    "$AppVersion = '4.1.0'      # changed by Build Tools\\Publish Update.ps1\n",
    "$AppVersion = '4.1.0'      # changed by Build Tools\\Publish Update.ps1\n"
    "# ---- locked / offline build: set by the launcher ----\n"
    "$script:Locked = ($env:EDL_LOCKED -eq '1')\n"
    "$SetupSourceB64 = '%SETUP_B64%'\n")

main = rep(main, "$Root = $PSScriptRoot\n",
    "$Root = if ($env:EDL_LOCKED -eq '1' -and $env:EDL_DATA) { $env:EDL_DATA } else { $PSScriptRoot }\n")

# run the tool-setup helper from memory instead of a .ps1 on disk
old_setup_fn = (
"function New-SetupProcess([string[]]$Need) {\n"
"    $ps = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\\v1.0\\powershell.exe'\n"
"    return (New-HiddenProcess $ps @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $SetupScript, '-Root', $DataDir, '-Need', ($Need -join ','), '-Current', $AppVersion) $Root)\n"
"}\n")
new_setup_fn = (
"# the tool-setup code, kept compressed in memory; never written to disk on the locked build\n"
"function Get-SetupSource {\n"
"    $b = [Convert]::FromBase64String($SetupSourceB64)\n"
"    $ms = New-Object IO.MemoryStream (, $b)\n"
"    $gz = New-Object IO.Compression.GZipStream $ms, ([IO.Compression.CompressionMode]::Decompress)\n"
"    $sr = New-Object IO.StreamReader $gz, (New-Object Text.UTF8Encoding $false)\n"
"    try { return $sr.ReadToEnd() } finally { $sr.Close() }\n"
"}\n"
"function New-SetupProcess([string[]]$Need) {\n"
"    $ps = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\\v1.0\\powershell.exe'\n"
"    if ($script:Locked) {\n"
"        $boot = '$i=New-Object IO.StreamReader([Console]::OpenStandardInput(),(New-Object Text.UTF8Encoding $false)); . ([ScriptBlock]::Create($i.ReadToEnd())) -Root $env:EDL_ROOT -Need $env:EDL_NEED -Current $env:EDL_CURRENT'\n"
"        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($boot))\n"
"        return (New-HiddenProcess $ps @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc) $Root (Get-SetupSource) @{ EDL_ROOT = $DataDir; EDL_NEED = ($Need -join ','); EDL_CURRENT = $AppVersion })\n"
"    }\n"
"    return (New-HiddenProcess $ps @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $SetupScript, '-Root', $DataDir, '-Need', ($Need -join ','), '-Current', $AppVersion) $Root)\n"
"}\n")
main = rep(main, old_setup_fn, new_setup_fn)

old_hidden = (
"function New-HiddenProcess([string]$File, [string[]]$ArgList, [string]$WorkDir) {\n"
"    $psi = New-Object System.Diagnostics.ProcessStartInfo\n"
"    $psi.FileName = $File\n"
"    $psi.Arguments = (($ArgList | ForEach-Object { ConvertTo-CmdArg $_ }) -join ' ')\n"
"    $psi.EnvironmentVariables['PATH'] = ($ToolDirs -join ';') + ';' + $env:PATH      # the engine finds ffmpeg, aria2c and deno there\n"
"    $psi.WorkingDirectory = $WorkDir\n"
"    $psi.UseShellExecute = $false\n"
"    $psi.RedirectStandardOutput = $true\n"
"    $psi.RedirectStandardError = $true\n"
"    $psi.CreateNoWindow = $true\n"
"    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8\n"
"    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8\n"
"    $psi.EnvironmentVariables['PYTHONIOENCODING'] = 'utf-8'\n"
"    $psi.EnvironmentVariables['PYTHONUTF8'] = '1'\n"
"    return [System.Diagnostics.Process]::Start($psi)\n"
"}\n")
new_hidden = (
"function New-HiddenProcess([string]$File, [string[]]$ArgList, [string]$WorkDir, [string]$StdinText = $null, [hashtable]$ExtraEnv = $null) {\n"
"    $psi = New-Object System.Diagnostics.ProcessStartInfo\n"
"    $psi.FileName = $File\n"
"    $psi.Arguments = (($ArgList | ForEach-Object { ConvertTo-CmdArg $_ }) -join ' ')\n"
"    $psi.EnvironmentVariables['PATH'] = ($ToolDirs -join ';') + ';' + $env:PATH      # the engine finds ffmpeg, aria2c and deno there\n"
"    if ($ExtraEnv) { foreach ($k in $ExtraEnv.Keys) { $psi.EnvironmentVariables[$k] = [string]$ExtraEnv[$k] } }\n"
"    $psi.WorkingDirectory = $WorkDir\n"
"    $psi.UseShellExecute = $false\n"
"    $psi.RedirectStandardOutput = $true\n"
"    $psi.RedirectStandardError = $true\n"
"    if ($null -ne $StdinText) { $psi.RedirectStandardInput = $true }\n"
"    $psi.CreateNoWindow = $true\n"
"    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8\n"
"    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8\n"
"    $psi.EnvironmentVariables['PYTHONIOENCODING'] = 'utf-8'\n"
"    $psi.EnvironmentVariables['PYTHONUTF8'] = '1'\n"
"    $p = [System.Diagnostics.Process]::Start($psi)\n"
"    if ($null -ne $StdinText) {\n"
"        $bytes = (New-Object Text.UTF8Encoding $false).GetBytes($StdinText)\n"
"        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)\n"
"        $p.StandardInput.BaseStream.Flush(); $p.StandardInput.Close()\n"
"    }\n"
"    return $p\n"
"}\n")
main = rep(main, old_hidden, new_hidden)

# the technical log stays hidden on the public locked build
main = rep(main,
    "function Switch-Log { if ($ui.txtLog.Visibility -eq 'Visible') { Hide-Log } else { Show-Log } }",
    "function Switch-Log { if ($script:Locked) { return }; if ($ui.txtLog.Visibility -eq 'Visible') { Hide-Log } else { Show-Log } }")
main = rep(main,
    '$ui.txtVersion.Text = "الإصدار $AppVersion"\n',
    '$ui.txtVersion.Text = "الإصدار $AppVersion"\nif ($script:Locked) { Hide-Log }\n')

main = main.replace('%SETUP_B64%', setup_b64)
data = main.encode('utf-8')
open(os.path.join(out_dir, 'main_offline.ps1'), 'wb').write(data)      # no BOM
open(os.path.join(out_dir, 'app.gz'), 'wb').write(gzip.compress(data, 9))
open(os.path.join(out_dir, 'setup_offline.ps1'), 'w', encoding='utf-8').write(setup)
print('ok  main', len(data), 'bytes  gz', os.path.getsize(os.path.join(out_dir, 'app.gz')))
