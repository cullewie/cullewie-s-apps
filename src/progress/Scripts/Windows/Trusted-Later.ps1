# Runs the TrustedInstaller steps that Tweaks and Services could not run during setup, once, after the restart.
# A Windows component change (an optional feature or capability removed by Tweaks, or an update) waits for a restart,
# and until then Windows keeps TrustedInstaller running and will not stop it, so a step that needs it cannot start.
# Those steps queue their command (*.cmd.ps1) next to a copy of this script in ProgramData\Cullewie\Work\trusted-later
# and register the startup task 'cullewie-trusted-later' (SYSTEM). At startup this script waits until Windows has
# finished the component change and TrustedInstaller is idle, runs the queued commands as TrustedInstaller in one start,
# then removes its task and folder. If TrustedInstaller is still held or busy, everything stays and it tries again at
# the next startup. Log: ProgramData\Cullewie\Work\trusted-later.log
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$later = $PSScriptRoot
$taskName = 'cullewie-trusted-later'
$pendingKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
$work = Split-Path -Parent $later
Start-Transcript -LiteralPath (Join-Path $work 'trusted-later.log') -Append -Force | Out-Null
# result log: each queued command's errors and exit code go to results.log (Results.ps1 is copied next to this script)
$results = Join-Path $later 'Results.ps1'
$global:CullewieResultsSource = 'trusted-later'
if (Test-Path -LiteralPath $results) { . $results } else { function Get-TrustedCommand([string]$Command, [string]$Done, [string]$Results = '') { "$Command`nSet-Content -LiteralPath '$Done' -Value ok" }; function Write-TrustedResult { } }

function Remove-TrustedLater {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $later -Recurse -Force -ErrorAction SilentlyContinue
}

$commands = @(Get-ChildItem -LiteralPath $later -Filter '*.cmd.ps1' -File -ErrorAction SilentlyContinue | Sort-Object Name)
if (-not $commands.Count) { Write-Host 'Nothing queued.'; Remove-TrustedLater; Stop-Transcript | Out-Null; exit 0 }
Write-Host "Queued TrustedInstaller steps: $($commands.Count)"

# at startup Windows finishes the waiting component change first; this runs in the background, so it can wait
$deadline = (Get-Date).AddMinutes(15)
while ((Test-Path -LiteralPath $pendingKey) -or (Get-Service TrustedInstaller).Status -ne 'Stopped') {
    # idle and nothing waits for a restart: stop it politely; otherwise wait
    if (-not (Test-Path -LiteralPath $pendingKey) -and -not (Get-Process TiWorker -ErrorAction SilentlyContinue)) {
        Stop-Service TrustedInstaller -ErrorAction SilentlyContinue
    }
    if ((Get-Date) -gt $deadline) {
        Write-Host 'TrustedInstaller is still held or busy; trying again at the next startup.' -ForegroundColor Yellow
        Stop-Transcript | Out-Null
        exit 0
    }
    Start-Sleep -Seconds 5
}

# Same as Run-Trusted in Tweaks.ps1: TrustedInstaller is pointed at powershell for one start, then its real path is put back
$default = "$env:SystemRoot\servicing\TrustedInstaller.exe"
$key = 'HKLM:\SYSTEM\CurrentControlSet\Services\TrustedInstaller'
$done = Join-Path $work ('trusted-' + [guid]::NewGuid().ToString('N') + '.done')
# one start for all of them; each command reports its own result into its own done file
$steps = @(foreach ($c in $commands) { [pscustomobject]@{ Text = (Get-Content -LiteralPath $c.FullName -Raw); Done = (Join-Path $work ('trusted-' + [guid]::NewGuid().ToString('N') + '.done')) } })
# the wrapped commands go into a file (an encoded command line this long could pass cmd.exe's 8191-character limit)
$runPs1 = Join-Path $work ('trusted-later-run-' + [guid]::NewGuid().ToString('N') + '.ps1')
$command = ($steps | ForEach-Object { Get-TrustedCommand $_.Text $_.Done $results }) -join "`n"
Set-Content -LiteralPath $runPs1 -Value "$command`nSet-Content -LiteralPath '$done' -Value ok" -Encoding UTF8
$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("Invoke-Expression ([IO.File]::ReadAllText('$runPs1'))"))
try {
    sc.exe config TrustedInstaller binPath= "cmd.exe /c powershell.exe -NoProfile -EncodedCommand $encoded" | Out-Null
    sc.exe start TrustedInstaller | Out-Null
    # 1053 ("did not respond in time") is expected: powershell is not a service. Any other error: it never ran, don't wait.
    $wait = if ($LASTEXITCODE -in 0, 1053) { (Get-Date).AddMinutes(3) } else { Get-Date }
    while (-not (Test-Path -LiteralPath $done) -and (Get-Date) -lt $wait) { Start-Sleep -Milliseconds 500 }
}
finally {
    for ($i = 0; $i -lt 10; $i++) {
        sc.exe config TrustedInstaller binPath= "`"$default`"" | Out-Null
        if ((Get-ItemProperty $key).ImagePath -match 'servicing\\TrustedInstaller\.exe"?$') { break }
        Start-Sleep -Seconds 1
    }
}
if ((Get-ItemProperty $key).ImagePath -notmatch 'servicing\\TrustedInstaller\.exe"?$') {
    Write-Host "TrustedInstaller path was NOT restored. Run as admin: sc.exe config TrustedInstaller binPath= `"$default`"" -ForegroundColor Red
}
foreach ($st in $steps) {
    Write-TrustedResult $st.Text $st.Done
    Remove-Item -LiteralPath $st.Done -Force -ErrorAction SilentlyContinue
}
if (Test-Path -LiteralPath $done) {
    Remove-Item -LiteralPath $done -Force
    # kept when the run timed out: TrustedInstaller may still be reading it
    Remove-Item -LiteralPath $runPs1 -Force -ErrorAction SilentlyContinue
    Write-Host 'Queued TrustedInstaller steps: done.' -ForegroundColor Green
    Remove-TrustedLater
}
else { Write-Host 'The queued TrustedInstaller steps did not finish in time; trying again at the next startup.' -ForegroundColor Yellow }
Stop-Transcript | Out-Null
exit 0
