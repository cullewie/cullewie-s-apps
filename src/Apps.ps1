# cullewie's apps: the apps window. WebView2 (the Edge engine in Windows 11) draws web\index.html, built from the
# design preview, so the window looks exactly like it. This script runs Install.ps1 and tells the page what happens;
# the page tells this script what the user picked (postMessage, JSON both ways). Run as administrator.
#   (no switch)          the list: missing apps and newer versions are picked; Kur installs them
#   -Auto                opened by the setup (cullewie-s-progress) at its end: the same list, optional; nothing starts
#                        by itself: Kur installs the picked apps, Geç (or closing the window) skips them
#   -Demo                the page plays the install through by itself; nothing is downloaded or installed
# The Ekran ayarları button (always there; it opens something only with an NVIDIA or AMD card, not in -Resume) opens the
# setup's display screen: Web.ps1 -Display from the newest setup release (C:\ProgramData\Cullewie\Releases), the same
# screen as the setup's last step. The Bilgisayar button shows this PC: hardware, BIOS, what the setup set (PcInfo.ps1).
# The Tema tick at the top right: when it is on, the next screen asks for a colour, and Theme.ps1 installs that colour's
# desktop, lock screen and account picture, before the picked apps.
#   -Resume              the sign-in after an NVIDIA update's safe mode (task cullewie-nvidia): installs the new driver
# The logs go to the developer by themselves (Send-Logs.ps1, names hidden): while an install runs, every 30 seconds
# when they changed, and once more at its end; each upload is kept. Not in -Auto: the setup sends them then.
#   -Installer <path>    tests: runs that script in place of Install.ps1
#   -Nvidia <path>       tests: runs that script in place of Nvidia.ps1
param([switch]$Auto, [switch]$Demo, [switch]$Resume, [string]$Installer = '', [string]$Nvidia = '', [string]$Folder = '')

$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
# Install.ps1 -List answers in UTF-8 (Turkish letters in its messages)
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
if (-not $Installer) { $Installer = Join-Path $PSScriptRoot 'Install.ps1' }
if (-not $Nvidia) { $Nvidia = Join-Path $PSScriptRoot 'Nvidia.ps1' }
$NvName = 'NVIDIA sürücüsü'
if (-not $Folder) { $Folder = Join-Path $PSScriptRoot 'web' }
$script:Worker = $null; $script:Checker = $null; $script:OutFile = ''; $script:OutSeen = 0

try {
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
# its own taskbar button with the logo, not one grouped under PowerShell (set before the window exists)
try {
    Add-Type -Namespace Cullewie -Name AppsShell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
    [void][Cullewie.AppsShell]::SetCurrentProcessExplicitAppUserModelID('Cullewie.Apps')
}
catch { }
$wv2 = Join-Path $PSScriptRoot 'WebView2'
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Wpf.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($wv2)
$ErrorActionPreference = 'Continue'

$win = New-Object Windows.Window
$win.Title = "cullewie's apps"; $win.Width = 1060; $win.Height = [Math]::Min(740, [Windows.SystemParameters]::WorkArea.Height)
$win.WindowStyle = 'None'; $win.ResizeMode = 'CanMinimize'; $win.WindowStartupLocation = 'CenterScreen'
$win.Background = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(6, 7, 8))
$ico = Join-Path $Folder 'cullewie.ico'
if (Test-Path -LiteralPath $ico) { try { $win.Icon = (New-Object Windows.Media.Imaging.IconBitmapDecoder ([Uri]$ico), ([Windows.Media.Imaging.BitmapCreateOptions]::None), ([Windows.Media.Imaging.BitmapCacheOption]::OnLoad)).Frames[0] } catch { } }
$win.TaskbarItemInfo = New-Object Windows.Shell.TaskbarItemInfo
$wv = New-Object Microsoft.Web.WebView2.Wpf.WebView2
$cp = New-Object Microsoft.Web.WebView2.Wpf.CoreWebView2CreationProperties
$cp.UserDataFolder = Join-Path $env:LOCALAPPDATA 'cullewie\WebView2'
$wv.CreationProperties = $cp
$wv.DefaultBackgroundColor = [Drawing.Color]::FromArgb(255, 6, 7, 8)
$win.Content = $wv

function Send-Page($Message) {
    try { $wv.CoreWebView2.PostWebMessageAsJson((ConvertTo-Json -InputObject $Message -Depth 6 -Compress)) } catch { }
}
# Install.ps1 in its own hidden PowerShell; what it prints goes to a file this window reads
function Start-Installer([string]$Arguments, [string]$Script = $Installer) {
    $out = Join-Path $env:TEMP ('cullewie-apps-' + [guid]::NewGuid().ToString('N') + '.txt')
    $cmd = "& '$($Script.Replace("'", "''"))' $Arguments"
    $p = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) -WindowStyle Hidden -RedirectStandardOutput $out -PassThru
    @{ Process = $p; Out = $out }
}
function Read-Out([string]$Path) {
    try {
        $fs = New-Object IO.FileStream $Path, 'Open', 'Read', 'ReadWrite'
        try { $sr = New-Object IO.StreamReader $fs, ([Text.Encoding]::UTF8); $sr.ReadToEnd() } finally { $fs.Dispose() }
    }
    catch { '' }
}
# the setup's Web.ps1 that has -Display, from the newest release; $null with no NVIDIA or AMD card (the screen talks to
# the card's driver) or no such release. An AMD card needs a release whose display step knows AMD (Initialize-AmdDisplay)
function Get-DisplayPage {
    $ids = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.PNPDeviceID })
    $pattern = if (($ids -like 'PCI\VEN_10DE&*').Count -and (Test-Path -LiteralPath "$env:SystemRoot\System32\nvapi64.dll")) { '\[switch\]\$Display' }
        elseif (($ids -like 'PCI\VEN_1002&*').Count -and (Test-Path -LiteralPath "$env:SystemRoot\System32\atiadlxx.dll")) { 'function Initialize-AmdDisplay' }
        else { return $null }
    Get-ChildItem -LiteralPath (Join-Path $env:ProgramData 'Cullewie\Releases') -Directory -ErrorAction SilentlyContinue |
        Sort-Object CreationTime -Descending | ForEach-Object { Join-Path $_.FullName 'Web.ps1' } |
        Where-Object { (Test-Path -LiteralPath $_) -and (Select-String -LiteralPath $_ -Pattern $pattern -Quiet) } | Select-Object -First 1
}
# the JSON line of -List / -Check
function Get-ListFrom([string]$Text) {
    $line = @($Text -split "`r?`n" | Where-Object { $_.TrimStart().StartsWith('[') }) | Select-Object -Last 1
    if (-not $line) { return @() }
    # PowerShell 5.1 returns a JSON array as one object: its items, one by one
    @(($line | ConvertFrom-Json) | ForEach-Object { $_ })
}
function Get-List {
    $o = & $ps -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding = [Text.Encoding]::UTF8; & '$($Installer.Replace("'", "''"))' -List"
    Get-ListFrom ($o -join "`n")
}

# ---------- Güncellemeleri denetle ----------
$script:CheckTimer = New-Object Windows.Threading.DispatcherTimer
$script:CheckTimer.Interval = [TimeSpan]::FromMilliseconds(400)
$script:CheckTimer.Add_Tick({
    if (-not $script:Checker.Process.HasExited) { return }
    $script:CheckTimer.Stop()
    $list = Get-ListFrom (Read-Out $script:Checker.Out)
    Remove-Item -LiteralPath $script:Checker.Out -Force -ErrorAction SilentlyContinue
    Send-Page @{ type = 'checked'; list = [object[]]$list }
})

# ---------- Bilgisayar ----------
# PcInfo.ps1 in its own hidden PowerShell (the CIM and NVRAM reads take a few seconds); its JSON goes to the page as it
# is. What it could not read is not shown; the reasons are in Work\pcinfo.json, which goes to the developer with the logs
$script:Info = $null
$script:InfoTimer = New-Object Windows.Threading.DispatcherTimer
$script:InfoTimer.Interval = [TimeSpan]::FromMilliseconds(400)
$script:InfoTimer.Add_Tick({
    if (-not $script:Info.Process.HasExited) { return }
    $script:InfoTimer.Stop()
    $json = ''
    try { $json = [IO.File]::ReadAllText($script:Info.Out, [Text.Encoding]::UTF8).Trim() } catch { }
    Remove-Item -LiteralPath $script:Info.Out -Force -ErrorAction SilentlyContinue
    $script:Info = $null
    if (-not $json.StartsWith('{')) { $json = 'null' }
    try { $wv.CoreWebView2.PostWebMessageAsJson('{"type":"pcinfo","data":' + $json + '}') } catch { }
    # the reasons for what could not be read reach the developer (in -Auto the setup sends the logs)
    if (-not $Demo -and -not $Auto) {
        if (-not $script:LiveSession) { $script:LiveSession = 'pcinfo-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }
        Start-SendLogs
    }
})
function Start-PcInfo {
    if ($script:Info) { return }
    $file = Join-Path $PSScriptRoot 'PcInfo.ps1'
    if (-not (Test-Path -LiteralPath $file)) { Send-Page @{ type = 'pcinfo'; data = $null }; return }
    $out = Join-Path $env:TEMP ('cullewie-pcinfo-' + [guid]::NewGuid().ToString('N') + '.json')
    $p = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$file`"", '-Out', "`"$out`"") -WindowStyle Hidden -PassThru
    $script:Info = @{ Process = $p; Out = $out }
    $script:InfoTimer.Start()
}

# ---------- the logs to the developer ----------
$script:Sender = $null; $script:SendNext = $null; $script:LiveSession = ''; $script:LiveAt = [datetime]::MinValue
$script:SendTimer = New-Object Windows.Threading.DispatcherTimer
$script:SendTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$script:SendTimer.Add_Tick({
    if (-not $script:Sender.Process.HasExited) { return }
    Remove-Item -LiteralPath $script:Sender.Out -Force -ErrorAction SilentlyContinue
    $script:Sender = $null
    if ($script:SendNext) { $n = $script:SendNext; $script:SendNext = $null; Start-SendLogs @n } else { $script:SendTimer.Stop() }
})
# the install's live upload (-IfChanged: only when the logs changed)
function Start-SendLogs([switch]$IfChanged) {
    if ($Demo) { return }
    # one upload at a time: the install's last one waits for the one still running
    if ($script:Sender) { if (-not $IfChanged) { $script:SendNext = @{ IfChanged = $false } }; return }
    $send = Join-Path $PSScriptRoot 'Send-Logs.ps1'
    if (-not (Test-Path -LiteralPath $send)) { return }
    $out = Join-Path $env:TEMP ('cullewie-send-' + [guid]::NewGuid().ToString('N') + '.txt')
    $a = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$send`"", '-Kind', 'apps', '-ResultPath', "`"$out`"", '-Auto', '-Session', $script:LiveSession)
    if ($IfChanged) { $a += '-IfChanged' }
    $p = Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden -PassThru
    $script:Sender = @{ Process = $p; Out = $out }
    $script:LiveAt = Get-Date
    $script:SendTimer.Start()
}
function Test-LiveLogs { -not $Auto -and -not $Demo -and $script:LiveSession }

# ---------- Kur ----------
# lines Install.ps1, Theme.ps1 and Nvidia.ps1 print: "<app> indiriliyor...", "<app> kuruluyor...", "##step<TAB><app> - <result><TAB>PASS|FAIL<TAB><detail>";
# Nvidia.ps1 also "##reboot" (the PC restarts into safe mode now), "##restart" (the driver wants a restart), "##note<TAB><text>"
function Read-InstallLines {
    $all = @((Read-Out $script:OutFile) -split "`r?`n")
    $end = $all.Count - 1   # the last piece may be a line still being written
    for ($i = $script:OutSeen; $i -lt $end; $i++) {
        $l = $all[$i]
        if ($l -match '^##step\t(.+) - (.+?)\t(PASS|FAIL)(?:\t(.*))?$') {
            $name = $Matches[1]; $result = $Matches[2]; $detail = [string]$Matches[4]
            if ($Matches[3] -eq 'FAIL') { Send-Page @{ type = 'app'; name = $name; st = 'fail'; detail = $detail } }
            else { Send-Page @{ type = 'app'; name = $name; st = 'ok'; same = ($result -eq 'zaten vardı'); detail = $detail } }
            $script:Done++
            $win.TaskbarItemInfo.ProgressValue = $script:Done / [math]::Max(1, $script:Total)
        }
        elseif ($l -match '^(.+) indiriliyor\.\.\.$') { Send-Page @{ type = 'app'; name = $Matches[1]; st = 'dl' } }
        elseif ($l -match '^(.+) kuruluyor\.\.\.$') { Send-Page @{ type = 'app'; name = $Matches[1]; st = 'in' } }
        elseif ($l -match 'Kurulumu tamamlamak için') { $script:Restart = $true; $script:Why = 'install' }
        elseif ($l -eq '##reboot') { $script:Reboot = $true; Send-Page @{ type = 'app'; name = $NvName; st = 'reboot' } }
        elseif ($l -eq '##restart') { $script:Restart = $true; $script:Why = 'nvidia' }
        elseif ($l -match '^##note\t(.+)$') { Send-Page @{ type = 'note'; text = $Matches[1] } }
    }
    $script:OutSeen = [math]::Max($script:OutSeen, $end)
}
$script:RunTimer = New-Object Windows.Threading.DispatcherTimer
$script:RunTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$script:RunTimer.Add_Tick({
    $exited = $script:Worker.HasExited
    Read-InstallLines
    if ((Test-LiveLogs) -and ((Get-Date) - $script:LiveAt).TotalSeconds -ge 30) { Start-SendLogs -IfChanged }
    if (-not $exited) { return }
    $script:OutSeen = 0; $script:Done = $script:DoneBase; Read-InstallLines   # the whole output once more, last line included
    # the next script in line (the NVIDIA update comes after the apps), or the end
    if ($script:Queue.Count) { Start-Next; return }
    $script:RunTimer.Stop()
    $win.TaskbarItemInfo.ProgressState = 'None'
    Send-Page @{ type = 'done'; restart = [bool]$script:Restart; why = [string]$script:Why; reboot = [bool]$script:Reboot }
    # the install's end: its logs once more, changed or not
    if (Test-LiveLogs) { Start-SendLogs }
})
function Start-Next {
    $job = $script:Queue[0]; $script:Queue.RemoveAt(0)
    $r = Start-Installer $job.Args $job.Script
    $script:Worker = $r.Process; $script:OutFile = $r.Out; $script:OutSeen = 0; $script:Done = $job.DoneBefore; $script:DoneBase = $job.DoneBefore
}
function Start-Install([string[]]$Names, [string]$Theme = '') {
    if ($script:Worker -and -not $script:Worker.HasExited) { return }
    # the colour goes into a command line: only the four known names
    if ($Theme -cnotin 'turuncu', 'turkuaz', 'su-yesili', 'koyu-yesil') { $Theme = '' }
    $script:Queue = New-Object System.Collections.ArrayList
    $script:Restart = $false; $script:Why = ''; $script:Reboot = $false
    $script:LiveSession = 'apps-' + (Get-Date -Format 'yyyyMMdd-HHmmss'); $script:LiveAt = Get-Date
    if ($Resume) {
        # after the safe mode: only the NVIDIA driver, already downloaded
        $Names = @($NvName)
        [void]$script:Queue.Add(@{ Script = $Nvidia; Args = '-Resume'; DoneBefore = 0 })
    }
    else {
        $before = 0
        if ($Theme) { [void]$script:Queue.Add(@{ Script = (Join-Path $PSScriptRoot 'Theme.ps1'); Args = "-Color $Theme"; DoneBefore = 0 }); $before = 1 }
        # the list takes a few seconds: not read when only the theme was picked
        $list = @(if ($Names.Count) { Get-List })
        $Names = @($Names | Where-Object { $_ -in @($list | ForEach-Object Name) })
        $apps = @($Names | Where-Object { $_ -ne $NvName })
        if ($Names -contains $NvName) {
            # the NVIDIA update removes the old driver with DDU: DDU first when it is not installed
            $ddu = $list | Where-Object Name -eq 'DDU' | Select-Object -First 1
            if ($ddu -and -not $ddu.Installed -and $apps -notcontains 'DDU') { $apps += 'DDU'; Send-Page @{ type = 'add'; name = 'DDU' } }
        }
        if ($apps.Count) {
            $quoted = ($apps | ForEach-Object { "'" + $_.Replace("'", "''") + "'" }) -join ','
            [void]$script:Queue.Add(@{ Script = $Installer; Args = "-Only $quoted"; DoneBefore = $before })
        }
        if ($Names -contains $NvName) { [void]$script:Queue.Add(@{ Script = $Nvidia; Args = '-Start'; DoneBefore = $before + $apps.Count }) }
        $Names = @(if ($Theme) { 'Tema' }) + @($apps) + @($Names | Where-Object { $_ -eq $NvName })
    }
    if (-not $script:Queue.Count) { Send-Page @{ type = 'done'; restart = $false }; return }
    $script:Total = $Names.Count
    $win.TaskbarItemInfo.ProgressState = 'Normal'; $win.TaskbarItemInfo.ProgressValue = 0
    Start-Next
    $script:RunTimer.Start()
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
            $type = switch ([IO.Path]::GetExtension($name)) { '.html' { 'text/html; charset=utf-8' } '.js' { 'text/javascript; charset=utf-8' } '.ico' { 'image/x-icon' } '.jpg' { 'image/jpeg' } default { 'application/octet-stream' } }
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
                'hello' {
                    $script:DisplayPage = if (-not $Demo -and -not $Resume) { try { Get-DisplayPage } catch { $null } } else { $null }
                    Send-Page @{ type = 'init'; demo = [bool]$Demo; auto = [bool]$Auto; resume = [bool]$Resume; display = [bool]$script:DisplayPage; list = [object[]](Get-List) }
                }
                'display' { if ($script:DisplayPage) { Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$($script:DisplayPage)`"", '-Display') -WindowStyle Hidden } }
                'check' { if (-not $script:Checker -or $script:Checker.Process.HasExited) { $script:Checker = Start-Installer '-Check'; $script:CheckTimer.Start() } }
                'pcinfo' { if (-not $Demo) { Start-PcInfo } }
                'install' { if (-not $Demo) { Start-Install @($msg.names) ([string]$msg.theme) } }
                'close' { $win.Close() }
                'min' { $win.WindowState = 'Minimized' }
                'drag' { try { $win.DragMove() } catch { } }
            }
        }
        catch { }
    })
    $c.Navigate("https://app.cullewie/index.html?app=apps&rim=gold")
})
# closing the window while it installs: the install runs on to the end, hidden
$win.Add_Loaded({ [void]$wv.EnsureCoreWebView2Async($null) })
$win.Add_ContentRendered({ $win.Topmost = $true; $win.Activate(); $win.Topmost = $false })
[void]$win.ShowDialog()
if ($script:NoWebView) { throw 'WebView2 did not start' }
}
catch {
    # no window: with -Resume the new NVIDIA driver is installed anyway, in a console that shows Nvidia.ps1's own lines;
    # with -Auto nothing is installed (the apps after the setup are optional)
    if ($Resume -and -not $script:Worker -and -not $Demo) { & $ps -NoLogo -NoProfile -ExecutionPolicy Bypass -File $Nvidia -Resume }
}
