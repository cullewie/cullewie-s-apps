[CmdletBinding()]
param()

# cullewie-s-apps: one command after a format.
#  1. Downloads this repo's files (folder src) from a pinned commit into C:\ProgramData\Cullewie\Apps (a folder only administrators
#     and SYSTEM can write): manifest.json, checked against the pin, then every file it lists, each checked against
#     the manifest's SHA-256 and size. Adds the Start menu entry "cullewie's apps" (it opens the apps window).
#  2. Registers a logon task (cullewie-apps-check) that looks for a newer NVIDIA driver at every sign-in (Notify.ps1).
#  3. Downloads the setup, this repo's copy of cullewie-s-progress (folder src/progress, All-in only), from the same commit
#     into C:\ProgramData\Cullewie\Releases\<commit>: progress/manifest.json, checked against its own pin, then every
#     file it lists. Then opens its window. At the end of the setup that window opens the apps window (installing the apps
#     is optional there: Kur or Geç), and shows the summary last.
#  With $AppsOnly = 1 typed before the command: steps 1 to 3 run, but the setup does not start; the apps window opens.
& {
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$previousSecurityProtocol = [Net.ServicePointManager]::SecurityProtocol
$Repository = 'cullewie/cullewie-s-apps'
$PayloadCommit = 'c713b52fa9718371bfab7563c4278cc830299c6b'
$ManifestSha256 = '3328a72443231914506539aa814b6072915fa3dccfddd428feb853d1d05b42a5'
$SetupManifestSha256 = 'e16f13dc768eb9418fcd2c9e58aa4af5e47f76c612ee2229722200701f868536'
# the files live in the repo's src folder; the manifests' paths are relative to it (the installed layout)
$RawRoot = 'https://raw.githubusercontent.com/' + $Repository + '/' + $PayloadCommit + '/src'
$stage = $null

try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Open PowerShell with Run as administrator, then run the one-line command again.'
    }
    if (-not [Environment]::Is64BitOperatingSystem -or -not [Environment]::Is64BitProcess) { throw 'Use 64-bit PowerShell on 64-bit Windows.' }
    if ([Environment]::OSVersion.Version.Build -lt 22000) { throw 'Windows 11 is required.' }
    if ($PayloadCommit -notmatch '^[0-9a-f]{40}$' -or $PayloadCommit -match '^0+$' -or $ManifestSha256 -notmatch '^[0-9a-f]{64}$' -or $ManifestSha256 -match '^0+$' -or
        $SetupManifestSha256 -notmatch '^[0-9a-f]{64}$' -or $SetupManifestSha256 -match '^0+$') {
        throw 'The bootstrap pins have not been configured.'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    # the apps' own folder: owned by Administrators, only SYSTEM and Administrators inside
    $dir = Join-Path $env:ProgramData 'Cullewie\Apps'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
    & $icacls $dir '/setowner' '*S-1-5-32-544' '/T' '/C' '/Q' | Out-Null
    & $icacls $dir '/inheritance:r' '/grant:r' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not restrict directory permissions: $dir" }

    # everything is downloaded and checked in a stage folder first; the old files are replaced only when all match
    $stage = Join-Path $dir ('stage-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $manifestPath = Join-Path $stage 'manifest.json'
    Invoke-WebRequest -Uri ($RawRoot + '/manifest.json') -UseBasicParsing -OutFile $manifestPath -TimeoutSec 60
    if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ne $ManifestSha256.ToUpperInvariant()) { throw 'manifest.json SHA-256 did not match the bootstrap pin.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1 -or -not @($manifest.files).Count) { throw 'Unsupported manifest.' }
    $stagePrefix = [IO.Path]::GetFullPath($stage).TrimEnd('\') + '\'
    foreach ($entry in $manifest.files) {
        $rel = [string]$entry.path
        if (-not $rel -or [IO.Path]::IsPathRooted($rel) -or $rel -match '(^|/)\.\.(/|$)' -or $rel.Contains(':') -or $rel.Contains('\')) { throw "Unsafe manifest path: $rel" }
        if ([string]$entry.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw "Invalid file metadata in manifest: $rel" }
        $dest = [IO.Path]::GetFullPath((Join-Path $stage ($rel -replace '/', '\')))
        if (-not $dest.StartsWith($stagePrefix, [StringComparison]::OrdinalIgnoreCase)) { throw "Manifest path escapes the folder: $rel" }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
        $url = $RawRoot + '/' + ((($rel -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/')
        Invoke-WebRequest -Uri $url -UseBasicParsing -OutFile $dest -TimeoutSec 120
        if ((Get-Item -LiteralPath $dest).Length -ne [int64]$entry.size) { throw "File size mismatch: $rel" }
        if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne ([string]$entry.sha256).ToUpperInvariant()) { throw "SHA-256 mismatch: $rel" }
    }
    # an open apps window holds its WebView2 DLLs (folder WebView2), so the old files could not go and the move below
    # stopped ("Cannot create a file when that file already exists"): every PowerShell running a file of this folder
    # closes first; while apps are being installed, nothing is touched and the command stops
    $users = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'pwsh.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.IndexOf($dir, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    if ($users | Where-Object { $_.CommandLine -match 'Install\.ps1|Nvidia\.ps1' }) { throw "Apps are being installed in the apps window. Wait until it ends, then run the command again." }
    foreach ($u in $users) { Stop-Process -Id $u.ProcessId -Force -ErrorAction SilentlyContinue }
    foreach ($u in $users) { Wait-Process -Id $u.ProcessId -Timeout 15 -ErrorAction SilentlyContinue }
    # in place: the old program files go (the TeamSpeak marker and the install logs stay)
    $oldFiles = 'Install.ps1', 'Install.sha256', 'Apps.ps1', 'Nvidia.ps1', 'Vibrance.ps1', 'Notify.ps1', 'Send-Logs.ps1', 'Nvram.ps1', 'PcInfo.ps1', 'manifest.json', 'web', 'WebView2'
    foreach ($try in 1..5) {
        foreach ($old in $oldFiles) { Remove-Item -LiteralPath (Join-Path $dir $old) -Recurse -Force -ErrorAction SilentlyContinue }
        $left = @($oldFiles | Where-Object { Test-Path -LiteralPath (Join-Path $dir $_) })
        if (-not $left) { break }
        Start-Sleep -Seconds 2
    }
    if ($left) { throw "A program still uses $($left -join ', ') in $dir. Close cullewie's apps (or restart the PC), then run the command again." }
    Get-ChildItem -LiteralPath $stage | Move-Item -Destination $dir -Force
    Remove-Item -LiteralPath $stage -Recurse -Force; $stage = $null
    Set-Content -LiteralPath (Join-Path $dir 'manifest.sha256') -Value $ManifestSha256.ToUpperInvariant() -Encoding ASCII

    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $apps = Join-Path $dir 'Apps.ps1'
    # the Start menu entry: the apps window, as administrator (Install.ps1 needs it)
    try {
        # the icon goes where Explorer can read it: Explorer runs without administrator rights, so it cannot read the
        # apps folder (administrators only) and showed a blank page in place of the logo
        $iconDir = Join-Path $env:ProgramFiles 'cullewie'
        New-Item -ItemType Directory -Force -Path $iconDir | Out-Null
        $ico = Join-Path $iconDir 'cullewie-apps.ico'
        Copy-Item -LiteralPath (Join-Path $dir 'web\cullewie.ico') -Destination $ico -Force
        $lnk = Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs\cullewie's apps.lnk"
        $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        # conhost --headless: no console flashes when the entry is clicked
        $s.TargetPath = "$env:SystemRoot\System32\conhost.exe"
        $s.Arguments = "--headless `"$ps`" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$apps`""
        $s.IconLocation = "$ico,0"; $s.Description = "cullewie's apps"; $s.WindowStyle = 7
        $s.Save()
        # "Run as administrator" (the shell link's SLDF_RUNAS_USER flag)
        $bytes = [IO.File]::ReadAllBytes($lnk); $bytes[0x15] = $bytes[0x15] -bor 0x20; [IO.File]::WriteAllBytes($lnk, $bytes)
        # one entry: an older setup also made "cullewie" (its settings window) with its own icon; both go
        Remove-Item -LiteralPath (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\cullewie.lnk') -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $iconDir 'cullewie.ico') -Force -ErrorAction SilentlyContinue
        # Explorer keeps showing an entry's old icon (a blank page) until its icon cache is refreshed
        try { & (Join-Path $env:SystemRoot 'System32\ie4uinit.exe') -show } catch { }
    }
    catch { Write-Host "Start menu entry not made: $($_.Exception.Message)" -ForegroundColor Yellow }

    # the old way (a logon task that opened the apps window after the setup) is gone: the setup opens it now
    Unregister-ScheduledTask -TaskName 'cullewie-apps' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $dir 'After-Setup.ps1') -Force -ErrorAction SilentlyContinue
    $principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Highest
    # every sign-in: a newer NVIDIA driver on NVIDIA's site shows a small box at the bottom right (Notify.ps1)
    $checkAction = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$ps`" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $dir 'Notify.ps1')`""
    $checkTrigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
    $checkTrigger.Delay = 'PT1M'
    $checkSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    Register-ScheduledTask -TaskName 'cullewie-apps-check' -Action $checkAction -Trigger $checkTrigger -Principal $principal -Settings $checkSettings -Force | Out-Null
    Write-Host "Verified apps release: $($PayloadCommit.Substring(0, 12))." -ForegroundColor Green

    # ---- the setup: this repo's progress folder, into Releases\<commit>, the way cullewie-s-progress's own bootstrap does it ----
    $root = Join-Path $env:ProgramData 'Cullewie'
    # a non-admin account may have created this folder first: take ownership of everything in it, drop every existing
    # permission, then allow only SYSTEM and Administrators
    & $icacls $root '/setowner' '*S-1-5-32-544' '/T' '/C' '/Q' | Out-Null
    & $icacls $root '/reset' '/T' '/C' '/Q' | Out-Null
    & $icacls $root '/inheritance:r' '/grant:r' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not restrict directory permissions: $root" }
    # Work holds the files that later run elevated or in safe mode (DDU, safe-mode scripts)
    $releases = Join-Path $root 'Releases'
    New-Item -ItemType Directory -Force -Path $releases, (Join-Path $root 'Staging'), (Join-Path $root 'Work') | Out-Null
    $release = Join-Path $releases $PayloadCommit.Substring(0, 12)
    $setupRaw = $RawRoot + '/progress'
    if (Test-Path -LiteralPath $release -PathType Container) {
        # already here: every file checked again against the pinned manifest
        $sm = Join-Path $release 'manifest.json'
        if (-not (Test-Path -LiteralPath $sm) -or (Get-FileHash -LiteralPath $sm -Algorithm SHA256).Hash -ne $SetupManifestSha256.ToUpperInvariant()) { throw 'Existing setup manifest failed SHA-256 verification.' }
        foreach ($entry in (Get-Content -LiteralPath $sm -Raw | ConvertFrom-Json).files) {
            $p = Join-Path $release (([string]$entry.path) -replace '/', '\')
            if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne ([string]$entry.sha256).ToUpperInvariant()) { throw "Existing setup file failed verification: $($entry.path)" }
        }
    }
    else {
        $stage = Join-Path (Join-Path $root 'Staging') ([Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        $sm = Join-Path $stage 'manifest.json'
        Invoke-WebRequest -Uri ($setupRaw + '/manifest.json') -UseBasicParsing -OutFile $sm -TimeoutSec 60
        if ((Get-FileHash -LiteralPath $sm -Algorithm SHA256).Hash -ne $SetupManifestSha256.ToUpperInvariant()) { throw 'Setup manifest.json SHA-256 did not match the bootstrap pin.' }
        $smf = Get-Content -LiteralPath $sm -Raw | ConvertFrom-Json
        if ($smf.schemaVersion -ne 1 -or -not @($smf.files).Count) { throw 'Unsupported setup manifest.' }
        $stagePrefix = [IO.Path]::GetFullPath($stage).TrimEnd('\') + '\'
        foreach ($entry in $smf.files) {
            $rel = [string]$entry.path
            if (-not $rel -or [IO.Path]::IsPathRooted($rel) -or $rel -match '(^|/)\.\.(/|$)' -or $rel.Contains(':') -or $rel.Contains('\')) { throw "Unsafe manifest path: $rel" }
            if ([string]$entry.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw "Invalid file metadata in manifest: $rel" }
            $dest = [IO.Path]::GetFullPath((Join-Path $stage ($rel -replace '/', '\')))
            if (-not $dest.StartsWith($stagePrefix, [StringComparison]::OrdinalIgnoreCase)) { throw "Manifest path escapes the folder: $rel" }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
            $url = $setupRaw + '/' + ((($rel -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/')
            Invoke-WebRequest -Uri $url -UseBasicParsing -OutFile $dest -TimeoutSec 120
            if ((Get-Item -LiteralPath $dest).Length -ne [int64]$entry.size) { throw "File size mismatch: $rel" }
            if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne ([string]$entry.sha256).ToUpperInvariant()) { throw "SHA-256 mismatch: $rel" }
        }
        Move-Item -LiteralPath $stage -Destination $release
        $stage = $null
    }
    $web = Join-Path $release 'Web.ps1'
    if (-not (Test-Path -LiteralPath $web -PathType Leaf)) { throw 'Verified setup does not contain Web.ps1.' }
    Write-Host "Verified setup: $($PayloadCommit.Substring(0, 12))" -ForegroundColor Green
    # $AppsOnly = 1 before the command: only the apps window opens; the setup is downloaded (the apps window's
    # Ekran ayarları button runs its display screen) but does not start
    if ($AppsOnly) {
        Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$apps`"") -WindowStyle Hidden
        Write-Host 'The apps window is open. The setup did not start. This PowerShell window closes now.' -ForegroundColor Green
    }
    else {
        Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$web`"") -WindowStyle Hidden
        Write-Host 'The setup window is open. This PowerShell window closes now.' -ForegroundColor Green
    }
    # the window is all the user needs from here: this console closes itself (only when the window started)
    Start-Sleep -Seconds 2
    [Environment]::Exit(0)
}
catch {
    Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red
    if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
}
finally {
    [Net.ServicePointManager]::SecurityProtocol = $previousSecurityProtocol
}
}
