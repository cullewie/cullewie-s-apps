# The sign-in check (task cullewie-apps-check): once per sign-in, in the background, looks for a newer NVIDIA driver on
# NVIDIA's site. When there is one, a small box opens at the bottom right: "Aç" opens the apps window, "Sonra" closes
# it; it closes by itself after a while. Windows notifications are off after the setup, so the box is this window's own.
#   -Demo   shows the box with made-up versions and checks nothing (to see how it looks)
param([switch]$Demo, [string]$Folder = '')

$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
if (-not $Folder) { $Folder = Join-Path $PSScriptRoot 'web' }

if ($Demo) { $row = [pscustomobject]@{ Installed = '621.47'; Newest = '625.10'; Newer = $true } }
else {
    # not while a setup or an NVIDIA update is under way (their own tasks still exist then)
    foreach ($t in 'cullewie-apps', 'cullewie-nvidia', 'cullewie-done', 'cullewie-full-setup') {
        if (Get-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue) { exit 0 }
    }
    # the network can come up after the sign-in: up to 3 minutes
    $online = $false
    for ($i = 0; $i -lt 36 -and -not $online; $i++) {
        try { Invoke-WebRequest -Uri 'https://www.nvidia.com' -Method Head -UseBasicParsing -TimeoutSec 5 | Out-Null; $online = $true }
        catch { Start-Sleep -Seconds 5 }
    }
    if (-not $online) { exit 0 }
    $row = $null
    try { $row = & (Join-Path $PSScriptRoot 'Nvidia.ps1') -Info -Online } catch { }
    if (-not $row -or -not $row.Newer) { exit 0 }
}

try {
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
try {
    Add-Type -Namespace Cullewie -Name NotifyShell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
    [void][Cullewie.NotifyShell]::SetCurrentProcessExplicitAppUserModelID('Cullewie.Apps')
}
catch { }
$wv2 = Join-Path $PSScriptRoot 'WebView2'
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $wv2 'Microsoft.Web.WebView2.Wpf.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($wv2)
$ErrorActionPreference = 'Continue'

# bottom right, above the taskbar; no taskbar button, never takes the focus from a game
$area = [Windows.SystemParameters]::WorkArea
$win = New-Object Windows.Window
$win.Title = "cullewie's apps"; $win.Width = 380; $win.Height = 124
$win.WindowStyle = 'None'; $win.ResizeMode = 'NoResize'; $win.ShowInTaskbar = $false; $win.Topmost = $true; $win.ShowActivated = $false
$win.WindowStartupLocation = 'Manual'; $win.Left = $area.Right - $win.Width - 16; $win.Top = $area.Bottom - $win.Height - 16
$win.Background = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(10, 11, 12))
$wv = New-Object Microsoft.Web.WebView2.Wpf.WebView2
$cp = New-Object Microsoft.Web.WebView2.Wpf.CoreWebView2CreationProperties
$cp.UserDataFolder = Join-Path $env:LOCALAPPDATA 'cullewie\WebView2'
$wv.CreationProperties = $cp
$wv.DefaultBackgroundColor = [Drawing.Color]::FromArgb(255, 10, 11, 12)
$win.Content = $wv

# closes by itself after 25 seconds
$script:Timer = New-Object Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromSeconds(25)
$script:Timer.Add_Tick({ $script:Timer.Stop(); $win.Close() })

$script:WebFiles = @{}
foreach ($n in 'notify.html') { $p = Join-Path $Folder $n; if (Test-Path -LiteralPath $p) { $script:WebFiles[$n] = [IO.File]::ReadAllBytes($p) } }
$wv.Add_CoreWebView2InitializationCompleted({ param($s, $e)
    if (-not $e.IsSuccess) { $win.Close(); return }
    $c = $wv.CoreWebView2
    $c.Settings.AreDevToolsEnabled = $false; $c.Settings.IsStatusBarEnabled = $false; $c.Settings.AreDefaultContextMenusEnabled = $false
    $c.Settings.IsZoomControlEnabled = $false; $c.Settings.AreBrowserAcceleratorKeysEnabled = $false
    # the page comes from this process (the folder is readable only by administrators, WebView2 runs sandboxed)
    $c.AddWebResourceRequestedFilter('https://app.cullewie/*', [Microsoft.Web.WebView2.Core.CoreWebView2WebResourceContext]::All)
    $c.Add_WebResourceRequested({ param($s2, $a)
        $name = ([Uri]$a.Request.Uri).AbsolutePath.TrimStart('/').ToLowerInvariant()
        $bytes = $script:WebFiles[$name]
        if ($bytes) { $a.Response = $s2.Environment.CreateWebResourceResponse((New-Object IO.MemoryStream (, $bytes)), 200, 'OK', 'Content-Type: text/html; charset=utf-8') }
        else { $a.Response = $s2.Environment.CreateWebResourceResponse($null, 404, 'Not Found', '') }
    })
    $c.Add_WebMessageReceived({ param($s2, $m)
        $msg = $null; try { $msg = $m.WebMessageAsJson | ConvertFrom-Json } catch { return }
        switch ($msg.cmd) {
            'hello' { try { $wv.CoreWebView2.PostWebMessageAsJson((ConvertTo-Json -Compress -InputObject @{ type = 'init'; have = [string]$row.Installed; newest = [string]$row.Newest })) } catch { }; $script:Timer.Start() }
            'open' {
                if (-not $Demo) { Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$(Join-Path $PSScriptRoot 'Apps.ps1')`"") -WindowStyle Hidden }
                $win.Close()
            }
            'later' { $win.Close() }
        }
    })
    $c.Navigate('https://app.cullewie/notify.html')
})
$win.Add_Loaded({ [void]$wv.EnsureCoreWebView2Async($null) })
[void]$win.ShowDialog()
}
catch { }
