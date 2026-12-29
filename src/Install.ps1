# Installs the owner's apps, each the newest version, straight from the vendor, after checking the file's signature.
# Run as administrator (IWR.ps1 does this). No winget: it may not work after an All-in setup, and its
# catalog lags the vendors.
# Switches (used by the cullewie's apps window):
#   -List          the apps as JSON (name, installed version, whether this script updates it); changes nothing, no download
#   -Check         -List plus the newest version on each vendor's page, for the apps this script updates
#   -Only <names>  installs / updates only these apps (names as in $Apps)
# The list also has the NVIDIA driver (Nvidia.ps1 -Info); Nvidia.ps1 updates it, -Only does not take it.
# On the owner's own graphics card there is one more row, its overclock (Gpu-Oc.ps1).
# CPU yamaları is a switch, not an app: -List also gives the state it goes to (To), and it runs only when -Only names it.
param([string[]]$Only = @(), [switch]$List, [switch]$Check)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the progress bar made a 168 MB download take minutes
# lines may go through a pipe to a window that reads them as UTF-8 (Turkish letters)
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
$Root = Join-Path $env:ProgramData 'Cullewie\Apps'

# ---------- finding the newest version

# newest TeamSpeak 6 client MSI on teamspeak.com: a release beats the betas of the same version, beta10 beats beta5.1
function Get-TeamSpeakUrl([string]$Html) {
    $found = foreach ($m in [regex]::Matches([string]$Html, 'https://files\.teamspeak-services\.com/(?:pre_)?releases/client/(6\.\d+\.\d+)(?:-beta(\d+(?:\.\d+)?))?/teamspeak-client\.msi')) {
        $beta = if ($m.Groups[2].Success) { [version]($m.Groups[2].Value + $(if ($m.Groups[2].Value.Contains('.')) { '' } else { '.0' })) } else { [version]'9999.0' }
        [pscustomobject]@{ Url = $m.Value; Base = [version]$m.Groups[1].Value; Beta = $beta }
    }
    $best = $found | Sort-Object Base, Beta -Descending | Select-Object -First 1
    if ($best) { $best.Url } else { $null }
}
# the version label in a TeamSpeak URL (6.0.0-beta5.1)
function Get-TeamSpeakLabel([string]$Url) { [regex]::Match($Url, '/client/([^/]+)/').Groups[1].Value }

# the newest DDU page on Wagnardsoft's DDU listing (the number in its address is the version without dots)
function Get-DduPage([string]$Html) {
    $best = [regex]::Matches([string]$Html, '/content/Download-Display-Driver-Uninstaller-DDU-(\d+)') |
        Sort-Object { [int64]$_.Groups[1].Value } -Descending | Select-Object -First 1
    if ($best) { 'https://www.wagnardsoft.com/content/Download-Display-Driver-Uninstaller-DDU-' + $best.Groups[1].Value } else { $null }
}
function Get-DduVersion([string]$Html) {
    $m = [regex]::Match([string]$Html, 'Display Driver Uninstaller \(DDU\) (\d+\.\d+\.\d+\.\d+)')
    if ($m.Success) { $m.Groups[1].Value } else { $null }
}
function Get-DduUrl([string]$Version) { 'https://download.wagnardsoft.com/DDU/DDU%20v' + $Version + '_setup.exe' }

# true when $Want is newer than $Have (nothing installed counts as older)
function Test-Newer([string]$Have, [string]$Want) {
    if (-not $Have) { return $true }
    try { return ([version]$Want -gt [version]$Have) } catch { return $Want -ne $Have }
}

# ---------- download, signature, running installers

function Get-Page([string]$Url, [hashtable]$Headers = @{}) {
    $h = @{ 'User-Agent' = $UserAgent } + $Headers
    $c = (Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers $h -TimeoutSec 60).Content
    if ($c -is [byte[]]) { $c = [Text.Encoding]::UTF8.GetString($c) }
    $c
}
function Save-Download([string]$Url, [string]$Path, [hashtable]$Headers = @{}) {
    $h = @{ 'User-Agent' = $UserAgent } + $Headers
    Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers $h -OutFile $Path -TimeoutSec 900
}
# the file is signed, the signature is valid, and the signer's name is exactly $Cn
function Test-Signer([string]$Path, [string]$Cn) {
    $s = Get-AuthenticodeSignature -LiteralPath $Path
    if ($s.Status -ne 'Valid' -or -not $s.SignerCertificate) { return $false }
    $subject = $s.SignerCertificate.Subject
    return ($subject -eq "CN=$Cn" -or $subject.StartsWith("CN=$Cn, "))
}
# runs an installer and returns its exit code; -1 when it ran past the limit (it and its children are stopped)
function Invoke-Installer([string]$File, [string]$Arguments, [double]$TimeoutMinutes = 15) {
    $p = Start-Process -FilePath $File -ArgumentList $Arguments -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit([int]($TimeoutMinutes * 60000))) {
        & "$env:SystemRoot\System32\taskkill.exe" /PID $p.Id /T /F 2>$null | Out-Null
        return -1
    }
    return $p.ExitCode
}
# runs an installer as the signed-in user, not elevated (Spotify refuses to install as administrator)
function Invoke-AsUser([string]$File, [string]$Arguments, [double]$TimeoutMinutes = 15) {
    $explorer = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" | Select-Object -First 1
    if (-not $explorer) { throw 'Kimse oturum açmamış (explorer.exe yok).' }
    $owner = Invoke-CimMethod -InputObject $explorer -MethodName GetOwner
    $user = "$($owner.Domain)\$($owner.User)"
    $name = 'cullewie-apps-asuser'
    Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
    $action = New-ScheduledTaskAction -Execute $File -Argument $Arguments
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Force | Out-Null
    try {
        Start-ScheduledTask -TaskName $name
        $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
        Start-Sleep -Seconds 2
        while ((Get-ScheduledTask -TaskName $name).State -eq 'Running') {
            if ((Get-Date) -gt $deadline) { Stop-ScheduledTask -TaskName $name; return -1 }
            Start-Sleep -Seconds 2
        }
        return [int](Get-ScheduledTaskInfo -TaskName $name).LastTaskResult
    }
    finally { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue }
}
# DisplayVersion of an installed program whose name matches $NamePattern exactly; $null when it is not installed.
# With $Exe: also $null when none of those files is there (an uninstall can leave the registration behind).
# $Exe lists every place the program can live: a copy somewhere else (Chrome installed for the user only, Steam on
# another drive) must count as installed, or a second copy is installed next to it and the user is signed out of
# everything (the new Chrome cannot read the old one's cookies; the new Steam has no login).
function Get-InstalledVersion([string]$NamePattern, [string[]]$Exe) {
    $Exe = @($Exe | Where-Object { $_ })
    if ($Exe.Count -and -not @($Exe | Where-Object { Test-Path -LiteralPath $_ }).Count) { return $null }
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $hit = Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match "^(?:$NamePattern)$" } | Select-Object -First 1
    if ($hit) { if ($hit.DisplayVersion) { [string]$hit.DisplayVersion } else { '0' } } else { $null }
}

# one result: kept for the summary, and printed as a ##step row: name - result, PASS or FAIL, the version or the problem (the apps window reads these)
function Add-Result([string]$Name, [string]$Result, [string]$Detail) {
    $script:results.Add([pscustomobject]@{ Name = $Name; Result = $Result; Detail = $Detail })
    Write-Host ("##step`t{0} - {1}`t{2}`t{3}" -f $Name, $Result, $(if ($Result -eq 'HATA') { 'FAIL' } else { 'PASS' }), (([string]$Detail) -replace '\s+', ' '))
}

# ---------- the CPU mitigations

# Windows' protection against Spectre variant 2 and Meltdown (Microsoft KB4073119): off while both values are 3, on (the
# Windows default) without them. A change works from the next restart
$CpuKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
$CpuValues = 'FeatureSettingsOverride', 'FeatureSettingsOverrideMask'
function Get-CpuPatches {
    $now = Get-ItemProperty -LiteralPath $CpuKey
    if (@($CpuValues | Where-Object { $now.$_ -is [int] -and ($now.$_ -band 3) -eq 3 }).Count -eq 2) { 'Kapalı' } else { 'Açık' }
}
# writes that state and returns what the registry then has
function Set-CpuPatches([string]$To) {
    foreach ($v in $CpuValues) {
        if ($To -eq 'Kapalı') { Set-ItemProperty -LiteralPath $CpuKey -Name $v -Value 3 -Type DWord }
        else { Remove-ItemProperty -LiteralPath $CpuKey -Name $v -ErrorAction SilentlyContinue }
    }
    $now = Get-CpuPatches
    if ($now -ne $To) { throw "Kayıt defterindeki değerler değişmedi ($now)." }
    $now
}

# ---------- the apps (order is the install order)
# Update = $true: the newest version is read before downloading and a newer one replaces the installed one.
# The others update themselves, so an installed copy is left alone.
$Apps = @(
    @{ Name = 'Chrome'; Detect = 'Google Chrome'; Exe = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"); Signer = 'Google LLC'; Url = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'; File = 'chrome.msi'; Msi = $true }
    @{ Name = 'TeamSpeak'; Detect = 'TeamSpeak'; Signer = 'TeamSpeak Systems GmbH'; File = 'teamspeak.msi'; Msi = $true; Update = $true; Resolve = { $u = Get-TeamSpeakUrl (Get-Page 'https://teamspeak.com/en/downloads/'); if ($u) { @{ Url = $u; Version = (Get-TeamSpeakLabel $u) } } } }
    @{ Name = 'Steam'; Detect = 'Steam'; Exe = @("${env:ProgramFiles(x86)}\Steam\steam.exe", (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamExe, $(if ($p = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction SilentlyContinue).InstallPath) { Join-Path $p 'steam.exe' })); Signer = 'Valve Corp.'; Url = 'https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe'; File = 'steam.exe'; Args = '/S' }
    @{ Name = 'Spotify'; Detect = 'Spotify'; Exe = "$env:APPDATA\Spotify\Spotify.exe"; Signer = 'Spotify AB'; Url = 'https://download.scdn.co/SpotifyFullSetupX64.exe'; File = 'spotify.exe'; Args = '/silent'; AsUser = $true }
    @{ Name = 'FACEIT AC'; Detect = 'FACEIT Anti-Cheat'; Signer = 'ESL FACEIT Group Ltd.'; Url = 'https://anticheat-client.faceit-cdn.net/FACEITInstaller_64.exe'; File = 'faceit.exe'; Args = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /MERGETASKS="!client"' }
    @{ Name = 'DDU'; Detect = 'Display Driver Uninstaller'; Exe = "$env:ProgramFiles\Display Driver Uninstaller\Display Driver Uninstaller.exe"; Signer = 'Wagnardsoft'; File = 'ddu.exe'; Args = '/S'; Update = $true; Resolve = { $page = Get-DduPage (Get-Page 'https://www.wagnardsoft.com/display-driver-uninstaller-ddu'); if ($page) { $v = Get-DduVersion (Get-Page $page); if ($v) { @{ Url = (Get-DduUrl $v); Version = $v } } } } }
)
try { $now = Get-CpuPatches; $Apps += @{ Name = 'CPU yamaları'; Installed = $now; To = $(if ($now -eq 'Açık') { 'Kapalı' } else { 'Açık' }) } } catch { }
# the owner's overclock, last (Gpu-Oc.ps1 knows the card; on every other PC it returns nothing and there is no such row)
$GpuOc = Join-Path $PSScriptRoot 'Gpu-Oc.ps1'
try { $Apps += @(& $GpuOc -Info | Where-Object { $_ }) } catch { }

# ---------- main
$markerTs = Join-Path $Root 'teamspeak.txt'   # every TeamSpeak 6 beta reports 6.0.0, so the installed beta is kept here

# the list for the apps window: one JSON array on one line, nothing installed
if ($List -or $Check) {
    $rows = foreach ($app in $Apps) {
        $have = if ($app.GpuOc -or $app.To) { $app.Installed } else { Get-InstalledVersion $app.Detect $app.Exe }
        if ($have -and $app.Name -eq 'TeamSpeak' -and (Test-Path -LiteralPath $markerTs)) { $have = (Get-Content -LiteralPath $markerTs -Raw).Trim() }
        $row = [ordered]@{ Name = $app.Name; Installed = $have; Updates = [bool]$app.Update; Signer = $app.Signer; Newest = $null; Newer = $false; Error = $null }
        if ($Check -and $app.Update) {
            try {
                $r = & $app.Resolve
                if (-not $r) { throw 'Üreticinin sayfasında indirme bağlantısı bulunamadı.' }
                $row.Newest = $r.Version
                $row.Newer = if (-not $have) { $false } elseif ($app.Name -eq 'TeamSpeak') { $have -ne $r.Version } else { Test-Newer $have $r.Version }
            }
            catch { $row.Error = $_.Exception.Message }
        }
        if ($app.To) { $row.To = $app.To }
        [pscustomobject]$row
    }
    # the NVIDIA driver, last: its update restarts the PC (Nvidia.ps1 installs it, not this script)
    $nv = & (Join-Path $PSScriptRoot 'Nvidia.ps1') -Info -Online:$Check
    if ($nv) { $rows = @($rows) + @($nv) }
    ConvertTo-Json -InputObject @($rows) -Depth 3 -Compress
    exit 0
}
$unknown = @($Only | Where-Object { $_ -notin @($Apps | ForEach-Object { $_.Name }) })
if ($unknown.Count) {
    Write-Host "Bilinmeyen uygulama: $($unknown -join ', ')" -ForegroundColor Red
    exit 2
}

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'PowerShell''i Yönetici olarak açıp komutu yeniden çalıştır.' -ForegroundColor Red
    exit 1
}
$work = Join-Path $Root 'Work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
Start-Transcript -Path (Join-Path $Root ('install-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')) | Out-Null
$results = New-Object System.Collections.Generic.List[object]
$restart = $false

# every service's start type before the installers run (restored after them)
$svcBefore = @{}
foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) { $svcBefore[$s.Name] = $s.StartMode }
foreach ($app in $Apps) {
    $name = $app.Name
    try {
        if ($Only.Count -and $Only -notcontains $name) { continue }
        if ($app.To) {
            if (-not $Only.Count) { continue }
            Add-Result $name $(if ($app.To -eq 'Kapalı') { 'kapatıldı' } else { 'açıldı' }) (Set-CpuPatches $app.To)
            $restart = $true
            continue
        }
        if ($app.GpuOc) {
            if ($app.Installed) { Add-Result $name 'zaten vardı' $app.Installed; continue }
            Write-Host "$name kuruluyor..." -ForegroundColor Cyan
            Add-Result $name 'kuruldu' (& $GpuOc -Install)
            continue
        }
        $have = Get-InstalledVersion $app.Detect $app.Exe
        # registered but its program file is gone (an uninstall that left Windows Installer's record): an MSI install
        # then does nothing, so it is repaired instead
        $stale = $app.Exe -and -not $have -and [bool](Get-InstalledVersion $app.Detect)
        if ($have -and -not $app.Update) { Add-Result $name 'zaten vardı' $have; continue }

        $url = $app.Url; $want = $null
        if ($app.Resolve) {
            $r = & $app.Resolve
            if (-not $r) { throw 'Üreticinin sayfasında indirme bağlantısı bulunamadı.' }
            $url = $r.Url; $want = $r.Version
        }
        if ($have -and $want) {
            $current = if ($name -eq 'TeamSpeak') { if (Test-Path $markerTs) { (Get-Content $markerTs -Raw).Trim() } else { '' } } else { $have }
            $same = if ($name -eq 'TeamSpeak') { $current -eq $want } else { -not (Test-Newer $current $want) }
            if ($same) { Add-Result $name 'zaten vardı' $want; continue }
        }

        Write-Host "$name indiriliyor..." -ForegroundColor Cyan
        # Spotify runs as the user, who cannot read the administrators-only work folder
        $dir = if ($app.AsUser) { $env:TEMP } else { $work }
        $file = Join-Path $dir $app.File
        $headers = if ($app.Headers) { $app.Headers } else { @{} }
        Save-Download $url $file $headers
        if (-not (Test-Signer $file $app.Signer)) {
            $s = Get-AuthenticodeSignature -LiteralPath $file
            Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
            throw "İmza tutmadı ($($s.Status), $($s.SignerCertificate.Subject)); dosya çalıştırılmadı."
        }
        Write-Host "$name kuruluyor..." -ForegroundColor Cyan
        $code = if ($app.Msi) { Invoke-Installer "$env:SystemRoot\System32\msiexec.exe" ("/i `"$file`" /qn /norestart" + $(if ($stale) { ' REINSTALL=ALL REINSTALLMODE=vomus' } else { '' })) }
                elseif ($app.AsUser) { Invoke-AsUser $file $app.Args }
                else { Invoke-Installer $file $app.Args }
        Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
        if ($code -eq -1) { throw 'Kurulum 15 dakikada bitmedi, durduruldu.' }
        $restartCodes = @(3010, 1641) + @($app.RestartCodes | Where-Object { $_ -ne $null })
        if ($code -ne 0 -and $code -notin $restartCodes) { throw "Kurulum hata koduyla bitti: $code" }
        $now = $null
        for ($i = 0; $i -lt 15 -and -not $now; $i++) { $now = Get-InstalledVersion $app.Detect $app.Exe; if (-not $now) { Start-Sleep -Seconds 2 } }
        if (-not $now) { throw 'Kurulum bitti ama program Windows''ta görünmüyor.' }
        if ($name -eq 'TeamSpeak') { Set-Content -Path $markerTs -Value $want }
        if ($code -in $restartCodes) { $restart = $true }
        Add-Result $name $(if ($have) { 'güncellendi' } else { 'kuruldu' }) $(if ($want) { $want } else { $now })
    }
    catch { Add-Result $name 'HATA' $_.Exception.Message }
}
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ''
# installers turn services back on (2026-11-24: right as the Chrome MSI finished, BITS went from disabled to automatic and
# Windows Update to manual): every service gets back the start type it had before, and one that was disabled is stopped
foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
    if (-not $svcBefore.ContainsKey($s.Name)) { continue }
    $was = $svcBefore[$s.Name]
    if ($s.StartMode -eq $was) { continue }
    $type = switch ($was) { 'Auto' { 'auto' } 'Manual' { 'demand' } 'Disabled' { 'disabled' } default { '' } }
    if (-not $type) { continue }
    & sc.exe config $s.Name start= $type | Out-Null
    if ($was -eq 'Disabled' -and $s.State -eq 'Running') { Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue }
    Write-Host "Hizmet geri alındı: $($s.Name) ($($s.StartMode) -> $was)"
}
foreach ($r in $results) {
    $color = switch ($r.Result) { 'HATA' { 'Red' } 'zaten vardı' { 'Gray' } default { 'Green' } }
    Write-Host ('{0,-12} {1,-12} {2}' -f $r.Name, $r.Result, $r.Detail) -ForegroundColor $color
}
if ($restart) { Write-Host "`nKurulumu tamamlamak için bilgisayarı yeniden başlat." -ForegroundColor Yellow }
Stop-Transcript | Out-Null
if ($results | Where-Object Result -eq 'HATA') { exit 1 }
exit 0
