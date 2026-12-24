# Easy Downloader - modern Arabic GUI for yt-dlp (PowerShell + WPF, nothing to install)
# Start it from "Easy Downloader.exe" in the main folder
# Optional: pass links as arguments to pre-fill the box.
param([string[]]$Urls)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$AppVersion = '4.1.0'      # changed by Build Tools\Publish Update.ps1
$Root = $PSScriptRoot
$DataDir = $Root
$SettingsFile = Join-Path $Root 'gui-settings.json'
$QueueFile = Join-Path $DataDir 'queue.json'        # unfinished downloads, to continue after a restart
$FollowFile = Join-Path $DataDir 'follows.json'     # followed channels and playlists
$FollowDir = Join-Path $DataDir 'Follows'           # one archive per followed list: what is already known
$BatchDir = Join-Path $Root 'Batch Scripts'
$CleanupBat = Join-Path $BatchDir '9-01 Tools - Cleanup Downloads.bat'
if (-not (Test-Path -LiteralPath $CleanupBat)) { $CleanupBat = Join-Path $Root '9-01 Tools - Cleanup Downloads.bat' }
# {0} = connections per file: 16 in total, shared by the downloads that run together (YouTube refuses too many)
$AriaArgs = 'aria2c:-x {0} -s {0} -k 1M --console-log-level=warn --summary-interval=0 --file-allocation=none'
$SubLangs = 'ar,ar-(SA|EG),en,en-(US|GB|orig)'
# YouTube lists come back with auto-translated titles in the requested language (English by default).
# Asking in a language nobody translates to (Zulu) returns the original titles, the same as the downloaded file names.
$OriginalTitles = @('--extractor-args', 'youtube:lang=zu')
$MissingEngineMsg = 'المحرك الأساسي للبرنامج لسه بيتجهّز - استنى لما كارت «تجهيز الأدوات» يخلص. لو وقف، اتأكد من النت ودوس «تحديث البرنامج».'
$PreviewTemplate ='%(playlist_title|)s@@%(playlist_count|)s@@%(title|)s@@%(duration_string|)s@@%(uploader,channel|)s@@%(id|)s@@%(thumbnail,thumbnails.-1.url|)s@@%(extractor_key|)s@@%(filesize,filesize_approx|)s'

# ======================= tools =======================
# "Tools" holds what the program downloads for itself (see Setup Tools.ps1); then the program folder, then Windows
$ToolsDir = Join-Path $DataDir 'Tools'
$ToolDirs = @((Join-Path $ToolsDir 'deno'), (Join-Path $ToolsDir 'aria2'), (Join-Path $ToolsDir 'ffmpeg'), $Root)
$SetupScript = Join-Path $Root 'Setup Tools.ps1'
function Find-Tool([string]$Name) {
    foreach ($d in $ToolDirs) {
        $local = Join-Path $d "$Name.exe"
        if (Test-Path -LiteralPath $local) { return $local }
    }
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}
# the unpacked engine starts much faster than the single yt-dlp.exe, which unpacks itself on every run
function Find-Engine {
    if (-not (Test-Path -LiteralPath $ToolsDir)) { return $null }
    $d = Get-ChildItem -LiteralPath $ToolsDir -Directory -Filter 'yt-dlp-*' | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'yt-dlp.exe') } | Sort-Object Name -Descending | Select-Object -First 1
    if ($d) { return (Join-Path $d.FullName 'yt-dlp.exe') }
    return $null
}
function Update-ToolPaths {
    $script:YtDlp = Find-Engine; if (-not $script:YtDlp) { $script:YtDlp = Find-Tool 'yt-dlp' }
    $script:Aria = Find-Tool 'aria2c'
    $script:Ffmpeg = Find-Tool 'ffmpeg'
    $script:Ffprobe = Find-Tool 'ffprobe'
    $script:Deno = Find-Tool 'deno'
}
Update-ToolPaths
# what is missing on this computer
function Get-NeededTools {
    if (-not (Find-Engine)) { 'engine' }
    if (-not $Aria) { 'aria2' }
    if (-not $Ffmpeg -or -not $Ffprobe) { 'ffmpeg' }
    if (-not $Deno -and [Environment]::Is64BitOperatingSystem) { 'deno' }
}

function ConvertTo-CmdArg([string]$s) {
    if ($s -ne '' -and $s -notmatch '[\s"]') { return $s }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $bs = 0
    foreach ($ch in $s.ToCharArray()) {
        if ($ch -eq '\') { $bs++; continue }
        if ($ch -eq '"') { [void]$sb.Append('\' * ($bs * 2 + 1)); [void]$sb.Append('"'); $bs = 0; continue }
        if ($bs) { [void]$sb.Append('\' * $bs); $bs = 0 }
        [void]$sb.Append($ch)
    }
    [void]$sb.Append('\' * ($bs * 2))
    [void]$sb.Append('"')
    return $sb.ToString()
}

function New-YtProcess([string[]]$ArgList, [string]$WorkDir) {
    if (-not $YtDlp -or -not (Test-Path -LiteralPath $YtDlp)) { Update-ToolPaths }      # another window updated the engine
    # without --encoding, yt-dlp.exe drops every letter the Windows code page lacks (all Arabic on an English Windows)
    return (New-HiddenProcess $YtDlp (@('--encoding', 'utf-8') + $ArgList) $WorkDir)
}
function New-SetupProcess([string[]]$Need) {
    $ps = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    return (New-HiddenProcess $ps @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $SetupScript, '-Root', $DataDir, '-Need', ($Need -join ','), '-Current', $AppVersion) $Root)
}
function New-HiddenProcess([string]$File, [string[]]$ArgList, [string]$WorkDir) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = (($ArgList | ForEach-Object { ConvertTo-CmdArg $_ }) -join ' ')
    $psi.EnvironmentVariables['PATH'] = ($ToolDirs -join ';') + ';' + $env:PATH      # the engine finds ffmpeg, aria2c and deno there
    $psi.WorkingDirectory = $WorkDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $psi.EnvironmentVariables['PYTHONIOENCODING'] = 'utf-8'
    $psi.EnvironmentVariables['PYTHONUTF8'] = '1'
    return [System.Diagnostics.Process]::Start($psi)
}

function Stop-ProcessTree($proc) {
    try {
        if ($proc -and -not $proc.HasExited) {
            Start-Process -FilePath 'taskkill.exe' -ArgumentList '/PID', $proc.Id, '/T', '/F' -WindowStyle Hidden -Wait
        }
    } catch { }
}

# ======================= settings =======================
$S = [ordered]@{
    OutDir = (Join-Path $env:USERPROFILE 'Downloads\YT-DLP')
    Type = 'video'; QVideo = 3; QAudio = 0
    Folder = $true; Numbered = $true; Archive = $true
    Mp4 = $true; Subs = $false; Fast = $true
    Theme = 'dark'; Parallel = 2; Limit = ''; Retry = $true; Sponsor = $false; Calm = $true; Fallback = $false
    QLinks = 0; LastUpdate = ''; AutoUpdate = $true; AppCheck = ''; AppLater = ''; AppNotified = ''
    Account = $false; CookieFile = ''
}
if (Test-Path -LiteralPath $SettingsFile) {
    try {
        $saved = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $saved.PSObject.Properties) { if ($S.Contains($p.Name)) { $S[$p.Name] = $p.Value } }
    } catch { }
}

$Qualities = @{
    video = @('أقل جودة', '360p', '480p', '720p', '1080p', 'أعلى جودة')
    audio = @('MP3 33k', 'MP3 128k', 'MP3 أعلى جودة', 'الصوت الأصلي', 'M4A', 'Opus', 'FLAC')
    links = @('ملف روابط بس', 'روابط + ملف بالأسماء')
}
$QualityHints = @{
    video = @('أصغر حجم وأسرع تحميل - مناسب للمحاضرات والدروس', 'جودة موبايل - حجم صغير', 'جودة متوسطة', 'HD - توازن ممتاز بين الجودة والحجم', 'Full HD - جودة عالية', 'أعلى جودة متاحة (ممكن توصل 4K) - أكبر حجم')
    audio = @('أصغر حجم - للمحاضرات والدروس والقرآن', 'جودة عادية للأغاني - ومعاها الاسم وصورة الغلاف', 'أعلى جودة MP3 - ومعاها الاسم وصورة الغلاف', 'الصوت زي ما هو من غير تحويل - الأسرع (M4A غالبًا)',
              'من غير تحويل غالبًا - بيشتغل على الموبايل والكمبيوتر والعربية، ومعاه الاسم وصورة الغلاف', 'أعلى جودة على يوتيوب وحجم صغير - ممتاز للكمبيوتر وأندرويد، ومعاه الاسم وصورة الغلاف', 'حجم كبير جدًا، ومش بيحسّن جودة يوتيوب - اختاره بس لو جهازك أو برنامجك محتاج الصيغة دي')
    links = @('ملف txt فيه رابط كل فيديو في سطر - تقدر تفتحه بعدين بزرار «من ملف» وتحمّل منه', 'ملف الروابط + ملف تاني فيه أرقام وأسماء الفيديوهات بالترتيب')
}
$VideoKeys = @('low', '360', '480', '720', '1080', 'best')
$AudioKeys = @('mp3-33', 'mp3-128', 'mp3-best', 'original', 'm4a', 'opus', 'flac')
$Pages = @{
    video = @('تحميل فيديو', 'حمّل فيديو أو قائمة تشغيل أو قناة كاملة بالجودة اللي تختارها')
    audio = @('تحميل صوت', 'حوّل أي فيديو لملف صوت بالصيغة اللي تختارها')
    subs  = @('تحميل الترجمة', 'ملفات ترجمة SRT عربي وإنجليزي من غير الفيديو')
    thumb = @('صور الغلاف', 'صورة الغلاف بتاعة كل فيديو بصيغة JPG')
    links = @('استخراج روابط', 'طلّع روابط كل فيديوهات القائمة أو القناة في ملف نصي - من غير تحميل')
}

# Each theme: display name, dark or light, colors. BgBrush may be 'A>B' for a gradient.
# Grad = the two accent colors of buttons and progress; Glow = 0 means no neon glow.
function New-Theme([string]$Name, [bool]$Dark, [double]$Glow, [string[]]$Grad, [string]$OnAccent, [string]$Accent, [string]$Bg, [string]$Side, [string]$Card,
                   [string]$Border, [string]$Text, [string]$Sub, [string]$Input_, [string]$Hover, [string]$Chip, [string]$Scroll) {
    $t = @{ Name = $Name; Dark = $Dark; Glow = $Glow; Grad = $Grad
        Brushes = @{
            BgBrush = $Bg; SidebarBrush = $Side; CardBrush = $Card; BorderBrush = $Border; TextBrush = $Text; SubTextBrush = $Sub
            AccentBrush = $Accent; AccentSoftBrush = ($(if ($Dark) { '#33' } else { '#1F' }) + $Accent.Substring(1)); OnAccentBrush = $OnAccent
            InputBrush = $Input_; HoverBrush = $Hover; ChipBrush = $Chip; ScrollBrush = $Scroll
        } }
    if ($Dark) { $t.Brushes.SuccessBrush = '#2FBF71'; $t.Brushes.ErrorBrush = '#F25C5C'; $t.Brushes.WarnBrush = '#F5A623' }
    else { $t.Brushes.SuccessBrush = '#1FA35C'; $t.Brushes.ErrorBrush = '#E04848'; $t.Brushes.WarnBrush = '#DB8A0A' }
    return $t
}
$Themes = [ordered]@{
    #                            name              dark    glow  gradient                 on-accent  accent     background         sidebar    card       border     text       subtext    input      hover      chip       scroll
    'dark'         = New-Theme 'داكن كلاسيك'     $true  0    @('#5B7CFF', '#8B5CF6') '#FFFFFF' '#5B7CFF' '#111318'         '#171A21' '#1C2028' '#2A2F3A' '#E9EBEF' '#98A0AE' '#14171D' '#262B35' '#222731' '#3A404C'
    'neon-cyan'    = New-Theme 'سيان سايبر'      $true  0.85 @('#00F0FF', '#00A2FF') '#00141C' '#00E5FF' '#04070D>#06202E' '#060C15' '#0A1521' '#14506A' '#E6FBFF' '#8FB8C8' '#060E17' '#10293A' '#0D1F2D' '#1C5A74'
    'neon-pink'    = New-Theme 'وردي نيون'       $true  0.85 @('#FF2BD6', '#B469FF') '#1A0018' '#FF4FDD' '#0B0410>#2A0A33' '#10061A' '#190B24' '#5C1C62' '#FFEBFB' '#C79CC9' '#10071A' '#33143F' '#260F31' '#6E2A78'
    'neon-green'   = New-Theme 'أخضر ماتريكس'    $true  0.8  @('#39FF14', '#00E5A0') '#021602' '#3DFF1F' '#030803>#062414' '#050D07' '#09170D' '#175A2A' '#E9FFEA' '#93BF9B' '#050F08' '#11321B' '#0D2615' '#22703A'
    'neon-orange'  = New-Theme 'برتقالي ناري'    $true  0.85 @('#FFB01C', '#FF5A4D') '#220800' '#FF9A2E' '#0D0603>#331008' '#130906' '#1D0F0A' '#69301A' '#FFF3EA' '#CFA792' '#130906' '#3B1D12' '#2C160E' '#7D3D24'
    'neon-violet'  = New-Theme 'بنفسجي كوني'     $true  0.85 @('#B77BFF', '#5AB8FF') '#0E0328' '#B98AFF' '#06050F>#1A1040' '#0A0817' '#120E24' '#3F2F85' '#F1EDFF' '#A79FCB' '#0B0819' '#251C4B' '#1C153A' '#4D3C98'
    'light'        = New-Theme 'فاتح كلاسيك'     $false 0    @('#5B7CFF', '#8B5CF6') '#FFFFFF' '#3D63F0' '#F3F5F9'         '#FFFFFF' '#FFFFFF' '#E1E5ED' '#1C2230' '#687185' '#F7F8FB' '#EBEEF5' '#F1F3F8' '#C7CDD8'
    'light-aqua'   = New-Theme 'تركواز مضيء'     $false 0.8  @('#19E6F5', '#22B4FF') '#00222E' '#007089' '#F1FDFF>#C9F3FF' '#FAFFFF' '#FFFFFF' '#8FE3F2' '#06303B' '#47707B' '#F3FDFF' '#D3F5FC' '#E4F9FD' '#7FD6E8'
    'light-pink'   = New-Theme 'فوشيا مضيء'      $false 0.75 @('#FF5AD1', '#FF8DB4') '#33001F' '#BE007A' '#FFF5FC>#FFD3F0' '#FFFBFE' '#FFFFFF' '#FFB0E4' '#3D0A2B' '#855371' '#FFF7FD' '#FFDDF3' '#FFEBF8' '#F79AD6'
    'light-lime'   = New-Theme 'ليموني مضيء'     $false 0.8  @('#9CF51A', '#2FE695') '#0D2400' '#357000' '#FAFFF1>#DBFFB3' '#FDFFF9' '#FFFFFF' '#B4EB6B' '#1B3006' '#566F3C' '#FAFFF3' '#E4FACB' '#F0FCE0' '#A3DB5C'
    'light-orange' = New-Theme 'مشمشي مضيء'      $false 0.8  @('#FFC02E', '#FF8652') '#331200' '#AD4400' '#FFFAF2>#FFE0BD' '#FFFDFA' '#FFFFFF' '#FFCB8F' '#3D1E06' '#80603F' '#FFFBF5' '#FFEBD3' '#FFF4E6' '#F5B877'
    'light-violet' = New-Theme 'لافندر مضيء'     $false 0.75 @('#BE8BFF', '#8AAEFF') '#1A0547' '#6B2BD9' '#F9F6FF>#E1D5FF' '#FDFCFF' '#FFFFFF' '#CDB6FF' '#23123F' '#5F4F80' '#FBF9FF' '#ECE3FF' '#F5F0FF' '#BDA3F2'
}

# ======================= XAML =======================
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Easy Downloader" Width="1160" Height="800" MinWidth="1000" MinHeight="660"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="CanResizeWithGrip" WindowStartupLocation="CenterScreen"
        FlowDirection="RightToLeft" FontFamily="Segoe UI" FontSize="14" AllowDrop="True"
        UseLayoutRounding="True">
  <Window.Resources>
    <LinearGradientBrush x:Key="AccentGradient" StartPoint="0,0" EndPoint="1,1">
      <GradientStop Color="#FF5B7CFF" Offset="0"/>
      <GradientStop Color="#FF8B5CF6" Offset="1"/>
    </LinearGradientBrush>
    <SolidColorBrush x:Key="OnAccentBrush" Color="White"/>
    <DropShadowEffect x:Key="Glow" BlurRadius="16" ShadowDepth="0" Opacity="0"/>
    <DropShadowEffect x:Key="WindowGlow" BlurRadius="20" ShadowDepth="0" Opacity="0.35"/>
    <FontFamily x:Key="Icons">Segoe MDL2 Assets</FontFamily>

    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource CardBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrush}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="14"/>
      <Setter Property="Padding" Value="18,16"/>
      <Setter Property="Margin" Value="0,0,0,12"/>
    </Style>
    <Style x:Key="H" TargetType="TextBlock">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
    </Style>
    <Style x:Key="Sub" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Foreground" Value="{DynamicResource SubTextBrush}"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border CornerRadius="4" Background="{DynamicResource ScrollBrush}"/>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="8"/>
        </Trigger>
      </Style.Triggers>
    </Style>

    <Style TargetType="TextBox">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource TextBrush}"/>
      <Setter Property="SelectionBrush" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="Background" Value="{DynamicResource InputBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrush}"/>
      <Setter Property="Padding" Value="10,8"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="Bd" CornerRadius="10" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" Focusable="False" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="NavItem" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource SubTextBrush}"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Margin" Value="12,3"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Bd" CornerRadius="10" Padding="14,11" Background="Transparent">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" FontFamily="{StaticResource Icons}" FontSize="17" VerticalAlignment="Center" Margin="0,0,12,0"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentSoftBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource AccentBrush}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Chip" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Grid>
              <Border x:Name="Gl" CornerRadius="18" Background="{DynamicResource AccentGradient}" Effect="{DynamicResource Glow}" Visibility="Hidden"/>
              <Border x:Name="Bd" CornerRadius="18" Padding="16,8" Background="{DynamicResource ChipBrush}" BorderBrush="{DynamicResource BorderBrush}" BorderThickness="1">
                <ContentPresenter HorizontalAlignment="Center"/>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentGradient}"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="Transparent"/>
                <Setter TargetName="Gl" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="Margin" Value="0,7,14,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Border x:Name="Track" Width="40" Height="22" CornerRadius="11" Background="{DynamicResource ChipBrush}" BorderBrush="{DynamicResource BorderBrush}" BorderThickness="1" VerticalAlignment="Center">
                <Ellipse x:Name="Knob" Width="16" Height="16" Fill="{DynamicResource SubTextBrush}" HorizontalAlignment="Left" Margin="2,0"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="Center" RecognizesAccessKey="False">
                <ContentPresenter.Resources><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style></ContentPresenter.Resources>
              </ContentPresenter>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource AccentGradient}"/>
                <Setter TargetName="Track" Property="BorderBrush" Value="Transparent"/>
                <Setter TargetName="Knob" Property="Fill" Value="White"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Ghost" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="Background" Value="{DynamicResource ChipBrush}"/>
      <Setter Property="Padding" Value="14,8"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" CornerRadius="10" Padding="{TemplateBinding Padding}" Background="{TemplateBinding Background}">
              <StackPanel Orientation="Horizontal" HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}">
                <TextBlock x:Name="Ico" Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" FontFamily="{StaticResource Icons}" FontSize="14" VerticalAlignment="Center" Margin="0,0,9,0"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Opacity" Value="0.75"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
              <Trigger Property="Tag" Value="{x:Null}">
                <Setter TargetName="Ico" Property="Visibility" Value="Collapsed"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SideButton" TargetType="Button" BasedOn="{StaticResource Ghost}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource SubTextBrush}"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Padding" Value="14,10"/>
      <Setter Property="Margin" Value="12,2"/>
    </Style>

    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border x:Name="Bd" CornerRadius="14" Background="{DynamicResource AccentGradient}">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Opacity" Value="0.92"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Bd" Property="Opacity" Value="0.78"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Caption" TargetType="Button">
      <Setter Property="Width" Value="44"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Foreground" Value="{DynamicResource SubTextBrush}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="FontFamily" Value="{StaticResource Icons}"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border CornerRadius="8" Background="{TemplateBinding Background}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="{DynamicResource HoverBrush}"/>
          <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="CaptionClose" TargetType="Button" BasedOn="{StaticResource Caption}">
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="#FFE81123"/>
          <Setter Property="Foreground" Value="White"/>
        </Trigger>
      </Style.Triggers>
    </Style>

    <Style x:Key="PickRow" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Bd" CornerRadius="9" Padding="10,8" Background="Transparent">
              <Grid>
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="Auto"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Border x:Name="Box" Width="20" Height="20" CornerRadius="6" Background="{DynamicResource InputBrush}" BorderBrush="{DynamicResource SubTextBrush}" BorderThickness="1" VerticalAlignment="Center">
                  <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="{StaticResource Icons}" FontSize="12" Foreground="{DynamicResource OnAccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
                </Border>
                <ContentPresenter Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource HoverBrush}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource AccentSoftBrush}"/>
                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentGradient}"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="Transparent"/>
                <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="TimeBox" TargetType="TextBox" BasedOn="{StaticResource {x:Type TextBox}}">
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="Padding" Value="2"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="HorizontalContentAlignment" Value="Center"/>
    </Style>

    <Style x:Key="SlimProgress" TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/>
      <Setter Property="Maximum" Value="100"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" CornerRadius="3" Background="{DynamicResource HoverBrush}"/>
              <Border x:Name="PART_Indicator" CornerRadius="3" HorizontalAlignment="Left" Background="{DynamicResource AccentGradient}" Effect="{DynamicResource Glow}"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="Outer" Margin="10">
    <Border x:Name="Shadow" CornerRadius="16" Background="{DynamicResource BgBrush}" Effect="{DynamicResource WindowGlow}">
    </Border>
    <Border x:Name="RootBorder" CornerRadius="16" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource BorderBrush}" BorderThickness="1"
            TextElement.Foreground="{DynamicResource TextBrush}">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="262"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <!-- ============ sidebar ============ -->
        <Border x:Name="Sidebar" Grid.RowSpan="2" Background="{DynamicResource SidebarBrush}" CornerRadius="15,0,0,15" BorderBrush="{DynamicResource BorderBrush}" BorderThickness="0,0,1,0">
          <DockPanel LastChildFill="True">
            <DockPanel x:Name="Brand" DockPanel.Dock="Top" Margin="20,22,16,0" Background="Transparent">
              <Grid DockPanel.Dock="Left" VerticalAlignment="Center">
              <Border CornerRadius="13" Background="{DynamicResource AccentGradient}" Effect="{DynamicResource Glow}"/>
              <Border Width="40" Height="40" CornerRadius="12" Background="{DynamicResource AccentGradient}">
                <TextBlock Text="&#xE896;" FontFamily="{StaticResource Icons}" FontSize="20" Foreground="{DynamicResource OnAccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              </Grid>
              <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
                <TextBlock Text="Easy Downloader" FontSize="16" FontWeight="Bold"/>
                <TextBlock Text="تحميل فيديو وصوت بسهولة" Style="{StaticResource Sub}"/>
              </StackPanel>
            </DockPanel>
            <Border DockPanel.Dock="Top" Margin="14,12,12,22" Padding="8,7" CornerRadius="9" Background="{DynamicResource AccentSoftBrush}">
              <TextBlock TextWrapping="Wrap" TextAlignment="Center" FontSize="11" Foreground="{DynamicResource SubTextBrush}">
                <Run Text="من تطوير المهندس"/>
                <Run x:Name="runDev" Text="أحمد عبد العال" FontWeight="SemiBold" Foreground="{DynamicResource AccentBrush}"/>
                <Run Text="[ابا أيوب]"/>
              </TextBlock>
            </Border>

            <StackPanel DockPanel.Dock="Bottom" Margin="0,0,0,16">
              <Button x:Name="btnUpdate" Style="{StaticResource SideButton}" Tag="&#xE895;" Content="تحديث البرنامج"/>
              <Button x:Name="btnClean" Style="{StaticResource SideButton}" Tag="&#xEA99;" Content="تنظيف التحميلات"/>
              <Button x:Name="btnOpenFolder" Style="{StaticResource SideButton}" Tag="&#xE838;" Content="فتح فولدر الحفظ"/>
              <Button x:Name="btnBatches" Style="{StaticResource SideButton}" Tag="&#xE756;" Content="الباتشات الجاهزة" ToolTip="فولدر الباتشات الكلاسيكية (للمحترفين)"/>
              <Button x:Name="btnTheme" Style="{StaticResource SideButton}" Tag="&#xE790;" Content="الثيمات"/>
              <Popup x:Name="popTheme" StaysOpen="False" AllowsTransparency="True" Placement="Top" PlacementTarget="{Binding ElementName=btnTheme}">
                <Border Margin="10" Padding="16,14" CornerRadius="14" Width="372" Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource BorderBrush}" BorderThickness="1" FlowDirection="RightToLeft" TextElement.Foreground="{DynamicResource TextBrush}" TextElement.FontFamily="Segoe UI">
                  <StackPanel>
                    <TextBlock Text="ثيمات داكنة" Style="{StaticResource H}" Margin="0,0,0,8"/>
                    <UniformGrid x:Name="pnlDark" Columns="2"/>
                    <TextBlock Text="ثيمات فاتحة" Style="{StaticResource H}" Margin="0,12,0,8"/>
                    <UniformGrid x:Name="pnlLight" Columns="2"/>
                  </StackPanel>
                </Border>
              </Popup>
              <Border Margin="24,14,20,0" Padding="12,10" CornerRadius="10" Background="{DynamicResource ChipBrush}">
                <StackPanel x:Name="pnlTools"/>
              </Border>
              <TextBlock x:Name="txtVersion" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,8,0,0"/>
            </StackPanel>

            <StackPanel>
              <TextBlock Text="نوع التحميل" Style="{StaticResource Sub}" Margin="26,0,0,8"/>
              <RadioButton x:Name="navVideo" Style="{StaticResource NavItem}" GroupName="nav" Tag="&#xE714;" Content="فيديو"/>
              <RadioButton x:Name="navAudio" Style="{StaticResource NavItem}" GroupName="nav" Tag="&#xE8D6;" Content="صوت"/>
              <RadioButton x:Name="navSubs" Style="{StaticResource NavItem}" GroupName="nav" Tag="&#xED1E;" Content="ترجمة"/>
              <RadioButton x:Name="navThumb" Style="{StaticResource NavItem}" GroupName="nav" Tag="&#xE8B9;" Content="صور الغلاف"/>
              <RadioButton x:Name="navLinks" Style="{StaticResource NavItem}" GroupName="nav" Tag="&#xE71B;" Content="استخراج روابط"/>
            </StackPanel>
          </DockPanel>
        </Border>

        <!-- ============ title bar ============ -->
        <Grid x:Name="TitleBar" Grid.Column="1" Background="Transparent" Margin="24,14,10,8">
          <StackPanel VerticalAlignment="Center" Margin="0,6,0,0">
            <TextBlock x:Name="txtPage" Text="تحميل فيديو" FontSize="22" FontWeight="Bold"/>
            <TextBlock x:Name="txtPageSub" Text="" Style="{StaticResource Sub}" Margin="0,2,0,0"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
            <Button x:Name="btnFollow" Style="{StaticResource Ghost}" Tag="&#xE728;" Content="المتابعة" Padding="12,6" Margin="0,0,10,0" ToolTip="القنوات والقوائم اللي بتتابعها - نزّل الجديد منها بضغطة"/>
            <Button x:Name="btnMin" Style="{StaticResource Caption}" Content="&#xE921;"/>
            <Button x:Name="btnMax" Style="{StaticResource Caption}" Content="&#xE922;"/>
            <Button x:Name="btnClose" Style="{StaticResource CaptionClose}" Content="&#xE8BB;"/>
          </StackPanel>
        </Grid>

        <!-- ============ main ============ -->
        <DockPanel Grid.Row="1" Grid.Column="1" Margin="24,8,24,22">
        <Border x:Name="pnlNew" DockPanel.Dock="Top" Margin="0,0,0,14" Padding="16,11" CornerRadius="12" Background="{DynamicResource AccentSoftBrush}" BorderBrush="{DynamicResource AccentBrush}" BorderThickness="1" Visibility="Collapsed">
          <DockPanel>
            <TextBlock Text="&#xE896;" FontFamily="{StaticResource Icons}" FontSize="18" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,12,0"/>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center" Margin="12,0,0,0">
              <Button x:Name="btnNewGet" Style="{StaticResource Primary}" Height="36" Width="112" Content="حدّث دلوقتي" FontSize="13" FontWeight="SemiBold" Margin="0,0,8,0"/>
              <Button x:Name="btnNewLater" Style="{StaticResource Ghost}" Content="بعدين"/>
            </StackPanel>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="txtNew" FontSize="14" FontWeight="SemiBold"/>
              <TextBlock x:Name="txtNewSub" Style="{StaticResource Sub}" TextWrapping="Wrap" MaxHeight="54" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>
          </DockPanel>
        </Border>
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="1.15*"/>
            <ColumnDefinition Width="18"/>
            <ColumnDefinition Width="1*"/>
          </Grid.ColumnDefinitions>

          <!-- settings column -->
          <Grid>
            <Grid.RowDefinitions>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,6,0">
              <StackPanel>
                <!-- links -->
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,10">
                      <TextBlock Text="&#xE71B;" FontFamily="{StaticResource Icons}" FontSize="15" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock Text="الروابط" Style="{StaticResource H}" VerticalAlignment="Center"/>
                      <TextBlock Text="رابط في كل سطر - أو اسحب ملف/رابط وارميه على البرنامج" Style="{StaticResource Sub}" VerticalAlignment="Center" HorizontalAlignment="Right"/>
                    </DockPanel>
                    <Grid>
                      <TextBox x:Name="txtUrls" Height="92" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" VerticalContentAlignment="Top" FlowDirection="LeftToRight"/>
                      <TextBlock x:Name="txtUrlsHint" Text="الصق الرابط هنا ..." IsHitTestVisible="False" Margin="14,10" Style="{StaticResource Sub}" FontSize="14"/>
                    </Grid>
                    <DockPanel Margin="0,12,0,0">
                      <Button x:Name="btnPaste" Style="{StaticResource Ghost}" Tag="&#xE77F;" Content="لصق"/>
                      <Button x:Name="btnFromFile" Style="{StaticResource Ghost}" Tag="&#xE8E5;" Content="من ملف"/>
                      <Button x:Name="btnClearUrls" Style="{StaticResource Ghost}" Tag="&#xE74D;" Content="مسح"/>
                      <Border x:Name="chipDetect" CornerRadius="8" Padding="10,6" Background="{DynamicResource AccentSoftBrush}" HorizontalAlignment="Right" Visibility="Collapsed">
                        <TextBlock x:Name="txtDetect" Foreground="{DynamicResource AccentBrush}" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap"/>
                      </Border>
                    </DockPanel>
                    <StackPanel x:Name="pnlPick" Margin="0,12,0,0" Visibility="Collapsed">
                      <WrapPanel>
                        <Button x:Name="btnPick" Style="{StaticResource Ghost}" Tag="&#xE762;" Content="اختار فيديوهات محددة"/>
                        <Button x:Name="btnFollowAdd" Style="{StaticResource Ghost}" Tag="&#xE728;" Content="تابع الجديد" ToolTip="احفظ القناة أو القائمة، وبعدين نزّل الفيديوهات الجديدة بس من زرار «المتابعة»"/>
                        <Button x:Name="btnPickReset" Style="{StaticResource Caption}" Width="30" Height="30" Content="&#xE711;" ToolTip="إلغاء الاختيار وتحميل القائمة كلها"/>
                      </WrapPanel>
                      <TextBlock x:Name="txtPicked" Style="{StaticResource Sub}" Margin="2,7,0,0"/>
                    </StackPanel>
                    <Border x:Name="pnlPreview" Margin="0,14,0,0" Padding="10" CornerRadius="12" Background="{DynamicResource ChipBrush}" Visibility="Collapsed">
                      <Grid>
                        <Grid.ColumnDefinitions>
                          <ColumnDefinition Width="Auto"/>
                          <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <Border x:Name="thumbBox" Width="136" Height="77" CornerRadius="9" Background="{DynamicResource HoverBrush}" FlowDirection="LeftToRight">
                          <TextBlock x:Name="thumbIcon" Text="&#xE714;" FontFamily="{StaticResource Icons}" FontSize="22" Foreground="{DynamicResource SubTextBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <StackPanel Grid.Column="1" Margin="14,2,4,0" VerticalAlignment="Center">
                          <TextBlock x:Name="txtPrevTitle" FontWeight="SemiBold" TextWrapping="Wrap" MaxHeight="40" TextTrimming="CharacterEllipsis"/>
                          <TextBlock x:Name="txtPrevSub" Style="{StaticResource Sub}" Margin="0,5,0,0"/>
                        </StackPanel>
                      </Grid>
                    </Border>
                  </StackPanel>
                </Border>

                <!-- quality -->
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,12">
                      <TextBlock Text="&#xE9CE;" FontFamily="{StaticResource Icons}" FontSize="15" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock x:Name="txtQualityHeader" Text="الجودة" Style="{StaticResource H}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <WrapPanel x:Name="pnlQuality"/>
                    <TextBlock x:Name="txtQualityHint" Style="{StaticResource Sub}" Margin="2,2,0,0"/>
                  </StackPanel>
                </Border>

                <!-- options -->
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,6">
                      <TextBlock Text="&#xE713;" FontFamily="{StaticResource Icons}" FontSize="15" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock Text="الإعدادات" Style="{StaticResource H}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <UniformGrid Columns="2">
                      <CheckBox x:Name="swFolder" Style="{StaticResource Switch}" Content="فولدر باسم القائمة"/>
                      <CheckBox x:Name="swNumbered" Style="{StaticResource Switch}" Content="ترقيم الملفات 001، 002"/>
                      <CheckBox x:Name="swArchive" Style="{StaticResource Switch}" Content="تخطي اللي اتحمل قبل كده"/>
                      <CheckBox x:Name="swOnlyThis" Style="{StaticResource Switch}" Content="الفيديو ده بس من غير القائمة"/>
                      <CheckBox x:Name="swMp4" Style="{StaticResource Switch}" Content="إخراج MP4 (يشتغل في أي جهاز)"/>
                      <CheckBox x:Name="swSubs" Style="{StaticResource Switch}" Content="ترجمة عربي وإنجليزي جوه الفيديو"/>
                      <CheckBox x:Name="swFast" Style="{StaticResource Switch}" Content="تحميل سريع (aria2c)"/>
                      <CheckBox x:Name="swRetry" Style="{StaticResource Switch}" Content="حاول تاني لوحدك لو النت قطع"/>
                      <CheckBox x:Name="swSponsor" Style="{StaticResource Switch}" Content="شيل إعلانات صاحب الفيديو (يوتيوب)" ToolTip="بيقص الأجزاء الإعلانية اللي جوه الفيديو نفسه حسب قاعدة بيانات SponsorBlock"/>
                    </UniformGrid>
                    <Border Height="1" Background="{DynamicResource BorderBrush}" Margin="0,10,0,12"/>
                    <StackPanel x:Name="pnlStart" Orientation="Horizontal" Margin="0,0,0,12">
                      <TextBlock Text="ابدأ من فيديو رقم" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBox x:Name="txtStart" Width="66" Text="1" HorizontalContentAlignment="Center" FlowDirection="LeftToRight"/>
                    </StackPanel>
                    <StackPanel x:Name="pnlClip">
                      <DockPanel Margin="0,0,0,10">
                        <TextBlock Text="تحميل جزء من الفيديو" FontWeight="SemiBold" VerticalAlignment="Center"/>
                        <Button x:Name="btnClipClear" Style="{StaticResource Ghost}" Tag="&#xE74D;" Content="مسح الوقت" Padding="10,5" Margin="0" HorizontalAlignment="Right"/>
                      </DockPanel>
                      <WrapPanel>
                        <StackPanel Orientation="Horizontal" Margin="0,0,22,8">
                          <TextBlock Text="من" Margin="0,10,10,0" MinWidth="24"/>
                          <StackPanel Orientation="Horizontal" FlowDirection="LeftToRight">
                            <StackPanel><TextBox x:Name="fromH" Style="{StaticResource TimeBox}"/><TextBlock Text="ساعة" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                            <TextBlock Text=":" FontSize="18" FontWeight="Bold" Margin="5,6,5,0"/>
                            <StackPanel><TextBox x:Name="fromM" Style="{StaticResource TimeBox}"/><TextBlock Text="دقيقة" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                            <TextBlock Text=":" FontSize="18" FontWeight="Bold" Margin="5,6,5,0"/>
                            <StackPanel><TextBox x:Name="fromS" Style="{StaticResource TimeBox}"/><TextBlock Text="ثانية" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                          </StackPanel>
                        </StackPanel>
                        <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                          <TextBlock Text="إلى" Margin="0,10,10,0" MinWidth="24"/>
                          <StackPanel Orientation="Horizontal" FlowDirection="LeftToRight">
                            <StackPanel><TextBox x:Name="toH" Style="{StaticResource TimeBox}"/><TextBlock Text="ساعة" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                            <TextBlock Text=":" FontSize="18" FontWeight="Bold" Margin="5,6,5,0"/>
                            <StackPanel><TextBox x:Name="toM" Style="{StaticResource TimeBox}"/><TextBlock Text="دقيقة" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                            <TextBlock Text=":" FontSize="18" FontWeight="Bold" Margin="5,6,5,0"/>
                            <StackPanel><TextBox x:Name="toS" Style="{StaticResource TimeBox}"/><TextBlock Text="ثانية" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                          </StackPanel>
                        </StackPanel>
                      </WrapPanel>
                      <TextBlock x:Name="txtClipHint" Style="{StaticResource Sub}"/>
                      <WrapPanel x:Name="pnlClips" Margin="0,8,0,0"/>
                      <Button x:Name="btnClipAdd" Style="{StaticResource Ghost}" Tag="&#xE710;" Content="أضف جزء تاني من نفس الفيديو" HorizontalAlignment="Left" Margin="0,4,0,0"/>
                    </StackPanel>
                  </StackPanel>
                </Border>

                <!-- speed and schedule -->
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,12">
                      <TextBlock Text="&#xE945;" FontFamily="{StaticResource Icons}" FontSize="15" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock Text="السرعة والجدولة" Style="{StaticResource H}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <WrapPanel>
                      <TextBlock Text="كام تحميل مع بعض" Margin="0,8,12,0"/>
                      <WrapPanel x:Name="pnlParallel"/>
                    </WrapPanel>
                    <TextBlock Text="قوائم وقنوات يوتيوب بتتقسم على العدد ده وتنزل مع بعض. لو يوتيوب رفض التحميل، قلّل العدد." Style="{StaticResource Sub}" Margin="0,0,0,12"/>
                    <CheckBox x:Name="swCalm" Style="{StaticResource Switch}" Content="وضع هادي للقوائم (استراحة قصيرة بين الفيديوهات)" ToolTip="بيقلل احتمال إن يوتيوب يطلب تأكيد إنك مش روبوت. اقفله لو القائمة صغيرة ومستعجل."/>
                    <StackPanel Orientation="Horizontal" Margin="0,8,0,8">
                      <TextBlock Text="أقصى سرعة" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBox x:Name="txtLimit" Width="66" HorizontalContentAlignment="Center" FlowDirection="LeftToRight"/>
                      <TextBlock Text="ميجا في الثانية (فاضي = من غير حد)" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="10,0,0,0"/>
                    </StackPanel>
                    <CheckBox x:Name="swSchedule" Style="{StaticResource Switch}" Content="ابدأ التحميل في وقت محدد"/>
                    <StackPanel x:Name="pnlSchedule" Orientation="Horizontal" Margin="0,4,0,6" Visibility="Collapsed">
                      <StackPanel Orientation="Horizontal" FlowDirection="LeftToRight">
                        <StackPanel><TextBox x:Name="schH" Style="{StaticResource TimeBox}"/><TextBlock Text="ساعة" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                        <TextBlock Text=":" FontSize="18" FontWeight="Bold" Margin="5,6,5,0"/>
                        <StackPanel><TextBox x:Name="schM" Style="{StaticResource TimeBox}"/><TextBlock Text="دقيقة" Style="{StaticResource Sub}" FontSize="11" HorizontalAlignment="Center" Margin="0,3,0,0"/></StackPanel>
                      </StackPanel>
                      <TextBlock x:Name="txtSchedule" Style="{StaticResource Sub}" Margin="14,11,0,0" MaxWidth="230"/>
                    </StackPanel>
                    <CheckBox x:Name="swShutdown" Style="{StaticResource Switch}" Content="اقفل الجهاز لما التحميلات كلها تخلص"/>
                  </StackPanel>
                </Border>

                <!-- account -->
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,6">
                      <TextBlock Text="&#xE72E;" FontFamily="{StaticResource Icons}" FontSize="15" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock Text="فيديوهات غير مدرجة أو خاصة" Style="{StaticResource H}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock Text="غير المدرج بيتحمّل بالرابط على طول. لو الفيديو خاص أو للمشتركين أو طالب تسجيل دخول، فعّل حسابك هنا." Style="{StaticResource Sub}"/>
                    <CheckBox x:Name="swAccount" Style="{StaticResource Switch}" Content="استخدم حسابي دايمًا (ملف cookies.txt)"/>
                    <CheckBox x:Name="swFallback" Style="{StaticResource Switch}" Content="استخدم حسابي بس لو يوتيوب رفض التحميل" ToolTip="بيحمّل كزائر، ولو يوتيوب طلب تأكيد إنك مش روبوت يكمّل بالحساب بدل ما يستنى"/>
                    <DockPanel x:Name="pnlCookie">
                      <Button x:Name="btnCookieHelp" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="إزاي أجيبه؟" Margin="8,0,0,0"/>
                      <Button x:Name="btnCookie" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Tag="&#xE8E5;" Content="اختيار" Margin="8,0,0,0"/>
                      <TextBox x:Name="txtCookie" IsReadOnly="True" FlowDirection="LeftToRight"/>
                    </DockPanel>
                  </StackPanel>
                </Border>

                <!-- output -->
                <Border Style="{StaticResource Card}" Margin="0,0,0,4">
                  <StackPanel>
                    <DockPanel Margin="0,0,0,10">
                      <TextBlock Text="&#xE8B7;" FontFamily="{StaticResource Icons}" FontSize="15" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock Text="الحفظ في" Style="{StaticResource H}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <DockPanel>
                      <Button x:Name="btnBrowse" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Tag="&#xE838;" Content="اختيار" Margin="8,0,0,0"/>
                      <TextBox x:Name="txtOut" FlowDirection="LeftToRight"/>
                    </DockPanel>
                  </StackPanel>
                </Border>
              </StackPanel>
            </ScrollViewer>

            <Border Grid.Row="1" Margin="0,12,6,0" CornerRadius="14" Background="{DynamicResource AccentGradient}" Effect="{DynamicResource Glow}"/>
            <Button x:Name="btnDownload" Grid.Row="1" Style="{StaticResource Primary}" Height="58" Margin="0,12,6,0">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="&#xE896;" FontFamily="{StaticResource Icons}" FontSize="20" VerticalAlignment="Center" Margin="0,0,12,0"/>
                <TextBlock x:Name="txtDownload" Text="ابدأ التحميل" FontSize="18" FontWeight="Bold" VerticalAlignment="Center"/>
                <TextBlock Text="Ctrl+Enter" FontSize="11.5" Opacity="0.7" VerticalAlignment="Center" Margin="12,2,0,0" FlowDirection="LeftToRight"/>
              </StackPanel>
            </Button>
          </Grid>

          <!-- queue column -->
          <Border Grid.Column="2" Style="{StaticResource Card}" Margin="0" Padding="18,16,12,16">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <DockPanel Margin="0,0,6,12">
                <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
                  <Button x:Name="btnStopAll" Style="{StaticResource Ghost}" Tag="&#xE71A;" Content="إيقاف" Padding="12,7" IsEnabled="False"/>
                  <Button x:Name="btnClearDone" Style="{StaticResource Ghost}" Tag="&#xE74D;" Content="مسح المنتهي" Padding="12,7" Margin="0"/>
                </StackPanel>
                <StackPanel>
                  <TextBlock Text="قائمة التحميل" Style="{StaticResource H}"/>
                  <TextBlock x:Name="txtSummary" Text="مفيش تحميلات لسه" Style="{StaticResource Sub}" Margin="0,2,0,0"/>
                </StackPanel>
              </DockPanel>

              <Grid Grid.Row="1">
                <ScrollViewer x:Name="queueScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,6,0">
                  <StackPanel x:Name="pnlQueue"/>
                </ScrollViewer>
                <StackPanel x:Name="emptyState" VerticalAlignment="Center" HorizontalAlignment="Center" IsHitTestVisible="False">
                  <Border Width="74" Height="74" CornerRadius="37" Background="{DynamicResource AccentSoftBrush}" HorizontalAlignment="Center">
                    <TextBlock Text="&#xE896;" FontFamily="{StaticResource Icons}" FontSize="28" Foreground="{DynamicResource AccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="القائمة فاضية" FontSize="16" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,14,0,4"/>
                  <TextBlock Text="الصق رابط ودوس «ابدأ التحميل»" Style="{StaticResource Sub}" HorizontalAlignment="Center"/>
                </StackPanel>
              </Grid>

              <Button x:Name="btnLog" Grid.Row="2" Style="{StaticResource Ghost}" Tag="&#xE943;" Content="إخفاء السجل" HorizontalAlignment="Left" Margin="0,10,0,0" Padding="12,7" Visibility="Collapsed"/>
              <TextBox x:Name="txtLog" Grid.Row="3" Height="170" Margin="0,10,6,0" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                       VerticalContentAlignment="Top" FontFamily="Consolas" FontSize="11.5" FlowDirection="LeftToRight" Visibility="Collapsed"/>
            </Grid>
          </Border>
        </Grid>
        </DockPanel>

        <!-- ============ playlist picker ============ -->
        <Border x:Name="pnlPicker" Grid.RowSpan="2" Grid.ColumnSpan="2" CornerRadius="15" Background="#B0000000" Visibility="Collapsed">
          <Border Style="{StaticResource Card}" Margin="60,36" Padding="22,18" MaxWidth="860">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <DockPanel>
                <Button x:Name="btnPickClose" DockPanel.Dock="Right" Style="{StaticResource Caption}" Content="&#xE711;" VerticalAlignment="Top"/>
                <StackPanel>
                  <TextBlock x:Name="txtPickTitle" FontSize="18" FontWeight="Bold" TextTrimming="CharacterEllipsis"/>
                  <TextBlock x:Name="txtPickStatus" Style="{StaticResource Sub}" Margin="0,3,0,0"/>
                </StackPanel>
              </DockPanel>
              <DockPanel Grid.Row="1" Margin="0,14,0,0">
                <Button x:Name="btnPickAll" Style="{StaticResource Ghost}" Content="تحديد الكل"/>
                <Button x:Name="btnPickNone" Style="{StaticResource Ghost}" Content="إلغاء الكل"/>
                <Button x:Name="btnPickInvert" Style="{StaticResource Ghost}" Content="عكس التحديد"/>
                <Grid>
                  <TextBox x:Name="txtPickSearch"/>
                  <TextBlock x:Name="txtPickSearchHint" Text="ابحث في أسماء الفيديوهات ..." IsHitTestVisible="False" Margin="14,0" VerticalAlignment="Center" Style="{StaticResource Sub}"/>
                </Grid>
              </DockPanel>
              <DockPanel Grid.Row="2" Margin="0,10,0,10">
                <TextBlock Text="تحديد بالأرقام:" VerticalAlignment="Center" Margin="0,0,10,0"/>
                <TextBox x:Name="txtPickRange" Width="210" FlowDirection="LeftToRight"/>
                <Button x:Name="btnPickRange" Style="{StaticResource Ghost}" Content="حدّد" Margin="8,0,10,0"/>
                <TextBlock Text="مثال: 1-10, 15, 20-25" Style="{StaticResource Sub}" VerticalAlignment="Center"/>
              </DockPanel>
              <ListBox x:Name="lstPick" Grid.Row="3" Background="Transparent" BorderThickness="0" Padding="0" HorizontalContentAlignment="Stretch"
                       ScrollViewer.HorizontalScrollBarVisibility="Disabled" VirtualizingStackPanel.VirtualizationMode="Recycling">
                <ListBox.ItemContainerStyle>
                  <Style TargetType="ListBoxItem">
                    <Setter Property="Focusable" Value="False"/>
                    <Setter Property="Template">
                      <Setter.Value>
                        <ControlTemplate TargetType="ListBoxItem"><ContentPresenter Margin="0,1,6,1"/></ControlTemplate>
                      </Setter.Value>
                    </Setter>
                  </Style>
                </ListBox.ItemContainerStyle>
                <ListBox.ItemTemplate>
                  <DataTemplate>
                    <CheckBox Style="{StaticResource PickRow}" IsChecked="{Binding Sel, Mode=TwoWay}">
                      <DockPanel>
                        <TextBlock Text="{Binding Num}" Width="44" Foreground="{DynamicResource SubTextBrush}" VerticalAlignment="Center"/>
                        <TextBlock DockPanel.Dock="Right" Text="{Binding Dur}" Foreground="{DynamicResource SubTextBrush}" FontSize="12.5" VerticalAlignment="Center" Margin="12,0,0,0" FlowDirection="LeftToRight"/>
                        <TextBlock Text="{Binding Title}" FlowDirection="{Binding Dir}" HorizontalAlignment="Left" TextTrimming="CharacterEllipsis" ToolTip="{Binding Title}"/>
                      </DockPanel>
                    </CheckBox>
                  </DataTemplate>
                </ListBox.ItemTemplate>
              </ListBox>
              <DockPanel Grid.Row="4" Margin="0,14,0,0">
                <Button x:Name="btnPickOk" DockPanel.Dock="Right" Style="{StaticResource Primary}" Width="190" Height="44" Content="اعتماد الاختيار" FontSize="15" FontWeight="SemiBold"/>
                <TextBlock x:Name="txtPickCount" VerticalAlignment="Center" FontWeight="SemiBold"/>
              </DockPanel>
            </Grid>
          </Border>
        </Border>

        <!-- ============ followed channels ============ -->
        <Border x:Name="pnlFollow" Grid.RowSpan="2" Grid.ColumnSpan="2" CornerRadius="15" Background="#B0000000" Visibility="Collapsed">
          <Border Style="{StaticResource Card}" Margin="60,36" Padding="22,18" MaxWidth="760">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <DockPanel>
                <Button x:Name="btnFollowClose" DockPanel.Dock="Right" Style="{StaticResource Caption}" Content="&#xE711;" VerticalAlignment="Top"/>
                <StackPanel>
                  <TextBlock Text="القنوات والقوائم اللي بتتابعها" FontSize="18" FontWeight="Bold"/>
                  <TextBlock Text="بينزل اللي اتنشر بعد ما بدأت المتابعة بس، بنفس الجودة والإعدادات اللي كانت مختارة وقتها." Style="{StaticResource Sub}" Margin="0,3,0,0"/>
                </StackPanel>
              </DockPanel>
              <ScrollViewer Grid.Row="1" Margin="0,16,0,0" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,6,0">
                <StackPanel>
                  <TextBlock x:Name="txtFollowEmpty" Style="{StaticResource Sub}" Text="مفيش متابعات لسه. الصق رابط قناة أو قائمة في خانة الروابط ودوس «تابع الجديد»."/>
                  <StackPanel x:Name="pnlFollowList"/>
                </StackPanel>
              </ScrollViewer>
              <Button x:Name="btnFollowCheck" Grid.Row="2" Style="{StaticResource Primary}" Width="230" Height="44" Margin="0,14,0,0" HorizontalAlignment="Right" Content="نزّل الجديد من الكل" FontSize="15" FontWeight="SemiBold"/>
            </Grid>
          </Border>
        </Border>

        <!-- ============ shutdown countdown ============ -->
        <Border x:Name="pnlShutdown" Grid.RowSpan="2" Grid.ColumnSpan="2" CornerRadius="15" Background="#B0000000" Visibility="Collapsed">
          <Border Style="{StaticResource Card}" Width="380" Padding="22,20" VerticalAlignment="Center" HorizontalAlignment="Center">
            <StackPanel>
              <TextBlock Text="التحميلات خلصت" FontSize="17" FontWeight="Bold"/>
              <TextBlock x:Name="txtShutdown" Margin="0,8,0,16" TextWrapping="Wrap"/>
              <Button x:Name="btnShutdownCancel" Style="{StaticResource Primary}" Height="44" Content="ماتقفلش الجهاز" FontSize="15" FontWeight="SemiBold"/>
            </StackPanel>
          </Border>
        </Border>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Parse($xaml)
$ui = @{}
foreach ($m in [regex]::Matches($xaml, 'x:Name="(\w+)"')) {
    $n = $m.Groups[1].Value
    $el = $window.FindName($n)
    if ($el) { $ui[$n] = $el }
}
$IconFont = New-Object System.Windows.Media.FontFamily 'Segoe MDL2 Assets'

# ======================= theme =======================
function ConvertTo-Color([string]$c) { return [System.Windows.Media.Color][System.Windows.Media.ColorConverter]::ConvertFromString($c) }
# ::new (not New-Object) so the resource is a real brush, not a PowerShell wrapper
function New-Gradient([string]$From, [string]$To) { return [System.Windows.Media.LinearGradientBrush]::new((ConvertTo-Color $From), (ConvertTo-Color $To), 45.0) }
function New-Glow([string]$Color, [double]$Blur, [double]$Opacity) {
    $e = [System.Windows.Media.Effects.DropShadowEffect]::new()
    $e.Color = ConvertTo-Color $Color; $e.BlurRadius = $Blur; $e.ShadowDepth = 0; $e.Opacity = $Opacity
    return $e
}

function Set-Theme([string]$Name) {
    if (-not $Themes.Contains($Name)) { $Name = 'dark' }
    $t = $Themes[$Name]
    foreach ($k in $t.Brushes.Keys) {
        $c = $t.Brushes[$k] -split '>'
        if ($c.Count -eq 2) { $window.Resources[$k] = New-Gradient $c[0] $c[1] }
        else { $window.Resources[$k] = [System.Windows.Media.SolidColorBrush]::new((ConvertTo-Color $c[0])) }
    }
    $window.Resources['AccentGradient'] = New-Gradient $t.Grad[0] $t.Grad[1]
    $window.Resources['Glow'] = New-Glow $t.Grad[0] 18 $t.Glow
    if ($t.Glow -gt 0) { $window.Resources['WindowGlow'] = New-Glow $t.Grad[0] 18 0.75 }
    else { $window.Resources['WindowGlow'] = New-Glow '#000000' 20 0.35 }
    $script:Theme = $Name
    $ui.btnTheme.Content = 'الثيم: ' + $t.Name
}

function Initialize-ThemePicker {
    foreach ($k in $Themes.Keys) {
        $t = $Themes[$k]
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $window.FindResource('Ghost')
        $b.HorizontalContentAlignment = 'Left'
        $b.Padding = New-Object System.Windows.Thickness 8, 6, 8, 6
        $b.Margin = New-Object System.Windows.Thickness 0, 0, 6, 6
        $sp = New-Object System.Windows.Controls.StackPanel
        $sp.Orientation = 'Horizontal'
        # swatch: the theme's background with its accent inside
        $sw = New-Object System.Windows.Controls.Border
        $sw.Width = 34; $sw.Height = 24; $sw.Padding = New-Object System.Windows.Thickness 8, 6, 8, 6
        $sw.CornerRadius = New-Object System.Windows.CornerRadius 7
        $sw.BorderThickness = New-Object System.Windows.Thickness 1
        $sw.Background = [System.Windows.Media.SolidColorBrush]::new((ConvertTo-Color ($t.Brushes.BgBrush -split '>')[0]))
        $sw.BorderBrush = [System.Windows.Media.SolidColorBrush]::new((ConvertTo-Color $t.Grad[0]))
        $dot = New-Object System.Windows.Controls.Border
        $dot.CornerRadius = New-Object System.Windows.CornerRadius 4
        $dot.Background = New-Gradient $t.Grad[0] $t.Grad[1]
        if ($t.Glow -gt 0) { $dot.Effect = New-Glow $t.Grad[0] 8 0.9 }
        $sw.Child = $dot
        $tx = New-Text $t.Name 13
        $tx.VerticalAlignment = 'Center'; $tx.Margin = New-Object System.Windows.Thickness 9, 0, 0, 0
        [void]$sp.Children.Add($sw); [void]$sp.Children.Add($tx)
        $b.Content = $sp
        # DataContext, not Tag: the Ghost style shows Tag as an icon
        $b.DataContext = $k
        $b.Add_Click({ Set-Theme ([string]$this.DataContext); Save-Settings })
        if ($t.Dark) { [void]$ui.pnlDark.Children.Add($b) } else { [void]$ui.pnlLight.Children.Add($b) }
    }
}

# ======================= small UI helpers =======================
function New-Text([string]$Text, [double]$Size = 13, [string]$BrushKey = 'TextBrush') {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size
    $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $BrushKey)
    return $t
}

function Show-Msg([string]$Text, [string]$Icon = 'Warning') {
    [void][System.Windows.MessageBox]::Show($window, $Text, 'Easy Downloader', 'OK', $Icon, 'OK', 'RtlReading, RightAlign')
}

function Confirm-Msg([string]$Text) {
    return ([System.Windows.MessageBox]::Show($window, $Text, 'Easy Downloader', 'YesNo', 'Question', 'Yes', 'RtlReading, RightAlign') -eq 'Yes')
}

function Format-Size([double]$b) {
    if ($b -ge 1GB) { return ('{0:0.0} جيجا' -f ($b / 1GB)) }
    return ('{0:0.#} ميجا' -f [Math]::Max(0.1, $b / 1MB))
}

# writes to a side file first, so a crash in the middle never leaves a broken file
function Save-Json([string]$Path, $Data) {
    try {
        $tmp = "$Path.new"
        [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $Data -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $Path -Force
    } catch { }
}
function Read-Json([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return , @() }
    try { $d = [IO.File]::ReadAllText($Path) | ConvertFrom-Json; return , @($d | Where-Object { $_ }) } catch { return , @() }
}

function Get-SelectedType {
    if ($ui.navAudio.IsChecked) { return 'audio' }
    if ($ui.navSubs.IsChecked) { return 'subs' }
    if ($ui.navThumb.IsChecked) { return 'thumb' }
    if ($ui.navLinks.IsChecked) { return 'links' }
    return 'video'
}

# Finds the links in any text: removes the invisible characters chat apps add, completes a
# missing https://, and turns a YouTube Studio link into the normal video link.
function ConvertTo-Links([string]$Text) {
    $clean = $Text -replace '[\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]', ''
    $found = foreach ($w in ($clean -split '\s+')) {
        $w = $w.Trim('<', '>', '"', "'", '(', ')', [char]0x00AB, [char]0x00BB)
        if ($w -match '^([\w-]+\.)+[a-z]{2,}/\S+$') { $w = "https://$w" }
        if ($w -match '^https?://studio\.youtube\.com/video/([\w-]{11})') { $w = "https://www.youtube.com/watch?v=$($matches[1])" }
        if ($w -match '^https?://\S+$') { $w }
    }
    # leading comma keeps a single link as a one-item list (not a string)
    return , @($found)
}
function Get-Urls { return , (ConvertTo-Links $ui.txtUrls.Text) }

# a channel's list title ends with the tab name in the requested language: keep the channel name only
function Get-ListTitle([string]$Title, [string]$Url) {
    if ($Url -match 'youtube\.com/(@|channel/|c/|user/)') { return ($Title -replace '\s+-\s+[^-]+$', '') }
    return $Title
}

function ConvertTo-LatinDigits([string]$t) {
    return [regex]::Replace($t, '\p{Nd}', { param($m) [string][int][char]::GetNumericValue($m.Value[0]) })
}

# ======================= account (cookies) =======================
# yt-dlp rewrites the cookies file when it exits, so every run gets its own copy: the user's file
# is never touched, and two runs never write the same file. Copies are deleted when the app closes.
$CookieRoot = Join-Path ([IO.Path]::GetTempPath()) 'EasyDownloader-cookies'
$CookieDir = Join-Path $CookieRoot "$PID"
function Remove-CookieCopies {
    if (Test-Path -LiteralPath $CookieDir) { Remove-Item -LiteralPath $CookieDir -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($d in @(Get-ChildItem -LiteralPath $CookieRoot -Directory -ErrorAction SilentlyContinue)) {
        if ($d.Name -match '^\d+$' -and -not (Get-Process -Id ([int]$d.Name) -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
function Get-AccountArgs([bool]$Use = ($ui.swAccount.IsChecked -eq $true)) {
    if (-not $Use) { return , [string[]]@() }
    $f = $ui.txtCookie.Text
    if (-not $f -or -not (Test-Path -LiteralPath $f)) { throw 'مفعّل «استخدم حسابي» بس ملف cookies.txt مش موجود. اختار الملف أو اقفل الاختيار ده.' }
    [void](New-Item -ItemType Directory -Force -Path $CookieDir)
    $copy = Join-Path $CookieDir ([guid]::NewGuid().ToString('N') + '.txt')
    Copy-Item -LiteralPath $f -Destination $copy
    return , [string[]]@('--cookies', $copy)
}
function Test-CookieFile([string]$f) {
    try { return [bool](Get-Content -LiteralPath $f -TotalCount 200 -Encoding UTF8 | Where-Object { ($_ -split "`t").Count -ge 7 } | Select-Object -First 1) } catch { return $false }
}
function Update-Account {
    $ui.swFallback.IsEnabled = ($ui.swAccount.IsChecked -ne $true)     # 'always' already covers it
    $ui.pnlCookie.Visibility = if ($ui.swAccount.IsChecked -or $ui.swFallback.IsChecked) { 'Visible' } else { 'Collapsed' }
}

function Test-On($sw) { return ($sw.IsEnabled -and $sw.IsChecked -eq $true) }

# ======================= tools panel =======================
function Update-ToolsPanel {
    $ui.pnlTools.Children.Clear()
    $items = @(@('Easy Downloader', $YtDlp, 'المحرك الأساسي للتحميل'), @('ffmpeg', ($Ffmpeg -and $Ffprobe), 'لدمج الفيديو والتحويل لـ MP3'), @('aria2c', $Aria, 'للتحميل السريع'), @('deno', $Deno, 'عشان كل جودات يوتيوب تظهر'))
    foreach ($it in $items) {
        $sp = New-Object System.Windows.Controls.StackPanel
        $sp.Orientation = 'Horizontal'; $sp.Margin = New-Object System.Windows.Thickness 0, 2, 0, 2
        if ($it[1]) { $g = New-Text ([string][char]0xE73E) 11 'SuccessBrush' } else { $g = New-Text ([string][char]0xE711) 11 'ErrorBrush' }
        $g.FontFamily = $IconFont; $g.VerticalAlignment = 'Center'; $g.Margin = New-Object System.Windows.Thickness 0, 0, 8, 0
        $t = New-Text $it[0] 12.5 'SubTextBrush'
        if (-not $it[1]) { $t.Text = "$($it[0]) مش موجود"; $t.ToolTip = $it[2] }
        [void]$sp.Children.Add($g); [void]$sp.Children.Add($t)
        [void]$ui.pnlTools.Children.Add($sp)
    }
}

# switches that need a tool: called at start, and again when the tools arrive
function Update-ToolSwitches {
    $ui.swFast.IsChecked = ([bool]$S.Fast -and [bool]$Aria)
    $ui.swFast.Content = if ($Aria) { $script:FastText } else { 'تحميل سريع (aria2c لسه مش موجود)' }
    $ui.swSponsor.IsChecked = ([bool]$S.Sponsor -and [bool]$Ffprobe)
    $ui.swSponsor.Content = if ($Ffprobe) { $script:SponsorText } else { 'شيل إعلانات صاحب الفيديو (ffprobe لسه مش موجود)' }
}

# ======================= page / quality / detect =======================
$script:QIdx = @{ video = [int]$S.QVideo; audio = [int]$S.QAudio; links = [int]$S.QLinks }
$script:Building = $false

function Update-QualityHint {
    $t = Get-SelectedType
    if ($QualityHints.ContainsKey($t)) { $ui.txtQualityHint.Text = $QualityHints[$t][$script:QIdx[$t]] }
}

function Update-Page {
    $t = Get-SelectedType
    $ui.txtPage.Text = $Pages[$t][0]
    $ui.txtPageSub.Text = $Pages[$t][1]

    $script:Building = $true
    $ui.pnlQuality.Children.Clear()
    if ($Qualities.ContainsKey($t)) {
        $i = $script:QIdx[$t]
        if ($i -lt 0 -or $i -ge $Qualities[$t].Count) { $i = 0; $script:QIdx[$t] = 0 }
        for ($k = 0; $k -lt $Qualities[$t].Count; $k++) {
            $rb = New-Object System.Windows.Controls.RadioButton
            $rb.Style = $window.FindResource('Chip')
            $rb.GroupName = 'quality'
            $rb.Content = $Qualities[$t][$k]
            $rb.Tag = $k
            $rb.IsChecked = ($k -eq $i)
            $rb.Add_Checked({
                if (-not $script:Building) { $script:QIdx[(Get-SelectedType)] = [int]$this.Tag; Update-QualityHint; $debounce.Stop(); $debounce.Start() }
            })
            [void]$ui.pnlQuality.Children.Add($rb)
        }
        Update-QualityHint
    } else {
        $ui.txtQualityHint.Text = 'النوع ده مالوش اختيار جودة - هيتحمل على طول.'
    }
    $script:Building = $false

    $isMedia = ($t -eq 'video' -or $t -eq 'audio')
    $ui.swMp4.IsEnabled = ($t -eq 'video')
    $ui.swSubs.IsEnabled = ($t -eq 'video')
    $ui.swArchive.IsEnabled = $isMedia
    $ui.swFast.IsEnabled = $isMedia -and [bool]$Aria
    $ui.swFolder.IsEnabled = ($t -ne 'links')
    $ui.swNumbered.IsEnabled = ($t -ne 'links')
    $ui.pnlClip.IsEnabled = $isMedia
    $ui.swSponsor.IsEnabled = $isMedia -and [bool]$Ffprobe
    $ui.thumbIcon.Text = [string][char]0xE714
    if ($t -eq 'links') { $ui.txtQualityHeader.Text = 'شكل الملف'; $ui.txtDownload.Text = 'استخرج الروابط' }
    else { $ui.txtQualityHeader.Text = 'الجودة'; $ui.txtDownload.Text = 'ابدأ التحميل' }
    Update-Detect
}

$script:Picks = @{}       # link -> chosen videos
$script:PrevLists = @{}   # links the preview found to be playlists (other sites)
function Test-ListUrl([string]$x) {
    if ($x -match '[?&]list=' -and $x -match '(watch\?|youtu\.be/|[?&]v=)') { return ($ui.swOnlyThis.IsChecked -ne $true) }
    return ($x -match 'playlist\?list=|/@|/channel/|/c/|/user/|/videos|/streams|/shorts/?$' -or $script:PrevLists.ContainsKey($x))
}
# a channel's home page is several lists in one (videos, shorts, live), so numbers would repeat: use its videos tab
function Get-FlatUrl([string]$Url) {
    if ($Url -match '^(https?://[^/]*youtube\.com/(?:@[^/?#]+|(?:channel|c|user)/[^/?#]+))/?(?:[?#].*)?$') { return $matches[1] + '/videos' }
    return $Url
}

function Update-Detect {
    $u = Get-Urls
    $ui.txtUrlsHint.Visibility = if ($ui.txtUrls.Text.Length -eq 0) { 'Visible' } else { 'Collapsed' }
    $script:ListVideo = $false; $list = $false
    foreach ($x in $u) {
        if ($x -match '[?&]list=' -and $x -match '(watch\?|youtu\.be/|[?&]v=)') { $script:ListVideo = $true }
        elseif (Test-ListUrl $x) { $list = $true }
    }
    if ($u.Count -eq 0) {
        $ui.chipDetect.Visibility = 'Collapsed'
    } else {
        if ($script:ListVideo) { $kind = 'فيديو من جوه قائمة تشغيل' }
        elseif ($list) { $kind = 'قائمة تشغيل أو قناة' }
        else { $kind = 'فيديو' }
        if ($u.Count -gt 1) { $kind = "$($u.Count) روابط  •  " + $kind }
        $ui.txtDetect.Text = $kind
        $ui.chipDetect.Visibility = 'Visible'
    }
    $ui.swOnlyThis.IsEnabled = $script:ListVideo -and (Get-SelectedType) -ne 'links'
    $lists = @($u | Where-Object { Test-ListUrl $_ })
    $picked = @($lists | Where-Object { $script:Picks.ContainsKey($_) })
    $ui.pnlStart.IsEnabled = ($lists.Count -gt $picked.Count)
    $ui.pnlPick.Visibility = if ($lists.Count) { 'Visible' } else { 'Collapsed' }
    $ui.btnPickReset.Visibility = if ($picked.Count) { 'Visible' } else { 'Collapsed' }
    if ($picked.Count) {
        $n = 0; $all = 0
        foreach ($p in $picked) { $n += $script:Picks[$p].Count; $all += $script:Picks[$p].Total }
        $ui.txtPicked.Text = "هيتحمّل $n من $all فيديو"
        if ($lists.Count -gt $picked.Count) { $ui.txtPicked.Text += "  •  وباقي $($lists.Count - $picked.Count) قائمة هتتحمّل كاملة" }
    } else { $ui.txtPicked.Text = 'لو ما اخترتش، القائمة كلها هتتحمّل' }
}

# ======================= preview =======================
$script:PrevProc = $null; $script:PrevTask = $null; $script:PrevErrTask = $null; $script:PrevKey = ''
$script:PrevInfo = @{}

function Hide-Preview {
    $ui.pnlPreview.Visibility = 'Collapsed'
    $script:PrevKey = ''
    if ($script:PrevProc) { Stop-ProcessTree $script:PrevProc; $script:PrevProc = $null; $script:PrevTask = $null }
}

function Start-Preview {
    $u = Get-Urls
    if ($u.Count -eq 0 -or -not $YtDlp) { Hide-Preview; return }
    $first = $u[0]
    $only = (Test-On $ui.swOnlyThis)
    $base = "$first|$only"
    $key = $base
    $t = Get-SelectedType
    # the size depends on the quality, so a single video is read again when it changes
    $isMedia = ($t -eq 'video' -or $t -eq 'audio')
    if ($isMedia -and -not (Test-ListUrl $first)) { $key = "$base|$t|$($script:QIdx[$t])|$(Test-On $ui.swMp4)" }
    if ($key -eq $script:PrevKey) { return }
    $script:PrevKey = $key; $script:PrevBase = $base; $script:PrevSize = 0
    if ($script:PrevProc) { Stop-ProcessTree $script:PrevProc; $script:PrevProc = $null; $script:PrevTask = $null }

    $ui.pnlPreview.Visibility = 'Visible'
    $ui.thumbBox.Background = $null
    $ui.thumbBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'HoverBrush')
    $ui.thumbIcon.Visibility = 'Visible'
    $ui.txtPrevTitle.Text = 'بيجيب معلومات الرابط ...'
    $ui.txtPrevSub.Text = $first

    $hold = Get-HoldTime ([pscustomobject]@{ Kind = 'preview'; Url = $first; Account = ($ui.swAccount.IsChecked -eq $true) })
    if ($hold) {
        $ui.txtPrevTitle.Text = 'يوتيوب طالب استراحة'
        $ui.txtPrevSub.Text = 'ضيف الرابط عادي، وهيتحمّل لوحده ' + (Format-When $hold)
        return
    }
    $a = @('--flat-playlist', '-I', '1', '--no-warnings', '--print', $PreviewTemplate)
    if ($only) { $a += '--no-playlist' }
    if ($isMedia) { $a += Get-FormatArgs $t }
    try {
        $a += Get-AccountArgs
        $a += @('--', $first)
        $script:PrevProc = New-YtProcess $a $Root
        $script:PrevTask = $script:PrevProc.StandardOutput.ReadToEndAsync()
        $script:PrevErrTask = $script:PrevProc.StandardError.ReadToEndAsync()
        $script:PrevFor = $first
    } catch { $ui.txtPrevTitle.Text = 'مش قادر يجيب معلومات الرابط ده'; $ui.txtPrevSub.Text = $_.Exception.Message }
}

function Complete-Preview {
    $out = ''
    try { $out = $script:PrevTask.Result } catch { }
    $script:PrevTask = $null; $script:PrevProc = $null
    $line = ($out -split "`r?`n" | Where-Object { $_ -match '@@' } | Select-Object -First 1)
    if (-not $line) {
        $ui.txtPrevTitle.Text = 'مش قادر يجيب معلومات الرابط ده'
        $err = ''
        try { $err = [string]($script:PrevErrTask.Result -split "`r?`n" | Where-Object { $_ -match '^ERROR:' } | Select-Object -First 1) } catch { }
        if ($err) { $ui.txtPrevSub.Text = Get-ErrorHint $err } else { $ui.txtPrevSub.Text = 'ممكن تحمّله برضه عادي - ولو فشل هيظهرلك السبب.' }
        return
    }
    $f = $line -split '@@'
    while ($f.Count -lt 9) { $f += '' }
    $f = $f | ForEach-Object { if ($_ -eq 'NA') { '' } else { $_ } }
    $plTitle = $f[0]; $plCount = $f[1]; $title = $f[2]; $dur = $f[3]; $upl = $f[4]; $id = $f[5]; $thumb = $f[6]; $ext = $f[7]

    $parts = @()
    if ($plTitle) {
        $ui.txtPrevTitle.Text = $plTitle
        $parts += 'قائمة تشغيل'
        if ($plCount) { $parts += "$plCount فيديو" }
        $script:PrevLists[$script:PrevFor] = [int]($plCount -replace '\D', '0')
        Update-Detect
    } else {
        $ui.txtPrevTitle.Text = $title
        if ($dur) { $parts += $dur }
        $size = 0.0
        if ((Get-SelectedType) -in 'video', 'audio' -and [double]::TryParse($f[8], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$size) -and $size -gt 0) {
            $script:PrevSize = $size
            $parts += 'حوالي ' + (Format-Size $size)
        }
    }
    if ($upl) { $parts += $upl }
    $more = (Get-Urls).Count - 1
    if ($more -gt 0) { $parts += "+ $more روابط تانية" }
    $ui.txtPrevSub.Text = ($parts -join '  •  ')
    $script:PrevInfo[$script:PrevBase] = $ui.txtPrevTitle.Text

    $img = ''
    if ($ext -like 'Youtube*' -and $id -match '^[\w-]{11}$') { $img = "https://i.ytimg.com/vi/$id/mqdefault.jpg" }
    elseif ($thumb -and $thumb -notmatch '\.webp($|\?)') { $img = $thumb }
    if ($img) {
        try {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit(); $bmp.UriSource = [Uri]$img; $bmp.DecodePixelWidth = 272; $bmp.EndInit()
            $brush = New-Object System.Windows.Media.ImageBrush $bmp
            $brush.Stretch = 'UniformToFill'
            $ui.thumbBox.Background = $brush
            $ui.thumbIcon.Visibility = 'Collapsed'
        } catch { }
    }
}

# ======================= args =======================
$script:ClipBoxes = @($ui.fromH, $ui.fromM, $ui.fromS, $ui.toH, $ui.toM, $ui.toS)

# seconds of one time (three boxes), or -1 when all three are empty
function Get-ClipSeconds([int]$First) {
    $v = @(0..2 | ForEach-Object { $script:ClipBoxes[$First + $_].Text })
    if (-not ($v -join '')) { return -1 }
    $n = @($v | ForEach-Object { if ($_) { [int]$_ } else { 0 } })
    if ($n[1] -gt 59 -or $n[2] -gt 59) { throw 'وقت القص غلط: الدقايق والثواني لازم يكونوا من 0 لـ 59.' }
    return $n[0] * 3600 + $n[1] * 60 + $n[2]
}
# '' = whole video, otherwise a yt-dlp section such as *90-150
function Get-ClipRange {
    $from = Get-ClipSeconds 0; $to = Get-ClipSeconds 3
    if ($from -lt 0 -and $to -lt 0) { return '' }
    if ($from -lt 0) { $from = 0 }
    if ($to -lt 0) { return "*$from-inf" }
    if ($to -le $from) { throw 'وقت القص غلط: وقت النهاية لازم يكون بعد وقت البداية.' }
    return "*$from-$to"
}
$script:Clips = New-Object System.Collections.Generic.List[string]    # parts added with the button
function Get-ClipList {
    $r = Get-ClipRange
    $all = @($script:Clips); if ($r) { $all += $r }
    return , @($all | Select-Object -Unique)
}
function Format-Clip([string]$r) {
    $p = $r.TrimStart('*') -split '-'
    $to = 'الآخر'; if ($p[1] -ne 'inf') { $to = [TimeSpan]::FromSeconds([int]$p[1]).ToString() }
    return [TimeSpan]::FromSeconds([int]$p[0]).ToString() + ' ← ' + $to
}
function Update-ClipChips {
    $ui.pnlClips.Children.Clear()
    foreach ($c in $script:Clips) {
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $window.FindResource('Ghost'); $b.Tag = [string][char]0xE711
        $b.Content = Format-Clip $c; $b.DataContext = $c; $b.ToolTip = 'شيل الجزء ده'
        $b.Padding = New-Object System.Windows.Thickness 10, 5, 10, 5
        $b.Margin = New-Object System.Windows.Thickness 0, 0, 6, 6
        $b.Add_Click({ [void]$script:Clips.Remove([string]$this.DataContext); Update-ClipChips })
        [void]$ui.pnlClips.Children.Add($b)
    }
}
function Clear-Clips { $script:Clips.Clear(); Update-ClipChips; foreach ($b in $script:ClipBoxes) { $b.Text = '' } }

function Update-ClipHint {
    $msg = 'اختياري - سيب المربعات فاضية لتحميل الفيديو كامل'
    try {
        $r = Get-ClipRange
        if ($r -match '^\*(\d+)-(\d+)$') { $msg = 'مدة الجزء: ' + [TimeSpan]::FromSeconds([int]$matches[2] - [int]$matches[1]).ToString() }
        elseif ($r) { $msg = 'من الوقت ده لحد آخر الفيديو' }
    } catch { $msg = $_.Exception.Message }
    $ui.txtClipHint.Text = $msg
}

# the -f / -S part, shared by the download and by the size shown in the preview
function Get-FormatArgs([string]$t) {
    $q = $script:QIdx[$t]
    if ($t -eq 'video') {
        if ($q -eq 0) { return , [string[]]@('-f', 'worstvideo[protocol^=https]+worstaudio[protocol^=https]/worstvideo+worstaudio/worst') }
        if ($q -eq 5) { $f = @('-f', 'bv*+ba/b') } else { $h = $VideoKeys[$q]; $f = @('-f', "bv*[height<=$h]+ba/b[height<=$h]") }
        if (Test-On $ui.swMp4) { $f += @('-S', 'res,fps,vcodec:h264,acodec:aac') }
        return , [string[]]$f
    }
    switch ($q) { 0 { $f = 'wa[protocol^=https]/wa/ba/b' } { $_ -in 3, 4 } { $f = 'ba[ext=m4a]/ba/b' } 5 { $f = 'ba[acodec^=opus]/ba/b' } default { $f = 'ba/b' } }
    return , [string[]]@('-f', $f)
}

# Which videos of the list each download takes. '' = everything. A YouTube list is dealt out to
# several downloads that run together: 1::3 = videos 1, 4, 7 ...; 2::3 = 2, 5, 8 ...
function Get-ItemSpecs([string]$Url) {
    $t = Get-SelectedType
    $n = 1; if ($t -eq 'video' -or $t -eq 'audio') { $n = $script:Parallel }
    if (-not (Test-ListUrl $Url)) { return , @('') }
    if ($script:Picks.ContainsKey($Url)) {
        $nums = @(ConvertFrom-Ranges $script:Picks[$Url].Spec | ForEach-Object { $_ } | Sort-Object)
        $n = [Math]::Min($n, $nums.Count)
        return , @(0..($n - 1) | ForEach-Object { $k = $_; $mine = for ($i = $k; $i -lt $nums.Count; $i += $n) { $nums[$i] }; ConvertTo-Ranges $mine })
    }
    $start = 1
    if ($ui.pnlStart.IsEnabled) { [void][int]::TryParse((ConvertTo-LatinDigits $ui.txtStart.Text.Trim()), [ref]$start) }
    $start = [Math]::Max(1, $start)
    # only a single flat list can be dealt out by number
    if ($Url -notmatch '[?&]list=|/(videos|streams|shorts)/?(\?.*)?$') { $n = 1 }
    $total = 0; if ($script:PrevLists.ContainsKey($Url)) { $total = $script:PrevLists[$Url] }
    if ($total -gt 0) { $n = [Math]::Max(1, [Math]::Min($n, $total - $start + 1)) }
    if ($n -gt 1) { return , @(0..($n - 1) | ForEach-Object { "$($start + $_)::$n" }) }
    if ($start -gt 1) { return , @("${start}:") }
    return , @('')
}

# -Follow: args for a followed list (no part of a video, and its own archive is added later)
function Get-JobArgs([string]$Url, [string]$OutDir, [string]$Items = '', [switch]$Follow) {
    $t = Get-SelectedType
    $q = $script:QIdx[$t]
    [void](Get-AccountArgs)   # stops here with a clear message if the cookies file is missing
    $clips = @()
    if (-not $Follow -and ($t -eq 'video' -or $t -eq 'audio')) { $clips = Get-ClipList }
    $clip = $clips.Count -gt 0
    if ($Follow) { $Url = Get-FlatUrl $Url }
    elseif ((Test-ListUrl $Url) -and $script:Picks.ContainsKey($Url)) { $Url = $script:Picks[$Url].Target }

    if ($t -eq 'links') {
        # list every entry without downloading; the GUI collects the lines and writes the .txt itself
        $l = @('-4', '--flat-playlist', '--no-warnings', '--print', '%(playlist_title|)s@@%(playlist_index|)s@@%(url,webpage_url|)s@@%(title|)s') + $OriginalTitles
        if ($Items) { $l += @('-I', $Items) }
        $l += @('--', $Url)
        return , [string[]]$l
    }

    $a = New-Object System.Collections.Generic.List[string]
    $a.AddRange([string[]]@('-4', '--newline', '--retries', '10', '--fragment-retries', '10', '-P', $OutDir))
    if ((Test-On $ui.swFast) -and -not $clip) { $a.AddRange([string[]]@('--downloader', 'aria2c', '--downloader-args', ($AriaArgs -f [int][Math]::Floor(16 / $script:Parallel)))) }
    if (Test-On $ui.swOnlyThis) { $a.Add('--no-playlist') }
    if ($Items) { $a.AddRange([string[]]@('-I', $Items)) }

    $key = $t
    if ($t -eq 'video' -or $t -eq 'audio') {
        $a.AddRange([string[]](Get-FormatArgs $t))
        # SponsorBlock times belong to the whole video, so not together with a part of it
        if ((Test-On $ui.swSponsor) -and -not $clip) { $a.AddRange([string[]]@('--sponsorblock-remove', 'sponsor,selfpromo')) }
    }
    switch ($t) {
        'video' {
            $key = 'video-' + $VideoKeys[$q]
            if (Test-On $ui.swMp4) { $a.AddRange([string[]]@('--merge-output-format', 'mp4', '--remux-video', 'mp4')) }
            if (Test-On $ui.swSubs) {
                $a.AddRange([string[]]@('--ignore-errors', '--write-subs', '--write-auto-subs', '--sub-langs', $SubLangs, '--embed-subs', '--compat-options', 'no-keep-subs', '--sleep-subtitles', '1'))
            }
        }
        'audio' {
            $key = 'audio-' + $AudioKeys[$q]
            switch ($q) {
                0 { $a.AddRange([string[]]@('-x', '--audio-format', 'mp3', '--audio-quality', '33K')) }
                1 { $a.AddRange([string[]]@('-x', '--audio-format', 'mp3', '--audio-quality', '128K', '--embed-metadata', '--embed-thumbnail')) }
                2 { $a.AddRange([string[]]@('-x', '--audio-format', 'mp3', '--audio-quality', '0', '--embed-metadata', '--embed-thumbnail')) }
                3 { $a.Add('-x') }
                default { $a.AddRange([string[]]@('-x', '--audio-format', $AudioKeys[$q], '--audio-quality', '0', '--embed-metadata', '--embed-thumbnail')) }
            }
        }
        'subs'  { $a.AddRange([string[]]@('--skip-download', '--ignore-errors', '--write-subs', '--write-auto-subs', '--sub-langs', $SubLangs, '--convert-subs', 'srt', '--sleep-subtitles', '1')) }
        'thumb' { $a.AddRange([string[]]@('--skip-download', '--write-thumbnail', '--convert-thumbnails', 'jpg')) }
    }
    foreach ($c in $clips) { $a.AddRange([string[]]@('--download-sections', $c)) }
    if ((Test-On $ui.swArchive) -and -not $clip -and -not $Follow) {
        $a.AddRange([string[]]@('--download-archive', (Join-Path $OutDir "archive-gui-$key.txt")))
    }

    $name = ''
    if ($ui.swFolder.IsChecked -eq $true) { $name += '%(playlist_title|.)s/' }
    # in a followed list the newest video is always number 1, so its number means nothing
    if ($ui.swNumbered.IsChecked -eq $true -and -not $Follow) { $name += '%(playlist_index&{:03d} - |)s' }
    $name += '%(title)s'
    if ($clip) { $name += ' - clip %(section_start)d-%(section_end)d sec' }
    $name += '.%(ext)s'
    $a.AddRange([string[]]@('-o', $name, '--', $Url))
    return , $a.ToArray()
}

# Added when a download starts, not when it is queued: the cookies copy lives only while the
# program is open, and the speed limit is shared between the downloads that run together.
function Get-StartArgs($job) {
    $x = New-Object System.Collections.Generic.List[string]
    if ($job.Kind -eq 'update') { return , $x.ToArray() }
    $x.AddRange([string[]](Get-AccountArgs ($job.Account -or $job.Fallback)))
    if ($job.Calm -and $ui.swCalm.IsChecked -eq $true) {
        # yt-dlp rests before every file, and a video is usually two files (picture + sound).
        # Downloads that run together each rest longer, so the total pace stays the same.
        $lo = 5; $hi = 10; if (@($job.Args | Where-Object { $_ -match '^(bv\*|worstvideo)' }).Count) { $lo = 3; $hi = 5 }
        $x.AddRange([string[]]@('--sleep-requests', '0.75', '--sleep-interval', "$($lo * $script:Parallel)", '--max-sleep-interval', "$($hi * $script:Parallel)"))
    }
    $mb = Get-SpeedLimit
    if ($mb -gt 0 -and $job.Kind -eq 'download') { $x.AddRange([string[]]@('-r', "$([int][Math]::Max(16, $mb * 1024 / $script:Parallel))K")) }
    if ($job.FollowId) { $x.AddRange([string[]]@('--download-archive', (Get-FollowArchive $job.FollowId))) }
    return , $x.ToArray()
}
function Get-SpeedLimit {
    $v = 0.0
    $txt = (ConvertTo-LatinDigits $ui.txtLimit.Text.Trim()) -replace '[,\u066B]', '.'
    if ($txt -and [double]::TryParse($txt, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v) -and $v -gt 0) { return $v }
    return 0
}

# next time the clock shows the chosen hour, or $null when the schedule is off
function Get-ScheduleTime {
    if ($ui.swSchedule.IsChecked -ne $true) { return $null }
    if ($ui.schH.Text -eq '') { throw 'اكتب ساعة بداية التحميل، أو اقفل «ابدأ التحميل في وقت محدد».' }
    $h = [int]$ui.schH.Text; $m = 0; if ($ui.schM.Text) { $m = [int]$ui.schM.Text }
    if ($h -gt 23 -or $m -gt 59) { throw 'وقت البداية غلط: الساعة من 0 لـ 23 والدقيقة من 0 لـ 59 (مثلًا 14 = 2 الضهر).' }
    $d = (Get-Date).Date.AddHours($h).AddMinutes($m)
    if ($d -le (Get-Date)) { $d = $d.AddDays(1) }
    return $d
}
function Format-When([datetime]$d) {
    $day = 'النهارده'; if ($d.Date -gt (Get-Date).Date) { $day = 'بكرة' }
    $half = 'ص'; if ($d.Hour -ge 12) { $half = 'م' }
    return "$day $($d.ToString('h:mm', [Globalization.CultureInfo]::InvariantCulture)) $half"
}
function Update-Schedule {
    $ui.pnlSchedule.Visibility = if ($ui.swSchedule.IsChecked) { 'Visible' } else { 'Collapsed' }
    $txt = 'بنظام 24 ساعة، وسيب البرنامج مفتوح.'
    try { $d = Get-ScheduleTime; if ($d) { $txt = 'هيبدأ ' + (Format-When $d) + ' - سيب البرنامج مفتوح.' } } catch { if ($ui.schH.Text) { $txt = $_.Exception.Message } }
    $ui.txtSchedule.Text = $txt
}

function Get-OutDir {
    $d = $ui.txtOut.Text.Trim()
    if ($d -eq '') { $d = Join-Path $env:USERPROFILE 'Downloads\YT-DLP'; $ui.txtOut.Text = $d }
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return (Resolve-Path -LiteralPath $d).Path
}

# ======================= queue =======================
$script:Jobs = New-Object System.Collections.ArrayList
$script:Running = New-Object System.Collections.ArrayList
$script:JobNum = 0
$script:NotifyPending = $false
$script:LastOutDir = $null
$RetryDelays = 15, 30, 60, 120, 300     # seconds before each automatic retry

function Test-NetworkError([string]$e) { return ($e -match "getaddrinfo|timed out|timeout|Connection|network|Network|IncompleteRead|unable to download video data: HTTP Error 403|HTTP Error 5\d\d|aria2c exited with code (1|2|6|19|22)\b") }

# ---- smart pause: YouTube asked for a rest ----
# Going on only makes the block longer, so every YouTube download waits and then continues by itself.
# A block of the guest does not stop a download that uses the account; a block of the account stops both.
$BlockMinutes = 30, 60, 120, 120      # the wait grows if YouTube refuses again right after a rest
$script:GuestBlock = $null; $script:AccountBlock = $null; $script:BlockCount = 0
function Test-YouTube([string]$Url) { return ($Url -match '^https?://([\w-]+\.)*(youtube\.com|youtu\.be|youtube-nocookie\.com)/') }
function Test-BlockError([string]$e) { return ($e -match '^ERROR:.*(not a bot|rate-limited by YouTube|content isn.t available, try again later|HTTP Error 429)') }
function Test-Fallback { return ($ui.swFallback.IsChecked -eq $true -and $ui.txtCookie.Text -and (Test-Path -LiteralPath $ui.txtCookie.Text)) }

# when this download may start, or $null when nothing holds it
function Get-HoldTime($job) {
    if ($job.Kind -eq 'update' -or -not (Test-YouTube $job.Url)) { return $null }
    $now = Get-Date
    if ($script:AccountBlock -gt $now) { return $script:AccountBlock }
    if ($script:GuestBlock -gt $now -and -not $job.Account -and -not (Test-Fallback)) { return $script:GuestBlock }
    return $null
}
function Clear-Block { $script:GuestBlock = $null; $script:AccountBlock = $null }

function Set-Blocked($job) {
    if ($job.Blocked -or $job.Stopped) { return }
    $job.Blocked = $true
    $account = $job.Account -or $job.Fallback
    $active = if ($account) { $script:AccountBlock } else { $script:GuestBlock }
    if (-not ($active -gt (Get-Date))) {     # downloads that run together report the same block once
        $until = (Get-Date).AddMinutes($BlockMinutes[[Math]::Min($script:BlockCount, $BlockMinutes.Count - 1)])
        $script:BlockCount++
        if ($account) { $script:AccountBlock = $until } else { $script:GuestBlock = $until }
        Add-Log $null "YouTube block ($(if ($account) { 'account' } else { 'guest' })), waiting until $until"
    }
    Stop-ProcessTree $job.Proc
    foreach ($j in @($script:Running)) {
        if ($j -ne $job -and -not $j.Blocked -and (Test-YouTube $j.Url) -and ($account -or -not ($j.Account -or $j.Fallback))) { $j.Blocked = $true; Stop-ProcessTree $j.Proc }
    }
}

function Get-ErrorHint([string]$e) {
    if ($e -match '^ERROR: setup folder') { return 'مقدرش يكتب في فولدر البرنامج - انقله لمكان تاني زي سطح المكتب وافتحه من هناك.' }
    if ($e -match '^ERROR: setup (\w+)') { return "مقدرش يجهّز $($matches[1]) - اتأكد من النت ودوس «تحديث البرنامج» تاني." }
    $acc = 'فعّل «استخدم حسابي» من كارت «فيديوهات غير مدرجة أو خاصة».'
    if ($ui.swAccount.IsChecked) { $acc = 'اتأكد إن الحساب اللي في ملف cookies.txt ليه صلاحية يشوفه، أو هات ملف جديد (بينتهي بعد فترة).' }
    if ($e -match 'Private video') { return "الفيديو ده خاص (Private) مش غير مدرج، ومحتاج حساب صاحبه سامحله. $acc" }
    if ($e -match 'members-only|members only|Join this channel') { return "الفيديو ده للمشتركين بس. $acc" }
    if ($e -match 'confirm your age|age-restricted|inappropriate for some') { return "الفيديو ده عليه قيد سن. $acc" }
    if ($e -match 'playlist does not exist|playlist is private') { return "القائمة خاصة أو اتحذفت. لو عاوز الفيديو نفسه فعّل «الفيديو ده بس من غير القائمة». ولو عاوز القائمة: $acc" }
    if ($e -match 'embed-only|embedding URL') { return 'الفيديو ده بيشتغل جوه موقع معين بس - الصق رابط الصفحة اللي فيها الفيديو بدل رابطه.' }
    if ($e -match 'logged-in|login required|log in|--cookies' -and $e -notmatch 'not a bot') { return "الموقع طالب تسجيل دخول. $acc" }
    if ($e -match 'Sign in to confirm|not a bot') { return 'يوتيوب طالب استراحة (تأكيد إنك مش روبوت) - استنى ساعة أو اتنين وجرّب تاني، أو فعّل «استخدم حسابي بس لو يوتيوب رفض».' }
    if ($e -match '403|Forbidden') { return 'السيرفر رفض التحميل - دوس «تحديث البرنامج»، ولو فضلت امسح الكاش من «تنظيف التحميلات».' }
    if ($e -match '429|Too Many Requests') { return 'طلبات كتير في وقت قصير - استنى ربع ساعة وجرّب تاني.' }
    if ($e -match 'unavailable|removed|This video is not available') { return 'الفيديو اتحذف أو مش متاح في بلدك - اتأكد إن الرابط كامل.' }
    if ($e -match 'ffmpeg|ffprobe') { return 'ffmpeg مش متسطب، وهو مطلوب لدمج الفيديو والتحويل لـ MP3.' }
    if ($e -match 'Unsupported URL|is not a valid URL') { return 'الرابط ده مش مدعوم أو مكتوب غلط.' }
    if ($e -match 'No space left|not enough space|Errno 28') { return 'المساحة على الهارد خلصت - فضّي مكان أو غيّر فولدر الحفظ وجرّب تاني.' }
    if ($e -match 'code 22\b') { return 'السيرفر رفض التحميل - جرّب تاني بعد شوية، أو قلّل «كام تحميل مع بعض».' }
    if (Test-NetworkError $e) { return 'مشكلة في النت - اتأكد من الاتصال وجرّب تاني.' }
    if ($e -match 'update|Update') { return 'التحديث ماخلصش - اتأكد من النت وجرّب تاني.' }
    return 'حصلت مشكلة غير متوقعة - جرّب تاني، ولو اتكررت كلّم مطوّر البرنامج.'
}

function New-JobCard($job) {
    $card = New-Object System.Windows.Controls.Border
    $card.CornerRadius = New-Object System.Windows.CornerRadius 12
    $card.Padding = New-Object System.Windows.Thickness 12
    $card.Margin = New-Object System.Windows.Thickness 0, 0, 0, 10
    $card.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'ChipBrush')

    $grid = New-Object System.Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w)
        $grid.ColumnDefinitions.Add($cd)
    }

    $iconBd = New-Object System.Windows.Controls.Border
    $iconBd.Width = 40; $iconBd.Height = 40; $iconBd.VerticalAlignment = 'Top'
    $iconBd.CornerRadius = New-Object System.Windows.CornerRadius 11
    $iconBd.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'CardBrush')
    $icon = New-Text '' 16
    $icon.FontFamily = $IconFont; $icon.HorizontalAlignment = 'Center'; $icon.VerticalAlignment = 'Center'
    $iconBd.Child = $icon

    $mid = New-Object System.Windows.Controls.StackPanel
    $mid.Margin = New-Object System.Windows.Thickness 12, 0, 8, 0
    [System.Windows.Controls.Grid]::SetColumn($mid, 1)
    $tt = New-Text '' 13.5
    $tt.FontWeight = 'SemiBold'; $tt.TextTrimming = 'CharacterEllipsis'
    $st = New-Text '' 12 'SubTextBrush'
    $st.TextWrapping = 'Wrap'; $st.Margin = New-Object System.Windows.Thickness 0, 3, 0, 0
    $bar = New-Object System.Windows.Controls.ProgressBar
    $bar.Style = $window.FindResource('SlimProgress')
    $bar.Margin = New-Object System.Windows.Thickness 0, 9, 0, 0
    [void]$mid.Children.Add($tt); [void]$mid.Children.Add($st); [void]$mid.Children.Add($bar)

    $btns = New-Object System.Windows.Controls.StackPanel
    $btns.Orientation = 'Horizontal'; $btns.VerticalAlignment = 'Top'
    [System.Windows.Controls.Grid]::SetColumn($btns, 2)

    $retry = New-Object System.Windows.Controls.Button
    $retry.Style = $window.FindResource('Caption')
    $retry.Width = 30; $retry.Height = 30
    $retry.Content = [string][char]0xE72C
    $retry.ToolTip = 'جرّب تاني'
    $retry.Tag = $job
    $retry.Add_Click({ Reset-Job $this.Tag })

    $btn = New-Object System.Windows.Controls.Button
    $btn.Style = $window.FindResource('Caption')
    $btn.Width = 30; $btn.Height = 30
    $btn.Content = [string][char]0xE711
    $btn.Tag = $job
    $btn.Add_Click({ Remove-OrStopJob $this.Tag })
    [void]$btns.Children.Add($retry); [void]$btns.Children.Add($btn)

    [void]$grid.Children.Add($iconBd); [void]$grid.Children.Add($mid); [void]$grid.Children.Add($btns)
    $card.Child = $grid

    # click a finished card to open what it produced
    $card.Tag = $job
    $card.Add_MouseLeftButtonUp({ Open-JobResult $this.Tag })

    $job.Card = $card; $job.Icon = $icon; $job.TitleTb = $tt; $job.SubTb = $st; $job.Bar = $bar; $job.Btn = $btn; $job.RetryBtn = $retry
    [void]$ui.pnlQueue.Children.Add($card)
}

function Update-Job($job) {
    $job.TitleTb.Text = $job.Title
    $job.TitleTb.ToolTip = $job.Url
    $glyph = 0xE823; $brush = 'SubTextBrush'; $sub = ''; $showBar = $false
    switch ($job.State) {
        'pending' { $glyph = 0xE823; $brush = 'SubTextBrush'; $sub = if (Test-ToolsReady) { 'في الانتظار' } else { 'هيبدأ لوحده أول ما الأدوات تجهز' }
            if ($job.RetryAt) { $brush = 'WarnBrush'; $sub = "التحميل اتقطع - هيحاول تاني بعد $([Math]::Max(0, [int]($job.RetryAt - (Get-Date)).TotalSeconds)) ثانية (محاولة $($job.Tries) من $($RetryDelays.Count))" }
            elseif ($hold = Get-HoldTime $job) { $glyph = 0xE769; $brush = 'WarnBrush'; $sub = 'يوتيوب طالب استراحة - هيكمّل لوحده ' + (Format-When $hold) }
            elseif ($job.StartAt) { $glyph = 0xE121; $sub = 'هيبدأ ' + (Format-When $job.StartAt) }
        }
        'running' {
            $glyph = 0xE896; $brush = 'AccentBrush'; $showBar = $true
            $p = @()
            if ($job.Item) { $p += "فيديو $($job.Item)" }
            if ($job.Phase) { $p += $job.Phase }
            elseif ($job.Pct -gt 0) {
                $p += ('{0:0}%' -f $job.Pct)
                if ($job.Speed) { $p += ($job.Speed -replace '/s$', '') + '/s' }
                if ($job.Eta) { $p += "باقي $($job.Eta)" }
            } else { $p += 'بيجهّز ...' }
            $sub = $p -join '   •   '
        }
        'done' {
            $glyph = 0xE73E; $brush = 'SuccessBrush'
            if ($job.Kind -eq 'update') {
                if ($job.UpToDate) { $sub = 'البرنامج محدّث بالفعل - عندك آخر نسخة' } else { $sub = 'كله جاهز ومحدّث لآخر نسخة' }
            } elseif ($job.Kind -eq 'follow') {
                $sub = "بدأت المتابعة - أي فيديو جديد بعد كده هينزل من زرار «المتابعة»"
            } elseif ($job.FollowId) {
                if ($job.NewCount) { $sub = "نزّل $($job.NewCount) فيديو جديد   •   دوس على الكارت لفتح المكان" } else { $sub = 'مفيش جديد' }
            } elseif ($job.NoItems) {
                $sub = 'مفيش فيديوهات تانية في القائمة'
            } elseif ($job.Kind -eq 'links') {
                $sub = "اتحفظ $($job.Links.Count) رابط في «$([IO.Path]::GetFileName($job.ResultFile))» - دوس على الكارت لفتحه"
            } else {
                $sub = 'تم ✓   •   دوس على الكارت لفتح مكان الملف'
            }
            if ($job.Skipped -and -not $job.FollowId) { $sub += "   •   اتخطى $($job.Skipped) اتحمل قبل كده" }
        }
        'partial' { $glyph = 0xE7BA; $brush = 'WarnBrush'; $sub = "خلص، بس $($job.Errors.Count) فيديو فيه مشكلة: " + (Get-ErrorHint $job.Errors[0]) }
        'error'   {
            $glyph = 0xE783; $brush = 'ErrorBrush'
            $first = ''; if ($job.Errors.Count) { $first = $job.Errors[0] }
            $sub = Get-ErrorHint $first
        }
        'stopped' { $glyph = 0xE71A; $brush = 'WarnBrush'; $sub = 'اتوقف - لو حمّلته تاني هيكمّل من مكان ما وقف' }
    }
    $job.Icon.Text = [string][char]$glyph
    $job.Icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $brush)
    if ($job.Suffix) { $sub = $job.Suffix + '   •   ' + $sub }
    $job.SubTb.Text = $sub
    $job.Bar.Visibility = if ($showBar) { 'Visible' } else { 'Collapsed' }
    $job.Bar.Value = [Math]::Max(0, [Math]::Min(100, $job.Pct))
    if ($job.State -eq 'running') { $job.Btn.ToolTip = 'إيقاف' } else { $job.Btn.ToolTip = 'شيله من القائمة' }
    $job.RetryBtn.Visibility = if (Test-CanRestart $job) { 'Visible' } else { 'Collapsed' }
    $job.RetryBtn.ToolTip = if ($job.State -eq 'pending') { 'ابدأ دلوقتي' } else { 'جرّب تاني' }
    if ($job.State -in 'done', 'partial' -and $job.Kind -notin 'update', 'follow') { $job.Card.Cursor = 'Hand' } else { $job.Card.Cursor = $null }
}

function Open-JobResult($job) {
    if ($job.State -notin 'done', 'partial' -or $job.Kind -in 'update', 'follow') { return }
    try {
        if ($job.ResultFile -and (Test-Path -LiteralPath $job.ResultFile)) { Start-Process -FilePath $job.ResultFile; return }
        if ($job.LastFile -and (Test-Path -LiteralPath $job.LastFile)) { Start-Process explorer.exe "/select,`"$($job.LastFile)`""; return }
        if ($job.WorkDir) { Start-Process explorer.exe $job.WorkDir }
    } catch { }
}

function Test-CanRestart($job) {
    return ($job.State -in 'error', 'partial', 'stopped' -or ($job.State -eq 'pending' -and ($job.StartAt -or $job.RetryAt -or (Get-HoldTime $job))))
}
function Clear-JobProgress($job) {
    $job.Stopped = $false; $job.Errors.Clear(); $job.Skipped = 0; $job.NoItems = $false
    $job.Item = ''; $job.Pct = 0; $job.Speed = ''; $job.Eta = ''; $job.Phase = ''
    $job.Links.Clear(); $job.Names.Clear(); $job.Ids.Clear(); $job.Blocked = $false
}
function Reset-Job($job) {
    if (-not (Test-CanRestart $job)) { return }
    if (Get-HoldTime $job) { Clear-Block }      # 'start now' during a rest: the user chose not to wait
    Clear-JobProgress $job
    $job.State = 'pending'; $job.Tries = 0; $job.RetryAt = $null; $job.StartAt = $null
    $script:NotifyPending = $true
    Update-Job $job; Update-Summary
    Start-NextJob
}

function Update-Summary {
    $pending = @($script:Jobs | Where-Object { $_.State -eq 'pending' }).Count
    $running = @($script:Jobs | Where-Object { $_.State -eq 'running' }).Count
    $done = @($script:Jobs | Where-Object { $_.State -eq 'done' }).Count
    $bad = @($script:Jobs | Where-Object { $_.State -in 'error', 'partial' }).Count
    $parts = @()
    if ($running) { $parts += "$running بيتحمل دلوقتي" }
    if ($pending) { $parts += "$pending مستني" }
    if ($done) { $parts += "$done خلص" }
    if ($bad) { $parts += "$bad فيه مشكلة" }
    if ($parts.Count) { $ui.txtSummary.Text = $parts -join '  •  ' } else { $ui.txtSummary.Text = 'مفيش تحميلات لسه' }
    $ui.emptyState.Visibility = if ($script:Jobs.Count -eq 0) { 'Visible' } else { 'Collapsed' }
    $ui.btnStopAll.IsEnabled = ($running + $pending) -gt 0
    $ui.btnUpdate.IsEnabled = ($running + $pending) -eq 0
    $tb = $window.TaskbarItemInfo
    if ($running) { $tb.ProgressState = 'Normal' } else { $tb.ProgressState = 'None' }
    Set-KeepAwake (($running + $pending) -gt 0)
    Save-Queue
}

# Windows must not go to sleep while something is downloading or waiting for its time
$script:Awake = $false
function Set-KeepAwake([bool]$On) {
    if ($On -eq $script:Awake) { return }
    $script:Awake = $On
    try {
        if (-not ('EasyDl.Power' -as [type])) { Add-Type -Namespace EasyDl -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);' }
        $f = [uint32]2147483648; if ($On) { $f = [uint32]2147483649 }   # ES_CONTINUOUS, + ES_SYSTEM_REQUIRED
        [void][EasyDl.Power]::SetThreadExecutionState($f)
    } catch { }
}

# ---- the queue survives a restart ----
# only the first open window owns the file, so two windows never download the same thing
$script:QueueReady = $false
$h = [BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($DataDir.ToLowerInvariant()))) -replace '-', ''
$script:OwnsQueue = $false
$script:QueueMutex = New-Object System.Threading.Mutex $true, "EasyDownloader-$h", ([ref]$script:OwnsQueue)

function Save-Queue {
    if (-not $script:QueueReady -or -not $script:OwnsQueue) { return }
    $list = @($script:Jobs | Where-Object { $_.State -ne 'done' -and $_.Kind -in 'download', 'links' } | ForEach-Object {
        $at = ''; if ($_.StartAt) { $at = $_.StartAt.ToString('o') }
        @{ Kind = $_.Kind; Url = $_.Url; Args = @($_.Args); WorkDir = $_.WorkDir; Title = $_.Title; Suffix = $_.Suffix; State = $_.State
           Account = $_.Account; Calm = $_.Calm; LinkMode = $_.LinkMode; StartAt = $at; FollowId = $_.FollowId; Errors = @($_.Errors | Select-Object -First 3) }
    })
    Save-Json $QueueFile $list
}
function Restore-Queue {
    $saved = @(); if ($script:OwnsQueue) { $saved = Read-Json $QueueFile }
    $wait = 0
    foreach ($q in $saved) {
        $job = New-Job $q.Kind $q.Url ([string[]]@($q.Args)) $q.WorkDir $q.Title
        $job.Suffix = [string]$q.Suffix; $job.Account = [bool]$q.Account; $job.Calm = [bool]$q.Calm; $job.LinkMode = [int]$q.LinkMode; $job.FollowId = [string]$q.FollowId
        foreach ($e in @($q.Errors)) { if ($e) { $job.Errors.Add([string]$e) } }
        if ($q.State -in 'pending', 'running') {
            $job.State = 'stopped'; $wait++
            $at = [datetime]::MinValue
            if ($q.StartAt -and [datetime]::TryParse([string]$q.StartAt, [ref]$at) -and $at -gt (Get-Date)) { $job.StartAt = $at }
        } else { $job.State = $q.State }
        if ($job.State -in 'error', 'partial' -and -not $job.Errors.Count) { $job.Errors.Add('ERROR') }
        $job.Resume = ($q.State -in 'pending', 'running')
        Update-Job $job
    }
    if ($wait -and (Confirm-Msg "فيه $wait تحميل ماكملوش من المرة اللي فاتت. أكمّلهم من مكان ما وقفوا؟")) {
        foreach ($j in @($script:Jobs | Where-Object { $_.Resume })) { $j.State = 'pending'; $j.Errors.Clear(); Update-Job $j }
        $script:NotifyPending = $true
    }
    $script:QueueReady = $true
    Update-Summary
    if ($wait) { Start-NextJob }
}

function Add-Log($job, [string]$line) {
    if ($job) { $line = "[$($job.Num)] $line" }
    if ($ui.txtLog.Text.Length -gt 300000) { $ui.txtLog.Text = $ui.txtLog.Text.Substring(150000) }
    $ui.txtLog.AppendText($line + "`r`n")
    if ($ui.txtLog.IsVisible) { $ui.txtLog.ScrollToEnd() }
}

function New-Job([string]$Kind, [string]$Url, [string[]]$ArgList, [string]$WorkDir, [string]$Title) {
    $job = [pscustomobject]@{
        Kind = $Kind; Url = $Url; Args = $ArgList; WorkDir = $WorkDir; Title = $Title; State = 'pending'
        Proc = $null; OutTask = $null; ErrTask = $null; Stopped = $false
        Errors = (New-Object System.Collections.Generic.List[string]); Skipped = 0
        Item = ''; Pct = 0; Speed = ''; Eta = ''; Phase = ''
        Card = $null; Icon = $null; TitleTb = $null; SubTb = $null; Bar = $null; Btn = $null; RetryBtn = $null
        Links = (New-Object System.Collections.Generic.List[string]); Names = (New-Object System.Collections.Generic.List[string])
        PlTitle = ''; ResultFile = ''; LastFile = ''; LinkMode = 0; UpToDate = $false
        Num = (++$script:JobNum); Suffix = ''; Account = $false; StartAt = $null; RetryAt = $null; Tries = 0; Resume = $false; NoItems = $false
        FollowId = ''; NewCount = 0; Known = 0; Ids = (New-Object System.Collections.Generic.List[string]); FollowInfo = $null
        Calm = $false; Fallback = $false; Blocked = $false
    }
    New-JobCard $job
    [void]$script:Jobs.Add($job)
    Update-Job $job
    return $job
}

# starts waiting downloads until the chosen number runs together
# without ffmpeg a video would end up as two files, picture and sound
function Test-ToolsReady { return [bool]($YtDlp -and $Ffmpeg) }
function Test-SetupRunning { return [bool]@($script:Jobs | Where-Object { $_.Kind -eq 'update' -and $_.State -in 'pending', 'running' }).Count }
function Start-NextJob {
    while ($true) {
        $pending = @($script:Jobs | Where-Object { $_.State -eq 'pending' })
        if (-not $pending.Count) { if (-not $script:Running.Count) { Complete-Queue }; return }
        # tools arrive in new folders, so an update runs beside the downloads and takes no place from them
        $setup = $pending | Where-Object { $_.Kind -eq 'update' } | Select-Object -First 1
        if ($setup -and -not @($script:Running | Where-Object { $_.Kind -eq 'update' }).Count) { Start-Job1 $setup; continue }
        if (-not (Test-ToolsReady)) { return }
        if (@($script:Running | Where-Object { $_.Kind -ne 'update' }).Count -ge $script:Parallel) { return }
        $now = Get-Date
        $job = $pending | Where-Object { $_.Kind -ne 'update' -and (-not $_.StartAt -or $_.StartAt -le $now) -and (-not $_.RetryAt -or $_.RetryAt -le $now) -and -not (Get-HoldTime $_) } | Select-Object -First 1
        if (-not $job) { return }
        Start-Job1 $job
    }
}

function Start-Job1($job) {
    $job.State = 'running'; $job.StartAt = $null; $job.RetryAt = $null
    # a guest first; the account only while the guest is refused
    $job.Fallback = (-not $job.Account -and $job.Kind -ne 'update' -and (Test-YouTube $job.Url) -and $script:GuestBlock -gt (Get-Date) -and (Test-Fallback))
    try {
        if ($job.Kind -ne 'update' -and -not (Test-Path -LiteralPath $job.WorkDir)) { [void](New-Item -ItemType Directory -Path $job.WorkDir -Force -ErrorAction Stop) }
        if ($job.FollowId) { $job.Known = Get-KnownCount $job.FollowId }
        $extra = Get-StartArgs $job      # assign first: wrapping the call in @() would nest the list
        $all = [string[]]($extra + $job.Args)
        Add-Log $job ('==== ' + $job.Title + ' ' + $job.Suffix + ' ====')
        Add-Log $job ('> ' + (($all | ForEach-Object { ConvertTo-CmdArg $_ }) -join ' '))
        $job.Proc = if ($job.Kind -eq 'update') { New-SetupProcess $all } else { New-YtProcess $all $job.WorkDir }
        $job.OutTask = $job.Proc.StandardOutput.ReadLineAsync()
        $job.ErrTask = $job.Proc.StandardError.ReadLineAsync()
        [void]$script:Running.Add($job)
    } catch {
        $job.Errors.Add('ERROR: ' + $_.Exception.Message)
        $job.State = 'error'
        Update-Job $job
        if ($_.Exception.Message -match 'cookies\.txt') { $job.SubTb.Text = $_.Exception.Message }
        Update-Summary
        return
    }
    Update-Job $job; Update-Summary
}

function Read-JobLine($job, [string]$line) {
    Add-Log $job $line
    if ($job.Kind -eq 'follow' -and $line -match '^FOLLOW@@(.*?)@@(.*?)@@(.*?)$') {
        if ($matches[1] -and $matches[1] -ne 'NA') { $job.PlTitle = $matches[1] }
        [void]$job.Ids.Add($matches[2].ToLowerInvariant() + ' ' + $matches[3])
        $job.Phase = "بيسجّل الفيديوهات الموجودة دلوقتي ... $($job.Ids.Count)"
        if ($job.Ids.Count % 25 -eq 1) { Update-Job $job }
        return
    }
    if ($job.Kind -eq 'links' -and $line -match '^(.*?)@@(.*?)@@(\S+)@@(.*)$') {
        $list = $matches[1]; $idx = $matches[2]; $url = $matches[3]; $name = $matches[4]
        if ($list -and $list -ne 'NA') { $job.PlTitle = Get-ListTitle $list $job.Url; $job.Title = $job.PlTitle }
        [void]$job.Links.Add($url)
        if ($idx -match '^\d+$') { $idx = '{0:000}' -f [int]$idx } else { $idx = '{0:000}' -f $job.Links.Count }
        [void]$job.Names.Add("$idx - $name")
        $job.Phase = "استخرج $($job.Links.Count) رابط لحد دلوقتي ..."
        if ($job.Links.Count % 25 -eq 1) { Update-Job $job }
        return
    }
    if ($job.Kind -eq 'update') {
        if ($line -match 'up to date') { $job.UpToDate = $true }
        elseif ($line -match '^SETUP (\w+) (\w+)$') {
            $name = @{ engine = 'محرك التحميل'; deno = 'deno'; aria2 = 'aria2c'; ffmpeg = 'ffmpeg' }[$matches[1]]; $step = $matches[2]
            if ($step -eq 'check') { $job.Phase = "بيشوف آخر نسخة من $name ..."; $job.Pct = 0 }
            elseif ($step -eq 'install') { $job.Phase = "بيتأكد إن $name سليم ..." }
            elseif ($step -eq 'done') { Update-ToolPaths; Update-ToolsPanel; Update-ToolSwitches; Update-Page; Start-NextJob }
            else { $job.Pct = [double]$step; $job.Phase = "بينزّل $name   $step%" }
            Update-Job $job
        }
        elseif ($line -match '^ERROR:') { $job.Errors.Add($line) }
        return
    }
    # remember the final file, so a finished card can open its location
    if ($line -match '^\[Merger\] Merging formats into "(.+)"$') { $job.LastFile = $matches[1] }
    elseif ($line -match '^\[\w+\] .*Destination: (.+)$') { $job.LastFile = $matches[1].Trim() }
    elseif ($line -match '^\[download\] (.+) has already been downloaded') { $job.LastFile = $matches[1].Trim() }
    $changed = $false
    if ($line -match '^\[#\w+ .*?\((\d+)%\)') {
        $job.Pct = [double]$matches[1]; $job.Phase = ''
        if ($line -match 'DL:(\S+?)(\]|\s)') { $job.Speed = $matches[1] }
        if ($line -match 'ETA:(\S+?)\]') { $job.Eta = $matches[1] } else { $job.Eta = '' }
        $changed = $true
    }
    elseif ($line -match '^\[download\]\s+(\d+(?:\.\d+)?)%') {
        $job.Pct = [double]$matches[1]; $job.Phase = ''
        if ($line -match '\sat\s+(\S+)') { $job.Speed = $matches[1] } else { $job.Speed = '' }
        if ($line -match 'ETA\s+(\S+)') { $job.Eta = $matches[1] } else { $job.Eta = '' }
        $changed = $true
    }
    elseif ($line -match 'Downloading (?:item|video) (\d+) of (\d+)') { $job.Item = "$($matches[1]) من $($matches[2])"; $changed = $true }
    elseif ($line -match '^\[download\] Downloading playlist: (.+)$') { $job.Title = $matches[1].Trim(); $changed = $true }
    elseif ($line -match '^\[download\] Destination: (.+)$') {
        if (-not $job.Item) {
            $n = [IO.Path]::GetFileNameWithoutExtension($matches[1]) -replace '\.f[\w-]+$', ''
            if ($n) { $job.Title = $n }
        }
        $job.Pct = 0; $job.Phase = ''; $changed = $true
    }
    elseif ($line -match '^\[Merger\]') { $job.Phase = 'بيدمج الصوت والصورة ...'; $changed = $true }
    elseif ($line -match '^\[ExtractAudio\]') { $job.Phase = 'بيحوّل الصوت ...'; $changed = $true }
    elseif ($line -match '^\[EmbedSubtitle\]') { $job.Phase = 'بيضيف الترجمة ...'; $changed = $true }
    elseif ($line -match '^\[VideoRemuxer\]|^\[VideoConvertor\]') { $job.Phase = 'بيجهّز ملف MP4 ...'; $changed = $true }
    elseif ($line -match 'already been recorded in the archive|has already been downloaded') { $job.Skipped++; $changed = $true }
    if ($line -match ': Downloading 0 items') { $job.NoItems = $true }
    if ($line -match '^\[SponsorBlock\]') { $job.Phase = 'بيدوّر على الإعلانات ...'; $changed = $true }
    elseif ($line -match '^\[ModifyChapters\]') { $job.Phase = 'بيشيل الإعلانات ...'; $changed = $true }
    if ($line -match '^\[download\] Sleeping') { $job.Phase = 'استراحة قصيرة قبل اللي بعده ...'; $changed = $true }
    if ($line -match '^\[download\] 100%') { $script:BlockCount = 0 }      # YouTube is answering again
    if ((Test-BlockError $line) -and (Test-YouTube $job.Url)) { Set-Blocked $job }
    if ($line -match '^ERROR:') { $job.Errors.Add($line) }
    if ($changed) { Update-Job $job }
}

function Complete-Job($job) {
    $code = $null
    try { [void]$job.Proc.WaitForExit(3000); $code = $job.Proc.ExitCode } catch { }
    if ($job.Kind -eq 'links' -and -not $job.Stopped -and $job.Links.Count -gt 0) {
        # write the links file(s) ourselves, so re-running replaces the file instead of appending
        $base = $job.PlTitle
        if (-not $base) { $base = 'روابط' }
        $base = ($base -replace '[\\/:*?"<>|]', '_').Trim().TrimEnd('.')
        if ($base.Length -gt 90) { $base = $base.Substring(0, 90).Trim() }
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        try {
            $job.ResultFile = Join-Path $job.WorkDir "$base - روابط.txt"
            [IO.File]::WriteAllLines($job.ResultFile, [string[]]$job.Links, $utf8)
            if ($job.LinkMode -eq 1) { [IO.File]::WriteAllLines((Join-Path $job.WorkDir "$base - أسماء الفيديوهات.txt"), [string[]]$job.Names, $utf8) }
            $job.Errors.Clear(); $code = 0
        } catch { $job.Errors.Add('ERROR: ' + $_.Exception.Message) }
    }
    if ($job.Kind -eq 'links' -and -not $job.Stopped -and $job.Links.Count -eq 0 -and $job.Errors.Count -eq 0) {
        $job.Errors.Add('ERROR: مفيش روابط فيديوهات في الرابط ده')
    }
    if ($job.Kind -eq 'follow' -and -not $job.Stopped -and $job.Errors.Count -eq 0) {
        if ($code -eq 0 -and $job.Ids.Count) { try { Add-Follow $job } catch { $job.Errors.Add('ERROR: ' + $_.Exception.Message) } }
        else { $job.Errors.Add('ERROR: مفيش روابط فيديوهات في الرابط ده') }
    }
    if ($job.FollowId) { $job.NewCount = [Math]::Max(0, (Get-KnownCount $job.FollowId) - $job.Known) }
    if ($job.Kind -eq 'update') {
        # also after a failure: some of the tools may have arrived
        Update-ToolPaths; Update-ToolsPanel; Update-ToolSwitches; Update-Page
        if ('engine' -in $job.Args -and -not $job.Stopped -and -not @($job.Errors | Where-Object { $_ -match 'setup (engine|folder)' }).Count) { $S.LastUpdate = (Get-Date).ToString('yyyy-MM-dd') }
        Save-Settings
    }
    $retry = -not $job.Stopped -and $job.Kind -in 'download', 'links' -and $ui.swRetry.IsChecked -eq $true -and $job.Tries -lt $RetryDelays.Count -and
             @($job.Errors | Where-Object { Test-NetworkError $_ }).Count
    if ($job.Stopped) { $job.State = 'stopped' }
    elseif ($job.Blocked -and $script:BlockCount -le $BlockMinutes.Count) {
        # goes back to the queue: what finished is skipped next time, the unfinished file continues
        Clear-JobProgress $job
        $job.State = 'pending'
    }
    elseif ($retry) {
        # what finished stays: the second run skips it and continues the unfinished file
        Clear-JobProgress $job
        $job.RetryAt = (Get-Date).AddSeconds($RetryDelays[$job.Tries]); $job.Tries++
        $job.State = 'pending'
    }
    elseif ($code -eq 0 -and $job.Errors.Count -eq 0) { $job.State = 'done'; $job.Pct = 100 }
    elseif ($job.Errors.Count -gt 0 -and $job.Item) { $job.State = 'partial' }
    else {
        if ($job.Errors.Count -eq 0) { $job.Errors.Add("ERROR: exit code $code") }
        $job.State = 'error'
    }
    $job.Phase = ''; $job.Proc = $null
    $script:Running.Remove($job)
    if ($job.State -eq 'error' -and $job.Blocked) {
        # still refused after several rests: stop asking, the user decides when to try again
        foreach ($j in @($script:Jobs | Where-Object { $_.State -eq 'pending' -and (Test-YouTube $_.Url) })) { $j.State = 'stopped'; Update-Job $j }
        Clear-Block; $script:BlockCount = 0
    }
    foreach ($j in @($script:Jobs | Where-Object { $_.State -eq 'pending' })) { Update-Job $j }
    Update-Job $job
    Update-Summary
    Start-NextJob
}

function Complete-Queue {
    Update-Summary
    if (-not $script:NotifyPending) { return }
    $script:NotifyPending = $false
    if ($ui.swShutdown.IsChecked -eq $true) { Start-Shutdown }
    $done = @($script:Jobs | Where-Object { $_.State -eq 'done' -and $_.Kind -notin 'update', 'follow' }).Count
    $bad = @($script:Jobs | Where-Object { $_.State -in 'error', 'partial' }).Count
    if ($done -eq 0 -and $bad -eq 0) { return }
    $msg = "$done مهمة خلصت"
    if ($bad) { $msg += " - و$bad فيه مشكلة" }
    try {
        [System.Media.SystemSounds]::Asterisk.Play()
        if (-not $window.IsActive) { $script:BalloonIsUpdate = $false; $script:Notify.ShowBalloonTip(6000, 'خلص التحميل', $msg + ' - دوس هنا لفتح الفولدر', 'Info') }
    } catch { }
}

# ---- shutdown when everything is finished: one minute to cancel ----
$script:ShutdownAt = $null
function Start-Shutdown {
    $script:ShutdownAt = (Get-Date).AddSeconds(60)
    $ui.pnlShutdown.Visibility = 'Visible'
    $window.WindowState = 'Normal'; [void]$window.Activate()
}
function Stop-Shutdown { $script:ShutdownAt = $null; $ui.swShutdown.IsChecked = $false; $ui.pnlShutdown.Visibility = 'Collapsed' }
# without /f, so a program with unsaved work can still stop the shutdown
function Invoke-Shutdown { Start-Process -FilePath 'shutdown.exe' -ArgumentList '/s', '/t', '0' -WindowStyle Hidden }

function Stop-Job($job) {
    if ($job.State -eq 'running' -and $job.Proc) { $job.Stopped = $true; Stop-ProcessTree $job.Proc }
}

function Remove-OrStopJob($job) {
    if ($job.State -eq 'running') { Stop-Job $job; return }
    [void]$ui.pnlQueue.Children.Remove($job.Card)
    $script:Jobs.Remove($job)
    Update-Summary
}

# ======================= followed channels and playlists =======================
$script:Follows = New-Object System.Collections.ArrayList
foreach ($x in (Read-Json $FollowFile)) { [void]$script:Follows.Add($x) }
function Get-FollowArchive([string]$Id) { return (Join-Path $FollowDir "$Id.txt") }
function Get-KnownCount([string]$Id) { try { return @([IO.File]::ReadAllLines((Get-FollowArchive $Id))).Count } catch { return 0 } }

# Following = writing down what exists now, so later only newer videos are downloaded
function Start-Follow {
    if (-not $YtDlp) { Show-Msg $MissingEngineMsg 'Error'; return }
    $t = Get-SelectedType
    if ($t -eq 'links') { Show-Msg 'اختار الأول هتنزّل الجديد فيديو ولا صوت (من القائمة اللي على اليمين).' 'Information'; return }
    $u = Get-Urls
    $lists = @($u | Where-Object { Test-ListUrl $_ } | Select-Object -Unique)
    $n = 0
    try {
        $out = Get-OutDir
        foreach ($url in $lists) {
            $flat = Get-FlatUrl $url
            if (@($script:Follows | Where-Object { $_.Url -eq $flat }).Count -or @($script:Jobs | Where-Object { $_.Kind -eq 'follow' -and $_.Url -eq $flat -and $_.State -in 'pending', 'running' }).Count) { continue }
            $desc = $Pages[$t][0]; if ($Qualities.ContainsKey($t)) { $desc += ' - ' + $Qualities[$t][$script:QIdx[$t]] }
            $info = @{ Args = (Get-JobArgs $url $out -Follow); OutDir = $out; Desc = $desc }
            $a = [string[]](@('-4', '--flat-playlist', '--no-warnings', '--print', 'FOLLOW@@%(playlist_title|)s@@%(ie_key,extractor_key)s@@%(id)s', '--', $flat))
            $job = New-Job 'follow' $flat $a $Root 'بدء متابعة'
            $job.Account = ($ui.swAccount.IsChecked -eq $true); $job.FollowInfo = $info
            $n++
        }
    } catch { Show-Msg $_.Exception.Message; return }
    if (-not $n) { Show-Msg 'بتتابع الرابط ده بالفعل.' 'Information'; return }
    Update-Summary; Start-NextJob
}
function Add-Follow($job) {
    $title = Get-ListTitle $job.PlTitle $job.Url
    if (-not $title) { $title = $job.Url }
    $id = [guid]::NewGuid().ToString('N')
    [void](New-Item -ItemType Directory -Force -Path $FollowDir)
    [IO.File]::WriteAllLines((Get-FollowArchive $id), [string[]]$job.Ids)
    [void]$script:Follows.Add([pscustomobject]@{ Id = $id; Url = $job.Url; Title = $title; Args = $job.FollowInfo.Args; OutDir = $job.FollowInfo.OutDir; Desc = $job.FollowInfo.Desc; Account = $job.Account })
    $job.Title = $title
    Save-Follows
}
function Save-Follows { Save-Json $FollowFile @($script:Follows); Update-Follows }

function Start-FollowCheck($Items) {
    $lost = @(); $n = 0
    foreach ($f in @($Items)) {
        # without its archive everything would look new: never download a whole channel by accident
        if (-not (Test-Path -LiteralPath (Get-FollowArchive $f.Id))) { $lost += $f.Title; continue }
        if (@($script:Jobs | Where-Object { $_.FollowId -eq $f.Id -and $_.State -in 'pending', 'running' }).Count) { continue }
        $job = New-Job 'download' $f.Url ([string[]]@($f.Args)) $f.OutDir $f.Title
        $job.FollowId = $f.Id; $job.Account = [bool]$f.Account; $job.Calm = $true; $n++
        $script:LastOutDir = $f.OutDir
    }
    $ui.pnlFollow.Visibility = 'Collapsed'
    if ($n) { $script:NotifyPending = $true; Update-Summary; Start-NextJob }
    if ($lost.Count) { Show-Msg ('ملف المتابعة ضاع للقنوات دي، امسحها وتابعها من جديد: ' + ($lost -join '، ')) }
}
function Remove-Follow($f) {
    if (@($script:Jobs | Where-Object { $_.FollowId -eq $f.Id -and $_.State -in 'pending', 'running' }).Count) { Show-Msg 'استنى لما التحميل بتاعها يخلص أو وقّفه الأول.' 'Information'; return }
    if (-not (Confirm-Msg "تبطّل متابعة «$($f.Title)»؟ الفيديوهات اللي نزلت مش هتتمسح.")) { return }
    $script:Follows.Remove($f)
    Remove-Item -LiteralPath (Get-FollowArchive $f.Id) -ErrorAction SilentlyContinue
    foreach ($j in @($script:Jobs | Where-Object { $_.FollowId -eq $f.Id })) { Remove-OrStopJob $j }
    Save-Follows
}
function Update-Follows {
    $n = $script:Follows.Count
    $ui.btnFollow.Content = if ($n) { "المتابعة ($n)" } else { 'المتابعة' }
    $ui.txtFollowEmpty.Visibility = if ($n) { 'Collapsed' } else { 'Visible' }
    $ui.btnFollowCheck.IsEnabled = $n -gt 0
    $ui.pnlFollowList.Children.Clear()
    foreach ($f in $script:Follows) {
        $bd = New-Object System.Windows.Controls.Border
        $bd.CornerRadius = New-Object System.Windows.CornerRadius 12
        $bd.Padding = New-Object System.Windows.Thickness 14, 10, 10, 10
        $bd.Margin = New-Object System.Windows.Thickness 0, 0, 0, 8
        $bd.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'ChipBrush')
        $dp = New-Object System.Windows.Controls.DockPanel
        $del = New-Object System.Windows.Controls.Button
        $del.Style = $window.FindResource('Caption'); $del.Width = 30; $del.Height = 30
        $del.Content = [string][char]0xE74D; $del.ToolTip = 'بطّل متابعة'; $del.Tag = $f
        $del.Add_Click({ Remove-Follow $this.Tag })
        $get = New-Object System.Windows.Controls.Button
        $get.Style = $window.FindResource('Caption'); $get.Width = 30; $get.Height = 30
        $get.Content = [string][char]0xE896; $get.ToolTip = 'نزّل الجديد من دي بس'; $get.Tag = $f
        $get.Add_Click({ Start-FollowCheck $this.Tag })
        foreach ($b in $del, $get) { [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); [void]$dp.Children.Add($b) }
        $sp = New-Object System.Windows.Controls.StackPanel
        $t1 = New-Text ([string]$f.Title) 14; $t1.FontWeight = 'SemiBold'; $t1.TextTrimming = 'CharacterEllipsis'
        $t2 = New-Text ([string]$f.Desc) 12 'SubTextBrush'; $t2.ToolTip = [string]$f.OutDir
        [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2); [void]$dp.Children.Add($sp)
        $bd.Child = $dp
        [void]$ui.pnlFollowList.Children.Add($bd)
    }
}

# ======================= technical log: hidden, opened with a click on the developer's name =======================
function Hide-Log { $ui.txtLog.Visibility = 'Collapsed'; $ui.btnLog.Visibility = 'Collapsed' }
function Show-Log { $ui.btnLog.Visibility = 'Visible'; $ui.txtLog.Visibility = 'Visible'; $ui.txtLog.ScrollToEnd() }
function Switch-Log { if ($ui.txtLog.Visibility -eq 'Visible') { Hide-Log } else { Show-Log } }

# ======================= playlist picker =======================
class PickItem { [bool]$Sel; [int]$Num; [string]$Dur; [string]$Title; [string]$Dir }
$script:PickItems = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$script:Pick = $null
$ui.lstPick.ItemsSource = $script:PickItems

# 1,2,3,7 -> 1-3,7
function ConvertTo-Ranges([int[]]$Nums) {
    $out = @(); $s0 = $null; $prev = $null
    foreach ($n in ($Nums | Sort-Object -Unique)) {
        if ($null -ne $prev -and $n -eq $prev + 1) { $prev = $n; continue }
        if ($null -ne $prev) { $out += $(if ($s0 -eq $prev) { "$prev" } else { "$s0-$prev" }) }
        $s0 = $n; $prev = $n
    }
    if ($null -ne $prev) { $out += $(if ($s0 -eq $prev) { "$prev" } else { "$s0-$prev" }) }
    return $out -join ','
}
# '1-3, 7' -> set of numbers; $null when the text is not valid
function ConvertFrom-Ranges([string]$Text) {
    $set = New-Object 'System.Collections.Generic.HashSet[int]'
    $txt = (ConvertTo-LatinDigits $Text) -replace '[\u060C;]', ',' -replace '\s*-\s*', '-'
    foreach ($p in ($txt -split '[,\s]+' | Where-Object { $_ })) {
        if ($p -notmatch '^(\d{1,6})(?:-(\d{1,6}))?$') { return $null }
        $x = [int]$matches[1]; $y = $x; if ($matches[2]) { $y = [int]$matches[2] }
        if ($y -lt $x) { $x, $y = $y, $x }
        for ($i = $x; $i -le $y; $i++) { [void]$set.Add($i) }
    }
    if (-not $set.Count) { return $null }
    return , $set
}

function Update-PickCount {
    $n = 0; foreach ($i in $script:PickItems) { if ($i.Sel) { $n++ } }
    $ui.txtPickCount.Text = "محدد $n من $($script:PickItems.Count)"
    # wait for the whole list: the numbers are final only then
    $ui.btnPickOk.IsEnabled = ($n -gt 0 -and $script:Pick -and -not $script:Pick.Proc)
}
function Set-PickVisible([scriptblock]$Value) {
    foreach ($i in @($ui.lstPick.Items)) { $i.Sel = [bool](& $Value $i) }
    $ui.lstPick.Items.Refresh(); Update-PickCount
}
function Stop-PickLoad { if ($script:Pick -and $script:Pick.Proc) { Stop-ProcessTree $script:Pick.Proc; $script:Pick.Proc = $null } }
function Close-Picker { Stop-PickLoad; $script:Pick = $null; $ui.pnlPicker.Visibility = 'Collapsed'; $script:PickItems.Clear() }

function Open-Picker {
    if (-not $YtDlp) { Show-Msg $MissingEngineMsg 'Error'; return }
    $u = Get-Urls   # assign first: piping Get-Urls directly passes the whole list as one item
    $lists = @($u | Where-Object { Test-ListUrl $_ })
    if (-not $lists.Count) { return }
    $url = $lists | Where-Object { -not $script:Picks.ContainsKey($_) } | Select-Object -First 1
    if (-not $url) { $url = $lists[0] }
    $target = Get-FlatUrl $url
    $old = $null
    if ($script:Picks.ContainsKey($url)) { $old = ConvertFrom-Ranges $script:Picks[$url].Spec }
    $script:PickItems.Clear()
    $ui.txtPickSearch.Text = ''; $ui.txtPickRange.Text = ''
    $ui.txtPickTitle.Text = 'اختيار فيديوهات من القائمة'
    $ui.txtPickStatus.Text = 'بيجيب أسماء الفيديوهات ...'
    try {
        $a = @('-4', '--flat-playlist', '--no-warnings', '--print', '%(playlist_index|)s@@%(duration_string|)s@@%(playlist_title|)s@@%(title|)s') + $OriginalTitles
        $a += Get-AccountArgs
        $a += @('--', $target)
        $p = New-YtProcess $a $Root
        $script:Pick = @{ Url = $url; Target = $target; Old = $old; Proc = $p; Error = ''; Seen = (New-Object 'System.Collections.Generic.HashSet[int]')
            OutTask = $p.StandardOutput.ReadLineAsync(); ErrTask = $p.StandardError.ReadToEndAsync() }
    } catch { Show-Msg $_.Exception.Message; return }
    $ui.pnlPicker.Visibility = 'Visible'
    Update-PickCount
}

# called by the timer: takes the lines that arrived, without blocking the window
function Read-PickLines {
    $k = $script:Pick; $n = 0
    while ($k.OutTask.IsCompleted -and $n -lt 300) {
        $line = $null
        try { $line = $k.OutTask.Result } catch { }
        if ($null -eq $line) {
            $k.Proc = $null
            if ($script:PickItems.Count) { $ui.txtPickStatus.Text = "$($script:PickItems.Count) فيديو - علّم على اللي عاوزه" }
            else {
                $err = ''; try { $err = [string]($k.ErrTask.Result -split "`r?`n" | Where-Object { $_ -match '^ERROR:' } | Select-Object -First 1) } catch { }
                $ui.txtPickStatus.Text = 'مش قادر يجيب القائمة: ' + (Get-ErrorHint $err)
            }
            $n = 1; break
        }
        $f = $line -split '@@', 4
        if ($f.Count -eq 4 -and $f[0] -match '^\d+$' -and $k.Seen.Add([int]$f[0])) {
            $it = [PickItem]::new()
            $it.Num = [int]$f[0]; $it.Dur = $f[1]; $it.Title = $f[3]
            # a title that starts with a Latin letter reads left to right, so its ? and ! stay at its end
            $it.Dir = if ($f[3] -match '^\P{L}*[A-Za-z]') { 'LeftToRight' } else { 'RightToLeft' }
            $it.Sel = ($k.Old -and $k.Old.Contains($it.Num))
            if ($f[2]) { $ui.txtPickTitle.Text = Get-ListTitle $f[2] $k.Url }
            $script:PickItems.Add($it)
        }
        $k.OutTask = $k.Proc.StandardOutput.ReadLineAsync(); $n++
    }
    if ($n) {
        if ($k.Proc) { $ui.txtPickStatus.Text = "بيجيب أسماء الفيديوهات ... $($script:PickItems.Count)" }
        Update-PickCount
    }
}

function Save-Pick {
    if (-not $ui.btnPickOk.IsEnabled) { return }
    $nums = @($script:PickItems | Where-Object { $_.Sel } | ForEach-Object { $_.Num })
    $script:Picks[$script:Pick.Url] = @{ Spec = (ConvertTo-Ranges $nums); Count = $nums.Count; Total = $script:PickItems.Count; Target = $script:Pick.Target }
    Close-Picker; Update-Detect
}

# ======================= timer =======================
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(120)
$script:LastTick = Get-Date
$timer.Add_Tick({
    foreach ($job in @($script:Running)) {
        $n = 0
        while ($job.OutTask -and $job.OutTask.IsCompleted -and $n -lt 200) {
            $line = $null
            try { $line = $job.OutTask.Result } catch { }
            if ($null -eq $line) { $job.OutTask = $null; break }
            Read-JobLine $job $line
            $job.OutTask = $job.Proc.StandardOutput.ReadLineAsync(); $n++
        }
        while ($job.ErrTask -and $job.ErrTask.IsCompleted -and $n -lt 400) {
            $line = $null
            try { $line = $job.ErrTask.Result } catch { }
            if ($null -eq $line) { $job.ErrTask = $null; break }
            Read-JobLine $job $line
            $job.ErrTask = $job.Proc.StandardError.ReadLineAsync(); $n++
        }
        if (-not $job.OutTask -and -not $job.ErrTask) { Complete-Job $job }
    }
    if ($script:Running.Count) {
        $sum = 0; foreach ($j in $script:Running) { $sum += $j.Pct }
        $window.TaskbarItemInfo.ProgressValue = [Math]::Max(0.02, $sum / $script:Running.Count / 100)
    }
    # once a second: scheduled starts, retry countdowns, shutdown countdown
    if (((Get-Date) - $script:LastTick).TotalSeconds -ge 1) {
        $script:LastTick = Get-Date
        $timed = @($script:Jobs | Where-Object { $_.State -eq 'pending' -and ($_.StartAt -or $_.RetryAt) })
        if ($timed.Count) { foreach ($j in $timed) { if ($j.RetryAt) { Update-Job $j } }; Start-NextJob }
        $now = Get-Date
        if (($script:GuestBlock -and $script:GuestBlock -le $now) -or ($script:AccountBlock -and $script:AccountBlock -le $now)) {
            if ($script:GuestBlock -le $now) { $script:GuestBlock = $null }
            if ($script:AccountBlock -le $now) { $script:AccountBlock = $null }
            foreach ($j in @($script:Jobs | Where-Object { $_.State -eq 'pending' })) { Update-Job $j }
            Start-NextJob
        }
        if ($S.AutoUpdate -and $now -ge $script:NextAppCheck -and -not $script:AppJob) { $script:NextAppCheck = $now.AddHours(1); Start-AppHelper 'check' }
        if ($script:ShutdownAt) {
            $left = [int]($script:ShutdownAt - (Get-Date)).TotalSeconds
            $ui.txtShutdown.Text = "الجهاز هيقفل بعد $([Math]::Max(0, $left)) ثانية."
            if ($left -le 0) { Stop-Shutdown; Save-Settings; Invoke-Shutdown }
        }
    }
    if ($script:AppJob) { Read-AppHelper }
    if ($script:PrevTask -and $script:PrevTask.IsCompleted) { Complete-Preview }
    if ($script:Pick -and $script:Pick.Proc) { Read-PickLines }
})

$debounce = New-Object System.Windows.Threading.DispatcherTimer
$debounce.Interval = [TimeSpan]::FromMilliseconds(700)
$debounce.Add_Tick({ $debounce.Stop(); Start-Preview })

# ======================= settings save =======================
function Save-Settings {
    $S.OutDir = $ui.txtOut.Text.Trim()
    $S.Type = Get-SelectedType
    $S.QVideo = $script:QIdx['video']; $S.QAudio = $script:QIdx['audio']; $S.QLinks = $script:QIdx['links']
    $S.Folder = ($ui.swFolder.IsChecked -eq $true); $S.Numbered = ($ui.swNumbered.IsChecked -eq $true)
    $S.Archive = ($ui.swArchive.IsChecked -eq $true); $S.Mp4 = ($ui.swMp4.IsChecked -eq $true)
    $S.Subs = ($ui.swSubs.IsChecked -eq $true)
    if ($Aria) { $S.Fast = ($ui.swFast.IsChecked -eq $true) }
    $S.Theme = $script:Theme
    $S.Account = ($ui.swAccount.IsChecked -eq $true); $S.CookieFile = $ui.txtCookie.Text
    $S.Parallel = $script:Parallel; $S.Limit = $ui.txtLimit.Text.Trim(); $S.Retry = ($ui.swRetry.IsChecked -eq $true)
    $S.Calm = ($ui.swCalm.IsChecked -eq $true); $S.Fallback = ($ui.swFallback.IsChecked -eq $true)
    if ($Ffprobe) { $S.Sponsor = ($ui.swSponsor.IsChecked -eq $true) }
    try { [IO.File]::WriteAllText($SettingsFile, ($S | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false))) } catch { }
}

function Add-UrlsText([string]$text) {
    $lines = ConvertTo-Links $text
    if (-not $lines.Count) { return $false }
    $cur = $ui.txtUrls.Text.TrimEnd()
    if ($cur) { $ui.txtUrls.Text = $cur + "`r`n" + ($lines -join "`r`n") } else { $ui.txtUrls.Text = ($lines -join "`r`n") }
    $ui.txtUrls.CaretIndex = $ui.txtUrls.Text.Length
    return $true
}

# ======================= events =======================
foreach ($nav in @($ui.navVideo, $ui.navAudio, $ui.navSubs, $ui.navThumb, $ui.navLinks)) { $nav.Add_Checked({ Update-Page }) }

$ui.txtUrls.Add_TextChanged({ Update-Detect; $debounce.Stop(); $debounce.Start() })
$ui.swOnlyThis.Add_Click({ Update-Detect; $debounce.Stop(); $debounce.Start() })

$ui.btnPick.Add_Click({ Open-Picker })
$ui.btnFollowAdd.Add_Click({ Start-Follow })
$ui.btnFollow.Add_Click({ Update-Follows; $ui.pnlFollow.Visibility = 'Visible' })
$ui.btnFollowClose.Add_Click({ $ui.pnlFollow.Visibility = 'Collapsed' })
$ui.btnFollowCheck.Add_Click({ Start-FollowCheck @($script:Follows) })
# the hidden way in: a click on the developer's name (no hand cursor or tooltip, so nothing gives it away)
$ui.runDev.Add_MouseLeftButtonUp({ Switch-Log })
$ui.btnShutdownCancel.Add_Click({ Stop-Shutdown })
$ui.swMp4.Add_Click({ $debounce.Stop(); $debounce.Start() })
$ui.swSchedule.Add_Click({ Update-Schedule })
foreach ($tb in $ui.schH, $ui.schM) {
    $tb.Add_TextChanged({
        $txt = (ConvertTo-LatinDigits $this.Text) -replace '\D', ''
        if ($txt.Length -gt 2) { $txt = $txt.Substring(0, 2) }
        if ($txt -cne $this.Text) { $this.Text = $txt; $this.CaretIndex = $txt.Length; return }
        if ($txt.Length -eq 2 -and $this.IsKeyboardFocused -and $this -eq $ui.schH) { [void]$ui.schM.Focus() }
        Update-Schedule
    })
    $tb.Add_GotKeyboardFocus({ $this.SelectAll() })
}
$ui.btnClipAdd.Add_Click({
    try {
        $r = Get-ClipRange
        if (-not $r) { Show-Msg 'اكتب وقت البداية أو النهاية الأول، وبعدين دوس «أضف جزء».' 'Information'; return }
        if (-not $script:Clips.Contains($r)) { $script:Clips.Add($r) }
        foreach ($b in $script:ClipBoxes) { $b.Text = '' }
        Update-ClipChips
    } catch { Show-Msg $_.Exception.Message }
})
$ui.btnPickReset.Add_Click({ $script:Picks.Clear(); Update-Detect })
$ui.btnPickClose.Add_Click({ Close-Picker })
$ui.btnPickOk.Add_Click({ Save-Pick })
$ui.btnPickAll.Add_Click({ Set-PickVisible { $true } })
$ui.btnPickNone.Add_Click({ Set-PickVisible { $false } })
$ui.btnPickInvert.Add_Click({ Set-PickVisible { param($i) -not $i.Sel } })
$ui.lstPick.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{ Update-PickCount })
$ui.txtPickSearch.Add_TextChanged({
    $q = $ui.txtPickSearch.Text.Trim()
    $ui.txtPickSearchHint.Visibility = if ($ui.txtPickSearch.Text) { 'Collapsed' } else { 'Visible' }
    $script:PickQuery = $q
    if ($q) { $ui.lstPick.Items.Filter = [Predicate[object]] { param($i) $i.Title.IndexOf($script:PickQuery, [StringComparison]::OrdinalIgnoreCase) -ge 0 } }
    else { $ui.lstPick.Items.Filter = $null }
})
$ui.btnPickRange.Add_Click({
    $script:PickSet = ConvertFrom-Ranges $ui.txtPickRange.Text
    if ($null -eq $script:PickSet) { Show-Msg 'اكتب الأرقام كده: 1-10, 15, 20-25' 'Information'; return }
    $ui.txtPickSearch.Text = ''
    Set-PickVisible { param($i) $i.Sel -or $script:PickSet.Contains($i.Num) }
})

# clip boxes: digits only, jump to the next box after two digits, and a pasted 1:02:30 fills all three
for ($i = 0; $i -lt 6; $i++) {
    $tb = $script:ClipBoxes[$i]
    $tb.Tag = $i
    $tb.Add_TextChanged({
        $i = [int]$this.Tag
        $txt = ConvertTo-LatinDigits $this.Text
        if ($txt -match '^\s*\d+(:\d+){1,2}\s*$') {
            $p = @($txt.Trim() -split ':'); if ($p.Count -eq 2) { $p = @('') + $p }
            $g = [Math]::Floor($i / 3) * 3
            for ($k = 0; $k -lt 3; $k++) { $script:ClipBoxes[$g + $k].Text = $p[$k] }
            return
        }
        $txt = $txt -replace '\D', ''
        if ($txt.Length -gt 2) { $txt = $txt.Substring(0, 2) }
        if ($txt -cne $this.Text) { $this.Text = $txt; $this.CaretIndex = $txt.Length; return }
        if ($txt.Length -eq 2 -and $this.IsKeyboardFocused -and $i -lt 5) { [void]$script:ClipBoxes[$i + 1].Focus() }
        Update-ClipHint
    })
    $tb.Add_GotKeyboardFocus({ $this.SelectAll() })
    $tb.Add_PreviewKeyDown({
        param($src, $e)
        if ($e.Key -eq 'Back' -and $this.Text -eq '' -and [int]$this.Tag -gt 0) { [void]$script:ClipBoxes[[int]$this.Tag - 1].Focus(); $e.Handled = $true }
    })
}
$ui.btnClipClear.Add_Click({ Clear-Clips })

$ui.swAccount.Add_Click({ Update-Account; Save-Settings; $script:PrevKey = ''; $debounce.Stop(); $debounce.Start() })
$ui.swFallback.Add_Click({ Update-Account; Save-Settings })
$ui.btnCookie.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'cookies.txt (*.txt)|*.txt'
    $dlg.Title = 'اختار ملف cookies.txt'
    if ($dlg.ShowDialog($window)) {
        if (-not (Test-CookieFile $dlg.FileName)) { Show-Msg 'الملف ده مش ملف cookies.txt صحيح. دوس «إزاي أجيبه؟» للخطوات.'; return }
        $ui.txtCookie.Text = $dlg.FileName
        Save-Settings; $script:PrevKey = ''; $debounce.Stop(); $debounce.Start()
    }
})
$ui.btnCookieHelp.Add_Click({
    Show-Msg ("1) نزّل على المتصفح إضافة «Get cookies.txt LOCALLY».`n" +
        "2) افتح نافذة خفية (Incognito) وسجّل دخول بالحساب اللي يقدر يشوف الفيديو.`n" +
        "3) من نفس النافذة افتح youtube.com/robots.txt ودوس على الإضافة ثم Export، وبعدها اقفل النافذة الخفية.`n" +
        "4) اختار الملف اللي نزل من زرار «اختيار».`n`n" +
        "مهم: الملف ده بيفتح حسابك زي الباسورد بالظبط، ماتبعتوش لحد. والأفضل تستخدم حساب إضافي مش حسابك الأساسي، لأن التحميل الكتير ممكن يخلي يوتيوب يوقف الحساب مؤقتًا أو نهائيًا.") 'Information'
})

$ui.btnPaste.Add_Click({
    try { $c = [System.Windows.Clipboard]::GetText() } catch { $c = '' }
    if (-not (Add-UrlsText $c)) { Show-Msg 'مفيش رابط في الحافظة. اعمل Copy للرابط الأول.' 'Information' }
})
$ui.btnClearUrls.Add_Click({ $ui.txtUrls.Clear(); Hide-Preview })
$ui.btnFromFile.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'Text files (*.txt)|*.txt|All files (*.*)|*.*'
    $dlg.Title = 'اختار ملف فيه روابط (رابط في كل سطر)'
    if ($dlg.ShowDialog($window)) {
        $txt = Get-Content -LiteralPath $dlg.FileName -Raw -Encoding UTF8
        if (-not (Add-UrlsText $txt)) { Show-Msg 'الملف ده مفيهوش روابط.' 'Information' }
    }
})

$ui.btnBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'اختار فولدر الحفظ'
    if (Test-Path -LiteralPath $ui.txtOut.Text) { $dlg.SelectedPath = $ui.txtOut.Text }
    if ($dlg.ShowDialog() -eq 'OK') { $ui.txtOut.Text = $dlg.SelectedPath; Save-Settings }
})
$ui.btnOpenFolder.Add_Click({ try { Start-Process explorer.exe (Get-OutDir) } catch { Show-Msg $_.Exception.Message } })

$ui.btnDownload.Add_Click({
    try {
        if (-not $YtDlp -and -not (Test-SetupRunning)) { Show-Msg $MissingEngineMsg 'Error'; return }
        $urls = Get-Urls
        if ($urls.Count -eq 0) { Show-Msg 'الصق رابط واحد على الأقل (لازم يبدأ بـ http).' 'Information'; $ui.txtUrls.Focus() | Out-Null; return }
        $kind = 'download'
        if ((Get-SelectedType) -eq 'links') { $kind = 'links' }
        $out = Get-OutDir
        $startAt = Get-ScheduleTime
        if ($ui.txtLimit.Text.Trim() -and -not (Get-SpeedLimit)) { Show-Msg 'أقصى سرعة مكتوبة غلط. اكتب رقم زي 2 أو 1.5، أو سيبها فاضية.'; return }
        # joining picture and sound needs room for both copies for a moment
        if ($urls.Count -eq 1 -and $script:PrevSize -gt 0 -and $script:PrevBase -eq "$($urls[0])|$(Test-On $ui.swOnlyThis)") {
            try { $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($out))).AvailableFreeSpace } catch { $free = [double]::MaxValue }
            if ($free -lt $script:PrevSize * 2.1 -and -not (Confirm-Msg "المساحة ممكن ماتكفيش: الفاضي $(Format-Size $free)، والفيديو محتاج حوالي $(Format-Size ($script:PrevSize * 2.1)) وقت التحميل. تكمّل برضه؟")) { return }
        }
        $built = @()
        $dupes = 0
        foreach ($u in ($urls | Select-Object -Unique)) {
            # skip a link that is already waiting or running with the same kind
            # (unless specific videos were chosen: that is a different download from the same list)
            if (-not ($script:Picks.ContainsKey($u) -and (Test-ListUrl $u)) -and @($script:Jobs | Where-Object { $_.Url -eq $u -and $_.Kind -eq $kind -and $_.State -in 'pending', 'running' }).Count) { $dupes++; continue }
            $specs = Get-ItemSpecs $u
            for ($i = 0; $i -lt $specs.Count; $i++) {
                $suffix = ''; if ($specs.Count -gt 1) { $suffix = "القسم $($i + 1) من $($specs.Count)" }
                $built += , @($u, (Get-JobArgs $u $out $specs[$i]), $suffix)
            }
        }
        if ($built.Count -eq 0) { Show-Msg 'الروابط دي موجودة في قائمة التحميل بالفعل.' 'Information'; return }
        foreach ($b in $built) {
            $title = $b[0]
            $pk = "$($b[0])|$(Test-On $ui.swOnlyThis)"
            if ($script:PrevInfo.ContainsKey($pk)) { $title = $script:PrevInfo[$pk] }
            $job = New-Job $kind $b[0] $b[1] $out $title
            $job.LinkMode = $script:QIdx['links']
            $job.Calm = ((Test-ListUrl $b[0]) -or $urls.Count -gt 5)      # a long file of links is a list too
            $job.Suffix = $b[2]; $job.StartAt = $startAt; $job.Account = ($ui.swAccount.IsChecked -eq $true)
            Update-Job $job
        }
        if ($dupes) { Add-Log $null "اتخطى $dupes رابط موجود في القائمة بالفعل." }
        $script:LastOutDir = $out
        $script:NotifyPending = $true
        $script:Picks.Clear(); Clear-Clips
        $ui.txtUrls.Clear(); Hide-Preview
        Save-Settings
        Update-Summary
        $ui.queueScroll.ScrollToEnd()
        Start-NextJob
    } catch {
        Show-Msg $_.Exception.Message
    }
})

$ui.btnStopAll.Add_Click({
    $ui.swShutdown.IsChecked = $false     # stopping by hand must never end in a shutdown
    foreach ($j in @($script:Jobs | Where-Object { $_.State -eq 'pending' })) { $j.State = 'stopped'; $j.RetryAt = $null; Update-Job $j }
    foreach ($j in @($script:Running)) { Stop-Job $j }
    Update-Summary
})
$ui.btnClearDone.Add_Click({
    foreach ($j in @($script:Jobs | Where-Object { $_.State -notin 'pending', 'running' })) {
        [void]$ui.pnlQueue.Children.Remove($j.Card); $script:Jobs.Remove($j)
    }
    Update-Summary
})
$ui.btnLog.Add_Click({ Hide-Log })

# missing tools, plus the engine when it is time to look for a new one (YouTube changes often)
function Get-UpdateList([bool]$Engine) {
    $need = @(Get-NeededTools)
    if ($Engine -and 'engine' -notin $need) { $need = @('engine') + $need }
    $v = Join-Path $ToolsDir 'deno\version.txt'      # deno changes little: every two months is enough
    if ($Engine -and 'deno' -notin $need -and (Test-Path -LiteralPath $v) -and ((Get-Date) - (Get-Item -LiteralPath $v).LastWriteTime).TotalDays -ge 60) { $need += 'deno' }
    return $need
}
function Start-Update([string]$Title, [string[]]$Need) {
    if (@($script:Jobs | Where-Object { $_.Kind -eq 'update' -and $_.State -in 'pending', 'running' }).Count) { return }
    [void](New-Job 'update' '' $Need $Root $Title)
    Update-Summary
    Start-NextJob
}
$ui.btnUpdate.Add_Click({
    $S.AppLater = ''; Start-AppHelper 'check'
    Start-Update 'تحديث البرنامج' (Get-UpdateList $true)
})
$ui.btnClean.Add_Click({
    if (-not (Test-Path -LiteralPath $CleanupBat)) { Show-Msg 'ملف التنظيف (9-01) مش موجود جنب البرنامج.'; return }
    try { Start-Process -FilePath 'cmd.exe' -ArgumentList "/c `"`"$CleanupBat`"`"" -WorkingDirectory (Get-OutDir) } catch { Show-Msg $_.Exception.Message }
})
if (@(Get-ChildItem -LiteralPath $BatchDir -Filter *.bat -ErrorAction SilentlyContinue).Count -lt 2) { $ui.btnBatches.Visibility = 'Collapsed' }
$ui.btnBatches.Add_Click({ try { Start-Process explorer.exe "`"$BatchDir`"" } catch { Show-Msg $_.Exception.Message } })
$ui.btnTheme.Add_Click({ $ui.popTheme.IsOpen = $true })

# window chrome
$dragHandler = {
    param($src, $e)
    if ($e.ClickCount -eq 2) { if ($window.WindowState -eq 'Maximized') { $window.WindowState = 'Normal' } else { $window.WindowState = 'Maximized' }; return }
    try { $window.DragMove() } catch { }
}
$ui.TitleBar.Add_MouseLeftButtonDown($dragHandler)
$ui.Brand.Add_MouseLeftButtonDown($dragHandler)
$ui.btnMin.Add_Click({ $window.WindowState = 'Minimized' })
$ui.btnMax.Add_Click({ if ($window.WindowState -eq 'Maximized') { $window.WindowState = 'Normal' } else { $window.WindowState = 'Maximized' } })
$ui.btnClose.Add_Click({ $window.Close() })
$window.Add_StateChanged({
    if ($window.WindowState -eq 'Maximized') {
        $ui.Outer.Margin = New-Object System.Windows.Thickness 0
        $ui.RootBorder.CornerRadius = New-Object System.Windows.CornerRadius 0
        $ui.Shadow.CornerRadius = New-Object System.Windows.CornerRadius 0
        $ui.Sidebar.CornerRadius = New-Object System.Windows.CornerRadius 0
        $ui.btnMax.Content = [string][char]0xE923
    } else {
        $ui.Outer.Margin = New-Object System.Windows.Thickness 10
        $ui.RootBorder.CornerRadius = New-Object System.Windows.CornerRadius 16
        $ui.Shadow.CornerRadius = New-Object System.Windows.CornerRadius 16
        $ui.Sidebar.CornerRadius = New-Object System.Windows.CornerRadius 15, 0, 0, 15
        $ui.btnMax.Content = [string][char]0xE922
    }
})
$wa = [System.Windows.SystemParameters]::WorkArea
$window.MaxHeight = $wa.Height + 1
$window.MaxWidth = $wa.Width + 1
$window.Height = [Math]::Min(800, $wa.Height - 16)
$window.Width = [Math]::Min(1160, $wa.Width - 16)

# Ctrl+V anywhere adds links; drag & drop of links or .txt files
$window.Add_PreviewKeyDown({
    param($src, $e)
    if ($e.Key -eq 'Escape' -and $script:ShutdownAt) { $e.Handled = $true; Stop-Shutdown; return }
    if ($e.Key -eq 'Escape' -and $ui.pnlFollow.Visibility -eq 'Visible') { $e.Handled = $true; $ui.pnlFollow.Visibility = 'Collapsed'; return }
    if ($script:Pick) {
        if ($e.Key -eq 'Escape') { $e.Handled = $true; Close-Picker }
        elseif ($e.Key -eq 'Return' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control') { $e.Handled = $true; Save-Pick }
        return
    }
    if ($e.Key -eq 'Return' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control') {
        $e.Handled = $true
        $ui.btnDownload.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        return
    }
    if ($e.Key -eq 'V' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control' -and -not ($e.OriginalSource -is [System.Windows.Controls.TextBox])) {
        try { if (Add-UrlsText ([System.Windows.Clipboard]::GetText())) { $e.Handled = $true } } catch { }
    }
})
$window.Add_PreviewDragOver({ param($src, $e) $e.Effects = 'Copy'; $e.Handled = $true })
$window.Add_PreviewDrop({
    param($src, $e)
    $e.Handled = $true
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        foreach ($f in $e.Data.GetData([System.Windows.DataFormats]::FileDrop)) {
            if ($f -match '\.txt$') { [void](Add-UrlsText (Get-Content -LiteralPath $f -Raw -Encoding UTF8)) }
        }
    } elseif ($e.Data.GetDataPresent([System.Windows.DataFormats]::UnicodeText)) {
        [void](Add-UrlsText ([string]$e.Data.GetData([System.Windows.DataFormats]::UnicodeText)))
    }
})

$window.Add_Closing({
    param($src, $e)
    $busy = @($script:Jobs | Where-Object { $_.State -in 'pending', 'running' -and $_.Kind -ne 'update' }).Count
    if ($busy) {
        $r = 'Yes'; if (-not $script:RunAfter) { $r = [System.Windows.MessageBox]::Show($window, 'فيه تحميلات لسه ماخلصتش. تقفل البرنامج؟ هتقدر تكمّلها من مكانها لما تفتحه تاني.', 'Easy Downloader', 'YesNo', 'Question', 'No', 'RtlReading, RightAlign') }
        if ($r -ne 'Yes') { $e.Cancel = $true; return }
        Save-Queue; $script:QueueReady = $false     # saved as unfinished, before stopping them
        foreach ($j in @($script:Running)) { Stop-Job $j }
    }
    foreach ($j in @($script:Running | Where-Object { $_.Kind -eq 'update' })) { Stop-Job $j }
    if ($script:AppJob) { Stop-ProcessTree $script:AppJob.Proc }
    if ($script:PrevProc) { Stop-ProcessTree $script:PrevProc }
    Stop-PickLoad
    Remove-CookieCopies
    Save-Settings
    $timer.Stop()
    Set-KeepAwake $false
    if ($script:OwnsQueue) { try { $script:QueueMutex.ReleaseMutex() } catch { } }
    $script:QueueMutex.Dispose()
    try { $script:Notify.Visible = $false; $script:Notify.Dispose() } catch { }
})

# Smart clipboard: when you come back to the app after copying a new link, it is added for you
$script:LastClip = ''
function Get-ClipboardLink {
    try {
        $c = [System.Windows.Clipboard]::GetText().Trim()
        if ($c -match '^https?://\S+$' -and $c -ne $script:LastClip) {
            $script:LastClip = $c
            $inBox = (Get-Urls) -contains $c
            $queued = @($script:Jobs | Where-Object { $_.Url -eq $c -and $_.State -in 'pending', 'running' }).Count
            if (-not $inBox -and -not $queued) { [void](Add-UrlsText $c) }
        }
    } catch { }
}
$window.Add_Activated({ Get-ClipboardLink })

$window.Add_Loaded({
    Get-ClipboardLink
    # get what is missing, and look for a new engine once a week
    $last = [datetime]::MinValue
    [void][datetime]::TryParse([string]$S.LastUpdate, [ref]$last)
    if ($S.AutoUpdate -or -not $YtDlp) {
        $missing = @(Get-NeededTools).Count
        $need = @(Get-UpdateList (((Get-Date) - $last).TotalDays -ge 7))
        if ($need.Count) { Start-Update $(if ($missing) { 'تجهيز الأدوات' } else { 'تحديث تلقائي للبرنامج (كل أسبوع)' }) $need }
    }
    Start-AppUpdates
    Restore-Queue
})

# ======================= new versions of the program =======================
# Only for the published single EXE (its launcher tells us where it is). The signed list of releases is read once
# a day by Setup Tools.ps1, which also checks the signature and the downloaded file.
$ReleaseFile = Join-Path $DataDir 'update.json'
$script:ExePath = [string]$env:EASYDL_EXE
$script:AppJob = $null; $script:NewVersion = ''; $script:RunAfter = ''; $script:BalloonIsUpdate = $false
$script:NextAppCheck = Get-Date
function Test-CanSelfUpdate { return [bool]($script:ExePath -and (Test-Path -LiteralPath $script:ExePath)) }

function Show-NewVersion {
    $r = @(Read-Json $ReleaseFile | ForEach-Object { $_ })[0]
    if (-not $r -or [string]$r.version -notmatch '^\d+\.\d+\.\d+$' -or [version]$r.version -le [version]$AppVersion) { $ui.pnlNew.Visibility = 'Collapsed'; return }
    $script:NewVersion = [string]$r.version
    if ([string]$S.AppLater -eq "$($script:NewVersion) $((Get-Date).ToString('yyyy-MM-dd'))") { return }
    $ui.txtNew.Text = "فيه إصدار جديد: $($script:NewVersion)"
    $ui.txtNewSub.Text = [string]$r.notes; $ui.txtNewSub.ToolTip = [string]$r.notes
    $ui.txtNewSub.Visibility = if ($r.notes) { 'Visible' } else { 'Collapsed' }
    $ui.btnNewGet.Visibility = 'Visible'; $ui.btnNewLater.Visibility = 'Visible'; $ui.pnlNew.Visibility = 'Visible'
    if ([string]$S.AppNotified -ne $script:NewVersion) {
        $S.AppNotified = $script:NewVersion; Save-Settings
        $script:BalloonIsUpdate = $true
        $script:Notify.ShowBalloonTip(8000, "Easy Downloader $($script:NewVersion)", 'فيه إصدار جديد - افتح البرنامج ودوس «حدّث دلوقتي»', 'Info')
    }
}
function Start-AppHelper([string]$Mode) {
    if ($script:AppJob -or -not (Test-CanSelfUpdate)) { return }
    try {
        $p = New-SetupProcess @($Mode)
        $script:AppJob = [pscustomobject]@{ Proc = $p; Mode = $Mode; Out = $p.StandardOutput.ReadLineAsync(); Err = $p.StandardError.ReadToEndAsync(); Ready = ''; Error = '' }
    } catch { Add-Log $null "update helper: $($_.Exception.Message)" }
}
function Read-AppHelper {
    $a = $script:AppJob; $n = 0
    while ($a.Out.IsCompleted -and $n -lt 200) {
        $line = $null; try { $line = $a.Out.Result } catch { }
        if ($null -eq $line) { $script:AppJob = $null; Complete-AppHelper $a; return }
        if ($line -match '^SETUP app (\d+)$') { $ui.txtNew.Text = "بينزّل الإصدار الجديد   $($matches[1])%" }
        elseif ($line -match '^READY (.+)$') { $a.Ready = $matches[1] }
        else { Add-Log $null $line; if ($line -match '^ERROR:') { $a.Error = $line } }
        $a.Out = $a.Proc.StandardOutput.ReadLineAsync(); $n++
    }
}
function Complete-AppHelper($a) {
    if ($a.Mode -eq 'check') {
        if ($a.Error) { $script:NextAppCheck = (Get-Date).AddHours(1); return }     # no internet now: ask again later
        $S.AppCheck = (Get-Date).ToString('yyyy-MM-dd'); $script:NextAppCheck = (Get-Date).AddHours(24)
        Save-Settings; Show-NewVersion
        return
    }
    if ($a.Ready -and (Test-Path -LiteralPath $a.Ready)) { Install-NewVersion $a.Ready; return }
    $S.AppLater = ''; Show-NewVersion
    $ui.txtNewSub.Text = 'التحديث ماكملش - اتأكد من النت ودوس «حدّث دلوقتي» تاني. نسختك الحالية شغالة زي ما هي.'; $ui.txtNewSub.Visibility = 'Visible'
}
# The new EXE takes the place of the old one (kept as .old until the new version has opened), then this window closes
# and the new version starts. If the place is read-only, the new EXE runs from the program's own folder.
function Install-NewVersion([string]$New) {
    $script:RunAfter = $New
    $old = "$($script:ExePath).old"
    try {
        if (Test-Path -LiteralPath $old) { [IO.File]::Delete($old) }
        [IO.File]::Move($script:ExePath, $old)
        try { [IO.File]::Copy($New, $script:ExePath); $script:RunAfter = $script:ExePath } catch { [IO.File]::Move($old, $script:ExePath); throw }
    } catch { Add-Log $null "the EXE was not replaced: $($_.Exception.Message)" }
    $window.Close()
}
function Start-NewVersion {
    if (-not $script:RunAfter) { return }
    try { Start-Process -FilePath $script:RunAfter -ErrorAction Stop } catch {
        $old = "$($script:ExePath).old"
        if (Test-Path -LiteralPath $old) { try { [IO.File]::Copy($old, $script:ExePath, $true); Start-Process -FilePath $script:ExePath } catch { } }
    }
}
$ui.btnNewGet.Add_Click({
    if (@($script:Jobs | Where-Object { $_.State -in 'pending', 'running' -and $_.Kind -ne 'update' }).Count -and
        -not (Confirm-Msg 'البرنامج هيقفل ويفتح تاني بالإصدار الجديد، والتحميلات اللي شغالة هتكمّل من مكانها. نحدّث دلوقتي؟')) { return }
    if ($script:AppJob) {      # the daily check may be running just now: it gives way
        if ($script:AppJob.Mode -ne 'check') { return }
        Stop-ProcessTree $script:AppJob.Proc; $script:AppJob = $null
    }
    $ui.txtNew.Text = 'بيجهّز التحديث ...'; $ui.btnNewGet.Visibility = 'Collapsed'; $ui.btnNewLater.Visibility = 'Collapsed'
    Start-AppHelper 'app'
    if (-not $script:AppJob) { Show-NewVersion }
})
$ui.btnNewLater.Add_Click({
    $S.AppLater = "$($script:NewVersion) $((Get-Date).ToString('yyyy-MM-dd'))"; Save-Settings
    $ui.pnlNew.Visibility = 'Collapsed'
})
function Start-AppUpdates {
    if (-not (Test-CanSelfUpdate)) { return }
    # this version has opened, so what the last update left behind can go
    foreach ($f in @("$($script:ExePath).old") + @(Get-ChildItem -LiteralPath (Join-Path $DataDir 'Update') -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })) {
        if ($f -ne $script:ExePath -and (Test-Path -LiteralPath $f)) { try { [IO.File]::Delete($f) } catch { } }
    }
    if ([string]$S.AppCheck -eq (Get-Date).ToString('yyyy-MM-dd')) { $script:NextAppCheck = (Get-Date).AddHours(12) }
    Show-NewVersion
}

# App icon (taskbar + tray) drawn from the same logo as the sidebar
function Set-AppIcon {
    try {
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        $dc.DrawRoundedRectangle($window.FindResource('AccentGradient'), $null, (New-Object System.Windows.Rect 0, 0, 64, 64), 16, 16)
        $ft = [System.Windows.Media.FormattedText]::new([string][char]0xE896, [Globalization.CultureInfo]::InvariantCulture, 'LeftToRight',
            (New-Object System.Windows.Media.Typeface 'Segoe MDL2 Assets'), 34, [System.Windows.Media.Brushes]::White)
        $dc.DrawText($ft, (New-Object System.Windows.Point ((64 - $ft.Width) / 2), ((64 - $ft.Height) / 2)))
        $dc.Close()
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap 64, 64, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($dv)
        $window.Icon = $bmp
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $ms = New-Object System.IO.MemoryStream
        $enc.Save($ms); $ms.Position = 0
        $dbmp = New-Object System.Drawing.Bitmap $ms
        $script:Notify.Icon = [System.Drawing.Icon]::FromHandle($dbmp.GetHicon())
    } catch { }
}

# ======================= start =======================
$window.TaskbarItemInfo = New-Object System.Windows.Shell.TaskbarItemInfo
$script:Notify = New-Object System.Windows.Forms.NotifyIcon
$script:Notify.Icon = [System.Drawing.SystemIcons]::Information
$script:Notify.Text = 'Easy Downloader'
$script:Notify.Visible = $true
$script:Notify.Add_BalloonTipClicked({
    if ($script:BalloonIsUpdate) { $script:BalloonIsUpdate = $false; $window.WindowState = 'Normal'; [void]$window.Activate(); return }
    if ($script:LastOutDir) { Start-Process explorer.exe $script:LastOutDir } })
$script:Notify.Add_DoubleClick({ $window.WindowState = 'Normal'; [void]$window.Activate() })
Set-AppIcon

Initialize-ThemePicker
Set-Theme ([string]$S.Theme)
Update-ToolsPanel
$ui.txtVersion.Text = "الإصدار $AppVersion"
$ui.txtOut.Text = [string]$S.OutDir
$ui.swFolder.IsChecked = [bool]$S.Folder
$ui.swNumbered.IsChecked = [bool]$S.Numbered
$ui.swArchive.IsChecked = [bool]$S.Archive
$ui.swMp4.IsChecked = [bool]$S.Mp4
$ui.swSubs.IsChecked = [bool]$S.Subs
$script:FastText = $ui.swFast.Content; $script:SponsorText = $ui.swSponsor.Content
Update-ToolSwitches
$script:Parallel = [Math]::Max(1, [Math]::Min(4, [int]$S.Parallel))
foreach ($k in 1..4) {
    $rb = New-Object System.Windows.Controls.RadioButton
    $rb.Style = $window.FindResource('Chip'); $rb.GroupName = 'parallel'; $rb.Content = "$k"; $rb.Tag = $k
    $rb.IsChecked = ($k -eq $script:Parallel)
    $rb.Add_Checked({ $script:Parallel = [int]$this.Tag; Start-NextJob })
    [void]$ui.pnlParallel.Children.Add($rb)
}
$ui.txtLimit.Text = [string]$S.Limit
$ui.swRetry.IsChecked = [bool]$S.Retry
$ui.swCalm.IsChecked = [bool]$S.Calm
$ui.swFallback.IsChecked = [bool]$S.Fallback
Update-Schedule
Update-Follows
switch ([string]$S.Type) { 'audio' { $ui.navAudio.IsChecked = $true } 'subs' { $ui.navSubs.IsChecked = $true } 'thumb' { $ui.navThumb.IsChecked = $true } 'links' { $ui.navLinks.IsChecked = $true } default { $ui.navVideo.IsChecked = $true } }
$ui.txtCookie.Text = [string]$S.CookieFile
$ui.swAccount.IsChecked = [bool]$S.Account
Update-Account
Remove-CookieCopies
Update-ClipHint
Update-Page
if ($Urls) { [void](Add-UrlsText ($Urls -join "`n")) }
Update-Detect
Update-Summary
$timer.Start()

[void]$window.ShowDialog()
Start-NewVersion
