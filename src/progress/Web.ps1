# cullewie's apps: the setup window. A copy of cullewie-s-progress that runs only All-in; at the end the apps window
# (C:\ProgramData\Cullewie\Apps\Apps.ps1) installs the apps, and the summary comes after it, last.
# WebView2 (the Edge engine in Windows 11) draws Scripts\App\web\index.html,
# built from the design preview, so the window looks exactly like it. This script does the real work and tells the
# page what happens; the page tells this script what the user picked (postMessage, JSON both ways).
# The setup itself is Launcher.ps1 -Ui, started as a hidden process; this window follows its run log
# (C:\ProgramData\Cullewie\Logs: current.txt, steps.log, NN-<step>.log) and never runs a setup step itself.
#   (no switch)          welcome, checks, this PC and the modes: All-in, Xbox & Store, Only Store, Vanilla
#   -Resume              logon task after the safe-mode restart: runs Launcher -ResumeFullSetup -Ui and follows it
#   -SafeScript <path>   safe mode: runs the safe-mode script FIRST, then shows its progress (a window that fails to
#                        open can never keep the PC in safe mode)
#   -Done                one-time logon task after the last restart: the display step, then the summary
#   -Display             only the display step, from cullewie's apps (its Ekran ayarları button): the settings go to
#                        the driver, then the window closes
#   -Auto                starts All-in without the mode screen (CULLEWIE_AUTO=all-in)
#   -Vanilla             starts Vanilla Mode without the mode screen (CULLEWIE_MODE=vanilla)
#   -Continue            logon task after a Windows Update restart: starts the full setup again in the saved mode
#   -Demo                the page plays the setup through by itself; nothing is started or written
#   -TestLogs <folder>   tests: follows the run log in that folder; a sleeping process stands in for the Launcher
# The run's logs go to the developer live (Send-Logs.ps1 from the apps folder, names hidden): at each new step line,
# at least every minute while they change, and once more at the summary; every upload is kept as its own snapshot.
param([switch]$Resume, [string]$SafeScript = '', [switch]$Done, [switch]$Auto, [switch]$Vanilla, [switch]$Continue, [switch]$Demo,
      [switch]$Display, [string]$Folder = '', [string]$TestLogs = '')

$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$script:Worker = $null
if ($SafeScript) {
    $script:Worker = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$SafeScript`"") -WindowStyle Hidden -PassThru
}

try {
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
# its own taskbar button with the logo, not one grouped under PowerShell (set before the window exists)
try {
    Add-Type -Namespace Cullewie -Name WebShell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
    [void][Cullewie.WebShell]::SetCurrentProcessExplicitAppUserModelID('Cullewie.Progress')
}
catch { }
$wv2 = Join-Path $PSScriptRoot 'Scripts\App\WebView2'
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Wpf.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($wv2)
if (-not $Folder) { $Folder = Join-Path $PSScriptRoot 'Scripts\App\web' }
$ErrorActionPreference = 'Continue'

. (Join-Path $PSScriptRoot 'Scripts\App\Core.ps1')
if ($TestLogs) { $script:LogRoot = $TestLogs; $statusPath = Join-Path $TestLogs 'ui-status.txt' }
# the display step uses the Ekran page's driver functions (its window part is not loaded)
$script:PageXaml = @{}; $script:AppRoot = $PSScriptRoot
. (Join-Path $PSScriptRoot 'Scripts\App\Ekran.ps1')

$script:Mode = 'full'; $script:Apps = 'off'; $script:Gpu = Get-Gpu
$script:Expected = @(); $script:StartedAt = [datetime]::MinValue; $script:Finished = $false
$script:LogFile = ''; $script:LogSent = 0; $script:DoneShown = $false; $script:CleanupStarted = $false
$modeOf = @{ allin = @('full', 'off'); xbox = @('full', 'xbox'); store = @('full', 'store'); vanilla = @('vanilla', 'off') }

$win = New-Object Windows.Window
$win.Title = "cullewie's apps"; $win.Width = 1060; $win.Height = 680
$win.WindowStyle = 'None'; $win.ResizeMode = 'CanMinimize'; $win.WindowStartupLocation = 'CenterScreen'
$win.Background = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(6, 7, 8))
$ico = Join-Path $PSScriptRoot 'Scripts\App\web\cullewie.ico'
if (Test-Path -LiteralPath $ico) { try { $win.Icon = (New-Object Windows.Media.Imaging.IconBitmapDecoder ([Uri]$ico), ([Windows.Media.Imaging.BitmapCreateOptions]::None), ([Windows.Media.Imaging.BitmapCacheOption]::OnLoad)).Frames[0] } catch { $_ | Out-String | Out-File (Join-Path $env:TEMP 'cullewie-web-icon.txt') } }
$win.TaskbarItemInfo = New-Object Windows.Shell.TaskbarItemInfo
$wv = New-Object Microsoft.Web.WebView2.Wpf.WebView2
$cp = New-Object Microsoft.Web.WebView2.Wpf.CoreWebView2CreationProperties
$cp.UserDataFolder = Join-Path $env:LOCALAPPDATA 'cullewie\WebView2'
$wv.CreationProperties = $cp
$wv.DefaultBackgroundColor = [Drawing.Color]::FromArgb(255, 6, 7, 8)
$win.Content = $wv

function Send-Page($Message) {
    try { $wv.CoreWebView2.PostWebMessageAsJson((ConvertTo-Json -InputObject $Message -Depth 8 -Compress)) } catch { }
}
function Invoke-Later([scriptblock]$Do, [int]$Ms = 40) {
    $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds($Ms)
    $t.Tag = $Do; $t.Add_Tick({ param($s) $s.Stop(); & $s.Tag }); $t.Start()
}

# ---------- what the page shows first ----------
function Get-Checks {
    $defs = @(
        @('admin', 'shield', 'Yönetici izni', 'Ayarlar sistem düzeyinde değiştiği için gerekli.'),
        @('net', 'wifi', 'İnternet bağlantısı', 'Sürücü ve güncellemeler internetten indirilir.'),
        @('win', 'windows', 'Windows sürümü', 'Windows 11 gerekli.'),
        @('power', 'bolt', 'Güç kaynağı', 'Kurulum sırasında bilgisayar kapanmamalı.'),
        @('restart', 'power', 'Yeniden başlatmalar', 'Bilgisayar 3 kez yeniden başlar; açık işlerini kaydet.'))
    foreach ($d in $defs) {
        $r = Get-CheckResult $d[0]
        , @($d[1], $d[2], $(if ($r[2]) { $r[2] } else { $d[3] }), $r[0], $r[1])
    }
}
function Get-Groups {
    @(foreach ($g in @(Get-SummaryGroups)) {
        while ($g.Count -eq 1 -and $g[0] -is [array]) { $g = $g[0] }
        , @($g[0], $g[1], [object[]]@($g[2]))
    })
}
function Get-SavedApps {
    $flag = Join-Path $work 'apps.flag'
    if (Test-Path -LiteralPath $flag) { ([string](Get-Content -LiteralPath $flag -Raw)).Trim().ToLowerInvariant() } else { 'off' }
}
function Get-PageMode { if ($script:Mode -eq 'vanilla') { 'vanilla' } elseif ($script:Apps -in 'xbox', 'store') { $script:Apps } else { 'allin' } }

# ---------- the setup ----------
function Start-Worker([string[]]$Arguments) {
    if ($TestLogs) { $script:Worker = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-Command', 'Start-Sleep 3600') -WindowStyle Hidden -PassThru; return }
    $launcher = Join-Path $PSScriptRoot 'Launcher.ps1'
    Remove-Item -LiteralPath $statusPath -Force -ErrorAction SilentlyContinue
    $script:Worker = Start-Process -FilePath $ps -ArgumentList (@('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$launcher`"") + $Arguments) -WindowStyle Hidden -PassThru
}
function Start-Setup([string]$PageMode) {
    if ($script:StartedAt -ne [datetime]::MinValue) { return }
    $m = $modeOf[$PageMode]; if (-not $m) { return }
    $script:Mode = $m[0]; $script:Apps = $m[1]
    $script:Expected = @(Get-ExpectedSteps $script:Mode $script:Apps $script:Gpu)
    $script:StartedAt = Get-Date; $script:Fresh = $true
    Start-Worker @('-Mode', $script:Mode, '-Apps', $script:Apps, '-Ui')
    $win.TaskbarItemInfo.ProgressState = 'Normal'
    Send-Run @(Get-StepRows -Expected $script:Expected -Lines @() -Running (ConvertTo-StepFileName $script:Expected[0].Key)) @() '' 'run' ''
    $script:Timer.Start()
}
function Set-ModeFromRun([string]$Run) {
    $leaf = Split-Path $Run -Leaf
    if ($leaf -match '-vanilla$') { $script:Mode = 'vanilla'; $script:Apps = 'off' }
    elseif ($leaf -match '-full-(off|store|xbox)$') { $script:Mode = 'full'; $script:Apps = $Matches[1] }
    $script:Expected = @(Get-ExpectedSteps $script:Mode $script:Apps $script:Gpu)
}
function Send-Run($Rows, $Log, [string]$Path, [string]$Phase, [string]$Banner, $Groups = $null) {
    $steps = @(foreach ($r in $Rows) {
        $i = $script:StepInfo[$r.Key]
        @{ t = $r.Label; s = $(if ($i) { $i[0] } else { '' }); i = $(if ($i) { $i[1] } else { 'gear' }); r = $(if ($i) { $i[2] } else { 0 }); st = $r.State }
    })
    # the step on the card: the one running; after a restart step, that step until the PC is back
    $cur = -1
    if ($Phase -eq 'restart') { for ($k = $steps.Count - 1; $k -ge 0; $k--) { if ($steps[$k].st -in 'Pass', 'Fail' -and $Rows[$k].Key -like 'Restart*') { $cur = $k; break } } }
    if ($cur -lt 0) { for ($k = 0; $k -lt $steps.Count; $k++) { if ($steps[$k].st -eq 'Run') { $cur = $k; break } } }
    if ($cur -lt 0) { for ($k = 0; $k -lt $steps.Count; $k++) { if ($steps[$k].st -eq 'Wait') { $cur = $k; break } } }
    if ($cur -lt 0) { $cur = [math]::Max(0, $steps.Count - 1) }
    $msg = @{ type = 'run'; steps = [object[]]$steps; cur = $cur; log = [object[]]@($Log); path = $Path; phase = $Phase; banner = $Banner }
    if ($Groups) { $msg.groups = [object[]]$Groups }
    Send-Page $msg
    $done = @($Rows | Where-Object { $_.State -in 'Pass', 'Fail' }).Count
    if ($Rows.Count) { $win.TaskbarItemInfo.ProgressValue = $done / $Rows.Count }
}
# new lines of the running step's log since the last look
function Get-NewLogLines([string]$File) {
    if (-not $File) { return @() }
    if ($File -ne $script:LogFile) { $script:LogFile = $File; $script:LogSent = 0 }
    $all = @((Read-Shared $File) -split "`r?`n" | Where-Object { $_.Trim() })
    if ($all.Count -le $script:LogSent) { return @() }
    $new = @($all[$script:LogSent..($all.Count - 1)]); $script:LogSent = $all.Count
    @($new | Select-Object -Last 40)
}
function Update-Live {
    $state = Get-RunState -Root $script:LogRoot -StatusPath $statusPath
    $workerDone = (-not $script:Worker) -or $script:Worker.HasExited
    $run = $state.Run
    # a fresh start skips an older run's log; after a restart (-Resume) the run began before this window and is followed
    if ($run -and $script:Fresh -and (Get-Item -LiteralPath $run).CreationTime -lt $script:StartedAt.AddSeconds(-5)) { $run = $null }
    if (-not $run) {
        if ($workerDone -and $script:Worker) {
            $script:Timer.Stop(); $win.TaskbarItemInfo.ProgressState = 'Error'
            $rows = @(Get-StepRows -Expected $script:Expected -Lines @() -Running '')
            Send-Run $rows @() '' 'stopped' $(if ($state.Status) { ConvertTo-TurkishStatus $state.Status } else { 'Kurulum hiç başlamadı. Pencereyi kapatıp yeniden dene.' })
        }
        return
    }
    if (-not $script:Expected.Count) { Set-ModeFromRun $run }
    $script:LiveRun = $run; $script:LiveLines = @($state.Lines).Count
    $rows = @(Get-StepRows -Expected $script:Expected -Lines $state.Lines -Running $state.Running)
    $fails = @($rows | Where-Object State -eq 'Fail')
    $banner = if ($fails.Count) { 'Hata veren adım: ' + (($fails | ForEach-Object Label) -join ', ') + '. Kurulum devam edebiliyorsa devam ediyor; ayrıntılar kayıtta.' } else { '' }
    $last = if (@($state.Lines).Count) { (@($state.Lines)[-1] -split "`t")[1] } else { '' }
    $phase = if ($last -like 'Restart*') { 'restart' } else { 'run' }
    $groups = $null
    if ($workerDone -and -not $script:Finished) {
        $script:Finished = $true; $script:Timer.Stop()
        if ($script:Mode -eq 'vanilla' -and -not $fails.Count -and $last -notlike 'Setup stopped*') {
            $phase = 'finished'; $groups = Get-Groups; $script:DoneShown = $true
            $win.TaskbarItemInfo.ProgressState = 'None'
        }
        elseif ($last -notlike 'Restart*') {
            $phase = 'stopped'; $win.TaskbarItemInfo.ProgressState = 'Error'
            $banner = if ($state.Status) { ConvertTo-TurkishStatus $state.Status } else { 'Kurulum bir hatayla durdu. Ayrıntılar kayıtta.' }
        }
    }
    elseif ($fails.Count) { $win.TaskbarItemInfo.ProgressState = 'Error' }
    Send-Run $rows (Get-NewLogLines $state.RunningLog) $run $phase $banner $groups
}

# ---------- the display step (NVIDIA: NVAPI, Ekran.ps1; AMD: ADL, below) ----------
function Initialize-Display {
    if ($script:Gpu -eq 'amd') { return (Initialize-AmdDisplay) }
    $ok = [bool](Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\VEN_10DE&*' }) -and (Test-Path "$env:SystemRoot\System32\nvapi64.dll")
    if (-not $ok) { return $false }
    try { . (Join-Path $PSScriptRoot 'Scripts\App\Vibrance.ps1') } catch { return $false }
    $script:EkMonitorInfo = Get-EkMonitor
    $script:EkSaved = Read-EkState
    $true
}
function Invoke-Display($d) {
    $w = @{ Mode = [int]$d.mode; Who = [string]$d.who; Override = $script:EkSaved.Override
            B = [double]$d.b; C = [double]$d.c; G = [double]$d.g; V = [double]$d.v }
    if ($w.Mode -lt 0 -or $w.Mode -gt 3) { $w.Mode = $script:EkSaved.Mode }
    if ($w.Mode -eq 3) { $w.Who = 'GPU' }
    $problems = @()
    if ($script:Gpu -eq 'amd') { $problems = @(Invoke-AmdDisplay $w) }
    else {
        $scaling = $script:EkHas.Scaling -and (Test-EkScalingChanged $w)
        if ($scaling) { $r = try { Write-EkScaling $w } catch { $_.Exception.Message }; if ($r) { $problems += $r; $scaling = $false } }
        $color = $script:EkHas.Color -and ((Test-EkDiff $w $script:EkSaved 'B') -or (Test-EkDiff $w $script:EkSaved 'C') -or (Test-EkDiff $w $script:EkSaved 'G'))
        if ($color) {
            try { Write-EkColor $w; Restart-Service -Name $EkColorService -Force -ErrorAction Stop } catch { $problems += 'Renk ayarları uygulanamadı.' }
        }
        # the service restart may bring back an older vibrance, so it is set after it
        if ($script:EkHas.Vibrance -and ((Test-EkDiff $w $script:EkSaved 'V') -or $color)) {
            try { if ([NvPanel]::SetVibrance([int]$w.V) -ne 0) { $problems += 'Dijital canlılık ayarlanamadı.' } else { Save-EkVibranceTask ([int]$w.V) } } catch { $problems += 'Dijital canlılık ayarlanamadı.' }
        }
        $script:EkReadBack = Read-EkState
    }
    $script:DisplayNote = if ($problems.Count) { ($problems -join ' ') + " cullewie's apps'teki Ekran ayarları ile yeniden deneyebilirsin." } else { '' }
    # the new settings stay as applied: no keep-or-undo question (the user does not want one)
    $script:EkSaved = $script:EkReadBack
    # -Display: nothing comes after it; a problem is said in a box, then the window closes
    if ($Display) {
        if ($script:DisplayNote) { [void][Windows.MessageBox]::Show($win, $script:DisplayNote, "cullewie's apps") }
        $win.Close(); return
    }
    Start-AppsThen { Send-Summary }
}

# ---------- the display step on AMD: AMD Software's own settings through ADL (Scripts\App\AmdPanel.ps1) ----------
#   scaling   GPU scaling on or off (who scales); with the GPU scaling, the scaling mode (ADL expansion mode: 2 aspect
#             ratio, 1 full panel, 0 center) or integer scaling (display property 12)
#   colour    Display Color: brightness, contrast, saturation in the driver's own range (read from the driver). The
#             page's default is the driver's default and its ends the driver's ends: brightness and contrast 0..100 %
#             with 50 = default, saturation 0..200 with 100 = default
# Every write is flushed (ADL2_Flush_Driver_Data keeps it after a restart) and read back; a sign-in task sets the
# colours again, as for NVIDIA's vibrance. Each call and its return code goes to the result log (results.log).
$AmdModeOf = @{ 0 = 2; 1 = 1; 2 = 0 }   # page mode -> ADL expansion mode
$AmdModeFrom = @{ 2 = 0; 1 = 1; 0 = 2 }
# key, ADL_DISPLAY_COLOR_* type, the page's top, the page's default, name in the log, name for the user
$AmdColors = @(@('B', 1, 100.0, 50.0, 'brightness', 'Aydınlık'), @('C', 2, 100.0, 50.0, 'contrast', 'Kontrast'), @('V', 4, 200.0, 100.0, 'saturation', 'Renk doygunluğu'))
# one line in the setup's result log (Results.ps1's format: time, source, state, what, detail)
function Write-DisplayResult([string]$State, [string]$What, [string]$Detail = '') {
    try {
        $log = Join-Path $env:ProgramData 'Cullewie\Work\results.log'
        $dir = Split-Path $log
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $line = "{0:yyyy-MM-ddTHH:mm:ss}`t{1}`t{2}`t{3}`t{4}" -f (Get-Date), 'display', $State, $What, $Detail
        [IO.File]::AppendAllText($log, $line + "`r`n", (New-Object Text.UTF8Encoding($false)))
    }
    catch { }
}
# the page's percent -> the driver's value ($R: rc, current, default, min, max, step)
function ConvertTo-AmdValue([double]$Ui, [double]$UiTop, [double]$UiDef, $R) {
    $def = $R[2]; $min = $R[3]; $max = $R[4]; $step = [math]::Max(1, $R[5])
    $v = if ($Ui -le $UiDef) { $min + ($def - $min) * $Ui / $UiDef } else { $def + ($max - $def) * ($Ui - $UiDef) / ($UiTop - $UiDef) }
    $v = $min + [math]::Round(($v - $min) / $step) * $step
    # [double] on both sides: [math]::Min(int, double) can pick Min(int, int) in PowerShell
    [int][math]::Max([double]$min, [math]::Min([double]$max, [double]$v))
}
# the driver's value -> the page's whole percent
function ConvertFrom-AmdValue([int]$V, [double]$UiTop, [double]$UiDef, $R) {
    $def = $R[2]; $min = $R[3]; $max = $R[4]
    $u = if ($V -le $def) { if ($def -gt $min) { $UiDef * ($V - $min) / ($def - $min) } else { $UiDef } }
         else { if ($max -gt $def) { $UiDef + ($UiTop - $UiDef) * ($V - $def) / ($max - $def) } else { $UiDef } }
    [double][math]::Round([math]::Max(0.0, [math]::Min([double]$UiTop, [double]$u)))
}
function Initialize-AmdDisplay {
    $ok = [bool](Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\VEN_1002&*' }) -and (Test-Path "$env:SystemRoot\System32\atiadlxx.dll")
    if (-not $ok) { Write-DisplayResult 'INFO' 'AMD display' 'no AMD card or no atiadlxx.dll'; return $false }
    try {
        . (Join-Path $PSScriptRoot 'Scripts\App\AmdPanel.ps1')
        Write-DisplayResult 'INFO' 'AMD displays' ([AmdPanel]::Displays())
    }
    catch { Write-DisplayResult 'ERROR' 'AMD display' $_.Exception.Message; return $false }
    $script:EkMonitorInfo = Get-EkMonitor
    $script:EkSaved = Read-AmdState
    $true
}
# everything as the driver has it now (the same fields as Read-EkState); the raw values go to the log
function Read-AmdState {
    $s = @{ Mode = 1; Who = 'GPU'; Code = -1; Override = $false; B = 50.0; C = 50.0; G = 1.0; V = 100.0 }
    $script:EkHas = @{ Scaling = $false; Override = $false; Color = $false; Vibrance = $false }
    $script:AmdRange = @{}
    try {
        $g = [AmdPanel]::GetGpuScaling()
        $p = [AmdPanel]::GetProperty(1)
        $i = [AmdPanel]::GetProperty(12)
        Write-DisplayResult 'INFO' 'AMD scaling read' "GPU scaling rc $($g[0]) supported $($g[1]) on $($g[2]); expansion rc $($p[0]) mode $($p[1]) support $($p[2]) current $($p[3]); integer rc $($i[0]) value $($i[1]) support $($i[2]) current $($i[3])"
        if ($g[0] -ge 0 -and $g[1] -ne 0) {
            $s.Who = if ($g[2] -ne 0) { 'GPU' } else { 'Ekran' }
            if ($p[0] -ge 0 -and $AmdModeFrom.ContainsKey($p[1])) { $s.Mode = $AmdModeFrom[$p[1]] }
            # integer scaling: its on/off is read from iCurrent (the field ADL documents as the property's current value)
            if ($i[0] -ge 0 -and $i[3] -eq 1 -and $s.Who -eq 'GPU') { $s.Mode = 3 }
            $script:EkHas.Scaling = $true
        }
    }
    catch { Write-DisplayResult 'ERROR' 'AMD scaling read' $_.Exception.Message }
    foreach ($c in $AmdColors) {
        try {
            $r = [AmdPanel]::GetColor($c[1])
            Write-DisplayResult 'INFO' "AMD $($c[4]) read" "rc $($r[0]) current $($r[1]) default $($r[2]) range $($r[3])..$($r[4]) step $($r[5])"
            if ($r[0] -ge 0 -and $r[4] -gt $r[3]) { $script:AmdRange[$c[0]] = $r; $s[$c[0]] = ConvertFrom-AmdValue $r[1] $c[2] $c[3] $r }
        }
        catch { Write-DisplayResult 'ERROR' "AMD $($c[4]) read" $_.Exception.Message }
    }
    $script:EkHas.Color = $script:AmdRange.ContainsKey('B') -and $script:AmdRange.ContainsKey('C')
    $script:EkHas.Vibrance = $script:AmdRange.ContainsKey('V')
    $s
}
# one ADL write and its return code in the log; $true when the driver took it
function Invoke-AmdWrite([string]$What, [scriptblock]$Call) {
    $rc = try { & $Call } catch { Write-DisplayResult 'ERROR' $What $_.Exception.Message; return $false }
    Write-DisplayResult $(if ($rc -ge 0) { 'OK' } else { 'FAIL' }) $What "rc $rc"
    $rc -ge 0
}
# writes what the page picked; returns the problems (Turkish, for the summary)
function Invoke-AmdDisplay($w) {
    $problems = @()
    $saved = $script:EkSaved
    $wrote = $false
    if ($script:EkHas.Scaling -and (Test-EkScalingChanged $w)) {
        $wrote = $true
        $ok = $true
        # integer scaling off first when leaving it
        if ($saved.Mode -eq 3 -and $w.Mode -ne 3) { $ok = (Invoke-AmdWrite 'AMD integer scaling off' { [AmdPanel]::SetProperty(12, 0) }) -and $ok }
        if ($w.Who -eq 'GPU') {
            # the scaling mode needs GPU scaling on, so that goes first
            $ok = (Invoke-AmdWrite 'AMD GPU scaling on' { [AmdPanel]::SetGpuScaling(1) }) -and $ok
            if ($w.Mode -eq 3) { $ok = (Invoke-AmdWrite 'AMD integer scaling on' { [AmdPanel]::SetProperty(12, 1) }) -and $ok }
            else { $m = $AmdModeOf[$w.Mode]; $ok = (Invoke-AmdWrite "AMD scaling mode $m" { [AmdPanel]::SetProperty(1, $m) }) -and $ok }
        }
        else {
            # the monitor scales: AMD keeps the mode for the next time GPU scaling is on, so it is written too (its
            # result does not count), then GPU scaling off
            $m = $AmdModeOf[$w.Mode]
            [void](Invoke-AmdWrite "AMD scaling mode $m (kept for GPU scaling)" { [AmdPanel]::SetProperty(1, $m) })
            $ok = (Invoke-AmdWrite 'AMD GPU scaling off' { [AmdPanel]::SetGpuScaling(0) }) -and $ok
        }
        if (-not $ok) { $problems += 'Sürücü ölçeklemeyi kabul etmedi.' }
    }
    $colorChanged = $false
    foreach ($c in $AmdColors) {
        $r = $script:AmdRange[$c[0]]
        if (-not $r -or -not (Test-EkDiff $w $saved $c[0])) { continue }
        $v = ConvertTo-AmdValue ([double]$w[$c[0]]) $c[2] $c[3] $r
        $colorChanged = $true; $wrote = $true
        if (-not (Invoke-AmdWrite "AMD $($c[4]) $($w[$c[0]]) % -> $v" { [AmdPanel]::SetColor($c[1], $v) })) { $problems += "$($c[5]) ayarlanamadı." }
    }
    if ($wrote) { [void](Invoke-AmdWrite 'AMD flush driver data' { [AmdPanel]::Flush() }) }
    $script:EkReadBack = Read-AmdState
    $back = $script:EkReadBack
    # read back: the driver must have what was written
    if ($script:EkHas.Scaling -and (Test-EkScalingChanged $w) -and -not ($problems -match 'ölçekleme')) {
        $same = $back.Who -eq $w.Who -and ($w.Who -eq 'Ekran' -or $back.Mode -eq $w.Mode)
        if (-not $same) {
            Write-DisplayResult 'FAIL' 'AMD scaling read back' "wanted mode $($w.Mode) $($w.Who), driver has mode $($back.Mode) $($back.Who)"
            $problems += 'Ölçekleme yazıldı ama sürücüden geri okununca farklı çıktı.'
        }
    }
    foreach ($c in $AmdColors) {
        if (-not $script:AmdRange[$c[0]] -or -not (Test-EkDiff $w $saved $c[0])) { continue }
        if ([math]::Abs([double]$back[$c[0]] - [double]$w[$c[0]]) -gt 1) {
            Write-DisplayResult 'FAIL' "AMD $($c[4]) read back" "wanted $($w[$c[0]]) %, driver has $($back[$c[0]]) %"
            if (-not ($problems -match [regex]::Escape($c[5]))) { $problems += "$($c[5]) sürücüden geri okununca farklı çıktı." }
        }
    }
    if ($colorChanged) {
        try { Save-AmdColorTask } catch { Write-DisplayResult 'ERROR' 'AMD sign-in task' $_.Exception.Message; $problems += 'Renk ayarları uygulandı ama oturum açılışı görevi kurulamadı.' }
    }
    $problems
}
# the colours again at every sign-in (task cullewie-vibrance), in the driver's own values; not needed when all three
# are the driver's defaults. Its script is a copy in a folder only administrators write (the task runs elevated)
function Save-AmdColorTask {
    Unregister-ScheduledTask -TaskName $EkVibranceTask -Confirm:$false -ErrorAction SilentlyContinue
    $cur = @{}
    foreach ($c in $AmdColors) { $r = [AmdPanel]::GetColor($c[1]); if ($r[0] -lt 0) { throw "ADL $($c[4]) read: $($r[0])" }; $cur[$c[0]] = $r }
    if (@($cur.Values | Where-Object { $_[1] -ne $_[2] }).Count -eq 0) { Write-DisplayResult 'INFO' 'AMD sign-in task' 'all defaults, no task'; return }
    $dir = Join-Path $env:ProgramData 'cullewie'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $copy = Join-Path $dir 'AmdPanel.ps1'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Scripts\App\AmdPanel.ps1') -Destination $copy -Force
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    # -Name:value, so a negative brightness is never read as a parameter name
    $values = "-Bright:$($cur.B[1]) -Contrast:$($cur.C[1]) -Saturation:$($cur.V[1])"
    $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$ps`" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$copy`" -Reapply $values"
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $EkVibranceTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Write-DisplayResult 'OK' 'AMD sign-in task' $values
}
# the display screen's start values: this PC's monitor and what the driver uses now
function Set-DisplayInit($Init) {
    $s = $script:EkSaved
    $Init.screen = 'display'
    $Init.mon = (@($script:EkMonitorInfo.Name, $script:EkMonitorInfo.Mode) | Where-Object { $_ }) -join ' · '
    $Init.disp = @{ mode = [int]$s.Mode; who = [string]$s.Who; b = [double]$s.B; c = [double]$s.C; g = [math]::Round([double]$s.G, 2); v = [double]$s.V }
    # the page shows AMD Software's rows (no gamma, saturation 0..200) for an AMD card
    $Init.gpu = $script:Gpu
}
function Send-Summary {
    $script:DoneShown = $true
    Send-LiveLogs -Final
    $note = if ($script:DisplayNote) { $script:DisplayNote } else { 'Bilgisayar kullanıma hazır.' }
    Send-Page @{ type = 'summary'; groups = [object[]](Get-Groups); note = $note; kind = $(if ($script:DisplayNote) { 'bad' } else { '' }) }
}

# ---------- the apps (cullewie's apps, installed in C:\ProgramData\Cullewie\Apps) ----------
$AppsDir = Join-Path $env:ProgramData 'Cullewie\Apps'
# the pc screen's app row: this PC's state, read in the background (Install.ps1 -List reads only, installs nothing)
function Start-AppsList {
    $inst = Join-Path $AppsDir 'Install.ps1'
    if (-not (Test-Path -LiteralPath $inst)) { Send-Page @{ type = 'apps'; list = @() }; return }
    $script:AppsOut = Join-Path $env:TEMP ('cullewie-apps-' + [guid]::NewGuid().ToString('N') + '.json')
    $cmd = "& '$($inst.Replace("'", "''"))' -List | Out-File -LiteralPath '$($script:AppsOut)' -Encoding utf8"
    $script:AppsLister = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) -WindowStyle Hidden -PassThru
    $script:AppsListTimer.Start()
}
$script:AppsListTimer = New-Object Windows.Threading.DispatcherTimer
$script:AppsListTimer.Interval = [TimeSpan]::FromMilliseconds(400)
$script:AppsListTimer.Add_Tick({
    if (-not $script:AppsLister.HasExited) { return }
    $script:AppsListTimer.Stop()
    # ConvertFrom-Json in PowerShell 5.1 hands a JSON array over as one object: unrolled here
    $rows = @(); try { $json = (Get-Content -LiteralPath $script:AppsOut -Raw -Encoding UTF8) | ConvertFrom-Json; $rows = @($json | ForEach-Object { $_ }) } catch { }
    Remove-Item -LiteralPath $script:AppsOut -Force -ErrorAction SilentlyContinue
    Send-Page @{ type = 'apps'; list = [object[]]@($rows | ForEach-Object { @{ Name = [string]$_.Name; Installed = [string]$_.Installed } }) }
})
# the apps window, then $Next: the setup window hides meanwhile and comes back for the summary. The apps' files are
# checked against the manifest pinned at download first; if anything is missing or changed, the apps are skipped.
function Test-AppsFiles {
    try {
        $manifest = Join-Path $AppsDir 'manifest.json'
        if ((Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash -ne (Get-Content -LiteralPath (Join-Path $AppsDir 'manifest.sha256') -Raw).Trim()) { return $false }
        foreach ($e in (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).files) {
            $p = Join-Path $AppsDir ($e.path -replace '/', '\')
            if (-not (Test-Path -LiteralPath $p) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne ([string]$e.sha256).ToUpperInvariant()) { return $false }
        }
        $true
    }
    catch { $false }
}
function Start-AppsThen([scriptblock]$Next) {
    $apps = Join-Path $AppsDir 'Apps.ps1'
    $test = $Demo -or $TestLogs
    if (-not (Test-Path -LiteralPath $apps) -or (-not $test -and -not (Test-AppsFiles))) { & $Next; return }
    $a = @('-NoLogo', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$apps`"", $(if ($test) { '-Demo' } else { '-Auto' }))
    $script:AppsWin = Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden -PassThru
    $script:AppsNext = $Next
    # Hide() would end ShowDialog (and the setup window with it): it moves off the screen and off the taskbar instead
    $script:WinAt = @($win.Left, $win.Top); $win.ShowInTaskbar = $false; $win.Left = -32000; $win.Top = -32000
    $script:AppsTimer.Start()
}
$script:AppsTimer = New-Object Windows.Threading.DispatcherTimer
$script:AppsTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$script:AppsTimer.Add_Tick({
    if (-not $script:AppsWin.HasExited) { return }
    $script:AppsTimer.Stop()
    $win.Left = $script:WinAt[0]; $win.Top = $script:WinAt[1]; $win.ShowInTaskbar = $true
    $win.Topmost = $true; $win.Activate(); $win.Topmost = $false
    & $script:AppsNext
})

# ---------- the run's logs to the developer, live ----------
# Send-Logs.ps1 -Session <run folder>: each upload is a snapshot of its own. One upload at a time; a new step line
# sends at once, otherwise every minute when the logs changed (-IfChanged), and the summary once more in any case.
$script:LiveRun = $null; $script:LiveLines = -1; $script:SentLines = -1; $script:SentAt = [datetime]::MinValue
$script:LiveSender = $null; $script:LiveFinal = $false
function Send-LiveLogs([switch]$Final) {
    if ($Demo -or $TestLogs -or $Display) { return }
    if ($Final) { $script:LiveFinal = $true }
    if ($script:LiveSender -and -not $script:LiveSender.HasExited) { return }
    $send = Join-Path $AppsDir 'Send-Logs.ps1'
    # -Done (the last sign-in) does not follow the run: the summary's upload names it from current.txt
    if (-not $script:LiveRun -and $script:LiveFinal) {
        try { $c = (Get-Content -LiteralPath (Join-Path $script:LogRoot 'current.txt') -Raw).Trim(); if ($c -and (Test-Path -LiteralPath $c)) { $script:LiveRun = $c } } catch { }
    }
    if (-not $script:LiveRun -or -not (Test-Path -LiteralPath $send)) { return }
    $final = $script:LiveFinal
    $due = $final -or $script:LiveLines -ne $script:SentLines -or (-not $script:DoneShown -and ((Get-Date) - $script:SentAt).TotalSeconds -ge 60)
    if (-not $due) { return }
    $script:LiveFinal = $false; $script:SentLines = $script:LiveLines; $script:SentAt = Get-Date
    $a = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$send`"", '-Kind', 'progress', '-Version', (Split-Path $PSScriptRoot -Leaf),
           '-Session', (Split-Path $script:LiveRun -Leaf), '-Auto')
    if (-not $final) { $a += '-IfChanged' }
    $script:LiveSender = Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden -PassThru
}
$script:LiveTimer = New-Object Windows.Threading.DispatcherTimer
$script:LiveTimer.Interval = [TimeSpan]::FromSeconds(3)
$script:LiveTimer.Add_Tick({ try { Send-LiveLogs } catch { } })
$script:LiveTimer.Start()

# ---------- the end: disk cleanup, then a restart ----------
function Start-Cleanup {
    if ($script:CleanupStarted) { return }
    $script:CleanupStarted = $true
    Send-Page @{ type = 'note'; text = 'Disk temizleniyor… Birkaç dakika sürebilir, bitince bilgisayar yeniden başlar.' }
    $script:CleanupResult = Join-Path $env:TEMP ('cullewie-cleanup-' + [guid]::NewGuid().ToString('N') + '.txt')
    $cleanup = Join-Path $PSScriptRoot 'Scripts\Windows\Cleanup.ps1'
    $script:Cleaner = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$cleanup`"", '-ResultPath', "`"$($script:CleanupResult)`"", '-Restart') -WindowStyle Hidden -PassThru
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
    Send-Page @{ type = 'note'; text = "Disk temizlendi: $text yer açıldı. Bilgisayar 10 saniye içinde yeniden başlıyor."; kind = 'ok' }
})
function Complete-Setup {
    if ($Demo) { return }
    if ($TestLogs) { Send-Page @{ type = 'note'; text = 'Test: temizlik ve yeniden başlatma atlandı.' }; return }
    # Vanilla Mode restarts by itself (the Launcher); the full setup cleans the disk first
    if ($script:Mode -eq 'vanilla') { $win.Close() } else { Start-Cleanup }
}

# ---------- what the page asks for ----------
$script:Timer = New-Object Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(800)
$script:Timer.Add_Tick({ try { Update-Live } catch { } })

function Send-Init {
    $init = @{ type = 'init'; demo = [bool]$Demo; specs = [object[]](Get-Specs) }
    if ($Display) {
        # cullewie's apps shows the button only with an NVIDIA or AMD card; with no driver to talk to the window just closes
        if ($script:Gpu -notin 'nvidia', 'amd' -or -not (Initialize-Display)) { $win.Close(); return }
        Set-DisplayInit $init
        $init.alone = $true
        Send-Page $init
        return
    }
    if ($Done) {
        if (-not $TestLogs) {
        Unregister-ScheduledTask -TaskName $doneTask -Confirm:$false -ErrorAction SilentlyContinue
        try { . (Join-Path $PSScriptRoot 'Scripts\TestLog.ps1'); Save-BootEvents; Write-TestStep 'Ready' 'INFO' } catch { }
        }
        $script:Mode = 'full'; $script:Apps = Get-SavedApps; $init.mode = Get-PageMode
        if ($script:Gpu -in 'nvidia', 'amd' -and (Initialize-Display)) { Set-DisplayInit $init }
        else {
            # no display step: the apps window first, the summary after it
            $init.screen = 'done'; $init.groups = [object[]](Get-Groups)
            $script:InitAfterApps = $init
            Start-AppsThen { $script:DoneShown = $true; Send-Page $script:InitAfterApps }
            return
        }
        Send-Page $init
        return
    }
    if ($Resume -or $SafeScript) {
        if ($Resume) { Start-Worker @('-ResumeFullSetup', '-Ui') }
        $script:StartedAt = Get-Date
        $init.screen = 'setup'
        Send-Page $init
        $script:Timer.Start()
        return
    }
    if ($Auto -or $Vanilla -or $Continue) {
        $pm = if ($Vanilla) { 'vanilla' } elseif ($Continue) { switch (Get-SavedApps) { 'xbox' { 'xbox' } 'store' { 'store' } default { 'allin' } } } else { 'allin' }
        $init.mode = $pm; $init.screen = 'setup'
        Send-Page $init
        Start-Setup $pm
        return
    }
    Send-Page $init
    Send-Page @{ type = 'checks'; list = [object[]](Get-Checks) }
    Start-AppsList
}

# the page's files, read once here (see WebResourceRequested below)
$script:WebFiles = @{}
Get-ChildItem -LiteralPath $Folder -File | ForEach-Object { $script:WebFiles[$_.Name.ToLowerInvariant()] = [IO.File]::ReadAllBytes($_.FullName) }
$wv.Add_CoreWebView2InitializationCompleted({ param($s, $e)
    if (-not $e.IsSuccess) { $script:NoWebView = $true; $win.Close(); return }
    $c = $wv.CoreWebView2
    $c.Settings.AreDevToolsEnabled = $false; $c.Settings.IsStatusBarEnabled = $false; $c.Settings.AreDefaultContextMenusEnabled = $false
    $c.Settings.IsZoomControlEnabled = $false; $c.Settings.AreBrowserAcceleratorKeysEnabled = $false
    # the page's files come from this process, not from the folder: the folder is readable only by administrators and
    # SYSTEM, and WebView2's own processes run sandboxed, so a folder mapping cannot read it (ERR_FILE_NOT_FOUND)
    # no-store: WebView2 keeps its cache between runs; a new release's page must never show an old file
    $c.AddWebResourceRequestedFilter('https://app.cullewie/*', [Microsoft.Web.WebView2.Core.CoreWebView2WebResourceContext]::All)
    $c.Add_WebResourceRequested({ param($s2, $a)
        $name = ([Uri]$a.Request.Uri).AbsolutePath.TrimStart('/').ToLowerInvariant()
        $bytes = $script:WebFiles[$name]
        if ($bytes) {
            $type = switch ([IO.Path]::GetExtension($name)) { '.html' { 'text/html; charset=utf-8' } '.js' { 'text/javascript; charset=utf-8' } '.ico' { 'image/x-icon' } default { 'application/octet-stream' } }
            $a.Response = $s2.Environment.CreateWebResourceResponse((New-Object IO.MemoryStream (, $bytes)), 200, 'OK', "Content-Type: $type`r`nCache-Control: no-store")
        }
        else { $a.Response = $s2.Environment.CreateWebResourceResponse($null, 404, 'Not Found', '') }
    })
    # links (the X button) open in the default browser, never inside the window
    $c.Add_NewWindowRequested({ param($s2, $a) $a.Handled = $true; if ($a.Uri -like 'https://*') { Start-Process $a.Uri } })
    $c.Add_WebMessageReceived({ param($s2, $m)
        $msg = $null; try { $msg = $m.WebMessageAsJson | ConvertFrom-Json } catch { return }
        try {
            switch ($msg.cmd) {
                'hello' { Send-Init }
                'start' { if (-not $Demo) { Start-Setup 'allin' } }   # this copy runs only All-in
                'display' { if ($TestLogs) { Invoke-Later { Start-AppsThen { Send-Summary } } 1500 } elseif (-not $Demo) { Invoke-Display $msg } }
                'displayKeep' { if ($script:EkReadBack) { $script:EkSaved = $script:EkReadBack }; Send-Summary }
                'displayUndo' {
                    # AMD: nothing to undo here (no keep-or-undo question); the driver's state is read again
                    if ($script:Gpu -eq 'amd') { if (-not $TestLogs) { $script:EkSaved = Read-AmdState } }
                    else { if (-not $TestLogs) { Undo-EkScaling }; $script:EkSaved = Read-EkState }
                    Send-Summary
                }
                'finish' { Complete-Setup }
                'close' { $win.Close() }
                'min' { $win.WindowState = 'Minimized' }
                'drag' { try { $win.DragMove() } catch { } }
            }
        }
        catch { }
    })
    # after a restart (and when started by another tool) the page opens on the setup screen, not on the welcome with
    # its Başla button: init comes only after this PC has been read (a few seconds at sign-in)
    $boot = if (-not $Demo -and ($Resume -or $SafeScript -or $Done -or $Display -or $Auto -or $Vanilla -or $Continue)) { '&boot=setup' } else { '' }
    $c.Navigate("https://app.cullewie/index.html?app=1&rim=gold$boot")
})
# closing the window on the summary is the same as Bitir (the cleanup keeps running after the window)
$win.Add_Closing({ if (-not $Demo -and -not $TestLogs -and $script:DoneShown -and $script:Mode -ne 'vanilla') { Start-Cleanup } })
$win.Add_Loaded({ [void]$wv.EnsureCoreWebView2Async($null) })
# at sign-in other windows open on top of it: bring it to the front once
$win.Add_ContentRendered({ $win.Topmost = $true; $win.Activate(); $win.Topmost = $false })
[void]$win.ShowDialog()
if ($script:NoWebView) { throw 'WebView2 did not start' }
}
catch {
    # no WebView2 window: the WPF window (UI.ps1) takes over, with the same switches, as long as nothing was started here
    $started = $script:Worker -or $script:StartedAt -gt [datetime]::MinValue -or $script:DoneShown
    $fallback = Join-Path $PSScriptRoot 'UI.ps1'
    if (-not $started -and -not $SafeScript -and -not $TestLogs -and (Test-Path -LiteralPath $fallback)) {
        $a = @('-NoLogo', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$fallback`"")
        foreach ($k in 'Resume', 'Done', 'Auto', 'Vanilla', 'Continue', 'Demo') { if ($PSBoundParameters[$k]) { $a += "-$k" } }
        # -Display: the WPF window's own Ekran page
        if ($Display) { $a += '-Page', 'Ekran' }
        Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden
        return
    }
    # no window (for example in safe mode): the work still runs to the end
    try { $_ | Out-String | Out-File (Join-Path $env:TEMP 'cullewie-web-error.txt') -Encoding utf8 } catch { }
    if ($script:Worker) { try { $script:Worker.WaitForExit() } catch { } }
}
