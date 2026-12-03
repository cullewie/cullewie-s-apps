# cullewie: the app. Kurulum (the setup) is a wizard of its own; Sistem, Ekran and Kayıtlar are pages with a sidebar.
# The setup itself is Launcher.ps1 -Ui, started as a hidden process; this window follows its run log
# (C:\ProgramData\Cullewie\Logs: current.txt, steps.log, NN-<step>.log) and never runs a setup step itself.
# The other pages are in Scripts\App (one file each, dot-sourced below).
#   (no switch)          the Kurulum page: All-in, Xbox & Store, Only Store Mode, Vanilla Mode
#   -Page <name>         opens on that page (Sistem, Ekran, Kayitlar); the Start menu shortcut opens Sistem
#   -Resume              logon task after the safe-mode restart: runs Launcher -ResumeFullSetup -Ui and follows it
#   -SafeScript <path>   safe mode: runs the safe-mode script FIRST, then shows its progress (a window that fails to
#                        open can never keep the PC in safe mode)
#   -Done                one-time logon task after the last restart: the "Hazır" screen with Digital Vibrance
#   -Snapshot <folder>   renders every page to PNG files and closes; writes nothing (tests)
#   -Auto                starts All-in without the mode screen (IWR.ps1: CULLEWIE_AUTO=all-in)
#   -Vanilla             starts Vanilla Mode without the mode screen (IWR.ps1: CULLEWIE_MODE=vanilla)
#   -Continue            logon task after a Windows Update restart: starts the full setup again in the saved mode
#   -Demo                plays the setup through on a timer and changes nothing on the PC (to look at the window)
#   -Shortcut            makes the Start menu entry and exits (Web.ps1 calls it when the setup is done)
param([switch]$Resume, [string]$SafeScript = '', [switch]$Done, [string]$Snapshot = '', [switch]$Auto, [switch]$Vanilla, [switch]$Continue, [switch]$Demo, [switch]$Shortcut,
      [ValidateSet('', 'Kurulum', 'Sistem', 'Ekran', 'Kayitlar')][string]$Page = '')

$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$work = Join-Path $env:ProgramData 'Cullewie\Work'
$statusPath = Join-Path $work 'ui-status.txt'
$doneTask = 'cullewie-done'

# safe mode: the script that leaves safe mode runs before anything else in this file
$script:Worker = $null
if ($SafeScript) {
    $safeArgs = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$SafeScript`"")
    $script:Worker = Start-Process -FilePath $ps -ArgumentList $safeArgs -WindowStyle Hidden -PassThru
}

$inv = [Globalization.CultureInfo]::InvariantCulture
$tr = [Globalization.CultureInfo]'tr-TR'

# ---------- run log ----------
function ConvertTo-StepFileName([string]$Step) { $Step -creplace '[^A-Za-z0-9-]', '-' }
# reads a file another process still writes (the transcript of the running step)
function Read-Shared([string]$Path) {
    try {
        $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        try { (New-Object IO.StreamReader($fs, $true)).ReadToEnd() } finally { $fs.Close() }
    }
    catch { '' }
}
function Read-Tail([string]$Path, [int]$Max = 400) {
    $lines = @((Read-Shared $Path) -split "`r?`n")
    ($lines | Select-Object -Last $Max) -join "`r`n"
}
# the run in progress: its folder, its steps.log lines, the step running now (file name form), and ui-status.txt
function Get-RunState([string]$Root, [string]$StatusPath) {
    $state = [pscustomobject]@{ Run = $null; Lines = @(); Running = ''; RunningLog = ''; Status = '' }
    if ($StatusPath -and (Test-Path -LiteralPath $StatusPath)) { $state.Status = (Read-Shared $StatusPath).Trim() }
    $pointer = Join-Path $Root 'current.txt'
    if (-not (Test-Path -LiteralPath $pointer)) { return $state }
    $run = (Read-Shared $pointer).Trim()
    if (-not $run -or -not (Test-Path -LiteralPath $run)) { return $state }
    $state.Run = $run
    $state.Lines = @((Read-Shared (Join-Path $run 'steps.log')) -split "`r?`n" | Where-Object { $_ -match "`t" })
    $files = @(Get-ChildItem -LiteralPath $run -Filter '??-*.log' -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($files.Count) {
        $last = $files[-1]
        $name = $last.BaseName.Substring(3)
        $started = @($files | Where-Object { $_.BaseName.Substring(3) -eq $name }).Count
        $finished = @($state.Lines | Where-Object { (ConvertTo-StepFileName (($_ -split "`t")[1])) -eq $name }).Count
        if ($started -gt $finished) { $state.Running = $name }
        $state.RunningLog = $last.FullName
    }
    $state
}
# the steps a mode goes through, in order: Key = the step name in steps.log, Label = what the window shows
function Get-ExpectedSteps([string]$Mode, [string]$Apps, [string]$Gpu) {
    if ($Mode -eq 'vanilla') { return @([pscustomobject]@{ Key = 'Back to Windows defaults (vanilla)'; Label = 'Windows varsayılanlarına dönüş' }) }
    $list = [ordered]@{}
    $list['Windows Update'] = 'Windows güncellemeleri'
    if ($Gpu) { $list['DDU (driver cleanup)'] = 'Hazırlık: sürücü temizliği' }
    $list['Defender Optimize'] = 'Hazırlık: Defender'
    $list['Restart (safe mode)'] = 'Güvenli modda yeniden başlatma'
    if ($Gpu) { $list['DDU'] = 'DDU: eski sürücü temizliği' }
    $list['Defender (safe mode)'] = 'Güvenli modda Defender'
    $list['Restart (after safe mode)'] = 'Yeniden başlatma'
    $list['Internet'] = 'İnternet bağlantısı'
    if ($Gpu -eq 'nvidia') { $list['NVIDIA Driver'] = 'NVIDIA sürücüsü'; $list['NVIDIA Settings (profile, P0, refresh rate)'] = 'NVIDIA ayarları' }
    elseif ($Gpu -eq 'amd') { $list['AMD Driver'] = 'AMD sürücüsü'; $list['AMD Settings (Adrenalin, refresh rate)'] = 'AMD ayarları' }
    else { $list['Highest Refresh Rate'] = 'En yüksek yenileme hızı' }
    $list['Power Plan On'] = 'Güç planı'
    $list['Timer Resolution On'] = 'Timer Resolution'
    $list['Windows Tweaks (apps, widgets, Copilot, settings)'] = 'Windows ayarları'
    if ($Apps -in 'store', 'xbox') { $list['Microsoft Store / Xbox apps'] = 'Store / Xbox uygulamaları' }
    $list['Display: full-screen scaling and vibrance'] = 'Ölçekleme: Monitör'
    $list['Services Off'] = 'Hizmetler'
    $list['Restart (final)'] = 'Son yeniden başlatma'
    foreach ($k in $list.Keys) { [pscustomobject]@{ Key = $k; Label = $list[$k] } }
}
# every step name the window knows, in Turkish (the log keeps the English ones)
function Get-StepLabel([string]$Key) {
    if (-not $script:StepLabels) {
        $script:StepLabels = @{ 'Restart (updates)' = 'Güncellemeler için yeniden başlatma'
                                'Ready' = 'Hazır'; 'start' = 'Başladı'; 'resume' = 'Devam etti' }
        foreach ($e in @(Get-ExpectedSteps 'full' 'xbox' 'nvidia') + @(Get-ExpectedSteps 'full' 'off' 'amd') + @(Get-ExpectedSteps 'full' 'off' '') + @(Get-ExpectedSteps 'vanilla' 'off' '')) {
            $script:StepLabels[$e.Key] = $e.Label
        }
    }
    if ($script:StepLabels.ContainsKey($Key)) { $script:StepLabels[$Key] } else { $Key }
}
# one row per expected step (Wait / Run / Pass / Fail), then every other step the log names
function Get-StepRows([object[]]$Expected, [string[]]$Lines, [string]$Running) {
    $results = [ordered]@{}
    foreach ($l in $Lines) {
        $f = $l -split "`t"
        if ($f.Count -lt 3 -or $f[1] -in 'start', 'resume') { continue }
        $results[$f[1]] = if ($f[2] -eq 'FAIL') { 'Fail' } else { 'Pass' }
    }
    foreach ($e in $Expected) {
        $state = if ($results.Contains($e.Key)) { $results[$e.Key] } elseif ($Running -and (ConvertTo-StepFileName $e.Key) -eq $Running) { 'Run' } else { 'Wait' }
        [pscustomobject]@{ Label = $e.Label; State = $state; Key = $e.Key }
    }
    $known = @($Expected | ForEach-Object Key)
    foreach ($k in $results.Keys) { if ($known -notcontains $k) { [pscustomobject]@{ Label = (Get-StepLabel $k); State = $results[$k]; Key = $k } } }
}
# the Launcher's messages are English (the console keeps them); the window shows the known ones in Turkish
function ConvertTo-TurkishStatus([string]$Text) {
    if ($Text -match 'waiting for a restart') { return 'Windows, güncellemeleri bitirmek için yeniden başlatma bekliyor. Bilgisayarı bir kez normal şekilde yeniden başlat, sonra kurulumu yeniden çalıştır.' }
    if ($Text -match 'No internet connection') { return 'İnternet bağlantısı yok (5 dakika beklendi). Bağlantıyı kontrol edip kurulumu yeniden çalıştır.' }
    if ($Text -match 'safe boot') { return 'Güvenli mod açılamadı, kurulum durdu. Hiçbir şey değiştirilmedi.' }
    if ($Text -match 'NVIDIA model name') { return 'Ekran kartının modeli kaydedilemedi, kurulum durdu.' }
    if ($Text -match '^DDU did not complete') { return 'DDU sürücü temizliğini bitiremedi; NVIDIA kurulumu durduruldu.' }
    if ($Text -match '^(.+) did not complete\. Full setup stopped') { return "'$(Get-StepLabel $Matches[1])' adımı tamamlanamadı, kurulum durdu. Ayrıntılar kayıtta." }
    $Text
}
$modeNames = @{ 'full-off' = 'All-in'; 'full-store' = 'Only Store Mode'; 'full-xbox' = 'Xbox & Store'; 'vanilla' = 'Vanilla Mode'; 'guided' = 'Yalnız sürücü'; 'live' = 'Canlı kurulum' }
$script:LogRoot = Join-Path $env:ProgramData 'Cullewie\Logs'
# one run folder (Logs\yyyyMMdd-HHmmss-<mode>): when, which mode, how it ended
#   Kind: ok (finished), fail (finished with failed steps / stopped), run (the current run, not finished), part (left unfinished)
function Get-RunSummary([string]$Dir) {
    $leaf = Split-Path $Dir -Leaf
    $m = [regex]::Match($leaf, '^(\d{8}-\d{6})-(.+)$')
    if (-not $m.Success) { return $null }
    $start = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($m.Groups[1].Value, 'yyyyMMdd-HHmmss', $inv, 'None', [ref]$start)) { return $null }
    $lines = @((Read-Shared (Join-Path $Dir 'steps.log')) -split "`r?`n" | Where-Object { $_ -match "`t" })
    $names = @($lines | ForEach-Object { ($_ -split "`t")[1] })
    $fails = @($lines | Where-Object { ($_ -split "`t")[2] -eq 'FAIL' })
    $steps = @($lines | Where-Object { ($_ -split "`t")[2] -in 'PASS', 'FAIL' })
    $modeKey = $m.Groups[2].Value
    $current = ''
    try { $current = (Read-Shared (Join-Path $script:LogRoot 'current.txt')).Trim() } catch { }
    $finished = ($names -contains 'Ready') -or ($modeKey -eq 'vanilla' -and ($names -contains 'Back to Windows defaults (vanilla)'))
    $stopped = [bool]($names | Where-Object { $_ -like 'Setup stopped*' })
    $kind, $text = if ($stopped) { 'fail', 'durdu' }
                   elseif ($finished -and $fails.Count) { 'fail', "$($fails.Count) adım hata verdi" }
                   elseif ($finished) { 'ok', 'tamamlandı' }
                   elseif ($current -eq $Dir) { 'run', 'sürüyor' }
                   else { 'part', 'yarım kaldı' }
    [pscustomobject]@{ Dir = $Dir; Start = $start; ModeKey = $modeKey; Mode = $(if ($modeNames.ContainsKey($modeKey)) { $modeNames[$modeKey] } else { $modeKey })
                       Lines = $lines; Steps = $steps.Count; Fails = $fails.Count; Kind = $kind; Result = $text }
}
function Get-Runs {
    if (-not (Test-Path -LiteralPath $script:LogRoot)) { return @() }
    @(Get-ChildItem -LiteralPath $script:LogRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending |
        ForEach-Object { Get-RunSummary $_.FullName } | Where-Object { $_ })
}
function Format-When([datetime]$When) { $When.ToString('d MMMM yyyy, HH:mm', $tr) }

function Get-Gpu {
    try {
        $ids = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { [string]$_.PNPDeviceID })
        if ($ids -match 'VEN_10DE') { return 'nvidia' }
        if ($ids -match 'VEN_1002') { return 'amd' }
    }
    catch { }
    ''
}

# ---------- window ----------
try {
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
# its own taskbar button, not one grouped under PowerShell (set before the window exists)
try {
    Add-Type -Namespace Cullewie -Name Shell -MemberDefinition @'
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
'@
    [void][Cullewie.Shell]::SetCurrentProcessExplicitAppUserModelID('Cullewie.Progress')
}
catch { }

# the pages: each file adds its XAML to $script:PageXaml and its functions (Initialize-<page> wires it once the window
# exists, Enter-<page> runs every time it is opened)
$script:PageXaml = [ordered]@{}
$script:Pages = @('Kurulum', 'Sistem', 'Ekran', 'Kayitlar')
# the release folder (inside a page's functions $PSScriptRoot is Scripts\App, the file they were written in)
$script:AppRoot = $PSScriptRoot
foreach ($p in 'Sistem', 'Ekran', 'Kayitlar') { . (Join-Path $PSScriptRoot "Scripts\App\$p.ps1") }
# the moving surfaces (shader tiles, the liquid rim), drawn by Scripts\App\Fx.cs
if (-not ('Cullewie.Fx' -as [type])) { Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Scripts\App\Fx.cs'))) -ReferencedAssemblies PresentationCore, WindowsBase, PresentationFramework, System.Xaml }
[Cullewie.Fx]::Init()

$xaml = @'
<!-- Glass, drawn by the window itself (Windows' own transparency is turned off by Tweaks.ps1): a dark backdrop with
     soft glows, translucent surfaces with a light rim, pill buttons, one accent #78C6F0. The title bar stays 46 high
     -->
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="cullewie's apps" Width="1060" Height="680" WindowStartupLocation="CenterScreen"
        WindowStyle="None" ResizeMode="CanMinimize" Background="#060708"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#ECEEF0"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <LinearGradientBrush x:Key="GlassFill" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#0BFFFFFF" Offset="0"/><GradientStop Color="#05FFFFFF" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="GlassRim" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#1FFFFFFF" Offset="0"/><GradientStop Color="#14FFFFFF" Offset="0.45"/><GradientStop Color="#12FFFFFF" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="GlassPicked" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#1A78C6F0" Offset="0"/><GradientStop Color="#0A78C6F0" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="YellowPill" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#B6E0F7" Offset="0"/><GradientStop Color="#78C6F0" Offset="0.55"/><GradientStop Color="#60BDED" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="LiquidFill" StartPoint="0,0" EndPoint="1,0">
      <GradientStop Color="#0878C6F0" Offset="0"/><GradientStop Color="#2E78C6F0" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Frame" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#5B6B80" Offset="0"/><GradientStop Color="#9A8F7C" Offset="0.55"/>
      <GradientStop Color="#433A30" Offset="0.56"/><GradientStop Color="#25211C" Offset="1"/>
    </LinearGradientBrush>

    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="#17181A"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{StaticResource YellowPill}" CornerRadius="19" Padding="24,9" BorderBrush="#66FFFFFF" BorderThickness="0,1,0,0">
          <Border.Effect><DropShadowEffect Color="#78C6F0" BlurRadius="18" ShadowDepth="0" Opacity="0.28"/></Border.Effect>
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#9ED6F4"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#53B7EB"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#ECEEF0"/><Setter TargetName="b" Property="BorderThickness" Value="1.5"/></Trigger>
          <Trigger Property="IsEnabled" Value="False">
            <Setter TargetName="b" Property="Background" Value="#1FFFFFFF"/><Setter TargetName="b" Property="Effect" Value="{x:Null}"/><Setter Property="Foreground" Value="#6E747B"/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Ghost" TargetType="Button">
      <Setter Property="Foreground" Value="#C4C9CE"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="Transparent" CornerRadius="19" Padding="16,8" BorderBrush="Transparent" BorderThickness="1">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="b" Property="Background" Value="{StaticResource GlassFill}"/><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource GlassRim}"/>
            <Setter Property="Foreground" Value="#ECEEF0"/>
          </Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource GlassRim}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- a quieter pill with a rim, for a page's own actions -->
    <Style x:Key="Soft" TargetType="Button">
      <Setter Property="Foreground" Value="#E3E6E9"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{StaticResource GlassFill}" CornerRadius="17" Padding="15,7" BorderBrush="{StaticResource GlassRim}" BorderThickness="1">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#26FFFFFF"/><Setter Property="Foreground" Value="#F2F3F4"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#14FFFFFF"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Flat" TargetType="Button">
      <Setter Property="Foreground" Value="#80868D"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="Transparent" Width="40" Height="30" CornerRadius="15"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1FFFFFFF"/><Setter Property="Foreground" Value="#ECEEF0"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- the sidebar: an icon (its Tag, 18 x 18 path data) and a name; the open page is a glass pill with a yellow mark -->
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="GroupName" Value="nav"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="#9AA0A6"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Margin" Value="0,0,0,4"/><Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Grid>
          <Border x:Name="b" CornerRadius="13" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" Padding="13,10">
            <StackPanel Orientation="Horizontal">
              <Path x:Name="ic" Data="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.6"
                    StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Width="18" Height="18" VerticalAlignment="Center"/>
              <ContentPresenter Margin="13,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <Border x:Name="mark" Width="3" Height="18" CornerRadius="1.5" Background="#78C6F0" HorizontalAlignment="Left" Margin="-1,0,0,0" Visibility="Collapsed">
            <Border.Effect><DropShadowEffect Color="#78C6F0" BlurRadius="8" ShadowDepth="0" Opacity="0.8"/></Border.Effect>
          </Border>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#12FFFFFF"/><Setter Property="Foreground" Value="#E3E6E9"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#59FFFFFF"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="b" Property="Background" Value="{StaticResource GlassFill}"/><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource GlassRim}"/>
            <Setter Property="Foreground" Value="#F2F3F4"/><Setter TargetName="ic" Property="Stroke" Value="#78C6F0"/><Setter TargetName="mark" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- a setup mode: a glass card with its own radio mark, the whole card is the target -->
    <Style x:Key="Card" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="#ECEEF0"/><Setter Property="GroupName" Value="mode"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" Background="{StaticResource GlassFill}" BorderBrush="{StaticResource GlassRim}" BorderThickness="1" CornerRadius="16" Padding="18,16,16,16" Margin="6">
          <ContentPresenter/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#21FFFFFF"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#8CFFFFFF"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="b" Property="BorderBrush" Value="#78C6F0"/><Setter TargetName="b" Property="Background" Value="{StaticResource GlassPicked}"/>
            <Setter TargetName="b" Property="Effect"><Setter.Value><DropShadowEffect Color="#78C6F0" BlurRadius="22" ShadowDepth="0" Opacity="0.45"/></Setter.Value></Setter>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- the display page's scaling modes: each option is a small picture of the screen -->
    <Style x:Key="Tile" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#9AA0A6"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="4"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="16" Padding="8,12,8,10" Background="{StaticResource GlassFill}" BorderBrush="{StaticResource GlassRim}" BorderThickness="1">
          <ContentPresenter/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#21FFFFFF"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="b" Property="BorderBrush" Value="#78C6F0"/><Setter TargetName="b" Property="Background" Value="{StaticResource GlassPicked}"/>
            <Setter Property="Foreground" Value="#F2F3F4"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- two named options: a segmented control, not a switch -->
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#9AA0A6"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FontSize" Value="12.5"/><Setter Property="MinWidth" Value="66"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="14" Padding="14,6" Background="Transparent">
          <ContentPresenter HorizontalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#ECEEF0"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="b" Property="Background" Value="{StaticResource YellowPill}"/><Setter Property="Foreground" Value="#17181A"/><Setter Property="FontWeight" Value="SemiBold"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.35"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Toggle" TargetType="ToggleButton">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToggleButton">
        <Grid Width="40" Height="22">
          <Border x:Name="t" CornerRadius="11" Background="#26FFFFFF" BorderBrush="{StaticResource GlassRim}" BorderThickness="1"/>
          <Ellipse x:Name="k" Width="16" Height="16" Fill="#C9CED3" HorizontalAlignment="Left" Margin="3,0,0,0">
            <Ellipse.RenderTransform><TranslateTransform X="0"/></Ellipse.RenderTransform>
          </Ellipse>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="t" Property="Background" Value="#78C6F0"/><Setter TargetName="t" Property="BorderBrush" Value="#78C6F0"/>
            <Setter TargetName="k" Property="Fill" Value="#17181A"/><Setter TargetName="k" Property="Margin" Value="21,0,0,0"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.35"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Glass" TargetType="Border">
      <Setter Property="Background" Value="{StaticResource GlassFill}"/><Setter Property="BorderBrush" Value="{StaticResource GlassRim}"/>
      <Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="16"/>
    </Style>
    <Style x:Key="PageTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="24"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI"/>
    </Style>
    <Style x:Key="PageSub" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13.5"/><Setter Property="Foreground" Value="#9AA0A6"/><Setter Property="Margin" Value="0,4,0,0"/><Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="CardTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="15"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Margin" Value="0,0,0,6"/>
    </Style>
    <Style x:Key="CardText" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12.5"/><Setter Property="Foreground" Value="#A0A6AD"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="LineHeight" Value="18"/>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="11"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="#8A9097"/>
    </Style>
    <Style x:Key="Hint" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/><Setter Property="Foreground" Value="#858B92"/><Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Mono" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/><Setter Property="FontSize" Value="12"/><Setter Property="Foreground" Value="#B4BAC0"/>
    </Style>
    <Style x:Key="Step" TargetType="RepeatButton">
      <Setter Property="Foreground" Value="#9AA0A6"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Focusable" Value="False"/><Setter Property="FontSize" Value="15"/>
      <Setter Property="Delay" Value="350"/><Setter Property="Interval" Value="45"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton">
        <Border x:Name="b" Width="26" Height="26" CornerRadius="13" Background="Transparent">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,-2,0,0"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#24FFFFFF"/><Setter Property="Foreground" Value="#F2F3F4"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#78C6F0"/><Setter Property="Foreground" Value="#17181A"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- the vibrance row is the slider: the filled part up to the value, a 2 px line at the value -->
    <Style x:Key="RowFill" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/><Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton">
        <Border Background="{TemplateBinding Background}"/>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="RowSlider" TargetType="Slider">
      <Setter Property="Cursor" Value="SizeWE"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider">
        <Track x:Name="PART_Track">
          <Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge" Style="{StaticResource RowFill}" Background="{StaticResource LiquidFill}"/></Track.DecreaseRepeatButton>
          <Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge" Style="{StaticResource RowFill}" Background="Transparent"/></Track.IncreaseRepeatButton>
          <Track.Thumb>
            <Thumb Width="2"><Thumb.Template><ControlTemplate TargetType="Thumb">
              <Rectangle Fill="#78C6F0"><Rectangle.Effect><DropShadowEffect Color="#78C6F0" BlurRadius="10" ShadowDepth="0" Opacity="0.8"/></Rectangle.Effect></Rectangle>
            </ControlTemplate></Thumb.Template></Thumb>
          </Track.Thumb>
        </Track>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- the setup's progress: a glass card the liquid fills, its front a moving wave (WAVEFILL / WAVELINE are drawn in
         code, and moved from code: a storyboard started by the template itself ends the whole process) -->
    <Style x:Key="Liquid" TargetType="ProgressBar">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ProgressBar">
        <Grid>
          <Border x:Name="PART_Track" CornerRadius="18" Background="{StaticResource GlassFill}" BorderBrush="{StaticResource GlassRim}" BorderThickness="1"/>
          <Grid x:Name="PART_Indicator" HorizontalAlignment="Left">
            <Rectangle Margin="0,0,6,0">
              <Rectangle.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#0578C6F0" Offset="0"/><GradientStop Color="#3378C6F0" Offset="1"/></LinearGradientBrush></Rectangle.Fill>
            </Rectangle>
            <Canvas Width="12" HorizontalAlignment="Right" Margin="0,0,-6,0" ClipToBounds="True">
              <Canvas x:Name="Wave">
                <Path Data="WAVEFILL" Fill="#3378C6F0"/>
                <Path Data="WAVELINE" Stroke="#78C6F0" StrokeThickness="2">
                  <Path.Effect><DropShadowEffect Color="#78C6F0" BlurRadius="10" ShadowDepth="0" Opacity="0.85"/></Path.Effect>
                </Path>
              </Canvas>
            </Canvas>
          </Grid>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- a thin bar: the sidebar's setup badge, the display page's steps -->
    <Style x:Key="Thin" TargetType="ProgressBar">
      <Setter Property="Height" Value="3"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ProgressBar">
        <Grid>
          <Border x:Name="PART_Track" CornerRadius="1.5" Background="#26FFFFFF"/>
          <Border x:Name="PART_Indicator" CornerRadius="1.5" Background="#78C6F0" HorizontalAlignment="Left"/>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Disclosure" TargetType="Expander">
      <Setter Property="Foreground" Value="#A0A6AD"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Expander">
        <DockPanel>
          <ToggleButton DockPanel.Dock="Top" HorizontalAlignment="Left" Cursor="Hand" FocusVisualStyle="{x:Null}" Foreground="{TemplateBinding Foreground}"
                        Content="{TemplateBinding Header}" IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
            <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
              <Border x:Name="b" Background="Transparent" CornerRadius="14" Padding="8,4,12,4" Margin="-8,0,0,0">
                <StackPanel Orientation="Horizontal">
                  <Path x:Name="chev" Data="M 0,0 L 4,4 L 0,8" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                        Width="8" Height="8" VerticalAlignment="Center" Margin="2,1,8,0" RenderTransformOrigin="0.3,0.5">
                    <Path.RenderTransform><RotateTransform Angle="0"/></Path.RenderTransform>
                  </Path>
                  <ContentPresenter VerticalAlignment="Center"/>
                </StackPanel>
              </Border>
              <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#14FFFFFF"/><Setter Property="Foreground" Value="#ECEEF0"/></Trigger>
                <Trigger Property="IsChecked" Value="True"><Setter TargetName="chev" Property="RenderTransform"><Setter.Value><RotateTransform Angle="90"/></Setter.Value></Setter></Trigger>
              </ControlTemplate.Triggers>
            </ControlTemplate></ToggleButton.Template>
          </ToggleButton>
          <ContentPresenter x:Name="body" Visibility="Collapsed"/>
        </DockPanel>
        <ControlTemplate.Triggers><Trigger Property="IsExpanded" Value="True"><Setter TargetName="body" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <!-- a list the logs page picks from: plain rows, the picked one a glass pill -->
    <Style x:Key="PickList" TargetType="ListBox">
      <Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Foreground" Value="#ECEEF0"/>
      <Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Disabled"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,0,3"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="b" CornerRadius="12" Padding="12,8" Background="Transparent" BorderBrush="Transparent" BorderThickness="1">
          <ContentPresenter/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#12FFFFFF"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource GlassFill}"/><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource GlassRim}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
        <Track x:Name="PART_Track" IsDirectionReversed="True">
          <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#33FFFFFF" CornerRadius="3" Margin="2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
        </Track>
      </ControlTemplate></Setter.Value></Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical"><Setter Property="Width" Value="10"/></Trigger>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Height" Value="10"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track">
              <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#33FFFFFF" CornerRadius="3" Margin="2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
            </Track>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="RimGo" TargetType="Button">
      <Setter Property="Foreground" Value="#E3F4FC"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontSize" Value="14"/>
      <Setter Property="Height" Value="42"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Grid x:Name="root" Background="Transparent">
          <Border x:Name="RimGlow" Margin="2" Opacity="0.35" IsHitTestVisible="False"><Border.Effect><BlurEffect Radius="30"/></Border.Effect></Border>
          <Border x:Name="inner" CornerRadius="21" Margin="1.6">
            <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#252A2E" Offset="0"/><GradientStop Color="#16181B" Offset="0.55"/><GradientStop Color="#101113" Offset="1"/></LinearGradientBrush></Border.Background>
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="22,0"/>
          </Border>
          <Border x:Name="RimEdge" IsHitTestVisible="False"/>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="RimGlow" Property="Opacity" Value="0.6"/><Setter Property="Foreground" Value="#E3F4FC"/>
            <Setter TargetName="inner" Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#1B2226" Offset="0"/><GradientStop Color="#0F1417" Offset="1"/></LinearGradientBrush></Setter.Value></Setter></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="root" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>

  <Grid Background="#0E0F11" ClipToBounds="True">
    <Grid.RowDefinitions><RowDefinition Height="46"/><RowDefinition/></Grid.RowDefinitions>

    <!-- what the glass sits on: ice dust drifting on near-black (Initialize-Dust fills it) -->
    <Canvas x:Name="BgDust" Grid.RowSpan="2" IsHitTestVisible="False" ClipToBounds="True"/>

    <Border x:Name="TitleBar" Background="Transparent">
      <Grid>
        <DockPanel LastChildFill="False">
          <StackPanel x:Name="TitleLeft" Orientation="Horizontal" VerticalAlignment="Center" Margin="22,0,0,0" DockPanel.Dock="Left">
            <Border x:Name="TitleMark" Width="9" Height="9" CornerRadius="2" Background="#78C6F0" Margin="0,0,11,0"/>
            <TextBlock x:Name="TitleText" Text="cullewie's apps" FontSize="13.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="0,0,8,0">
            <Button x:Name="MinBtn" Style="{StaticResource Flat}" Content="—"/>
            <Button x:Name="CloseBtn" Style="{StaticResource Flat}" Content="✕"/>
          </StackPanel>
        </DockPanel>
      </Grid>
    </Border>

    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions><ColumnDefinition x:Name="SideCol" Width="214"/><ColumnDefinition/></Grid.ColumnDefinitions>

      <!-- the sidebar -->
      <DockPanel x:Name="Sidebar" Margin="14,4,8,18">
        <StackPanel DockPanel.Dock="Bottom">
          <Border x:Name="SetupBadge" Style="{StaticResource Glass}" CornerRadius="14" Padding="13,10,13,11" Cursor="Hand" Visibility="Collapsed" Margin="0,0,0,10">
            <StackPanel>
              <DockPanel>
                <TextBlock x:Name="SetupBadgePct" DockPanel.Dock="Right" Text="%0" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#78C6F0"/>
                <TextBlock x:Name="SetupBadgeText" Text="Kurulum sürüyor" FontSize="12" Foreground="#E3E6E9"/>
              </DockPanel>
              <ProgressBar x:Name="SetupBadgeBar" Style="{StaticResource Thin}" Minimum="0" Maximum="100" Value="0" Margin="0,8,0,0"/>
            </StackPanel>
          </Border>
          <TextBlock x:Name="VersionText" Text="" FontSize="11" Foreground="#5E646B" Margin="14,0,0,0"/>
        </StackPanel>
        <StackPanel>
          <RadioButton x:Name="NavKurulum" Style="{StaticResource Nav}" Content="Kurulum" Tag="M 9,2.5 V 11 M 5.5,7.8 L 9,11.3 L 12.5,7.8 M 3,12.5 V 15.5 H 15 V 12.5"/>
          <RadioButton x:Name="NavSistem" Style="{StaticResource Nav}" Content="Sistem" Tag="M 2.5,3 H 15.5 V 12 H 2.5 Z M 6.5,15.5 H 11.5 M 9,12 V 15.5"/>
          <RadioButton x:Name="NavEkran" Style="{StaticResource Nav}" Content="Ekran" Tag="M 5.5,9 A 3.5,3.5 0 1 0 12.5,9 A 3.5,3.5 0 1 0 5.5,9 Z M 9,1.5 V 3 M 9,15 V 16.5 M 1.5,9 H 3 M 15,9 H 16.5 M 3.7,3.7 L 4.8,4.8 M 13.2,13.2 L 14.3,14.3 M 3.7,14.3 L 4.8,13.2 M 13.2,4.8 L 14.3,3.7"/>
          <RadioButton x:Name="NavKayitlar" Style="{StaticResource Nav}" Content="Kayıtlar" Tag="M 4,2 H 11 L 14.5,5.5 V 16 H 4 Z M 11,2 V 5.5 H 14.5 M 6.5,9 H 12 M 6.5,12 H 12"/>
        </StackPanel>
      </DockPanel>

      <Grid Grid.Column="1">
        <!-- page: Kurulum: a wizard (welcome, checks, this PC and the mode, one step at a time, the summary) -->
        <Grid x:Name="PageKurulum" Margin="8,0,26,18">

          <!-- welcome: page 1 the app, page 2 the checks before anything starts -->
          <Grid x:Name="WelcomeScreen">
            <Grid.RowDefinitions><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <StackPanel x:Name="WelcomeP1" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="0,0,0,10">
              <Grid x:Name="WelcomeLogo" Width="112" Height="112" HorizontalAlignment="Center"/>
              <TextBlock Text="cullewie's apps" FontSize="30" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" HorizontalAlignment="Center" Margin="0,26,0,10"/>
              <TextBlock x:Name="WelcomeSub" Width="470" FontSize="14" Foreground="#A0A6AD" TextWrapping="Wrap" TextAlignment="Center" HorizontalAlignment="Center" LineHeight="21"
                         Text="Windows güncellemelerini ve gerekli uygulamaları kurar, ekran kartı sürücüsünü yeniler. Oyun için güç ve sistem ayarlarını düzenler."/>
              <Button x:Name="WelcomeGo" Style="{StaticResource RimGo}" Content="Başla" HorizontalAlignment="Center" Margin="0,30,0,0" MinWidth="150"/>
            </StackPanel>
            <DockPanel x:Name="WelcomeP2" Visibility="Collapsed" Margin="40,10,40,0">
              <StackPanel DockPanel.Dock="Top" Margin="0,50,0,24" HorizontalAlignment="Center">
                <TextBlock Text="Başlamadan önce" Style="{StaticResource PageTitle}" HorizontalAlignment="Center"/>
                <TextBlock Text="Kurulum bu kontroller bitince başlar. Bir sorun varsa burada görürsün." Style="{StaticResource PageSub}" HorizontalAlignment="Center"/>
              </StackPanel>
              <Border Style="{StaticResource Glass}" Padding="0" VerticalAlignment="Top" Width="640" CornerRadius="14"><StackPanel x:Name="CheckRows"/></Border>
            </DockPanel>
            <Grid Grid.Row="1" Margin="40,0,40,4" Height="44">
              <Button x:Name="WelcomeBack" Style="{StaticResource Soft}" Content="Geri" VerticalAlignment="Center" HorizontalAlignment="Left" Visibility="Hidden"/>
              <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
                <Border x:Name="Dot1" Width="18" Height="6" CornerRadius="3" Background="#78C6F0" Margin="4,0"/>
                <Border x:Name="Dot2" Width="6" Height="6" CornerRadius="3" Background="#33FFFFFF" Margin="4,0"/>
              </StackPanel>
              <Button x:Name="WelcomeNext" Style="{StaticResource RimGo}" Content="Devam" HorizontalAlignment="Right" Visibility="Hidden"/>
            </Grid>
          </Grid>

          <!-- this PC and the mode -->
          <Grid x:Name="ModeScreen" Visibility="Collapsed" Margin="18,0,18,0">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <StackPanel Margin="2,0,0,14">
              <TextBlock Text="Bilgisayarın" Style="{StaticResource PageTitle}"/>
              <TextBlock Text="Kurulum bu donanıma göre ayarlanır. Bir mod seç ve Başlat'a bas; gerisi kendiliğinden ilerler." Style="{StaticResource PageSub}"/>
              <TextBlock x:Name="LastRunNote" FontSize="12" Foreground="#7A8087" Margin="0,6,0,0" Visibility="Collapsed"/>
            </StackPanel>
            <UniformGrid x:Name="Specs" Grid.Row="1" Columns="3" Margin="-5,0,-5,6"/>
            <TextBlock Grid.Row="2" Text="MOD" Style="{StaticResource Section}" Margin="2,10,0,6"/>
            <UniformGrid Grid.Row="3" Rows="1" Columns="4" Margin="-6,0,-6,10" VerticalAlignment="Top">
              <RadioButton x:Name="ModeAllIn" Style="{StaticResource Card}" IsChecked="True">
                <StackPanel><StackPanel Orientation="Horizontal" Height="40" Margin="0,0,0,10"><Border Width="36" Height="36" CornerRadius="9" BorderBrush="#1AFFFFFF" BorderThickness="1" Margin="0,0,6,0"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2A2B2F" Offset="0"/><GradientStop Color="#121315" Offset="1"/></LinearGradientBrush></Border.Background><Viewbox><Canvas Width="96" Height="96"><Path Fill="#78C6F0" Data="M8,16 L78.9,16 L22.4,42.6 Z M81.5,28 L48,90 L28.1,53.2 Z"><Path.RenderTransform><TransformGroup><TranslateTransform X="-44.75" Y="-53"/><ScaleTransform ScaleX="0.66" ScaleY="0.66"/><TranslateTransform X="48" Y="50"/></TransformGroup></Path.RenderTransform></Path><Path Fill="#1E1F22" Data="M28,28 L68,28 L48,63 Z"><Path.RenderTransform><TransformGroup><TranslateTransform X="-44.75" Y="-53"/><ScaleTransform ScaleX="0.66" ScaleY="0.66"/><TranslateTransform X="48" Y="50"/></TransformGroup></Path.RenderTransform></Path></Canvas></Viewbox></Border></StackPanel><TextBlock Text="All-in" Style="{StaticResource CardTitle}"/>
                  <TextBlock Style="{StaticResource CardText}" Text="Store ve Xbox kaldırılır, Windows güncellemeleri kapanır."/></StackPanel>
              </RadioButton>
              <RadioButton x:Name="ModeXbox" Style="{StaticResource Card}">
                <StackPanel><StackPanel Orientation="Horizontal" Height="40" Margin="0,0,0,10"><Border Width="36" Height="36" CornerRadius="9" BorderBrush="#1AFFFFFF" BorderThickness="1" Margin="0,0,6,0"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2A2B2F" Offset="0"/><GradientStop Color="#121315" Offset="1"/></LinearGradientBrush></Border.Background><Viewbox><Canvas Width="96" Height="96"><Ellipse Canvas.Left="22" Canvas.Top="22" Width="52" Height="52" Fill="#78C6F0"/><Path Stroke="#1C1D20" StrokeThickness="6.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Data="M33,29 C43,35 52,45 63,66 M63,29 C53,35 44,45 33,66"/></Canvas></Viewbox></Border><Border Width="36" Height="36" CornerRadius="9" BorderBrush="#1AFFFFFF" BorderThickness="1" Margin="0,0,6,0"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2A2B2F" Offset="0"/><GradientStop Color="#121315" Offset="1"/></LinearGradientBrush></Border.Background><Viewbox><Canvas Width="96" Height="96"><Path Stroke="#78C6F0" StrokeThickness="4" Data="M38,34 V30 A10,10 0 0 1 58,30 V34"/><Rectangle Canvas.Left="22" Canvas.Top="33" Width="52" Height="41" RadiusX="6" RadiusY="6" Fill="#78C6F0"/><Path Fill="#1C1D20" Data="M37,42 h10 v10 h-10 Z M49,42 h10 v10 h-10 Z M37,54 h10 v10 h-10 Z M49,54 h10 v10 h-10 Z"/></Canvas></Viewbox></Border></StackPanel><TextBlock Text="Xbox &amp; Store" Style="{StaticResource CardTitle}"/>
                  <TextBlock Style="{StaticResource CardText}" Text="All-in ile aynı; Store, Xbox ve Game Pass çalışır. Windows Update yalnızca aylık güncellemeyi alır."/></StackPanel>
              </RadioButton>
              <RadioButton x:Name="ModeStore" Style="{StaticResource Card}">
                <StackPanel><StackPanel Orientation="Horizontal" Height="40" Margin="0,0,0,10"><Border Width="36" Height="36" CornerRadius="9" BorderBrush="#1AFFFFFF" BorderThickness="1" Margin="0,0,6,0"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2A2B2F" Offset="0"/><GradientStop Color="#121315" Offset="1"/></LinearGradientBrush></Border.Background><Viewbox><Canvas Width="96" Height="96"><Path Stroke="#78C6F0" StrokeThickness="4" Data="M38,34 V30 A10,10 0 0 1 58,30 V34"/><Rectangle Canvas.Left="22" Canvas.Top="33" Width="52" Height="41" RadiusX="6" RadiusY="6" Fill="#78C6F0"/><Path Fill="#1C1D20" Data="M37,42 h10 v10 h-10 Z M49,42 h10 v10 h-10 Z M37,54 h10 v10 h-10 Z M49,54 h10 v10 h-10 Z"/></Canvas></Viewbox></Border></StackPanel><TextBlock Text="Only Store" Style="{StaticResource CardTitle}"/>
                  <TextBlock Style="{StaticResource CardText}" Text="All-in ile aynı; yalnızca Microsoft Store çalışır. Xbox kaldırılır."/></StackPanel>
              </RadioButton>
              <RadioButton x:Name="ModeVanilla" Style="{StaticResource Card}">
                <StackPanel><StackPanel Orientation="Horizontal" Height="40" Margin="0,0,0,10"><Border Width="36" Height="36" CornerRadius="9" BorderBrush="#1AFFFFFF" BorderThickness="1" Margin="0,0,6,0"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2A2B2F" Offset="0"/><GradientStop Color="#121315" Offset="1"/></LinearGradientBrush></Border.Background><Viewbox><Canvas Width="96" Height="96"><Path Fill="#78C6F0" Data="M25.5,24 H45.5 A1.5,1.5 0 0 1 47,25.5 V45.5 A1.5,1.5 0 0 1 45.5,47 H25.5 A1.5,1.5 0 0 1 24,45.5 V25.5 A1.5,1.5 0 0 1 25.5,24 Z"/><Path Fill="#78C6F0" Data="M25.5,24 H45.5 A1.5,1.5 0 0 1 47,25.5 V45.5 A1.5,1.5 0 0 1 45.5,47 H25.5 A1.5,1.5 0 0 1 24,45.5 V25.5 A1.5,1.5 0 0 1 25.5,24 Z" Canvas.Left="25"/><Path Fill="#78C6F0" Data="M25.5,24 H45.5 A1.5,1.5 0 0 1 47,25.5 V45.5 A1.5,1.5 0 0 1 45.5,47 H25.5 A1.5,1.5 0 0 1 24,45.5 V25.5 A1.5,1.5 0 0 1 25.5,24 Z" Canvas.Top="25"/><Path Fill="#78C6F0" Data="M25.5,24 H45.5 A1.5,1.5 0 0 1 47,25.5 V45.5 A1.5,1.5 0 0 1 45.5,47 H25.5 A1.5,1.5 0 0 1 24,45.5 V25.5 A1.5,1.5 0 0 1 25.5,24 Z" Canvas.Left="25" Canvas.Top="25"/></Canvas></Viewbox></Border></StackPanel><TextBlock Text="Vanilla Mode" Style="{StaticResource CardTitle}"/>
                  <TextBlock Style="{StaticResource CardText}" Text="Yapılan Windows değişikliklerini geri alır. Ekran kartı sürücüsü kalır."/></StackPanel>
              </RadioButton>
            </UniformGrid>
            <Border Grid.Row="4" Style="{StaticResource Glass}" CornerRadius="20" Padding="20,10,10,10">
              <DockPanel LastChildFill="True">
                <Button x:Name="StartBtn" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="20,0,0,0" Style="{StaticResource RimGo}" Content="Başlat" MinWidth="130"/>
                <TextBlock x:Name="ModeNote" VerticalAlignment="Center" TextWrapping="Wrap" FontSize="12.5" Foreground="#B4B9BE"
                           Text="Önce bekleyen Windows güncellemeleri kurulur. Sonra bilgisayar 3 kez yeniden başlar; her açılışta bu pencere kaldığı yerden devam eder."/>
              </DockPanel>
            </Border>
          </Grid>

          <!-- the setup: one card for the step running now, the steps under it -->
          <Grid x:Name="ProgressScreen" Visibility="Collapsed" Margin="18,0,18,0">
            <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="1.25*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <Grid x:Name="ActiveWrap" Grid.Row="1" Height="212">
              <Border x:Name="ActiveGlow" Margin="2" Opacity="0.32" IsHitTestVisible="False"><Border.Effect><BlurEffect Radius="36"/></Border.Effect></Border>
              <Border x:Name="ActiveCard" CornerRadius="18" Margin="1.2" ClipToBounds="True">
                <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#1D1E21" Offset="0"/><GradientStop Color="#17181B" Offset="1"/></LinearGradientBrush></Border.Background>
              <Grid>
              <Border CornerRadius="18" IsHitTestVisible="False">
                <Border.Background><RadialGradientBrush Center="0,0" GradientOrigin="0,0" RadiusX="0.65" RadiusY="1.2"><GradientStop Color="#1278C6F0" Offset="0"/><GradientStop Color="#0078C6F0" Offset="1"/></RadialGradientBrush></Border.Background>
              </Border>
              <StackPanel Margin="24,20,24,20">
                <DockPanel>
                  <TextBlock x:Name="StepNum" DockPanel.Dock="Right" Visibility="Collapsed" Text="" FontSize="11.5" FontFamily="Cascadia Mono, Consolas" Foreground="#8A9097" VerticalAlignment="Center"/>
                  <TextBlock x:Name="ModeTitle" Text="" FontSize="12" Foreground="#78C6F0" FontWeight="SemiBold" VerticalAlignment="Center"/>
                </DockPanel>
                <DockPanel Margin="0,14,0,0">
                  <Grid x:Name="StepTile" DockPanel.Dock="Left" Width="66" Height="66" VerticalAlignment="Center"/>
                  <TextBlock x:Name="Percent" DockPanel.Dock="Right" Text="%0" FontSize="54" FontWeight="Light" FontFamily="Segoe UI Variable Display, Segoe UI" VerticalAlignment="Center" Margin="16,0,0,0"/>
                  <StackPanel VerticalAlignment="Center" Margin="20,0,0,0">
                    <TextBlock x:Name="Current" Text="Başlatılıyor…" FontSize="26" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextTrimming="CharacterEllipsis"/>
                    <TextBlock x:Name="CurrentSub" Text="" FontSize="13.5" Foreground="#9AA0A6" TextWrapping="Wrap" Margin="0,6,0,0"/>
                  </StackPanel>
                </DockPanel>
                <StackPanel Orientation="Horizontal" Margin="0,16,0,0">
                  <Border x:Name="Pill" CornerRadius="15" Height="30" Padding="10,0,14,0" Background="#0F78C6F0" BorderBrush="#2978C6F0" BorderThickness="1">
                    <StackPanel Orientation="Horizontal">
                      <Ellipse x:Name="PillDot" Visibility="Collapsed"/>
                      <UniformGrid x:Name="PillDots" Columns="5" Rows="3" Width="28" Height="16" VerticalAlignment="Center"/>
                      <TextBlock x:Name="PillText" Text="Çalışıyor" FontSize="12.5" FontWeight="SemiBold" Margin="10,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                  </Border>
                  <Border x:Name="RestartChip" CornerRadius="15" Padding="12,6" Background="#0AFFFFFF" BorderBrush="#14FFFFFF" BorderThickness="1" Margin="10,0,0,0" Visibility="Collapsed">
                    <TextBlock x:Name="RestartInfo" FontSize="12" Foreground="#A9AFB5" Text=""/>
                  </Border>
                </StackPanel>
                <ProgressBar x:Name="Bar" Minimum="0" Maximum="100" Value="0" Height="3" Margin="0,16,0,0">
                  <ProgressBar.Template><ControlTemplate TargetType="ProgressBar"><Grid>
                    <Border x:Name="PART_Track" CornerRadius="1.5" Background="#0FFFFFFF"/>
                    <Border x:Name="PART_Indicator" HorizontalAlignment="Left" CornerRadius="1.5">
                      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#199ADD" Offset="0"/><GradientStop Color="#78C6F0" Offset="0.5"/><GradientStop Color="#D9EEFB" Offset="1"/></LinearGradientBrush></Border.Background>
                      <Border.Effect><DropShadowEffect Color="#78C6F0" BlurRadius="10" ShadowDepth="0" Opacity="0.6"/></Border.Effect>
                    </Border>
                  </Grid></ControlTemplate></ProgressBar.Template>
                </ProgressBar>
              </StackPanel>
              </Grid>
              </Border>
              <Border x:Name="ActiveEdge" IsHitTestVisible="False"/>
            </Grid>
            <StackPanel Grid.Row="2" Margin="0,12,0,0">
              <UniformGrid x:Name="Pips" Rows="1" Margin="0,12,0,10" Visibility="Collapsed"/>
              <Border x:Name="Banner" Background="#2EE05A4F" BorderBrush="#73E05A4F" BorderThickness="1" CornerRadius="16" Padding="14,10,8,10" Margin="0,0,0,10" Visibility="Collapsed">
                <DockPanel>
                  <Path DockPanel.Dock="Left" Data="M 3,3 L 11,11 M 11,3 L 3,11" Stroke="#FF7A6E" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                        Width="14" Height="14" VerticalAlignment="Top" Margin="0,2,10,0"/>
                  <Button x:Name="OpenLogBtn" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Kayıtlarda aç" Foreground="#ECEEF0" VerticalAlignment="Center" Margin="10,0,0,0"/>
                  <TextBlock x:Name="BannerText" Text="" FontSize="12.5" TextWrapping="Wrap" VerticalAlignment="Center" Foreground="#F4DAD7"/>
                </DockPanel>
              </Border>
            </StackPanel>
            <Grid Grid.Row="3">
              <Border x:Name="StepCard" Style="{StaticResource Glass}" Padding="18,12,18,6" Visibility="Collapsed">
                <ScrollViewer VerticalScrollBarVisibility="Auto"><UniformGrid x:Name="StepGrid" Columns="2" VerticalAlignment="Top"/></ScrollViewer>
              </Border>
              <Border x:Name="LogBox" Background="#C70A0B0D" BorderBrush="#1AFFFFFF" BorderThickness="1" CornerRadius="16" Padding="14,10" Visibility="Collapsed">
                <DockPanel>
                  <DockPanel DockPanel.Dock="Top" Margin="0,0,0,8">
                    <Button x:Name="OpenFolderBtn" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Klasörü aç" FontSize="12"/>
                    <Button x:Name="CopyLogBtn" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="Kopyala" FontSize="12"/>
                    <Ellipse Width="7" Height="7" Fill="#78C6F0" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBlock x:Name="LogPath" VerticalAlignment="Center" FontSize="11.5" FontFamily="Cascadia Mono, Consolas" Foreground="#7A8087" Text="" TextTrimming="CharacterEllipsis"/>
                  </DockPanel>
                  <TextBox x:Name="Log" Background="Transparent" BorderThickness="0" Foreground="#B4BAC0" FontFamily="Cascadia Mono, Consolas" FontSize="12"
                           IsReadOnly="True" TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" CaretBrush="Transparent">
                    <TextBox.Resources><SolidColorBrush x:Key="{x:Static SystemColors.ControlBrushKey}" Color="Transparent"/></TextBox.Resources>
                  </TextBox>
                </DockPanel>
              </Border>
            </Grid>
            <DockPanel Grid.Row="5" Margin="0,10,0,14" LastChildFill="False">
              <Button x:Name="MoreBtn" DockPanel.Dock="Left" Style="{StaticResource Ghost}" Content="Ayrıntıları göster" FontSize="12.5" Visibility="Collapsed"/>
              <Button x:Name="RestartBtn" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="Şimdi yeniden başlat" Visibility="Collapsed"/>
            </DockPanel>
          </Grid>

          <!-- the end: the finish mark, the last question (colour vibrance), what changed -->
          <Grid x:Name="DoneScreen" Visibility="Collapsed" Margin="18,0,18,0">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
            <DockPanel Margin="0,2,0,14">
              <Grid x:Name="DoneMark" DockPanel.Dock="Left" Width="54" Height="54" VerticalAlignment="Center"/>
              <Button x:Name="XLink" DockPanel.Dock="Right" Cursor="Hand" VerticalAlignment="Center" FocusVisualStyle="{x:Null}" ToolTip="Soru ya da sorun için">
                <Button.Template><ControlTemplate TargetType="Button">
                  <Border x:Name="b" CornerRadius="9" ClipToBounds="True" Background="#1E4E63" BorderBrush="#14FFFFFF" BorderThickness="1">
                    <Border.Effect><DropShadowEffect Color="Black" BlurRadius="10" ShadowDepth="3" Direction="270" Opacity="0.45"/></Border.Effect>
                    <Grid>
                      <Border x:Name="XShade" CornerRadius="9">
                        <Border.Background>
                          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                            <GradientStop Color="#236679" Offset="0"/><GradientStop Color="#52ACCA" Offset="0.55"/><GradientStop Color="#0D2025" Offset="1"/>
                          </LinearGradientBrush>
                        </Border.Background>
                      </Border>
                      <Border CornerRadius="9" Background="#6B040810"/>
                      <ContentPresenter Margin="11.17,8.5,13,7.5"/>
                    </Grid>
                  </Border>
                  <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger></ControlTemplate.Triggers>
                </ControlTemplate></Button.Template>
                <StackPanel Orientation="Horizontal">
                  <Path Data="M17.8 3h3.1l-6.8 7.7L22 21h-6.2l-4.9-6.4L5.3 21H2.2l7.3-8.3L2 3h6.4l4.4 5.8L17.8 3Zm-1.1 16.2h1.7L7.4 4.7H5.6l11.1 14.5Z"
                        Fill="White" Width="14.67" Height="14.67" Stretch="Uniform" VerticalAlignment="Center" Margin="0,0,8,0"/>
                  <TextBlock Text="cullewie" Foreground="White" FontWeight="Bold" FontSize="13" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <StackPanel VerticalAlignment="Center" Margin="16,0,0,0">
                <TextBlock x:Name="DoneTitle" Text="Kurulum tamamlandı" Style="{StaticResource PageTitle}"/>
                <TextBlock x:Name="DoneSub" Text="Son bir ayar kaldı: ekran renklerinin canlılığı." Style="{StaticResource PageSub}"/>
              </StackPanel>
            </DockPanel>
            <Border Grid.Row="1" x:Name="VibranceCard" Style="{StaticResource Glass}" Padding="16,12" Margin="0,0,0,12">
              <DockPanel>
                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center" Margin="14,0,0,0">
                  <Button x:Name="SkipBtn" Style="{StaticResource Ghost}" Content="Atla, dokunma" Margin="0,0,8,0"/>
                  <Button x:Name="ApplyBtn" Style="{StaticResource RimGo}" Content="Uygula"/>
                </StackPanel>
                <StackPanel x:Name="VibrancePanel">
                  <Border Height="40" CornerRadius="20" Background="{StaticResource GlassFill}" BorderBrush="{StaticResource GlassRim}" BorderThickness="1">
                    <Grid x:Name="VibranceRow">
                      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                      <Grid>
                        <Slider x:Name="Vibrance" Style="{StaticResource RowSlider}" Minimum="50" Maximum="100" Value="50" IsSnapToTickEnabled="True" TickFrequency="1" SmallChange="1" LargeChange="10"/>
                        <TextBlock x:Name="VibranceLabel" Text="Dijital canlılık" Margin="18,0,0,0" VerticalAlignment="Center" Foreground="#E3E6E9" IsHitTestVisible="False"/>
                      </Grid>
                      <Border Grid.Column="1" BorderBrush="#1FFFFFFF" BorderThickness="1,0,0,0" Padding="4,0,8,0">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                          <RepeatButton x:Name="VibMinus" Style="{StaticResource Step}" Content="−"/>
                          <TextBlock x:Name="VibranceValue" Text="%50" Width="52" TextAlignment="Center" VerticalAlignment="Center" FontFamily="Cascadia Mono, Consolas" FontSize="12.5"/>
                          <RepeatButton x:Name="VibPlus" Style="{StaticResource Step}" Content="+"/>
                        </StackPanel>
                      </Border>
                    </Grid>
                  </Border>
                  <TextBlock x:Name="VibranceHint" Text="− / +, tekerlek ya da sürükle" FontSize="11.5" Foreground="#7A8087" Margin="18,6,0,0"/>
                </StackPanel>
              </DockPanel>
            </Border>
            <DockPanel Grid.Row="2">
              <TextBlock x:Name="DoneNote" DockPanel.Dock="Bottom" Text="" FontSize="12.5" Foreground="#A0A6AD" HorizontalAlignment="Center" Margin="0,8,0,0" TextWrapping="Wrap" TextAlignment="Center"/>
              <ScrollViewer VerticalScrollBarVisibility="Auto"><UniformGrid x:Name="Groups" Columns="3" VerticalAlignment="Top" Margin="-5,0,-5,0"/></ScrollViewer>
            </DockPanel>
          </Grid>
        </Grid>



<!--PAGES-->
      </Grid>

      <!-- a short note after an action, over every page -->
      <Border x:Name="Toast" Grid.ColumnSpan="2" VerticalAlignment="Bottom" HorizontalAlignment="Center" Margin="214,0,0,84"
              CornerRadius="17" Background="#F2232529" BorderBrush="{StaticResource GlassRim}" BorderThickness="1" Padding="14,7,16,7" Visibility="Collapsed" IsHitTestVisible="False">
        <StackPanel Orientation="Horizontal">
          <Path x:Name="ToastIcon" Data="M 2,7.5 L 5.5,11 L 12,3.5" Stroke="#78C6F0" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Width="14" Height="14" VerticalAlignment="Center"/>
          <TextBlock x:Name="ToastText" Margin="8,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# the liquid's front: a wave 36 high, repeated far enough for the card (it moves up one wave and starts again)
$waveLine = 'M 6,0'
for ($y = 0; $y -lt 504; $y += 36) { $waveLine += [string]::Format($inv, ' Q 11,{0} 6,{1} Q 1,{2} 6,{3}', $y + 9, $y + 18, $y + 27, $y + 36) }
$xaml = $xaml.Replace('WAVEFILL', 'M 0,0 L ' + $waveLine.Substring(2) + ' L 0,504 Z').Replace('WAVELINE', $waveLine)
$xaml = $xaml.Replace('<!--PAGES-->', ($script:PageXaml.Values -join "`n"))
$win = [Windows.Markup.XamlReader]::Parse($xaml)
# every named element, by its name (names inside templates are not found and are left out)
$ui = @{}
foreach ($m in [regex]::Matches($xaml, 'x:Name="([A-Za-z][A-Za-z0-9_]*)"')) {
    $n = $m.Groups[1].Value
    if (-not $ui.ContainsKey($n)) { $el = $win.FindName($n); if ($el) { $ui[$n] = $el } }
}

# ---------- shared ----------
$conv = [Windows.Media.BrushConverter]::new()
function Br([string]$c) { [Windows.Media.Brush]$conv.ConvertFrom($c) }
function Th([double]$l, [double]$t, [double]$r, [double]$b) { New-Object Windows.Thickness $l, $t, $r, $b }
$brush = @{ Wait = Br '#6E747B'; Run = Br '#F2F3F4'; Pass = Br '#E3E6E9'; Fail = Br '#E05A4F'; Text = Br '#ECEEF0'; Dim = Br '#9AA0A6' }
# step labels: waiting dim, running bright, done quieter than running, failed red
$rowBrush = @{ Wait = Br '#6E747B'; Run = Br '#F2F3F4'; Pass = Br '#A9AFB5'; Fail = Br '#E05A4F' }
$script:yellow = Br '#78C6F0'; $script:red = Br '#E05A4F'
$yellow = $script:yellow
$mono = New-Object Windows.Media.FontFamily 'Cascadia Mono, Consolas'
# runs $Do once, a moment later: a page shows "Okunuyor…" first, then reads (the window would stay blank otherwise)
function Invoke-Later([scriptblock]$Do, [int]$Ms = 40) {
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds($Ms); $t.Tag = $Do
    $t.Add_Tick({ param($s, $e) $s.Stop(); try { & $s.Tag } catch { } })
    $t.Start()
}
# the mark in front of a step: an empty ring (waiting), a turning arc (running), a check (done), a cross (failed)
function New-StepIcon([string]$State) {
    $p = New-Object Windows.Shapes.Path
    $p.StrokeThickness = 1.8; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.Width = 14; $p.Height = 14
    switch ($State) {
        { $_ -in 'Pass', 'done' } { $p.Data = [Windows.Media.Geometry]::Parse('M 2,7.5 L 5.5,11 L 12,3.5'); $p.Stroke = $yellow }
        { $_ -in 'Fail', 'fail' } { $p.Data = [Windows.Media.Geometry]::Parse('M 3,3 L 11,11 M 11,3 L 3,11'); $p.Stroke = $script:red }
        { $_ -in 'Run', 'active' } {
            $p.Data = [Windows.Media.Geometry]::Parse('M 7,1.5 A 5.5,5.5 0 1 1 1.5,7'); $p.Stroke = $yellow
            $rt = New-Object Windows.Media.RotateTransform 0, 7, 7; $p.RenderTransform = $rt
            $a = New-Object Windows.Media.Animation.DoubleAnimation 0.0, 360.0, ([Windows.Duration][TimeSpan]::FromSeconds(0.9))
            $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            $rt.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $a)
        }
        { $_ -in 'Info' } { $p.Data = New-Object Windows.Media.EllipseGeometry (New-Object Windows.Point 7.0, 7.0), 2.0, 2.0; $p.Fill = Br '#8A9097'; $p.StrokeThickness = 0 }
        default { $p.Data = New-Object Windows.Media.EllipseGeometry (New-Object Windows.Point 7.0, 7.0), 5.5, 5.5; $p.Stroke = Br '#4A5057'; $p.StrokeThickness = 1.5 }
    }
    $p
}
# a small status pill: ok (green), warn (yellow), fail (red), run (yellow, brighter), info / part (grey)
function New-Chip([string]$Text, [string]$Kind = 'info') {
    $colors = @{ ok = @('#1F6FD08A', '#8FE0A8'); warn = @('#2478C6F0', '#B1DCF1'); run = @('#3378C6F0', '#B6E0F7'); fail = @('#29E05A4F', '#FF8F84'); info = @('#14FFFFFF', '#B4B9BE'); part = @('#14FFFFFF', '#B4B9BE') }
    $c = if ($colors.ContainsKey($Kind)) { $colors[$Kind] } else { $colors.info }
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = New-Object Windows.CornerRadius 10; $b.Padding = Th 9 2 9 3; $b.Background = Br $c[0]; $b.VerticalAlignment = 'Center'
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $Text; $t.FontSize = 11.5; $t.Foreground = Br $c[1]
    $b.Child = $t
    $b
}
function Show-Toast([string]$Text, [switch]$Bad) {
    $ui.ToastText.Text = $Text
    $ui.ToastIcon.Data = [Windows.Media.Geometry]::Parse($(if ($Bad) { 'M 3,3 L 11,11 M 11,3 L 3,11' } else { 'M 2,7.5 L 5.5,11 L 12,3.5' }))
    $ui.ToastIcon.Stroke = if ($Bad) { $script:red } else { $yellow }
    $ui.Toast.Visibility = 'Visible'
    $a = New-Object Windows.Media.Animation.DoubleAnimation 0.0, 1.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(180))
    $ui.Toast.BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
    if ($script:ToastTimer) { $script:ToastTimer.Stop() }
    $script:ToastTimer = New-Object Windows.Threading.DispatcherTimer; $script:ToastTimer.Interval = [TimeSpan]::FromMilliseconds(3000)
    $script:ToastTimer.Add_Tick({ $script:ToastTimer.Stop(); $ui.Toast.Visibility = 'Collapsed' }); $script:ToastTimer.Start()
}
# a running setup owns the PC: the pages that change something wait for it
function Test-SetupBusy { [bool]($script:Worker -and -not $script:Worker.HasExited) }
function Open-Folder([string]$Path) { if ($Path -and (Test-Path -LiteralPath $Path)) { Start-Process explorer.exe "`"$Path`"" } }

# ---------- pages ----------
$script:Entered = @{}
function Show-Page([string]$Name) {
    if ($script:Pages -notcontains $Name) { $Name = 'Kurulum' }
    foreach ($p in $script:Pages) { $ui["Page$p"].Visibility = if ($p -eq $Name) { 'Visible' } else { 'Collapsed' } }
    $script:CurrentPage = $Name
    $wizard = ($Name -eq 'Kurulum' -or $script:DoneDisplay) -and -not $script:AppMode
    $ui.Sidebar.Visibility = if ($wizard) { 'Collapsed' } else { 'Visible' }
    $ui.SideCol.Width = New-Object Windows.GridLength $(if ($wizard) { 0 } else { 214 })
    $ui.PageKurulum.Margin = if ($wizard) { Th 26 0 26 18 } else { Th 8 0 26 18 }
    $ui.PageEkran.Margin = if ($wizard) { Th 26 0 26 18 } else { Th 8 0 26 18 }
    if (-not $ui["Nav$Name"].IsChecked) { $script:Navigating = $true; $ui["Nav$Name"].IsChecked = $true; $script:Navigating = $false }
    $first = -not $script:Entered.ContainsKey($Name); $script:Entered[$Name] = $true
    $enter = Get-Command "Enter-$Name" -ErrorAction SilentlyContinue
    if ($enter) { try { & $enter -First:$first } catch { } }
}
foreach ($p in $script:Pages) {
    $ui["Nav$p"].Tag = [Windows.Media.Geometry]::Parse([string]$ui["Nav$p"].Tag)
    $ui["Nav$p"].Add_Checked({ param($s, $e) if (-not $script:Navigating) { Show-Page ($s.Name.Substring(3)) } })
}

# ---------- window frame ----------
# the liquid and the vibrance fill stay inside their rounded cards

$ui.VibranceRow.Add_SizeChanged({ param($s, $e) $s.Clip = New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect 0, 0, $s.ActualWidth, $s.ActualHeight), 20, 20 })
# the wave moves up one wave and starts again, for as long as the window is open
try {
    [void]$ui.Bar.ApplyTemplate()
    $waveMove = New-Object Windows.Media.TranslateTransform
    $ui.Bar.Template.FindName('Wave', $ui.Bar).RenderTransform = $waveMove
    $waveAnim = New-Object Windows.Media.Animation.DoubleAnimation 0.0, -36.0, ([Windows.Duration][TimeSpan]::FromSeconds(1.6))
    $waveAnim.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $waveMove.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $waveAnim)
}
catch { }
# dark title area and rounded corners (Windows 11)
$win.Add_SourceInitialized({
    try {
        $h = (New-Object Windows.Interop.WindowInteropHelper $win).Handle
        $v = 1; [void][Cullewie.Shell]::DwmSetWindowAttribute($h, 20, [ref]$v, 4)
        $v = 2; [void][Cullewie.Shell]::DwmSetWindowAttribute($h, 33, [ref]$v, 4)
    }
    catch { }
})

# the icon (title bar, taskbar, Alt+Tab, the Start menu entry): the logo tile (New-LogoBitmap, defined with the Kurulum page)
function New-AppIcon([int]$Size) { New-LogoBitmap $Size }
# the progress also shows on the taskbar button: green while it runs, red when a step fails
$win.TaskbarItemInfo = New-Object Windows.Shell.TaskbarItemInfo
# the release this window runs from (Releases\<id>), shown under the sidebar
$releaseLeaf = Split-Path $PSScriptRoot -Leaf
$script:InRelease = (Split-Path (Split-Path $PSScriptRoot -Parent) -Leaf) -eq 'Releases'
$ui.VersionText.Text = if ($script:InRelease) { "Sürüm $releaseLeaf" } else { 'Geliştirme kopyası' }

# the Start menu entry (cullewie), always for this release: it opens the Sistem page and asks for administrator rights
# (the toolkit's folder is readable only by administrators). Only from an installed release, never from a test copy
function Install-AppShortcut {
    if (-not $script:InRelease -or $Snapshot) { return }
    try {
        $iconDir = Join-Path $env:ProgramFiles 'cullewie'
        New-Item -ItemType Directory -Force -Path $iconDir | Out-Null
        $ico = Join-Path $iconDir 'cullewie.ico'
        # an .ico holding one 256 px PNG (Windows reads PNG frames in .ico files)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create((New-AppIcon 256)))
        $ms = New-Object IO.MemoryStream; $enc.Save($ms); $png = $ms.ToArray()
        $head = New-Object byte[] 22
        $head[2] = 1; $head[4] = 1; $head[10] = 1; $head[12] = 32
        [BitConverter]::GetBytes([int]$png.Length).CopyTo($head, 14); [BitConverter]::GetBytes([int]22).CopyTo($head, 18)
        [IO.File]::WriteAllBytes($ico, [byte[]]($head + $png))
        $lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\cullewie.lnk'
        $shell = New-Object -ComObject WScript.Shell
        $s = $shell.CreateShortcut($lnk)
        $s.TargetPath = $ps
        $s.Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Page Sistem"
        $s.IconLocation = "$ico,0"; $s.Description = 'cullewie'; $s.WindowStyle = 7
        $s.Save()
        # "Run as administrator" (the shell link's SLDF_RUNAS_USER flag)
        $bytes = [IO.File]::ReadAllBytes($lnk); $bytes[0x15] = $bytes[0x15] -bor 0x20; [IO.File]::WriteAllBytes($lnk, $bytes)
    }
    catch { }
}

$script:Icons = @{
    refresh = 'M 20 12 a 8 8 0 1 1 -2.6 -5.9 L 20 8.5 M 20 3.5 v 5 h -5'
    shield = 'M 12 3 l 7.5 3 v 5.5 c 0 4.6 -3.2 7.9 -7.5 9 -4.3 -1.1 -7.5 -4.4 -7.5 -9 V 6 z'
    power = 'M 12 3 v 8 M 6.6 6.6 a 7.5 7.5 0 1 0 10.8 0'
    trash = 'M 4 7 h 16 M 9.5 7 V 4.5 h 5 V 7 M 6 7 l 1 13 h 10 l 1 -13'
    wifi = 'M 2.5 9 a 14 14 0 0 1 19 0 M 5.5 12.5 a 9.5 9.5 0 0 1 13 0 M 8.7 16 a 5 5 0 0 1 6.6 0 M 11.1,19.3 A 0.9,0.9 0 1 0 12.9,19.3 A 0.9,0.9 0 1 0 11.1,19.3 Z'
    download = 'M 12 3.5 v 11 M 7.5 10.5 L 12 15 l 4.5 -4.5 M 4.5 20 h 15'
    sliders = 'M 4 6.5 h 9 M 17 6.5 h 3 M 4 12 h 3 M 11 12 h 9 M 4 17.5 h 11 M 19 17.5 h 1 M 13,6.5 A 2,2 0 1 0 17,6.5 A 2,2 0 1 0 13,6.5 Z M 7,12 A 2,2 0 1 0 11,12 A 2,2 0 1 0 7,12 Z M 15,17.5 A 2,2 0 1 0 19,17.5 A 2,2 0 1 0 15,17.5 Z'
    bolt = 'M 13 2.5 L 4.5 14 H 11 l -1 7.5 L 18.5 10 H 12 z'
    clock = 'M 3.5,12 A 8.5,8.5 0 1 0 20.5,12 A 8.5,8.5 0 1 0 3.5,12 Z M 12 7.5 V 12 l 3 2'
    gear = 'M 9,12 A 3,3 0 1 0 15,12 A 3,3 0 1 0 9,12 Z M 12 2.5 v 3 M 12 18.5 v 3 M 2.5 12 h 3 M 18.5 12 h 3 M 5.3 5.3 l 2.1 2.1 M 16.6 16.6 l 2.1 2.1 M 5.3 18.7 l 2.1 -2.1 M 16.6 7.4 l 2.1 -2.1'
    monitor = 'M 5,4 H 19 A 2,2 0 0 1 21,6 V 14 A 2,2 0 0 1 19,16 H 5 A 2,2 0 0 1 3,14 V 6 A 2,2 0 0 1 5,4 Z M 8.5 20 h 7 M 12 16 v 4'
    services = 'M 5.6,4 H 18.4 A 1.6,1.6 0 0 1 20,5.6 V 8.9 A 1.6,1.6 0 0 1 18.4,10.5 H 5.6 A 1.6,1.6 0 0 1 4,8.9 V 5.6 A 1.6,1.6 0 0 1 5.6,4 Z M 5.6,13.5 H 18.4 A 1.6,1.6 0 0 1 20,15.1 V 18.4 A 1.6,1.6 0 0 1 18.4,20 H 5.6 A 1.6,1.6 0 0 1 4,18.4 V 15.1 A 1.6,1.6 0 0 1 5.6,13.5 Z M 8 7.3 h .01 M 8 16.8 h .01'
    bag = 'M 5 8 h 14 l -1.2 12 H 6.2 z M 9 8 V 6.5 a 3 3 0 0 1 6 0 V 8'
    grid = 'M 5.6,4 H 9.4 A 1.6,1.6 0 0 1 11,5.6 V 9.4 A 1.6,1.6 0 0 1 9.4,11 H 5.6 A 1.6,1.6 0 0 1 4,9.4 V 5.6 A 1.6,1.6 0 0 1 5.6,4 Z M 14.6,4 H 18.4 A 1.6,1.6 0 0 1 20,5.6 V 9.4 A 1.6,1.6 0 0 1 18.4,11 H 14.6 A 1.6,1.6 0 0 1 13,9.4 V 5.6 A 1.6,1.6 0 0 1 14.6,4 Z M 5.6,13 H 9.4 A 1.6,1.6 0 0 1 11,14.6 V 18.4 A 1.6,1.6 0 0 1 9.4,20 H 5.6 A 1.6,1.6 0 0 1 4,18.4 V 14.6 A 1.6,1.6 0 0 1 5.6,13 Z M 14.6,13 H 18.4 A 1.6,1.6 0 0 1 20,14.6 V 18.4 A 1.6,1.6 0 0 1 18.4,20 H 14.6 A 1.6,1.6 0 0 1 13,18.4 V 14.6 A 1.6,1.6 0 0 1 14.6,13 Z'
    undo = 'M 9 14 L 4 9 l 5 -5 M 4 9 h 10.5 a 5 5 0 0 1 0 10 H 12'
    check = 'M 5 12 l 4.5 4.5 L 19 7'
    lock = 'M 7,11 H 17 A 2,2 0 0 1 19,13 V 18 A 2,2 0 0 1 17,20 H 7 A 2,2 0 0 1 5,18 V 13 A 2,2 0 0 1 7,11 Z M 8 11 V 8 a 4 4 0 0 1 8 0 v 3'
    cpu = 'M 8.5,7 H 15.5 A 1.5,1.5 0 0 1 17,8.5 V 15.5 A 1.5,1.5 0 0 1 15.5,17 H 8.5 A 1.5,1.5 0 0 1 7,15.5 V 8.5 A 1.5,1.5 0 0 1 8.5,7 Z M 10 3.5 V 7 M 14 3.5 V 7 M 10 17 v 3.5 M 14 17 v 3.5 M 3.5 10 H 7 M 3.5 14 H 7 M 17 10 h 3.5 M 17 14 h 3.5'
    gpu = 'M 4.5,7 H 19.5 A 2,2 0 0 1 21.5,9 V 15 A 2,2 0 0 1 19.5,17 H 4.5 A 2,2 0 0 1 2.5,15 V 9 A 2,2 0 0 1 4.5,7 Z M 6.6,12 A 2.4,2.4 0 1 0 11.4,12 A 2.4,2.4 0 1 0 6.6,12 Z M 13.1,12 A 2.4,2.4 0 1 0 17.9,12 A 2.4,2.4 0 1 0 13.1,12 Z M 5 17 v 3'
    ram = 'M 4.5,7 H 19.5 A 1.5,1.5 0 0 1 21,8.5 V 14.5 A 1.5,1.5 0 0 1 19.5,16 H 4.5 A 1.5,1.5 0 0 1 3,14.5 V 8.5 A 1.5,1.5 0 0 1 4.5,7 Z M 7 10 v 3 M 11 10 v 3 M 15 10 v 3 M 6 16 v 3 M 18 16 v 3'
    board = 'M 6,4 H 18 A 2,2 0 0 1 20,6 V 18 A 2,2 0 0 1 18,20 H 6 A 2,2 0 0 1 4,18 V 6 A 2,2 0 0 1 6,4 Z M 8.8,8 H 12.2 A 0.8,0.8 0 0 1 13,8.8 V 12.2 A 0.8,0.8 0 0 1 12.2,13 H 8.8 A 0.8,0.8 0 0 1 8,12.2 V 8.8 A 0.8,0.8 0 0 1 8.8,8 Z M 15.5 8.5 h 1.5 M 15.5 11.5 h 1.5 M 8 16 h 8.5'
    windows = 'M 4.6,4 H 10.4 A 0.6,0.6 0 0 1 11,4.6 V 10.4 A 0.6,0.6 0 0 1 10.4,11 H 4.6 A 0.6,0.6 0 0 1 4,10.4 V 4.6 A 0.6,0.6 0 0 1 4.6,4 Z M 13.6,4 H 19.4 A 0.6,0.6 0 0 1 20,4.6 V 10.4 A 0.6,0.6 0 0 1 19.4,11 H 13.6 A 0.6,0.6 0 0 1 13,10.4 V 4.6 A 0.6,0.6 0 0 1 13.6,4 Z M 4.6,13 H 10.4 A 0.6,0.6 0 0 1 11,13.6 V 19.4 A 0.6,0.6 0 0 1 10.4,20 H 4.6 A 0.6,0.6 0 0 1 4,19.4 V 13.6 A 0.6,0.6 0 0 1 4.6,13 Z M 13.6,13 H 19.4 A 0.6,0.6 0 0 1 20,13.6 V 19.4 A 0.6,0.6 0 0 1 19.4,20 H 13.6 A 0.6,0.6 0 0 1 13,19.4 V 13.6 A 0.6,0.6 0 0 1 13.6,13 Z'
    pad = 'M 8,7 H 16 A 5.5,5.5 0 0 1 21.5,12.5 V 12.5 A 5.5,5.5 0 0 1 16,18 H 8 A 5.5,5.5 0 0 1 2.5,12.5 V 12.5 A 5.5,5.5 0 0 1 8,7 Z M 7.5 10.5 v 4 M 5.5 12.5 h 4 M 14.6,11.5 A 0.9,0.9 0 1 0 16.4,11.5 A 0.9,0.9 0 1 0 14.6,11.5 Z M 17.1,14 A 0.9,0.9 0 1 0 18.9,14 A 0.9,0.9 0 1 0 17.1,14 Z'
}

# ---------- page: Kurulum ----------
$script:Mode = 'full'; $script:Apps = 'off'; $script:Gpu = Get-Gpu
$script:Expected = @(); $script:StartedAt = [datetime]::MinValue; $script:LastLogLen = -1; $script:Finished = $false

# what each step says on the card while it runs, and its icon ($script:Icons); r = which of the 3 restarts it is
$script:StepInfo = @{
    'Windows Update' = @('Bekleyen Windows güncellemeleri indiriliyor ve kuruluyor.', 'refresh', 0)
    'DDU (driver cleanup)' = @('Eski sürücü temizliği için hazırlık yapılıyor.', 'shield', 0)
    'Defender Optimize' = @('Defender ayarları güvenli mod için hazırlanıyor.', 'shield', 0)
    'Restart (safe mode)' = @('Bilgisayar güvenli modda yeniden başlatılıyor. Uygulama kendiliğinden açılacak.', 'power', 1)
    'DDU' = @('Eski ekran kartı sürücüsü siliniyor.', 'trash', 0)
    'Defender (safe mode)' = @('Defender ayarları değiştiriliyor.', 'shield', 0)
    'Restart (after safe mode)' = @('Bilgisayar normal Windows modunda yeniden başlatılıyor.', 'power', 2)
    'Internet' = @('İnternet bağlantısı bekleniyor.', 'wifi', 0)
    'NVIDIA Driver' = @('En güncel NVIDIA sürücüsü gereksiz bileşenler olmadan kuruluyor.', 'download', 0)
    'NVIDIA Settings (profile, P0, refresh rate)' = @('Oyun profili uygulanıyor ve ekran kartı yüksek performansa ayarlanıyor.', 'sliders', 0)
    'AMD Driver' = @('En güncel AMD sürücüsü kuruluyor.', 'download', 0)
    'AMD Settings (Adrenalin, refresh rate)' = @('Ekran kartı ayarları uygulanıyor.', 'sliders', 0)
    'Highest Refresh Rate' = @('Monitör en yüksek yenileme hızına ayarlanıyor.', 'monitor', 0)
    'Power Plan On' = @('Performans odaklı güç planı etkinleştiriliyor; uyku ve ekran kapanması kapatılıyor.', 'bolt', 0)
    'Timer Resolution On' = @("Windows zamanlayıcısını 0,5 ms'de tutan hizmet kuruluyor.", 'clock', 0)
    'Windows Tweaks (apps, widgets, Copilot, settings)' = @('Windows özellikleri, gizlilik ve görünüm ayarları uygulanıyor.', 'windows', 0)
    'Microsoft Store / Xbox apps' = @('Microsoft Store ve Xbox bileşenleri kuruluyor.', 'bag', 0)
    'Display: full-screen scaling and vibrance' = @('Ölçekleme ayarı uygulanıyor.', 'monitor', 0)
    'Services Off' = @('Gereksiz Windows hizmetleri kapatılıyor.', 'services', 0)
    'Restart (final)' = @('Bilgisayar son kez yeniden başlatılıyor.', 'power', 3)
    'Back to Windows defaults (vanilla)' = @('Windows ayarları varsayılan durumuna döndürülüyor.', 'undo', 0)
}

# ---------- look: the logo tile, icon tiles, the dust background ----------
$script:IceRamp = @('#0D2025', '#236679', '#52ACCA', '#B7D6E3')
# a shader surface (Cullewie.ShaderTile) as an Image with rounded corners; -Static draws one frame and does not move
function New-ShaderImage([double]$Size, [double]$Radius, [double]$Seed, [double]$Cell, [double]$Grain = 1, [double]$Lift = 0, [double]$Spd = 1, [switch]$Static) {
    $px = [int][math]::Ceiling($Size)
    $tile = New-Object Cullewie.ShaderTile $px, $px, $Seed, $Cell, $Grain, $Lift, $Spd, $false
    $img = New-Object Windows.Controls.Image; $img.Source = $tile.Bitmap; $img.Width = $Size; $img.Height = $Size; $img.Stretch = 'Fill'
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
    if (-not $Static) { $tile.Host = $img; [Cullewie.Fx]::Add($tile) }
    @{ Image = $img; Tile = $tile }
}
function Set-RoundClip($El, [double]$Size, [double]$Radius) {
    $El.Clip = New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect 0, 0, $Size, $Size), $Radius, $Radius
}
# the logo (FV): two triangles with the inner cut, pressed into the moving surface ("oyma": dark inside, a lit lower edge),
# its longer side the tile divided by the golden ratio, the free space split top : bottom = phi : 1
function New-LogoTile([double]$Size, [switch]$Static) {
    $k = $Size / 96
    $g = New-Object Windows.Controls.Grid; $g.Width = $Size; $g.Height = $Size
    $sh = New-ShaderImage $Size ($Size * .243) 7 9 0.5 0 2.5 -Static:$Static
    [void]$g.Children.Add($sh.Image)
    $outer = [Windows.Media.Geometry]::Parse('M 8,16 L 78.9,16 L 22.4,42.6 Z M 81.5,28 L 48,90 L 28.1,53.2 Z')
    $cut = [Windows.Media.Geometry]::Parse('M 28,28 L 68,28 L 48,63 Z')
    $s = (96 / 1.6180339887) / 74 * $k
    foreach ($layer in @(@('#61DBF2FB', 1.1), @('#59000000', -0.8), @('ink', 0))) {
        $geo = New-Object Windows.Media.CombinedGeometry ([Windows.Media.GeometryCombineMode]::Exclude), $outer, $cut
        $tg = New-Object Windows.Media.TransformGroup
        $tg.Children.Add((New-Object Windows.Media.TranslateTransform -44.75, -53))
        $tg.Children.Add((New-Object Windows.Media.ScaleTransform $s, $s))
        $tg.Children.Add((New-Object Windows.Media.TranslateTransform (48 * $k), ((52.33 + $layer[1]) * $k)))
        $geo.Transform = $tg
        $p = New-Object Windows.Shapes.Path; $p.Data = $geo
        if ($layer[0] -eq 'ink') {
            $lg = New-Object Windows.Media.LinearGradientBrush; $lg.StartPoint = '0,0'; $lg.EndPoint = '0,1'
            $lg.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString('#020202')), 0))
            $lg.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString('#2B2318')), 1))
            $p.Fill = $lg
        }
        else { $p.Fill = Br $layer[0] }
        [void]$g.Children.Add($p)
    }
    # the rim: light on top, dark at the bottom
    $rim = New-Object Windows.Shapes.Rectangle; $rim.RadiusX = 23.3 * $k; $rim.RadiusY = 23.3 * $k; $rim.StrokeThickness = [math]::Max(0.8, 1.4 * $k); $rim.Margin = Th (0.7 * $k) (0.7 * $k) (0.7 * $k) (0.7 * $k)
    $rb = New-Object Windows.Media.LinearGradientBrush; $rb.StartPoint = '0,0'; $rb.EndPoint = '0,1'
    foreach ($st in @(@('#80E8F6FC', 0), @('#00FFFFFF', 0.45), @('#8C000000', 1))) { $rb.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($st[0])), $st[1])) }
    $rim.Stroke = $rb; [void]$g.Children.Add($rim)
    Set-RoundClip $g $Size ($Size * .243)
    $g
}
# the window's icon: 16-256 px pictures, each drawn at its own size, so the taskbar does not shrink a big one
function New-LogoIcon {
    $ms = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter $ms
    $sizes = @(16, 20, 24, 32, 40, 48, 64, 256); $pngs = New-Object Collections.ArrayList
    foreach ($s in $sizes) {
        $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create((New-LogoBitmap $s)))
        $m = New-Object IO.MemoryStream; $e.Save($m); [void]$pngs.Add($m.ToArray())
    }
    $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
    $off = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $b = [byte]$(if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] })
        $bw.Write($b); $bw.Write($b); $bw.Write([byte]0); $bw.Write([byte]0); $bw.Write([uint16]1); $bw.Write([uint16]32)
        $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$off); $off += $pngs[$i].Length
    }
    foreach ($p in $pngs) { $bw.Write([byte[]]$p) }
    $bw.Flush(); $script:IconBytes = $ms.ToArray(); $ms.Position = 0
    $dec = New-Object Windows.Media.Imaging.IconBitmapDecoder $ms, ([Windows.Media.Imaging.BitmapCreateOptions]::None), ([Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
    $dec.Frames[0]
}
# the logo as a picture (taskbar, Alt+Tab, the Start menu entry)
# small sizes (32 px and below): the flat logo, as in the preview: a plain ice tile and the dark mark, no surface
function New-LogoFlat([double]$Size, [string]$Frame = $script:LogoFrame) {
    $k = $Size / 96; $c = [Cullewie.Fx]::Recolor('#c49a2a')
    $tileBrush = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb([byte](255 * $c[0]), [byte](255 * $c[1]), [byte](255 * $c[2])))
    $g = New-Object Windows.Controls.Grid; $g.Width = $Size; $g.Height = $Size
    $bg = New-Object Windows.Shapes.Rectangle; $bg.RadiusX = 24 * $k; $bg.RadiusY = 24 * $k; $bg.Fill = $tileBrush; [void]$g.Children.Add($bg)
    $geo = New-Object Windows.Media.CombinedGeometry ([Windows.Media.GeometryCombineMode]::Exclude), ([Windows.Media.Geometry]::Parse('M 8,16 L 78.9,16 L 22.4,42.6 Z M 81.5,28 L 48,90 L 28.1,53.2 Z')), ([Windows.Media.Geometry]::Parse('M 28,28 L 68,28 L 48,63 Z'))
    $s = (96 / 1.6180339887) / 74 * $k
    $tg = New-Object Windows.Media.TransformGroup
    $tg.Children.Add((New-Object Windows.Media.TranslateTransform -44.75, -53)); $tg.Children.Add((New-Object Windows.Media.ScaleTransform $s, $s)); $tg.Children.Add((New-Object Windows.Media.TranslateTransform (48 * $k), (52.33 * $k)))
    $geo.Transform = $tg
    $p = New-Object Windows.Shapes.Path; $p.Data = $geo; $p.Fill = Br '#141414'; [void]$g.Children.Add($p)
    # a thin white frame so the tile stands out on a dark taskbar
    if ($Frame) {
        $w = [math]::Max(1, $Size / 24)
        $fr = New-Object Windows.Shapes.Rectangle; $fr.RadiusX = 24 * $k - $w / 2; $fr.RadiusY = 24 * $k - $w / 2; $fr.Stroke = Br $Frame; $fr.StrokeThickness = $w
        [void]$g.Children.Add($fr)
    }
    $g
}
$script:LogoFrame = ''
function New-LogoBitmap([int]$Size) {
    $g = if ($Size -le 32) { New-LogoFlat $Size } else { New-LogoTile $Size -Static }
    $g.Measure((New-Object Windows.Size $Size, $Size)); $g.Arrange((New-Object Windows.Rect 0, 0, $Size, $Size)); $g.UpdateLayout()
    $b = New-Object Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $b.Render($g); $b
}
# a step's tile: the moving surface (faster than the logo's) with the step's icon on it in white
function New-IconTile([string]$Icon, [double]$Size = 66) {
    $g = New-Object Windows.Controls.Grid; $g.Width = $Size; $g.Height = $Size
    $sh = New-ShaderImage $Size 18 (Get-Random -Maximum 50.0) 8 1 0 2.5
    [void]$g.Children.Add($sh.Image)
    $p = New-StepGlyph $Icon
    [void]$g.Children.Add($p)
    Set-RoundClip $g $Size 18
    @{ Grid = $g; Tile = $sh.Tile; Glyph = $p }
}
function New-StepGlyph([string]$Icon) {
    $p = New-Object Windows.Shapes.Path
    $p.Data = [Windows.Media.Geometry]::Parse($(if ($script:Icons.ContainsKey($Icon)) { $script:Icons[$Icon] } else { $script:Icons['gear'] }))
    $p.Stroke = Br '#F0FAFD'; $p.StrokeThickness = 1.7; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
    $p.Width = 26; $p.Height = 26; $p.Stretch = 'None'; $p.HorizontalAlignment = 'Center'; $p.VerticalAlignment = 'Center'
    $p.Width = 24; $p.Height = 24; $p.RenderTransformOrigin = '0.5,0.5'
    $p.RenderTransform = New-Object Windows.Media.ScaleTransform (26 / 24), (26 / 24)
    $fx = New-Object Windows.Media.Effects.DropShadowEffect; $fx.Color = [Windows.Media.Colors]::Black; $fx.Opacity = 0.55; $fx.BlurRadius = 4; $fx.ShadowDepth = 1; $fx.Direction = 270
    $p.Effect = $fx
    $p
}
# the liquid rim of an element: its edge and its glow follow the element's size
function Set-LiquidRim($Edge, $Glow, $Sizer, [double]$Radius, [double]$Thick, [switch]$Button) {
    $Sizer.Tag = @{ Edge = $Edge; Glow = $Glow; Radius = $Radius; Thick = $Thick; Button = [bool]$Button }
    $Sizer.Add_SizeChanged({
        param($s, $e)
        $o = $s.Tag; $w = [int][math]::Round($s.ActualWidth); $h = [int][math]::Round($s.ActualHeight)
        if ($w -lt 4 -or $h -lt 4) { return }
        $r = New-Object Cullewie.Rim $w, $h, $(if ($o.Button) { $h / 2 } else { $o.Radius }), $o.Thick, $false
        $r.Host = $s; [Cullewie.Fx]::Add($r)
        if ($o.Rim) { $o.Rim.Dead = $true }
        $o.Rim = $r; $o.Edge.Background = New-Object Windows.Media.ImageBrush $r.Edge; $o.Glow.Background = New-Object Windows.Media.ImageBrush $r.Glow
        if ($s.Name -eq 'ActiveWrap') { $script:ActiveRim = $r }
    })
}
function Set-RimButton($B) {
    [void]$B.ApplyTemplate()
    $edge = $B.Template.FindName('RimEdge', $B); $glow = $B.Template.FindName('RimGlow', $B)
    if ($edge) { Set-LiquidRim $edge $glow $B 21 1.6 -Button }
}

# a small line icon (spec cards, summary groups)
function New-LineIcon([string]$Icon, [double]$Size = 18, [string]$Color = '#78C6F0') {
    $p = New-Object Windows.Shapes.Path
    $p.Data = [Windows.Media.Geometry]::Parse($script:Icons[$Icon])
    $p.Stroke = Br $Color; $p.StrokeThickness = 1.7; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
    $p.Width = $Size; $p.Height = $Size; $p.Stretch = 'Uniform'; $p.VerticalAlignment = 'Center'
    $p
}
# the background: ice dust at three depths drifting slowly on near-black, a faint cold light from the top
function Initialize-Dust {
    [void]$ui.BgDust.Children.Add((New-Object Cullewie.Dust))
    $ui.BgDust.Add_SizeChanged({ param($s, $e) foreach ($c in $s.Children) { $c.Width = $s.ActualWidth; $c.Height = $s.ActualHeight } })
}

# ---------- welcome and checks ----------
function Show-Screen([string]$Name) { foreach ($s in 'WelcomeScreen', 'ModeScreen', 'ProgressScreen', 'DoneScreen') { $ui[$s].Visibility = if ($s -eq $Name) { 'Visible' } else { 'Collapsed' } } }
function Set-WelcomePage([int]$N) {
    $ui.WelcomeP1.Visibility = if ($N -eq 0) { 'Visible' } else { 'Collapsed' }
    $ui.WelcomeP2.Visibility = if ($N -eq 1) { 'Visible' } else { 'Collapsed' }
    $ui.Dot1.Width = if ($N -eq 0) { 18 } else { 6 }; $ui.Dot1.Background = if ($N -eq 0) { $yellow } else { Br '#33FFFFFF' }
    $ui.Dot2.Width = if ($N -eq 1) { 18 } else { 6 }; $ui.Dot2.Background = if ($N -eq 1) { $yellow } else { Br '#33FFFFFF' }
    $ui.WelcomeBack.Visibility = if ($N -eq 1) { 'Visible' } else { 'Hidden' }
    $ui.WelcomeNext.Visibility = if ($N -eq 1) { 'Visible' } else { 'Hidden' }
    if ($N -eq 1) { Start-Checks }
}
# the checks run one after another, each row turns from "Kontrol ediliyor" to its result
function Get-CheckResult([string]$Key) {
    switch ($Key) {
        'admin' { if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { @('ok', 'Hazır', $null) } else { @('fail', 'Yok', 'Pencereyi yönetici olarak aç.') } }
        'net' { $ok = $false; try { $ok = (New-Object Net.NetworkInformation.Ping).Send('1.1.1.1', 1500).Status -eq 'Success' } catch { }
                if ($ok) { @('ok', 'Bağlı', $null) } else { @('fail', 'Bağlı değil', 'İnternete bağlan, sonra yeniden dene.') } }
        'win' { $b = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
                $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
                $name = ([string]$cv.ProductName) -replace 'Windows 10', 'Windows 11'
                if ($b -ge 22000) { @('ok', 'Uygun', "$name $($cv.DisplayVersion) · derleme $b") } else { @('fail', 'Uygun değil', "Windows 11 gerekli (derleme $b).") } }
        'power' { $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
                  if (-not $bat.Count) { @('ok', 'Hazır', 'Masaüstü bilgisayar; pil yok.') } elseif (@($bat | Where-Object { $_.BatteryStatus -eq 2 }).Count) { @('ok', 'Hazır', 'Şarja takılı.') } else { @('warn', 'Takılı değil', 'Kurulum boyunca şarja takılı tut.') } }
        default { @('warn', 'Bilgi', $null) }
    }
}
$script:CheckDefs = @(
    @('admin', 'shield', 'Yönetici izni', 'Ayarlar sistem düzeyinde değiştiği için gerekli.'),
    @('net', 'wifi', 'İnternet bağlantısı', 'Sürücü ve güncellemeler internetten indirilir.'),
    @('win', 'windows', 'Windows sürümü', 'Windows 11 gerekli.'),
    @('power', 'bolt', 'Güç kaynağı', 'Kurulum sırasında bilgisayar kapanmamalı.'),
    @('restart', 'power', 'Yeniden başlatmalar', 'Bilgisayar 3 kez yeniden başlar; açık işlerini kaydet.')
)
function Start-Checks {
    $ui.CheckRows.Children.Clear(); $script:CheckCells = @(); $script:CheckFailed = $false
    $ui.WelcomeNext.IsEnabled = $false
    foreach ($d in $script:CheckDefs) {
        $last = $d -eq $script:CheckDefs[-1]
        $wrap = New-Object Windows.Controls.Border; $wrap.Padding = Th 26 13 18 13
        if (-not $last) { $wrap.BorderBrush = Br '#12FFFFFF'; $wrap.BorderThickness = Th 0 0 0 1 }
        $row = New-Object Windows.Controls.DockPanel; $wrap.Child = $row
        $ico = New-LineIcon $d[1] 18 '#D6DADE'; $ico.Margin = Th 0 0 20 0; [Windows.Controls.DockPanel]::SetDock($ico, 'Left')
        # the result: a small filled badge (check or !) and the word
        $stp = New-Object Windows.Controls.StackPanel; $stp.Orientation = 'Horizontal'; $stp.VerticalAlignment = 'Center'
        $badge = New-Object Windows.Controls.Grid; $badge.Width = 15; $badge.Height = 15; $badge.Margin = Th 0 0 6 0; $badge.Visibility = 'Collapsed'
        $st = New-Object Windows.Controls.TextBlock; $st.Text = 'Kontrol ediliyor'; $st.Foreground = Br '#7A8087'; $st.FontSize = 12.5; $st.VerticalAlignment = 'Center'
        [void]$stp.Children.Add($badge); [void]$stp.Children.Add($st)
        [Windows.Controls.DockPanel]::SetDock($stp, 'Right')
        $tx = New-Object Windows.Controls.StackPanel
        $t1 = New-Object Windows.Controls.TextBlock; $t1.Text = $d[2]; $t1.FontWeight = 'SemiBold'; $t1.FontSize = 13.5; $t1.Foreground = Br '#F2F4F6'
        $t2 = New-Object Windows.Controls.TextBlock; $t2.Text = $d[3]; $t2.Foreground = Br '#A9AFB5'; $t2.FontSize = 12; $t2.Margin = Th 0 2 0 0
        [void]$tx.Children.Add($t1); [void]$tx.Children.Add($t2)
        [void]$row.Children.Add($ico); [void]$row.Children.Add($stp); [void]$row.Children.Add($tx)
        [void]$ui.CheckRows.Children.Add($wrap)
        $script:CheckCells += ,@($d[0], $st, $t2, $badge)
    }
    $script:CheckIndex = 0
    if ($script:CheckTimer) { $script:CheckTimer.Stop() }
    $script:CheckTimer = New-Object Windows.Threading.DispatcherTimer; $script:CheckTimer.Interval = [TimeSpan]::FromMilliseconds(420)
    $script:CheckTimer.Add_Tick({
        if ($script:CheckIndex -ge $script:CheckCells.Count) { $script:CheckTimer.Stop(); $ui.WelcomeNext.IsEnabled = $Demo -or -not $script:CheckFailed; return }
        $cell = $script:CheckCells[$script:CheckIndex]; $script:CheckIndex++
        $r = @('warn', 'Bilgi', $null); try { $r = Get-CheckResult $cell[0] } catch { }
        $cell[1].Text = $r[1]; $cell[1].FontWeight = 'SemiBold'
        $cell[1].Foreground = switch ($r[0]) { 'ok' { Br '#5FD08F' } 'fail' { $script:red } default { Br '#F0A23C' } }
        $bc = switch ($r[0]) { 'ok' { '#5FD08F' } 'fail' { '#E05A4F' } default { '#F0A23C' } }
        $b = $cell[3]; $b.Children.Clear()
        $el = New-Object Windows.Shapes.Ellipse; $el.Fill = Br $bc; [void]$b.Children.Add($el)
        $gl = New-Object Windows.Shapes.Path; $gl.Stroke = Br '#121315'; $gl.StrokeThickness = 1.8; $gl.StrokeStartLineCap = 'Round'; $gl.StrokeEndLineCap = 'Round'; $gl.StrokeLineJoin = 'Round'
        $gl.Data = [Windows.Media.Geometry]::Parse($(switch ($r[0]) { 'ok' { 'M 4.2,7.8 L 6.6,10.1 L 10.9,5.2' } 'fail' { 'M 5,5 L 10,10 M 10,5 L 5,10' } default { 'M 7.5,4 L 7.5,8.4 M 7.5,10.9 L 7.5,11' } }))
        [void]$b.Children.Add($gl); $b.Visibility = 'Visible'
        if ($r[2]) { $cell[2].Text = $r[2] }
        if ($r[0] -eq 'fail') { $script:CheckFailed = $true }
    })
    $script:CheckTimer.Start()
}

# ---------- this PC ----------
function Get-Specs {
    $list = @()
    try { $c = Get-CimInstance Win32_Processor | Select-Object -First 1; $list += ,@('cpu', 'İşlemci', ("$(($c.Name -replace '\s+\d+-Core Processor', '').Trim()) · $($c.NumberOfCores) çekirdek")) } catch { }
    try { $v = @(Get-CimInstance Win32_VideoController); $g = $v | Where-Object { $_.PNPDeviceID -match 'VEN_10DE|VEN_1002' } | Select-Object -First 1; if (-not $g) { $g = $v | Select-Object -First 1 }
          $list += ,@('gpu', 'Ekran kartı', [string]$g.Name) } catch { }
    try { $ram = (Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum; $list += ,@('ram', 'Bellek', ("{0} GB" -f [math]::Round($ram / 1GB))) } catch { }
    try { $b = Get-CimInstance Win32_BaseBoard; $list += ,@('board', 'Anakart', [string]$b.Product) } catch { }
    try { $m = Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentHorizontalResolution } | Select-Object -First 1
          $list += ,@('monitor', 'Monitör', ("{0} × {1} · {2} Hz" -f $m.CurrentHorizontalResolution, $m.CurrentVerticalResolution, $m.CurrentRefreshRate)) } catch { }
    try { $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'; $list += ,@('windows', 'Windows', ((([string]$cv.ProductName) -replace 'Windows 10', 'Windows 11') + ' ' + $cv.DisplayVersion)) } catch { }
    $list
}
function Show-Specs {
    if ($script:SpecsShown) { return }; $script:SpecsShown = $true
    foreach ($s in @(Get-Specs)) {
        $b = New-Object Windows.Controls.Border; $b.Style = $win.FindResource('Glass'); $b.Padding = Th 14 11 14 11; $b.Margin = Th 5 5 5 5
        $dp = New-Object Windows.Controls.DockPanel
        $ico = New-LineIcon $s[0] 18; $ico.HorizontalAlignment = 'Center'; $ico.VerticalAlignment = 'Center'
        $ib = New-Object Windows.Controls.Border; $ib.Width = 38; $ib.Height = 38; $ib.CornerRadius = 10; $ib.Background = Br '#1478C6F0'; $ib.Child = $ico; $ib.Margin = Th 0 0 12 0
        [Windows.Controls.DockPanel]::SetDock($ib, 'Left'); [void]$dp.Children.Add($ib)
        $st = New-Object Windows.Controls.StackPanel
        $k = New-Object Windows.Controls.TextBlock; $k.Text = $s[1]; $k.FontSize = 11.5; $k.Foreground = Br '#8A9097'
        $v = New-Object Windows.Controls.TextBlock; $v.Text = $s[2]; $v.FontSize = 13; $v.TextTrimming = 'CharacterEllipsis'; $v.ToolTip = $s[2]; $v.Margin = Th 0 1 0 0
        [void]$st.Children.Add($k); [void]$st.Children.Add($v); [void]$dp.Children.Add($st)
        $b.Child = $dp; [void]$ui.Specs.Children.Add($b)
    }
}
function Show-ModeScreen { Show-Screen 'ModeScreen'; Invoke-Later { Show-Specs } }

# ---------- the setup ----------
# the steps under the card: a number (a check when done), the name, the restart it is
$script:RowCache = New-Object Collections.ArrayList
function Set-Rows($Rows) {
    $Rows = @($Rows)
    $same = $script:RowCache.Count -eq $Rows.Count
    if ($same) { for ($i = 0; $i -lt $Rows.Count; $i++) { if ($script:RowCache[$i].Label -ne $Rows[$i].Label) { $same = $false; break } } }
    if (-not $same) {
        $ui.StepGrid.Children.Clear(); $ui.Pips.Children.Clear(); $script:RowCache.Clear()
        $ui.StepGrid.Rows = [math]::Ceiling($Rows.Count / 2)
        # column by column: the first half on the left
        $half = [int][math]::Ceiling($Rows.Count / 2); $order = @()
        for ($r = 0; $r -lt $half; $r++) { $order += $r; if ($r + $half -lt $Rows.Count) { $order += ($r + $half) } else { $order += -1 } }
        $cells = @{}
        for ($i = 0; $i -lt $Rows.Count; $i++) {
            $r = $Rows[$i]
            $dp = New-Object Windows.Controls.DockPanel; $dp.Margin = Th 0 5 14 5
            $n = New-Object Windows.Controls.Grid; $n.Width = 22; $n.Height = 22; $n.Margin = Th 0 0 10 0; [Windows.Controls.DockPanel]::SetDock($n, 'Left')
            $l = New-Object Windows.Controls.TextBlock; $l.Text = $r.Label; $l.TextTrimming = 'CharacterEllipsis'; $l.VerticalAlignment = 'Center'; $l.ToolTip = $r.Label; $l.FontSize = 12.5
            $info = $script:StepInfo[$r.Key]
            if ($info -and $info[2]) {
                $rt = New-Object Windows.Controls.TextBlock; $rt.Text = "yeniden başlatma $($info[2])/3"; $rt.FontSize = 11; $rt.Foreground = Br '#5E646B'; $rt.VerticalAlignment = 'Center'; $rt.Margin = Th 8 0 0 0
                [Windows.Controls.DockPanel]::SetDock($rt, 'Right'); [void]$dp.Children.Add($rt)
            }
            [void]$dp.Children.Insert(0, $n); [void]$dp.Children.Add($l)
            $pip = New-Object Windows.Controls.Border; $pip.Height = 4; $pip.CornerRadius = New-Object Windows.CornerRadius 2; $pip.Margin = Th 2 0 2 0; $pip.Background = Br '#12FFFFFF'
            [void]$ui.Pips.Children.Add($pip)
            $cells[$i] = $dp
            [void]$script:RowCache.Add(@{ Label = $r.Label; Key = $r.Key; State = ''; Num = $n; Text = $l; Pip = $pip; Index = $i })
        }
        foreach ($o in $order) { if ($o -ge 0) { [void]$ui.StepGrid.Children.Add($cells[[int]$o]) } else { [void]$ui.StepGrid.Children.Add((New-Object Windows.Controls.Border)) } }
    }
    $done = @($Rows | Where-Object { $_.State -in 'Pass', 'Fail' }).Count
    $runIdx = -1; for ($i = 0; $i -lt $Rows.Count; $i++) { if ($Rows[$i].State -eq 'Run') { $runIdx = $i; break } }
    $shown = if ($runIdx -ge 0) { $runIdx + 1 } else { [math]::Min($Rows.Count, $done + 1) }
    $ui.StepNum.Text = "Adım $shown / $($Rows.Count)"
    for ($i = 0; $i -lt $Rows.Count; $i++) {
        $c = $script:RowCache[$i]; $st = $Rows[$i].State
        if ($c.State -eq $st) { continue }
        $c.State = $st
        $c.Num.Children.Clear()
        $ring = New-Object Windows.Shapes.Ellipse; $ring.StrokeThickness = 1.2
        switch ($st) {
            'Pass' { $ring.Fill = Br '#2678C6F0'; $ring.Stroke = Br '#8078C6F0'; [void]$c.Num.Children.Add($ring)
                     $p = New-Object Windows.Shapes.Path; $p.Data = [Windows.Media.Geometry]::Parse('M 6.5,11.2 L 9.6,14.2 L 15.5,8'); $p.Stroke = $yellow; $p.StrokeThickness = 1.8
                     $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; [void]$c.Num.Children.Add($p); $c.Pip.Background = $yellow }
            'Fail' { $ring.Fill = Br '#29E05A4F'; $ring.Stroke = $script:red; [void]$c.Num.Children.Add($ring)
                     $p = New-Object Windows.Shapes.Path; $p.Data = [Windows.Media.Geometry]::Parse('M 7.5,7.5 L 14.5,14.5 M 14.5,7.5 L 7.5,14.5'); $p.Stroke = $script:red; $p.StrokeThickness = 1.7
                     $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; [void]$c.Num.Children.Add($p); $c.Pip.Background = $script:red }
            default {
                $ring.Stroke = if ($st -eq 'Run') { $yellow } else { Br '#33FFFFFF' }
                if ($st -eq 'Run') { $ring.Fill = Br '#1F78C6F0' }
                [void]$c.Num.Children.Add($ring)
                $t = New-Object Windows.Controls.TextBlock; $t.Text = [string]($c.Index + 1); $t.FontSize = 10.5; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
                $t.Foreground = if ($st -eq 'Run') { $yellow } else { Br '#6E747B' }
                [void]$c.Num.Children.Add($t)
                $c.Pip.Background = if ($st -eq 'Run') { $script:ShimBrush } else { Br '#12FFFFFF' }
            }
        }
        $c.Text.Foreground = $rowBrush[$st]
        $c.Text.FontWeight = if ($st -eq 'Run') { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal }
    }
    if ($runIdx -ge 0) { Set-ActiveStep $Rows[$runIdx] }
}
# the card shows the step running now: its tile, its name and what it does. When the step ends the tile's cells flip
# to green, its icon becomes a check, the rim flashes green and the pill says Tamamlandı; then the next step comes in.
function Set-ActiveStep($Row) {
    if ($script:ActiveKey -eq $Row.Key) { return }
    if ($script:Completing) { $script:PendingRow = $Row; return }
    if ($script:ActiveKey -and $script:ActiveTile) {
        $script:Completing = $true; $script:PendingRow = $Row
        Complete-ActiveStep
        Invoke-Later { $script:Completing = $false; $r = $script:PendingRow; $script:PendingRow = $null; if ($r) { Show-ActiveStep $r } } 1950
        return
    }
    Show-ActiveStep $Row
}
function Show-ActiveStep($Row) {
    $script:ActiveKey = $Row.Key; $script:StepStarted = Get-Date; $script:StepPart = 0
    $info = $script:StepInfo[$Row.Key]
    $ui.Current.Text = $Row.Label
    $ui.CurrentSub.Text = if ($info) { $info[0] } else { '' }
    if ($script:ActiveTile) { $script:ActiveTile.Tile.Dead = $true }
    $ui.StepTile.Children.Clear()
    $script:ActiveTile = New-IconTile $(if ($info) { $info[1] } else { 'gear' }) 66
    [void]$ui.StepTile.Children.Add($script:ActiveTile.Grid)
    Set-PillState 'run'
    # the new step comes in from below
    foreach ($el in $ui.StepTile, $ui.Current, $ui.CurrentSub) {
        $tt = New-Object Windows.Media.TranslateTransform 0, 18; $el.RenderTransform = $tt
        $a = New-Object Windows.Media.Animation.DoubleAnimation 18.0, 0.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(450))
        $a.EasingFunction = New-Object Windows.Media.Animation.CubicEase
        $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $a)
        $o = New-Object Windows.Media.Animation.DoubleAnimation 0.0, 1.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(450))
        $el.BeginAnimation([Windows.UIElement]::OpacityProperty, $o)
    }
}
# the card's bar: green while the rim flashes green, then ice blue again
function Set-BarGreen([bool]$On) {
    [void]$ui.Bar.ApplyTemplate(); $ind = $ui.Bar.Template.FindName('PART_Indicator', $ui.Bar); if (-not $ind) { return }
    if (-not $script:BarBlue) { $script:BarBlue = $ind.Background }
    $c = if ($On) { '#5FD08F' } else { '#78C6F0' }
    if ($On) {
        $g = New-Object Windows.Media.LinearGradientBrush; $g.StartPoint = '0,0'; $g.EndPoint = '1,0'
        foreach ($s in @(@('#2FA866', 0), @('#5FD08F', 0.5), @('#C9F2D8', 1))) { $g.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($s[0])), $s[1])) }
        $ind.Background = $g
    }
    else { $ind.Background = $script:BarBlue }
    $fx = New-Object Windows.Media.Effects.DropShadowEffect; $fx.Color = [Windows.Media.ColorConverter]::ConvertFromString($c); $fx.BlurRadius = 10; $fx.ShadowDepth = 0; $fx.Opacity = 0.6; $ind.Effect = $fx
}
function Complete-ActiveStep {
    if (-not $script:ActiveTile) { return }
    $script:StepPart = 1; Update-PillDots
    $script:ActiveTile.Tile.DnTo = 1
    if ($script:ActiveRim) { $script:ActiveRim.Flash([Cullewie.Fx]::Now) }
    Set-BarGreen $true; Invoke-Later { Set-BarGreen $false } 1950
    Set-PillState 'ok'
    $script:DoneTile = $script:ActiveTile
    Invoke-Later {
        $t = $script:DoneTile; if (-not $t) { return }
        $t.Grid.Children.Remove($t.Glyph)
        $t.Glyph = New-StepGlyph 'check'; [void]$t.Grid.Children.Add($t.Glyph)
        $a = New-Object Windows.Media.Animation.DoubleAnimation 0.6, 1.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(300))
        $a.EasingFunction = New-Object Windows.Media.Animation.BackEase
        $sc = New-Object Windows.Media.ScaleTransform 1, 1; $t.Glyph.RenderTransform = $sc
        $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $a); $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $a)
    } 700
}

# ---------- the pill: 15 dots that light column by column while the step runs, and the shimmering word ----------
$script:DotOn = New-Object Windows.Media.Effects.DropShadowEffect; $script:DotOn.Color = [Windows.Media.ColorConverter]::ConvertFromString('#78C6F0'); $script:DotOn.BlurRadius = 6; $script:DotOn.ShadowDepth = 0; $script:DotOn.Opacity = 0.9
$script:DotOk = New-Object Windows.Media.Effects.DropShadowEffect; $script:DotOk.Color = [Windows.Media.ColorConverter]::ConvertFromString('#5FD08F'); $script:DotOk.BlurRadius = 6; $script:DotOk.ShadowDepth = 0; $script:DotOk.Opacity = 0.8
$script:Dots = @()
for ($k = 0; $k -lt 15; $k++) {
    $d = New-Object Windows.Shapes.Ellipse; $d.Width = 4; $d.Height = 4; $d.Margin = Th 1 1 1 1; $d.Fill = $yellow; $d.Opacity = 0.15
    [void]$ui.PillDots.Children.Add($d)
    $script:Dots += ,@($d, (($k % 5) * 3 + [math]::Floor($k / 5)))
}
$script:LitShown = -2
$script:CurPulse = New-Object Windows.Media.Animation.DoubleAnimation 0.2, 0.9, ([Windows.Duration][TimeSpan]::FromMilliseconds(700))
$script:CurPulse.AutoReverse = $true; $script:CurPulse.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
function Update-PillDots {
    if ($script:PillState -ne 'run') { return }
    $part = $script:StepPart
    # a real step does not say how far it is: the dots fill over about a minute and wait at the last one
    if (-not $Demo -and $script:StepStarted) { $part = [math]::Min(0.93, ((Get-Date) - $script:StepStarted).TotalSeconds / 70) }
    $lit = [math]::Min(14, [math]::Floor($part * 15))
    if ($part -ge 1) { $lit = 15 }
    if ($lit -eq $script:LitShown) { return }
    $script:LitShown = $lit
    foreach ($e in $script:Dots) {
        $d = $e[0]; $r = $e[1]
        $d.BeginAnimation([Windows.UIElement]::OpacityProperty, $null); $d.Fill = $yellow
        if ($r -lt $lit) { $d.Opacity = 1; $d.Effect = $script:DotOn }
        elseif ($r -eq $lit) { $d.Effect = $null; $d.BeginAnimation([Windows.UIElement]::OpacityProperty, $script:CurPulse) }
        else { $d.Opacity = 0.15; $d.Effect = $null }
    }
}
$script:ShimBrush = New-Object Windows.Media.LinearGradientBrush; $script:ShimBrush.StartPoint = '0,0'; $script:ShimBrush.EndPoint = '1,0'
foreach ($st in @(@('#5296BA', 0), @('#DDF0FB', 0.45), @('#78C6F0', 0.55), @('#5296BA', 1))) { $script:ShimBrush.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($st[0])), $st[1])) }
$script:ShimMove = New-Object Windows.Media.TranslateTransform; $script:ShimBrush.RelativeTransform = $script:ShimMove
$script:ShimBrush.SpreadMethod = 'Repeat'
$sa = New-Object Windows.Media.Animation.DoubleAnimation 0.0, -1.0, ([Windows.Duration][TimeSpan]::FromSeconds(1.6)); $sa.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
$script:ShimMove.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $sa)
function Set-PillState([string]$State) {
    $script:PillState = $State; $script:LitShown = -2
    switch ($State) {
        'ok' {
            $ui.PillText.Text = 'Tamamlandı'; $ui.PillText.Foreground = Br '#9FD89F'
            $ui.Pill.Background = Br '#1278C878'; $ui.Pill.BorderBrush = Br '#4078C878'
            foreach ($e in $script:Dots) { $d = $e[0]; $d.BeginAnimation([Windows.UIElement]::OpacityProperty, $null); $d.Fill = Br '#5FD08F'; $d.Opacity = 1; $d.Effect = $script:DotOk }
        }
        'stop' {
            $ui.PillText.Foreground = $script:red; $ui.Pill.Background = Br '#1AE05A4F'; $ui.Pill.BorderBrush = Br '#40E05A4F'
            foreach ($e in $script:Dots) { $d = $e[0]; $d.BeginAnimation([Windows.UIElement]::OpacityProperty, $null); $d.Fill = $script:red; $d.Opacity = 0.5; $d.Effect = $null }
        }
        default {
            $ui.PillText.Text = 'Çalışıyor'; $ui.PillText.Foreground = $script:ShimBrush
            $ui.Pill.Background = Br '#0F78C6F0'; $ui.Pill.BorderBrush = Br '#2978C6F0'
            Update-PillDots
        }
    }
}
$script:DotTimer = New-Object Windows.Threading.DispatcherTimer; $script:DotTimer.Interval = [TimeSpan]::FromMilliseconds(120)
$script:DotTimer.Add_Tick({ try { Update-PillDots } catch { } }); $script:DotTimer.Start()
# the card's rim and glow; the go buttons get the quieter rim
Set-LiquidRim $ui.ActiveEdge $ui.ActiveGlow $ui.ActiveWrap 18 1.7
foreach ($b in 'WelcomeGo', 'StartBtn', 'WelcomeNext', 'ApplyBtn') { Set-RimButton $ui[$b] }
function Set-Progress([int]$Pct) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation ([double]$Pct), ([Windows.Duration][TimeSpan]::FromMilliseconds(600))
    $a.EasingFunction = New-Object Windows.Media.Animation.CubicEase
    $ui.Bar.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty, $a)
    $ui.Percent.Text = "%$Pct"
    $ui.SetupBadgeBar.Value = $Pct; $ui.SetupBadgePct.Text = "%$Pct"
    $win.TaskbarItemInfo.ProgressValue = $Pct / 100
}
function Show-Banner([string]$Text) { $ui.BannerText.Text = $Text; $ui.Banner.Visibility = 'Visible'; $win.TaskbarItemInfo.ProgressState = 'Error' }
function Set-ModeFromRun([string]$Run) {
    $leaf = Split-Path $Run -Leaf
    if ($leaf -match '-vanilla$') { $script:Mode = 'vanilla'; $script:Apps = 'off' }
    elseif ($leaf -match '-full-(off|store|xbox)$') { $script:Mode = 'full'; $script:Apps = $Matches[1] }
    $script:Expected = @(Get-ExpectedSteps $script:Mode $script:Apps $script:Gpu)
    $ui.ModeTitle.Text = $modeNames["$($script:Mode)$(if ($script:Mode -eq 'full') { '-' + $script:Apps })"]
}
function Update-Progress {
    $state = if ($Demo) { Get-DemoState } else { Get-RunState -Root $script:LogRoot -StatusPath $statusPath }
    $workerDone = if ($Demo) { $script:DemoDone } else { (-not $script:Worker) -or $script:Worker.HasExited }
    $run = $state.Run
    if (-not $Demo -and $run -and $script:StartedAt -ne [datetime]::MinValue -and (Get-Item -LiteralPath $run).CreationTime -lt $script:StartedAt.AddSeconds(-5)) { $run = $null }
    $ui.SetupBadge.Visibility = if ($workerDone) { 'Collapsed' } else { 'Visible' }
    if (-not $run) {
        if ($workerDone -and $script:Worker -and -not $Demo) {
            $ui.Current.Text = 'Kurulum başlamadı'
            Show-Banner $(if ($state.Status) { ConvertTo-TurkishStatus $state.Status } else { 'Kurulum hiç başlamadı. Pencereyi kapatıp yeniden dene.' })
            $script:Timer.Stop()
        }
        return
    }
    $script:CurrentRun = $run
    if (-not $script:Expected.Count) { Set-ModeFromRun $run }
    $ui.LogPath.Text = $run
    $rows = @(Get-StepRows -Expected $script:Expected -Lines $state.Lines -Running $state.Running)
    Set-Rows $rows
    $done = @($rows | Where-Object { $_.State -in 'Pass', 'Fail' }).Count
    $pct = if ($rows.Count) { [int](100 * $done / $rows.Count) } else { 0 }
    if (-not $Demo -and $pct -ne $script:LastPct) { $script:LastPct = $pct; Set-Progress $pct }
    if ($win.TaskbarItemInfo.ProgressState -ne 'Error') { $win.TaskbarItemInfo.ProgressState = 'Normal' }
    $running = $rows | Where-Object State -eq 'Run' | Select-Object -First 1
    if ($running) { $ui.SetupBadgeText.Text = $running.Label }
    $restarts = @($state.Lines | Where-Object { $n = ($_ -split "`t")[1]; $n -like 'Restart*' -and $n -ne 'Restart (updates)' }).Count
    if ($script:Mode -eq 'full') { $ui.RestartInfo.Text = "Yeniden başlatma $restarts / 3 · bilgisayar açılınca bu pencere kendiliğinden açılır."; $ui.RestartChip.Visibility = 'Visible' }
    $fails = @($rows | Where-Object State -eq 'Fail')
    if ($fails.Count) { Show-Banner ("Hata veren adım: " + (($fails | ForEach-Object Label) -join ', ') + '. Kurulum devam edebiliyorsa devam ediyor; ayrıntılar kayıtta.') }
    if ($state.RunningLog) {
        $len = (Get-Item -LiteralPath $state.RunningLog -ErrorAction SilentlyContinue).Length
        if ($len -ne $script:LastLogLen) {
            $script:LastLogLen = $len
            $ui.Log.Text = Read-Tail $state.RunningLog 400
            $ui.Log.CaretIndex = $ui.Log.Text.Length; $ui.Log.ScrollToEnd()
        }
    }
    $last = if (@($state.Lines).Count) { (@($state.Lines)[-1] -split "`t")[1] } else { '' }
    if ($last -like 'Restart*') {
        $ui.Current.Text = if ($last -eq 'Restart (final)') { 'Bitti · bilgisayar yeniden başlıyor…' } else { 'Bilgisayar yeniden başlıyor…' }
        $ui.CurrentSub.Text = 'Bilgisayar açılınca bu pencere kendiliğinden açılır.'; $ui.PillText.Text = 'Yeniden başlatılıyor'
    }
    if ($workerDone -and ($script:Worker -or $Demo) -and -not $script:Finished) {
        $script:Finished = $true
        if ($Demo -and $script:Mode -ne 'vanilla') { Set-Progress 100; $script:Timer.Stop(); Complete-ActiveStep; Invoke-Later { Show-Done } 2800; return }
        if ($script:Mode -eq 'vanilla' -and -not $fails.Count -and $last -notlike 'Setup stopped*') {
            $ui.Current.Text = 'Kurulum bitti'; Set-Progress 100
            $ui.CurrentSub.Text = 'Bilgisayar 30 saniye içinde kendiliğinden yeniden başlar. Uygulamalar oturum açınca kurulur.'
            $ui.PillText.Text = 'Tamamlandı'; $ui.Pill.Background = Br '#1F6FD08A'; $ui.PillDot.Fill = Br '#8FE0A8'
            $ui.RestartBtn.Visibility = 'Visible'
        }
        elseif ($last -notlike 'Restart*') {
            $ui.Current.Text = 'Kurulum durdu'; $ui.PillText.Text = 'Durdu'; $ui.Pill.Background = Br '#29E05A4F'; $ui.PillDot.Fill = $script:red
            Show-Banner $(if ($state.Status) { ConvertTo-TurkishStatus $state.Status } else { 'Kurulum bir hatayla durdu. Ayrıntılar kayıtta.' })
        }
    }
}
function Start-Worker([string[]]$Arguments) {
    $launcher = Join-Path $PSScriptRoot 'Launcher.ps1'
    Remove-Item -LiteralPath $statusPath -Force -ErrorAction SilentlyContinue
    $script:Worker = Start-Process -FilePath $ps -ArgumentList (@('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$launcher`"") + $Arguments) -WindowStyle Hidden -PassThru
}

# ---------- the end ----------
# what changed, in groups (only what the setup really does)
# the display settings as the driver has them after the display step (read again, not what was picked)
function Get-DisplaySummary {
    $s = $script:EkSaved
    if (-not $s) { return @('Ölçekleme: Monitör.') }
    $mode = @('En boy oranı', 'Tam ekran', 'Ölçekleme yok', 'Tamsayı')[$s.Mode]
    $who = if ($s.Who -eq 'Ekran') { 'Monitör' } else { 'Ekran kartı' }
    @("Ölçekleme: $mode, $who yapıyor.",
      ('Aydınlık %' + [int]$s.B + ' · kontrast %' + [int]$s.C + ' · gama ' + $s.G.ToString('0.00', $inv) + ' · canlılık %' + [int]$s.V + '.'))
}
function Get-SummaryGroups {
    if ($script:Mode -eq 'vanilla') { return ,@(,@('undo', 'Varsayılan ayarlar', @('Windows ayarları varsayılan durumuna döndürüldü.', 'Kaldırılan uygulamalar geri yüklendi.', 'Ekran kartı sürücüsü olduğu gibi kaldı.'))) }
    $hz = ''; try { $hz = [string](Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentRefreshRate -gt 1 } | Select-Object -First 1).CurrentRefreshRate } catch { }
    $gpuLine = switch ($script:Gpu) { 'nvidia' { 'NVIDIA sürücüsü kuruldu; oyun profili uygulandı.' } 'amd' { 'AMD sürücüsü kuruldu; ayarları uygulandı.' } default { 'Ekran kartı sürücüsüne dokunulmadı.' } }
    $svc = switch ($script:Apps) {
        'xbox' { @('Windows Update yalnızca aylık güncellemeyi alıyor.', 'Store ve Xbox bileşenleri kuruldu.', 'Gereksiz hizmetler kapatıldı.') }
        'store' { @('Windows Update yalnızca aylık güncellemeyi alıyor.', 'Microsoft Store kullanılabilir durumda.', 'Xbox kaldırıldı.') }
        default { @('Windows Update, arka plan indirme ve Teslim İyileştirme kapatıldı.', 'Store ve Xbox kaldırıldı.', 'Gereksiz hizmetler kapatıldı.') }
    }
    @(
        ,@('windows', 'Windows özellikleri', @("Widget'lar, Copilot ve reklamlar kapatıldı.", 'Telemetri ve öneriler kapatıldı.', "Edge'in arka plan özellikleri kapatıldı.", 'Koyu tema ve Gezgin düzeni uygulandı.')),
        ,@('shield', 'Güvenlik ve kurtarma', @('Defender hafifletildi; gerçek zamanlı koruma açık.', 'Sistem Geri Yükleme ve BitLocker kapatıldı.')),
        ,@('pad', 'Oyun ayarları', @('Oyun Modu açıldı, oyun kaydı kapatıldı.', 'GPU zamanlaması açıldı.', 'Fare ivmesi ve bellek sıkıştırma kapatıldı.')),
        ,@('monitor', 'Ekran kartı ve monitör', (@($gpuLine) + $(if ($hz) { @("Monitör $hz Hz.") } else { @() }) + @(Get-DisplaySummary))),
        ,@('bolt', 'Performans ve güç', @('Performans odaklı güç planı etkin.', 'USB ve PCIe güç tasarrufu kapatıldı.', 'Uyku ve hızlı başlatma kapatıldı.', 'Zamanlayıcı hizmeti açılışta çalışıyor.')),
        ,@('grid', 'Hizmetler ve uygulamalar', $svc)
    )
}
function Show-Summary {
    $ui.Groups.Children.Clear()
    $groups = @(Get-SummaryGroups)
    $ui.Groups.Columns = if ($groups.Count -eq 1) { 1 } else { 3 }
    $k = 0
    foreach ($g in $groups) {
        # a group may come wrapped in one more array (the leading commas in Get-SummaryGroups)
        while ($g.Count -eq 1 -and $g[0] -is [array]) { $g = $g[0] }
        $b = New-Object Windows.Controls.Border; $b.Style = $win.FindResource('Glass'); $b.Padding = Th 16 13 16 12; $b.Margin = Th 5 5 5 5
        $sp = New-Object Windows.Controls.StackPanel
        $h = New-Object Windows.Controls.StackPanel; $h.Orientation = 'Horizontal'; $h.Margin = Th 0 0 0 8
        $ico = New-LineIcon $g[0] 17; $ico.Margin = Th 0 0 9 0; [void]$h.Children.Add($ico)
        $t = New-Object Windows.Controls.TextBlock; $t.Text = $g[1]; $t.FontWeight = 'SemiBold'; $t.FontSize = 13.5; $t.VerticalAlignment = 'Center'; [void]$h.Children.Add($t)
        [void]$sp.Children.Add($h)
        foreach ($line in $g[2]) {
            $row = New-Object Windows.Controls.DockPanel; $row.Margin = Th 0 2 0 2
            $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 4; $dot.Height = 4; $dot.Fill = Br '#78C6F0'; $dot.VerticalAlignment = 'Top'; $dot.Margin = Th 1 7 9 0
            [Windows.Controls.DockPanel]::SetDock($dot, 'Left'); [void]$row.Children.Add($dot)
            $l = New-Object Windows.Controls.TextBlock; $l.Text = $line; $l.FontSize = 12; $l.Foreground = Br '#A0A6AD'; $l.TextWrapping = 'Wrap'; [void]$row.Children.Add($l)
            [void]$sp.Children.Add($row)
        }
        $b.Child = $sp; $b.Opacity = 0
        [void]$ui.Groups.Children.Add($b)
        $a = New-Object Windows.Media.Animation.DoubleAnimation 0.0, 1.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(420))
        $a.BeginTime = [TimeSpan]::FromMilliseconds(120 + 90 * $k); $k++
        $b.BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
    }
}
# the finish mark: the ice tile (its own slow surface), a white check drawn into it, then a small pop
function Show-DoneMark {
    $ui.DoneMark.Children.Clear()
    $g = New-Object Windows.Controls.Grid; $g.Width = 54; $g.Height = 54
    $sh = New-ShaderImage 54 15 5 7 1 0 1
    [void]$g.Children.Add($sh.Image)
    $p = New-Object Windows.Shapes.Path; $p.Data = [Windows.Media.Geometry]::Parse('M 17,28 L 24,35 L 38,19')
    $p.Stroke = Br '#FFFFFF'; $p.StrokeThickness = 3.4; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
    $p.StrokeDashArray = New-Object Windows.Media.DoubleCollection; $p.StrokeDashArray.Add(12); $p.StrokeDashArray.Add(12); $p.StrokeDashOffset = 12
    $fx = New-Object Windows.Media.Effects.DropShadowEffect; $fx.Color = [Windows.Media.Colors]::Black; $fx.Opacity = 0.5; $fx.BlurRadius = 4; $fx.ShadowDepth = 1; $fx.Direction = 270; $p.Effect = $fx
    [void]$g.Children.Add($p)
    $ring = New-Object Windows.Controls.Border; $ring.CornerRadius = New-Object Windows.CornerRadius 15; $ring.BorderThickness = 1; $ring.BorderBrush = Br '#14FFFFFF'; [void]$g.Children.Add($ring)
    Set-RoundClip $g 54 15
    $host2 = New-Object Windows.Controls.Border; $host2.CornerRadius = New-Object Windows.CornerRadius 15; $host2.Child = $g
    $sd = New-Object Windows.Media.Effects.DropShadowEffect; $sd.Color = [Windows.Media.Colors]::Black; $sd.Opacity = 0.45; $sd.BlurRadius = 18; $sd.ShadowDepth = 6; $sd.Direction = 270; $host2.Effect = $sd
    [void]$ui.DoneMark.Children.Add($host2)
    $a = New-Object Windows.Media.Animation.DoubleAnimation 12.0, 0.0, ([Windows.Duration][TimeSpan]::FromMilliseconds(450))
    $a.BeginTime = [TimeSpan]::FromMilliseconds(1000); $a.EasingFunction = New-Object Windows.Media.Animation.CubicEase
    $p.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, $a)
    $sc = New-Object Windows.Media.ScaleTransform 1, 1, 27, 27; $host2.RenderTransform = $sc
    $pop = New-Object Windows.Media.Animation.DoubleAnimation 1.0, 1.08, ([Windows.Duration][TimeSpan]::FromMilliseconds(250))
    $pop.AutoReverse = $true; $pop.BeginTime = [TimeSpan]::FromMilliseconds(1350)
    $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $pop); $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $pop)
}
function Show-Done {
    $script:DoneShown = $true
    Show-Page 'Kurulum'; Show-Screen 'DoneScreen'
    $ui.SetupBadge.Visibility = 'Collapsed'
    $win.TaskbarItemInfo.ProgressState = 'None'
    if (-not $script:Expected.Count) {
        $flag = Join-Path $work 'apps.flag'
        $script:Apps = if (Test-Path -LiteralPath $flag) { ([string](Get-Content -LiteralPath $flag -Raw)).Trim().ToLowerInvariant() } else { 'off' }
    }
    if ($script:Gpu -eq 'nvidia' -and -not $script:DisplayStepDone) {
        # the last step before the summary: the display settings, read from the driver
        $script:DoneDisplay = $true
        $ui.EkTitle.Text = 'Ekran ayarları'
        $ui.EkDone.Visibility = 'Visible'
        Show-Page 'Ekran'
        return
    }
    Show-DoneMark; Show-Summary
    if ($script:Gpu -eq 'nvidia') {
        $ui.VibrancePanel.Visibility = 'Collapsed'; $ui.SkipBtn.Visibility = 'Collapsed'; $ui.ApplyBtn.Content = 'Bitir'
        $ui.DoneSub.Text = 'Bilgisayar kullanıma hazır.'
    }
    elseif ($script:Gpu -eq 'amd') {
        $ui.VibranceLabel.Text = 'Renk doygunluğu'; $ui.Vibrance.Minimum = 100; $ui.Vibrance.Maximum = 200; $ui.Vibrance.Value = 100
    }
    elseif ($script:Gpu -ne 'nvidia') {
        $ui.VibrancePanel.Visibility = 'Collapsed'; $ui.SkipBtn.Visibility = 'Collapsed'; $ui.ApplyBtn.Content = 'Kapat'
        $ui.DoneSub.Text = 'Bilgisayar kullanıma hazır.'
    }
    $ui.VibranceValue.Text = '%' + [int]$ui.Vibrance.Value
    Install-AppShortcut
}
# the mode screen tells when the last setup ran
function Enter-Kurulum([switch]$First) {
    if (-not $First) { return }
    $last = @(Get-Runs) | Select-Object -First 1
    if ($last) {
        $ui.LastRunNote.Text = "Son kurulum: $(Format-When $last.Start) · $($last.Mode) · $($last.Result)"
        $ui.LastRunNote.Visibility = 'Visible'
    }
}

$ui.WelcomeGo.Add_Click({ Set-WelcomePage 1 })
$ui.WelcomeBack.Add_Click({ if ($script:CheckTimer) { $script:CheckTimer.Stop() }; Set-WelcomePage 0 })
$ui.WelcomeNext.Add_Click({ Show-ModeScreen })
$ui.ModeVanilla.Add_Checked({ $ui.ModeNote.Text = 'Windows ayarları varsayılan durumuna döner. Ekran kartı sürücüsü kalır. Bitince bilgisayar bir kez yeniden başlar.' })
foreach ($rb in 'ModeAllIn', 'ModeXbox', 'ModeStore') { $ui[$rb].Add_Checked({ $ui.ModeNote.Text = 'Önce bekleyen Windows güncellemeleri kurulur. Sonra bilgisayar 3 kez yeniden başlar; her açılışta bu pencere kaldığı yerden devam eder.' }) }
$ui.StartBtn.Add_Click({
    if ($ui.ModeVanilla.IsChecked) { $script:Mode = 'vanilla'; $script:Apps = 'off' }
    else { $script:Mode = 'full'; $script:Apps = if ($ui.ModeXbox.IsChecked) { 'xbox' } elseif ($ui.ModeStore.IsChecked) { 'store' } else { 'off' } }
    $script:Expected = @(Get-ExpectedSteps $script:Mode $script:Apps $script:Gpu)
    $ui.ModeTitle.Text = $modeNames["$($script:Mode)$(if ($script:Mode -eq 'full') { '-' + $script:Apps })"]
    $rows = @(Get-StepRows -Expected $script:Expected -Lines @() -Running '')
    Set-Rows $rows
    if ($rows.Count) { $r0 = $rows[0]; $r0.State = 'Run'; Set-ActiveStep $r0 }
    if ($script:Mode -eq 'full') { $ui.RestartInfo.Text = 'Yeniden başlatma 0 / 3 · bilgisayar açılınca bu pencere kendiliğinden açılır.'; $ui.RestartChip.Visibility = 'Visible' }
    Show-Screen 'ProgressScreen'
    $script:StartedAt = Get-Date
    if ($Demo) { Start-Demo } else { Start-Worker @('-Mode', $script:Mode, '-Apps', $script:Apps, '-Ui') }
    $ui.SetupBadge.Visibility = 'Visible'
    $script:Timer.Start()
})
# the log: hidden under the steps until asked for
$ui.MoreBtn.Add_Click({
    $open = $ui.LogBox.Visibility -ne 'Visible'
    $ui.LogBox.Visibility = if ($open) { 'Visible' } else { 'Collapsed' }
    $ui.MoreBtn.Content = if ($open) { 'Ayrıntıları gizle' } else { 'Ayrıntıları göster' }
})
$ui.CopyLogBtn.Add_Click({ try { [Windows.Clipboard]::SetText($ui.Log.Text); Show-Toast 'Kayıt kopyalandı' } catch { } })
$ui.OpenFolderBtn.Add_Click({ Open-Folder $script:CurrentRun })
# the X button: the moving ice surface under a dark veil, as in the preview
$ui.XLink.Add_SizeChanged({ param($s, $e)
    $w = [int][math]::Round($s.ActualWidth); $h = [int][math]::Round($s.ActualHeight); if ($w -lt 4) { return }
    [void]$s.ApplyTemplate(); $shade = $s.Template.FindName('XShade', $s); if (-not $shade) { return }
    if ($script:XTile) { $script:XTile.Dead = $true }
    $script:XTile = New-Object Cullewie.ShaderTile $w, $h, 9.0, 6.0, 0.5, 0.0, 1.0, $false
    $script:XTile.Host = $s; [Cullewie.Fx]::Add($script:XTile)
    $shade.Background = New-Object Windows.Media.ImageBrush $script:XTile.Bitmap
})
$ui.XLink.Add_Click({ Start-Process 'https://x.com/cullewie' })

# ---------- -Demo: the setup played through without running anything ----------
# Every screen works as in a real run; the steps advance on a timer, the log shows what a real step writes, and
# nothing on the PC changes: no worker, no restart, no cleanup, no display change.
$script:DemoLog = @{
    'Windows Update' = @('Searching for updates…', 'KB5072033 (2026-11 cumulative) 412 MB: downloading', 'KB5072033: installing', 'installed 1/1, restart not required')
    'DDU (driver cleanup)' = @('Display Driver Uninstaller: downloading', 'SHA256 OK', 'RunOnce + safeboot minimal set')
    'Defender Optimize' = @('Defender settings queued for safe mode')
    'Restart (safe mode)' = @('bcdedit /set {current} safeboot minimal', 'Restart 1/3: safe mode')
    'DDU' = @('DDU -silent -cleannvidia', 'NVIDIA packages removed')
    'Defender (safe mode)' = @('Defender: real-time ON, cloud sample OFF', 'bcdedit /deletevalue safeboot')
    'Restart (after safe mode)' = @('Restart 2/3: normal mode')
    'Internet' = @('ping 1.1.1.1: 9 ms', 'DNS OK')
    'NVIDIA Driver' = @('Latest driver for this card: downloading', 'signature: NVIDIA Corporation, valid', 'stripped: telemetry, NVIDIA App, HD Audio', 'setup -s -clean: exit 0')
    'NVIDIA Settings (profile, P0, refresh rate)' = @('Importing profiles: Base Profile 44, Counter-strike 2 39 settings', 'P-state: P0', 'refresh rate: highest')
    'AMD Driver' = @('Latest driver for this card: downloading', 'signature valid', 'installed')
    'AMD Settings (Adrenalin, refresh rate)' = @('Adrenalin settings applied', 'refresh rate: highest')
    'Highest Refresh Rate' = @('refresh rate: highest')
    'Power Plan On' = @('CULLEWIE999 (99999999-...) from Ultimate Performance', 'sleep never, display off never, hibernate off', 'Power plan: CULLEWIE999 active')
    'Timer Resolution On' = @('SetTimerResolution 5000 (0.5 ms)', 'service: automatic, running')
    'Windows Tweaks (apps, widgets, Copilot, settings)' = @('registry values applied', 'BitLocker: off, System Restore: off', 'Visual C++ 2005-2022 installed')
    'Microsoft Store / Xbox apps' = @('Microsoft.WindowsStore: installed', 'Gaming Services: installed')
    'Display: full-screen scaling and vibrance' = @('Scaling: monitor')
    'Services Off' = @('services: manual/disabled')
    'Restart (final)' = @('Restart 3/3')
    'Back to Windows defaults (vanilla)' = @('registry defaults restored', 'services: Windows defaults')
}
function Start-Demo {
    $script:DemoLines = New-Object Collections.ArrayList
    $script:DemoIdx = 0; $script:DemoSub = 0; $script:DemoDone = $false
    $script:DemoNext = (Get-Date).AddMilliseconds(900); $script:DemoRunning = ''
    $script:DemoRun = Join-Path $script:LogRoot ((Get-Date).ToString('yyyyMMdd-HHmmss') + '-' + $(if ($script:Mode -eq 'vanilla') { 'vanilla' } else { "full-$($script:Apps)" }))
    $ui.Log.Text = ''
    Add-DemoLog "$((Get-Specs | ForEach-Object { $_[2] }) -join ' · ')"
    $script:DemoTimer = New-Object Windows.Threading.DispatcherTimer
    $script:DemoTimer.Interval = [TimeSpan]::FromMilliseconds(150)
    $script:DemoTimer.Add_Tick({ try { Step-Demo } catch { } })
    $script:DemoTimer.Start()
}
function Add-DemoLog([string]$Text) {
    $ui.Log.AppendText((Get-Date).ToString('HH:mm:ss') + '  ' + $Text + "`r`n"); $ui.Log.ScrollToEnd()
}
function Step-Demo {
    if ((Get-Date) -lt $script:DemoNext) {
        # the card's number climbs while the step runs: the share of steps done plus this step's part
        if ($script:DemoRunning -and $script:DemoSpan -gt 0) {
            $part = 1 - (($script:DemoNext - (Get-Date)).TotalMilliseconds / $script:DemoSpan)
            $n = [math]::Max(1, $script:Expected.Count)
            $p = [int][math]::Floor(100 * ($script:DemoIdx + [math]::Max(0, [math]::Min(1, $part))) / $n)
            if ($p -gt $script:LastPct) { $script:LastPct = $p; Set-Progress $p }
            $script:StepPart = [math]::Max(0, [math]::Min(0.999, $part))
        }
        return
    }
    $steps = @($script:Expected)
    if ($script:DemoIdx -ge $steps.Count) { $script:DemoTimer.Stop(); $script:DemoDone = $true; return }
    $key = $steps[$script:DemoIdx].Key
    $log = @($script:DemoLog[$key])
    if (-not $script:DemoRunning) {
        $script:DemoRunning = $key; $script:DemoSub = 0
        $ui.ActiveCard.Opacity = 1
        Add-DemoLog "== $key"
    }
    # the extra setup: one app after another, each a row of its own (as the real ##step lines)
    if ($false) { }
    elseif ($script:DemoSub -lt $log.Count) {
        Add-DemoLog $log[$script:DemoSub]; $script:DemoSub++
        $ms = if ($key -like 'Restart*') { 1300 } else { 700 + (Get-Random -Maximum 900) }
        $script:DemoSpan = $ms * ($log.Count - $script:DemoSub + 1); $script:DemoNext = (Get-Date).AddMilliseconds($ms); return
    }
    [void]$script:DemoLines.Add("$(Get-Date -Format s)`t$key`t$(if ($key -like 'Restart*') { 'INFO' } else { 'PASS' })")
    $script:DemoRunning = ''; $script:DemoIdx++
    $script:DemoNext = (Get-Date).AddMilliseconds($(if ($key -like 'Restart*') { 2200 } else { 650 }))
    # a restart: the card says so for a moment, as the real window does before the PC goes down
    if ($key -like 'Restart*') { $script:ActiveKey = '' }
}
function Get-DemoState {
    [pscustomobject]@{ Run = $script:DemoRun; Lines = @($script:DemoLines); Running = $(if ($script:DemoRunning) { ConvertTo-StepFileName $script:DemoRunning } else { '' }); RunningLog = ''; Status = '' }
}

Initialize-Dust
[void]$ui.WelcomeLogo.Children.Add((New-LogoTile 112))
if ($true) {
    try { try { $win.Icon = New-LogoIcon } catch { $win.Icon = New-LogoBitmap 64 } } catch { }
    $ui.TitleMark.Width = 18; $ui.TitleMark.Height = 18; $ui.TitleMark.Background = $null; $ui.TitleMark.CornerRadius = New-Object Windows.CornerRadius 4.5
    try { $ui.TitleMark.Child = New-LogoFlat 18 } catch { }
}

# the failed run, opened on the Kayıtlar page
$ui.OpenLogBtn.Add_Click({ $script:OpenRun = $script:CurrentRun; Show-Page 'Kayitlar' })
$ui.SetupBadge.Add_MouseLeftButtonUp({ Show-Page 'Kurulum' })
$ui.RestartBtn.Add_Click({ if ($Demo) { Show-Toast 'Önizleme: yeniden başlatılmadı' } else { shutdown -r -t 5 } })
$ui.Vibrance.Add_ValueChanged({ $ui.VibranceValue.Text = '%' + [int]$ui.Vibrance.Value })
$ui.VibMinus.Add_Click({ $ui.Vibrance.Value = [math]::Max($ui.Vibrance.Minimum, $ui.Vibrance.Value - 1) })
$ui.VibPlus.Add_Click({ $ui.Vibrance.Value = [math]::Min($ui.Vibrance.Maximum, $ui.Vibrance.Value + 1) })
# the whole row drags (not only its 2 px line); the wheel and the arrow keys move it one step
function Set-VibranceFromMouse($e) {
    $s = $ui.Vibrance; $w = $s.ActualWidth
    if ($w -le 0) { return }
    $t = [math]::Max(0.0, [math]::Min(1.0, $e.GetPosition($s).X / $w))
    $s.Value = [math]::Round([double]$s.Minimum + $t * ([double]$s.Maximum - [double]$s.Minimum))
}
$ui.Vibrance.Add_PreviewMouseLeftButtonDown({ param($s, $e) [void]$s.Focus(); [void]$s.CaptureMouse(); Set-VibranceFromMouse $e; $e.Handled = $true })
$ui.Vibrance.Add_PreviewMouseMove({ param($s, $e) if ($s.IsMouseCaptured) { Set-VibranceFromMouse $e } })
$ui.Vibrance.Add_PreviewMouseLeftButtonUp({ param($s, $e) if ($s.IsMouseCaptured) { $s.ReleaseMouseCapture() } })
$ui.Vibrance.Add_PreviewMouseWheel({ param($s, $e) $s.Value = [math]::Max([double]$s.Minimum, [math]::Min([double]$s.Maximum, $s.Value + [math]::Sign($e.Delta))); $e.Handled = $true })
# the end: disk cleanup once, then Cleanup.ps1 restarts Windows itself (closing this window does not stop it)
function Start-Cleanup([string]$Before = '') {
    if ($script:CleanupStarted) { return }
    $script:CleanupStarted = $true
    $ui.ApplyBtn.IsEnabled = $false; $ui.SkipBtn.IsEnabled = $false
    $ui.DoneNote.Foreground = $brush.Dim; $ui.DoneNote.Text = ($Before + 'Disk temizleniyor… Birkaç dakika sürebilir, bitince bilgisayar yeniden başlar.').Trim()
    $script:CleanupResult = Join-Path $env:TEMP ('cullewie-cleanup-' + [guid]::NewGuid().ToString('N') + '.txt')
    $cleanup = Join-Path $PSScriptRoot 'Scripts\Windows\Cleanup.ps1'
    $script:Cleaner = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$cleanup`"", '-ResultPath', "`"$($script:CleanupResult)`"", '-Restart') -WindowStyle Hidden -PassThru
    $script:CleanupBefore = $Before
    $script:CleanupTimer.Start()
}
$script:CleanupTimer = New-Object Windows.Threading.DispatcherTimer
$script:CleanupTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$script:CleanupTimer.Add_Tick({
    if (-not $script:Cleaner.HasExited) { return }
    $script:CleanupTimer.Stop()
    $freed = 0L
    try { $freed = [int64](((Get-Content -LiteralPath $script:CleanupResult -Raw) -replace '^freed=', '').Trim()) } catch { }
    $text = if ($freed -ge 1GB) { ([double]$freed / 1GB).ToString('0.0', $tr) + ' GB' } else { [string][int][math]::Round([math]::Max(0, $freed) / 1MB) + ' MB' }
    $ui.DoneNote.Foreground = $brush.Pass
    $ui.DoneNote.Text = ($script:CleanupBefore + "Disk temizlendi: $text yer açıldı. Bilgisayar 10 saniye içinde yeniden başlıyor.").Trim()
})
# closing the window on the Done screen is the same as skipping (never for -Snapshot: it once restarted the PC from a test)
$win.Add_Closing({ if (-not $Snapshot -and -not $Demo -and $script:DoneShown) { Start-Cleanup } })
# the display step's Devam: on to the summary (changes not applied stay as they are on the driver)
$ui.EkDone.Add_Click({
    $script:DoneDisplay = $false; $script:DisplayStepDone = $true
    $ui.EkDone.Visibility = 'Collapsed'; $ui.EkTitle.Text = 'Ekran'
    Show-Done
})
$ui.SkipBtn.Add_Click({ if ($Demo) { $ui.DoneNote.Text = 'Önizleme: disk temizliği ve yeniden başlatma atlandı.'; return }; Start-Cleanup 'Renk ayarına dokunulmadı. ' })
$ui.ApplyBtn.Add_Click({
    if ($Demo) { $ui.DoneNote.Text = "Önizleme: $($ui.VibranceLabel.Text) $($ui.VibranceValue.Text) uygulanmadı; hiçbir şey değişmedi."; return }
    if ($ui.VibrancePanel.Visibility -ne 'Visible') { Start-Cleanup; return }
    $ui.ApplyBtn.IsEnabled = $false; $ui.SkipBtn.IsEnabled = $false
    $ui.DoneNote.Foreground = $brush.Dim; $ui.DoneNote.Text = 'Uygulanıyor…'
    $display = Join-Path $PSScriptRoot 'Scripts\GPU\Display-Options.ps1'
    $script:Applier = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$display`"", '-Scaling', 'no', '-Level', [string][int]$ui.Vibrance.Value) -WindowStyle Hidden -PassThru
    $script:ApplyTimer.Start()
})
$script:ApplyTimer = New-Object Windows.Threading.DispatcherTimer
$script:ApplyTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$script:ApplyTimer.Add_Tick({
    if (-not $script:Applier.HasExited) { return }
    $script:ApplyTimer.Stop()
    if ($script:Applier.ExitCode -eq 0) { Start-Cleanup "$($ui.VibranceLabel.Text) $($ui.VibranceValue.Text) olarak ayarlandı. " }
    else { $ui.DoneNote.Foreground = $brush.Fail; $ui.DoneNote.Text = "Ayarlanamadı (çıkış kodu $($script:Applier.ExitCode)). Ekran sayfasından ayarlayabilirsin."; $ui.ApplyBtn.IsEnabled = $true }
})
$ui.CloseBtn.Add_Click({ $win.Close() })
$ui.MinBtn.Add_Click({ $win.WindowState = 'Minimized' })
$ui.TitleBar.Add_MouseLeftButtonDown({ $win.DragMove() })
# at sign-in other windows (a terminal, the desktop) open on top of it: bring it to the front once
$win.Add_ContentRendered({ $win.Topmost = $true; $win.Activate(); $win.Topmost = $false })
$script:Timer = New-Object Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(800)
$script:Timer.Add_Tick({ try { Update-Progress } catch { } })

# the other pages wire their controls now that the window exists
foreach ($p in 'Sistem', 'Ekran', 'Kayitlar') { try { & "Initialize-$p" } catch { } }

if ($Snapshot) {
    New-Item -ItemType Directory -Force -Path $Snapshot | Out-Null
    $script:SnapshotMode = $true
    $win.WindowStartupLocation = 'Manual'; $win.Left = -4000; $win.Top = 0; $win.ShowActivated = $false
    $win.Show()
    function Save-Shot([string]$Name) {
        $win.UpdateLayout()
        $win.Dispatcher.Invoke([Action]{ }, [Windows.Threading.DispatcherPriority]::Background)
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$win.ActualWidth, [int]$win.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($win)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create((Join-Path $Snapshot $Name)); $enc.Save($fs); $fs.Close()
    }
    $script:Entered['Kurulum'] = $true; Show-Page 'Kurulum'; Enter-Kurulum -First
    Show-Screen 'WelcomeScreen'; Save-Shot '00-hosgeldin.png'; try { $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; foreach ($fv in @(@('yok', ''), @('yari', '#99FFFFFF'), @('tam', '#FFFFFFFF'))) { foreach ($z in 24, 32) { $script:LogoFrame = $fv[1]; $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create((New-LogoBitmap $z))); $fs = [IO.File]::Create((Join-Path $Snapshot "cerceve-$($fv[0])-$z.png")); $e.Save($fs); $fs.Close() } }; $script:LogoFrame = ''
            foreach ($z in 24, 32, 48, 64) { $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create((New-LogoBitmap $z))); $fs = [IO.File]::Create((Join-Path $Snapshot "ikon$z.png")); $e.Save($fs); $fs.Close() } } catch { }
if ($script:IconBytes) { [IO.File]::WriteAllBytes((Join-Path $Snapshot 'cullewie.ico'), $script:IconBytes) }
    Show-Screen 'ModeScreen'; Show-Specs; Save-Shot '01-kurulum.png'
    $script:Gpu = 'nvidia'; $script:Expected = @(Get-ExpectedSteps 'full' 'off' 'nvidia'); $ui.ModeTitle.Text = 'All-in'
    $t = "`t"; $shotLines = @("x${t}DDU (driver cleanup)${t}PASS", "x${t}Defender Optimize${t}PASS", "x${t}Restart (safe mode)${t}INFO", "x${t}DDU${t}FAIL")
    Set-Rows @(Get-StepRows -Expected $script:Expected -Lines $shotLines -Running 'Defender--safe-mode-')
    $ui.Current.Text = 'Güvenli modda Defender'; $ui.Bar.Value = 25; $ui.Percent.Text = '%25'
    $ui.SetupBadge.Visibility = 'Visible'; $ui.SetupBadgeText.Text = 'Güvenli modda Defender'; $ui.SetupBadgeBar.Value = 25; $ui.SetupBadgePct.Text = '%25'
    $ui.RestartInfo.Text = 'Yeniden başlatma 1 / 3 · bilgisayar açılınca bu pencere kendiliğinden açılır.'
    Show-Banner 'Hata veren adım: DDU: eski sürücü temizliği. Kurulum devam edebiliyorsa devam ediyor; ayrıntılar kayıtta.'
    $ui.Log.Text = "Defender settings applied`r`n"; $ui.LogPath.Text = 'Kayıt: C:\ProgramData\Cullewie\Logs\20261123-120000-full-off'
    Show-Screen 'ProgressScreen'; Save-Shot '02-ilerleme.png'
    $script:DoneShown = $false
    $ui.SetupBadge.Visibility = 'Collapsed'
    Show-Screen 'DoneScreen'; Show-DoneMark; Show-Summary; Save-Shot '03-hazir.png'
    foreach ($p in 'Sistem', 'Ekran', 'Kayitlar') {
        $script:Entered[$p] = $true
        Show-Page $p
        try { & "Show-${p}Snapshot" } catch { $_ | Out-File (Join-Path $Snapshot "$p-hata.txt") }
    }
    $win.Close()
    return
}

# -Shortcut (Web.ps1 -Done): only the Start menu entry, no window
if ($Shortcut) { Install-AppShortcut; return }
$script:AppMode = [bool]$Page -and $Page -ne 'Kurulum'
if ($Demo) {
    $win.Title = "cullewie's apps · önizleme"
    Show-Page 'Kurulum'; Show-Screen 'WelcomeScreen'
}
elseif ($Done) {
    # one time only: remove the task first, record this boot for the test log, then ask the last question
    Unregister-ScheduledTask -TaskName $doneTask -Confirm:$false -ErrorAction SilentlyContinue
    try { . (Join-Path $PSScriptRoot 'Scripts\TestLog.ps1'); Save-BootEvents } catch { }
    Show-Page 'Kurulum'
    try { Write-TestStep 'Ready' 'INFO' } catch { }
    Show-Done
}
elseif ($Auto -or $Vanilla -or $Continue) {
    # started by another tool (All-in), with CULLEWIE_MODE=vanilla, or after a Windows Update restart (the mode saved
    # before it: apps.flag store / xbox, no file = All-in; the Launcher removes its logon task itself): no mode screen,
    # the same start as pressing Başlat
    Show-Page 'Kurulum'
    if ($Vanilla) { $ui.ModeVanilla.IsChecked = $true }
    elseif ($Continue) {
        $flag = Join-Path $work 'apps.flag'
        $saved = if (Test-Path -LiteralPath $flag) { ([string](Get-Content -LiteralPath $flag -Raw)).Trim().ToLowerInvariant() } else { 'off' }
        $ui[$(switch ($saved) { 'xbox' { 'ModeXbox' } 'store' { 'ModeStore' } default { 'ModeAllIn' } })].IsChecked = $true
    }
    else { $ui.ModeAllIn.IsChecked = $true }
    $win.Add_ContentRendered({ $ui.StartBtn.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
}
elseif ($Resume -or $SafeScript) {
    Show-Page 'Kurulum'
    if ($Resume) { Start-Worker @('-ResumeFullSetup', '-Ui') }
    Show-Screen 'ProgressScreen'
    $ui.Current.Text = 'Devam ediliyor…'
    $ui.SetupBadge.Visibility = 'Visible'
    $script:Timer.Start()
}
else {
    Show-Page $(if ($Page) { $Page } else { 'Kurulum' })
    if (-not $script:AppMode) { Show-Screen 'WelcomeScreen' }
    Install-AppShortcut
}
[void]$win.ShowDialog()
}
catch {
    # no window (for example in safe mode): the work still runs to the end
    if ($Snapshot) { $_ | Out-String | Out-File (Join-Path $Snapshot 'hata.txt') -Encoding utf8 }
    if ($script:Worker) { try { $script:Worker.WaitForExit() } catch { } }
}