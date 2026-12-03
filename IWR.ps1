[CmdletBinding()]
param()

# cullewie-s-apps: one command after a format.
#  1. Downloads this repo's files from a pinned commit into C:\ProgramData\Cullewie\Apps (a folder only administrators
#     and SYSTEM can write): manifest.json, checked against the pin, then every file it lists, each checked against
#     the manifest's SHA-256 and size. Adds the Start menu entry "cullewie's apps" (it opens the apps window).
#  2. Registers a logon task (cullewie-apps) of its own. It does nothing until cullewie-s-progress has finished (its run
#     has a Ready line and the PC has restarted since), then checks the files again, opens the apps window, which
#     installs the apps by itself, and removes itself.
#     A second logon task (cullewie-apps-check) looks for a newer NVIDIA driver at every sign-in (Notify.ps1).
#  3. Starts cullewie-s-progress with CULLEWIE_AUTO=all-in: All-in runs by itself. cullewie-s-progress knows nothing
#     about the apps.
& {
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$previousSecurityProtocol = [Net.ServicePointManager]::SecurityProtocol
$Repository = 'cullewie/cullewie-s-apps'
$PayloadCommit = 'f93c6451143b47bcc88536b7b22a17d7669f93a4'
$ManifestSha256 = '0fa85e30b4e2c6064316ba91ff48748c128d1c0b5c6b269d81f3b444d3023204'
$RawRoot = 'https://raw.githubusercontent.com/' + $Repository + '/' + $PayloadCommit
$ProgressIwr = 'https://github.com/cullewie/cullewie-s-progress/raw/refs/heads/main/IWR.ps1'
$stage = $null

try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Open PowerShell with Run as administrator, then run the one-line command again.'
    }
    if (-not [Environment]::Is64BitOperatingSystem -or -not [Environment]::Is64BitProcess) { throw 'Use 64-bit PowerShell on 64-bit Windows.' }
    if ([Environment]::OSVersion.Version.Build -lt 22000) { throw 'Windows 11 is required.' }
    if ($PayloadCommit -notmatch '^[0-9a-f]{40}$' -or $PayloadCommit -match '^0+$' -or $ManifestSha256 -notmatch '^[0-9a-f]{64}$' -or $ManifestSha256 -match '^0+$') {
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
    # in place: the old program files go (the TeamSpeak marker and the install logs stay)
    foreach ($old in 'Install.ps1', 'Install.sha256', 'Apps.ps1', 'Nvidia.ps1', 'Vibrance.ps1', 'Notify.ps1', 'manifest.json', 'web', 'WebView2') {
        Remove-Item -LiteralPath (Join-Path $dir $old) -Recurse -Force -ErrorAction SilentlyContinue
    }
    Get-ChildItem -LiteralPath $stage | Move-Item -Destination $dir -Force
    Remove-Item -LiteralPath $stage -Recurse -Force; $stage = $null
    Set-Content -LiteralPath (Join-Path $dir 'manifest.sha256') -Value $ManifestSha256.ToUpperInvariant() -Encoding ASCII

    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $apps = Join-Path $dir 'Apps.ps1'
    # the Start menu entry: the apps window, as administrator (Install.ps1 needs it)
    try {
        $lnk = Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs\cullewie's apps.lnk"
        $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $s.TargetPath = $ps
        $s.Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$apps`""
        $s.IconLocation = (Join-Path $dir 'web\cullewie.ico') + ',0'; $s.Description = "cullewie's apps"; $s.WindowStyle = 7
        $s.Save()
        # "Run as administrator" (the shell link's SLDF_RUNAS_USER flag)
        $bytes = [IO.File]::ReadAllBytes($lnk); $bytes[0x15] = $bytes[0x15] -bor 0x20; [IO.File]::WriteAllBytes($lnk, $bytes)
    }
    catch { Write-Host "Start menu entry not made: $($_.Exception.Message)" -ForegroundColor Yellow }

    # the logon task's script: waits for the setup to be over, then opens the apps window once
    $runner = @"
# cullewie-apps logon task: opens the apps window once, after cullewie-s-progress has finished. Removes itself.
`$dir = '$dir'
`$logs = Join-Path `$env:ProgramData 'Cullewie\Logs'
try {
    `$cur = (Get-Content -LiteralPath (Join-Path `$logs 'current.txt') -Raw -ErrorAction Stop).Trim()
    `$steps = Join-Path `$cur 'steps.log'
    `$boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    # the setup is over: its run says Ready, nothing was written to it since this boot, and its own tasks are gone
    if (-not (Select-String -LiteralPath `$steps -Pattern "``tReady``t" -Quiet)) { exit 0 }
    if ((Get-Item -LiteralPath `$steps).LastWriteTime -gt `$boot) { exit 0 }
    if (Get-ScheduledTask -TaskName 'cullewie-done' -ErrorAction SilentlyContinue) { exit 0 }
}
catch { exit 0 }
Unregister-ScheduledTask -TaskName 'cullewie-apps' -Confirm:`$false -ErrorAction SilentlyContinue
# every file again, as the manifest pinned at download lists it: nothing runs if one was changed since
`$manifest = Join-Path `$dir 'manifest.json'
if ((Get-FileHash -LiteralPath `$manifest -Algorithm SHA256).Hash -ne (Get-Content -LiteralPath (Join-Path `$dir 'manifest.sha256') -Raw).Trim()) { exit 1 }
foreach (`$f in (Get-Content -LiteralPath `$manifest -Raw | ConvertFrom-Json).files) {
    `$p = Join-Path `$dir (`$f.path -replace '/', '\')
    if (-not (Test-Path -LiteralPath `$p) -or (Get-FileHash -LiteralPath `$p -Algorithm SHA256).Hash -ne ([string]`$f.sha256).ToUpperInvariant()) { exit 1 }
}
& (Join-Path `$env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File (Join-Path `$dir 'Apps.ps1') -Auto
Remove-Item -LiteralPath `$MyInvocation.MyCommand.Path -Force -ErrorAction SilentlyContinue
"@
    $runnerPath = Join-Path $dir 'After-Setup.ps1'
    [IO.File]::WriteAllText($runnerPath, $runner, (New-Object Text.UTF8Encoding($true)))
    $action = New-ScheduledTaskAction -Execute $ps -Argument "-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$runnerPath`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
    $trigger.Delay = 'PT20S'
    $principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName 'cullewie-apps' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    # every sign-in: a newer NVIDIA driver on NVIDIA's site shows a small box at the bottom right (Notify.ps1)
    $checkAction = New-ScheduledTaskAction -Execute $ps -Argument "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $dir 'Notify.ps1')`""
    $checkTrigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
    $checkTrigger.Delay = 'PT1M'
    $checkSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    Register-ScheduledTask -TaskName 'cullewie-apps-check' -Action $checkAction -Trigger $checkTrigger -Principal $principal -Settings $checkSettings -Force | Out-Null
    Write-Host "Verified apps release: $($PayloadCommit.Substring(0, 12)). The apps install after the setup has finished." -ForegroundColor Green
    $env:CULLEWIE_AUTO = 'all-in'
    Remove-Item Env:\CULLEWIE_MODE, Env:\CULLEWIE_APPS -ErrorAction SilentlyContinue
    $bootstrap = (Invoke-WebRequest -Uri $ProgressIwr -UseBasicParsing -TimeoutSec 60).Content
    if ($bootstrap -is [byte[]]) { $bootstrap = [Text.Encoding]::UTF8.GetString($bootstrap) }
    # the file starts with a UTF-8 BOM; Invoke-Expression cannot parse it in front of [CmdletBinding()]
    Invoke-Expression $bootstrap.TrimStart([char]0xFEFF)
}
catch {
    Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red
    if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
}
finally {
    Remove-Item Env:\CULLEWIE_AUTO -ErrorAction SilentlyContinue
    [Net.ServicePointManager]::SecurityProtocol = $previousSecurityProtocol
}
}
