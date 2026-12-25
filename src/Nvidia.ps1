# NVIDIA sürücüsü for the cullewie's apps window. A new driver goes in clean, the way the setup put the first one in:
# the old one is removed with DDU in safe mode, the new one installs with NVIDIA's clean switch, then the NVIDIA profiles,
# P0 state, the card's own keys (MSI mode, interrupt priority, HDCP) and the display settings that were in use before are
# written again.
#   -Info [-Online]  the row for the apps list: installed version; with -Online also the newest on NVIDIA's site.
#                    Changes nothing. Returns nothing when this PC has no single NVIDIA card.
#   -Start           normal Windows (the apps window): downloads the newest driver, checks its signature, unpacks it,
#                    saves the display settings and the card's own keys, then restarts into safe mode
#   -Safe            safe mode (RunOnce): DDU removes the NVIDIA driver, safe mode is turned off, restart
#   -Resume          normal Windows (the apps window, task cullewie-nvidia at sign-in): installs the driver clean, then
#                    the profiles, P0 state, the card's own keys and the saved display settings
#   -Display         the saved display settings only (task cullewie-nvidia, when the driver wanted a restart first)
# Lines for the apps window: "<name> indiriliyor...", "<name> kuruluyor...", "##step<TAB><name> - <result><TAB>PASS|FAIL<TAB><detail>",
# "##reboot" (the PC restarts into safe mode), "##restart" (the driver wants a restart), "##note<TAB><text>".
param([switch]$Info, [switch]$Online, [switch]$Start, [switch]$Safe, [switch]$Resume, [switch]$Display)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$RowName = 'NVIDIA sürücüsü'
$Root = Join-Path $env:ProgramData 'Cullewie\Apps'
$Work = Join-Path $Root 'Nvidia'
$StatePath = Join-Path $Work 'state.json'
$NipPath = Join-Path $Root 'inspector.nip'
$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$Task = 'cullewie-nvidia'
$RunOnceName = '*cullewienvidia'
$Ddu = "$env:ProgramFiles\Display Driver Uninstaller\Display Driver Uninstaller.exe"
$InspectorDir = "${env:ProgramFiles(x86)}\Nvidia Profile Inspector"
$Inspector = Join-Path $InspectorDir 'Nvidia Profile Inspector.exe'
$Headers = @{ 'User-Agent' = 'Mozilla/5.0' }
$ColorNames = '3538946', '3538947', '3538948', '3538949', '3538950', '3538951', '3538952', '3538953', '3538954', 'NvCplGammaSet'
$DduArgs = '-Silent -NoSafeModeMsg -NoRestorePoint -CleanNvidia -RemovePhysx -RemoveGFE -RemoveNVBROADCAST -RemoveNVCP -RemoveVulkan -RemoveNvidiaDirs -Remove3DTVPlay'

# ---------- the card and its driver

# NVIDIA display devices (PCI class 03), found even with no driver; the card's HD audio function (class 04) is skipped
function Get-NvGpu { @(Get-CimInstance Win32_PnPEntity -Filter "PNPDeviceID LIKE 'PCI\\VEN_10DE%'" | Where-Object { @($_.CompatibleID) -match '^PCI\\CC_03' }) }
# the installed version as NVIDIA names it: Windows reports 32.0.15.8157 for 581.57 (the last five digits)
function Get-NvInstalled {
    $d = Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceClass -eq 'DISPLAY' -and $_.DeviceID -like 'PCI\VEN_10DE&*' -and $_.DriverProviderName -match 'NVIDIA' } | Select-Object -First 1
    if (-not $d -or -not $d.DriverVersion) { return $null }
    $digits = $d.DriverVersion -replace '\D', ''
    if ($digits.Length -lt 5) { return $null }
    $digits.Substring($digits.Length - 5).Insert(3, '.')
}
function Test-NvNewer([string]$Have, [string]$Want) {
    if (-not $Have) { return $false }
    try { [version]$Want -gt [version]$Have } catch { $Want -ne $Have }
}
# the newest WHQL driver for this card on NVIDIA's site: @{ Version; Url; Gpu }
function Resolve-NvLatest($Gpu) {
    $api = 'https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID='
    $series = (Invoke-RestMethod -Uri "${api}2" -Headers $Headers -UseBasicParsing -TimeoutSec 60).LookupValueSearch.LookupValues.LookupValue
    $products = (Invoke-RestMethod -Uri "${api}3" -Headers $Headers -UseBasicParsing -TimeoutSec 60).LookupValueSearch.LookupValues.LookupValue
    $name = [string]$Gpu.Name
    # no driver: Windows gives a generic name; the PCI device ID is looked up in pci.ids and matched to NVIDIA's catalog
    if ($name -notmatch 'NVIDIA|GeForce|Quadro|RTX|GTX|TITAN') {
        if ($Gpu.PNPDeviceID -notmatch 'DEV_([0-9A-F]{4})') { throw 'Ekran kartının kimliği okunamadı.' }
        $id = $Matches[1].ToLowerInvariant()
        $pci = (Invoke-WebRequest -Uri 'https://pci-ids.ucw.cz/v2.2/pci.ids' -UseBasicParsing -TimeoutSec 60).Content
        if ($pci -is [byte[]]) { $pci = [Text.Encoding]::UTF8.GetString($pci) }
        $catalog = @($products | ForEach-Object { [string]$_.Name -replace '^NVIDIA\s+', '' })
        $inVendor = $false; $name = $null
        foreach ($line in $pci -split "`n") {
            if ($line -match '^10de\s') { $inVendor = $true; continue }
            if ($inVendor -and $line -match '^[0-9a-f]{4}\s') { break }
            if ($inVendor -and $line -match "^\t$id  (\S+).*?\[(.+)\]") {
                $chip = $Matches[1]; $n = ($Matches[2] -split ' / ')[0]
                $laptop = $chip -match 'M$' -or $Matches[2] -match 'Mobile|Max-Q|Laptop GPU'
                $n = $n -replace '\s+(Max-Q|Mobile|Laptop GPU|Lite Hash Rate|Engineering Sample|Refresh|GDDR6X|OEM|Rev\.\s*\S+|\d+\s?GB)\b', ''
                $n = ($n -replace '\s+', ' ').Trim()
                $name = @($(if ($laptop) { "$n Laptop GPU" }), $n) | Where-Object { $_ -and $catalog -contains $_ } | Select-Object -First 1
                break
            }
        }
        if (-not $name) { throw 'Ekran kartı NVIDIA''nın listesinde bulunamadı.' }
    }
    $short = $name -replace '^NVIDIA\s+', ''
    $product = $products | Where-Object { ($_.Name -replace '^NVIDIA\s+', '') -eq $short } | Select-Object -First 1
    if (-not $product) { throw 'Ekran kartı NVIDIA''nın listesinde bulunamadı.' }
    if (-not ($series | Where-Object { $_.Value -eq $product.ParentID })) { throw 'Ekran kartının serisi NVIDIA''nın listesinde bulunamadı.' }
    $osList = (Invoke-RestMethod -Uri "${api}4" -Headers $Headers -UseBasicParsing -TimeoutSec 60).LookupValueSearch.LookupValues.LookupValue
    $os = $osList | Where-Object { $_.Name -eq $(if ([Environment]::OSVersion.Version.Build -ge 22000) { 'Windows 11' } else { 'Windows 10' }) } | Select-Object -First 1
    if (-not $os) { throw 'Windows sürümü NVIDIA''nın listesinde bulunamadı.' }
    $uri = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=$($product.ParentID)&pfid=$($product.Value)&osID=$($os.Value)&languageCode=1033&isWHQL=1&dch=1&sort1=0&numberOfResults=1"
    $entry = (Invoke-RestMethod -Uri $uri -Headers $Headers -UseBasicParsing -TimeoutSec 60).IDS | Where-Object { $_.downloadInfo.Success -eq '1' } | Select-Object -First 1
    if (-not $entry -or -not $entry.downloadInfo.DownloadURL) { throw 'NVIDIA''nın sitesinde bu kart için sürücü bulunamadı.' }
    $u = [Uri]$entry.downloadInfo.DownloadURL
    if ($u.Scheme -ne 'https' -or $u.Host -notmatch '(^|\.)nvidia\.com$') { throw 'Sürücünün indirme adresi NVIDIA''ya ait değil.' }
    @{ Version = [string]$entry.downloadInfo.Version; Url = $u.AbsoluteUri; Gpu = $name }
}

# ---------- the window's lines

function Write-Step([string]$Result, [string]$Detail, [switch]$Fail) {
    Write-Host ("##step`t{0} - {1}`t{2}`t{3}" -f $RowName, $Result, $(if ($Fail) { 'FAIL' } else { 'PASS' }), (([string]$Detail) -replace '\s+', ' '))
}

# ---------- display settings: scaling, color, vibrance, resolution and refresh rate

function Initialize-NvApi { if (-not ('NvPanel' -as [type])) { . (Join-Path $PSScriptRoot 'Vibrance.ps1') } }
function Initialize-DisplayRate {
    if ('AppsDisplayRate' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AppsDisplayRate {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE devMode, IntPtr hwnd, int flags, IntPtr lParam);
}
'@
    Add-Type -AssemblyName System.Windows.Forms
}
function New-DevMode { [AppsDisplayRate+DEVMODE]$m = New-Object AppsDisplayRate+DEVMODE; $m.dmSize = [Runtime.InteropServices.Marshal]::SizeOf([type][AppsDisplayRate+DEVMODE]); $m }
function Get-ScreenModes {
    Initialize-DisplayRate
    foreach ($s in [System.Windows.Forms.Screen]::AllScreens) {
        [AppsDisplayRate+DEVMODE]$cur = New-DevMode
        if ([AppsDisplayRate]::EnumDisplaySettings($s.DeviceName, -1, [ref]$cur)) {
            [pscustomobject]@{ Primary = $s.Primary; Width = $cur.dmPelsWidth; Height = $cur.dmPelsHeight; Hz = $cur.dmDisplayFrequency }
        }
    }
}
# each screen back to its saved resolution and refresh rate (the primary to the primary, the rest in order);
# a screen with no such mode gets the highest rate at its current resolution
function Restore-ScreenModes($Saved) {
    Initialize-DisplayRate
    $bad = 0
    $screens = @([System.Windows.Forms.Screen]::AllScreens | Sort-Object { -not $_.Primary })
    $want = @($Saved | Sort-Object { -not $_.Primary })
    for ($i = 0; $i -lt $screens.Count; $i++) {
        $dev = $screens[$i].DeviceName
        [AppsDisplayRate+DEVMODE]$cur = New-DevMode
        if (-not [AppsDisplayRate]::EnumDisplaySettings($dev, -1, [ref]$cur)) { continue }
        $w = if ($i -lt $want.Count) { $want[$i] } else { $null }
        $target = $null; $best = $null
        [AppsDisplayRate+DEVMODE]$m = New-DevMode
        for ($k = 0; [AppsDisplayRate]::EnumDisplaySettings($dev, $k, [ref]$m); $k++) {
            if ($w -and $m.dmPelsWidth -eq $w.Width -and $m.dmPelsHeight -eq $w.Height -and $m.dmDisplayFrequency -eq $w.Hz) { $target = @($m.dmPelsWidth, $m.dmPelsHeight, $m.dmDisplayFrequency) }
            if ($m.dmPelsWidth -eq $cur.dmPelsWidth -and $m.dmPelsHeight -eq $cur.dmPelsHeight -and (-not $best -or $m.dmDisplayFrequency -gt $best[2])) { $best = @($m.dmPelsWidth, $m.dmPelsHeight, $m.dmDisplayFrequency) }
        }
        if (-not $target) { $target = $best }
        if (-not $target -or ($target[0] -eq $cur.dmPelsWidth -and $target[1] -eq $cur.dmPelsHeight -and $target[2] -eq $cur.dmDisplayFrequency)) { continue }
        $cur.dmPelsWidth = $target[0]; $cur.dmPelsHeight = $target[1]; $cur.dmDisplayFrequency = $target[2]
        $cur.dmFields = 0x80000 -bor 0x100000 -bor 0x400000
        if ([AppsDisplayRate]::ChangeDisplaySettingsEx($dev, [ref]$cur, [IntPtr]::Zero, 1, [IntPtr]::Zero) -ne 0) { $bad++ }
    }
    $bad
}
# NVIDIA Control Panel's color values (brightness, contrast, gamma) live under the card's device id
function Get-NvColorKey {
    Get-ChildItem 'HKCU:\Software\NVIDIA Corporation\Global\NVTweak\Devices' -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.PSPath 'Color' } | Where-Object { Test-Path $_ } | Select-Object -First 1
}
function Read-NvDisplay {
    $s = [ordered]@{ Scaling = -1; Vibrance = -1; ColorKey = $null; Color = $null; Modes = @(Get-ScreenModes) }
    try {
        Initialize-NvApi
        try { $s.Scaling = [NvPanel]::GetScaling() } catch { }
        try { $v = [NvPanel]::GetVibrance(); if ($v[0] -eq 0) { $s.Vibrance = $v[1] } } catch { }
    }
    catch { }
    $key = Get-NvColorKey
    if ($key) {
        $item = Get-Item $key; $c = [ordered]@{}
        foreach ($n in $ColorNames) { $x = $item.GetValue($n); if ($null -ne $x) { $c[$n] = [int]$x } }
        if ($c.Count) { $s.ColorKey = ($key -replace '^Microsoft\.PowerShell\.Core\\Registry::HKEY_CURRENT_USER', 'HKCU:'); $s.Color = $c }
    }
    $s
}
# writes the saved settings; returns what could not be written
function Restore-NvDisplay($S) {
    $problems = @()
    try { Initialize-NvApi } catch { return @('ekran ayarları') }
    if ($S.Scaling -gt 0) {
        try { if ([NvPanel]::GetScaling() -ne $S.Scaling -and [NvPanel]::SetScaling([int]$S.Scaling) -ne 0) { $problems += 'ölçekleme' } } catch { $problems += 'ölçekleme' }
    }
    if ($S.Color -and $S.ColorKey) {
        # a clean install drops the values; the card keeps its device id, so the same key is made again
        try {
            New-Item -Path $S.ColorKey -Force -ErrorAction Stop | Out-Null
            foreach ($p in $S.Color.PSObject.Properties) { Set-ItemProperty -Path $S.ColorKey -Name $p.Name -Value ([int]$p.Value) -Type DWord }
            Restart-Service -Name 'NVDisplay.ContainerLocalSystem' -Force -ErrorAction Stop
        }
        catch { $problems += 'renk' }
    }
    # after the service restart, which can bring back an older level
    if ($S.Vibrance -ge 0) {
        try { if ([NvPanel]::SetVibrance([int]$S.Vibrance) -ne 0) { $problems += 'dijital canlılık' } } catch { $problems += 'dijital canlılık' }
    }
    if ($S.Modes) { try { if ((Restore-ScreenModes @($S.Modes)) -gt 0) { $problems += 'yenileme hızı' } } catch { $problems += 'yenileme hızı' } }
    $problems
}
function Test-NvDriverReady {
    $g = Get-NvGpu | Select-Object -First 1
    $g -and $g.ConfigManagerErrorCode -eq 0 -and $g.Name -match 'NVIDIA|GeForce|Quadro|RTX|GTX|TITAN' -and (Test-Path "$env:SystemRoot\System32\nvapi64.dll")
}

# ---------- the card's own keys: MSI mode, interrupt priority, HDCP

# the setup's Windows step writes them (Tweaks.ps1) and DDU removes them with the old driver: what was there comes back,
# and nothing that was not
function Get-NvCardKeys {
    $device = "HKLM:\SYSTEM\CurrentControlSet\Enum\$((Get-NvGpu | Select-Object -First 1).PNPDeviceID)"
    $interrupts = "$device\Device Parameters\Interrupt Management"
    $keys = [ordered]@{
        MSISupported      = "$interrupts\MessageSignaledInterruptProperties"
        DevicePriority    = "$interrupts\Affinity Policy"
        RMHdcpKeyglobZero = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$((Get-Item -LiteralPath $device).GetValue('Driver'))"
    }
    # power saving and wake off, as on every other device
    foreach ($n in 'EnhancedPowerManagementEnabled', 'SelectiveSuspendEnabled', 'SelectiveSuspendOn', 'WaitWakeEnabled') { $keys[$n] = "$device\Device Parameters" }
    $keys
}
function Read-NvCard {
    $keys = Get-NvCardKeys; $card = [ordered]@{}
    foreach ($n in $keys.Keys) {
        if (Test-Path -LiteralPath $keys[$n]) { $v = (Get-Item -LiteralPath $keys[$n]).GetValue($n); if ($null -ne $v) { $card[$n] = [int]@($v)[0] } }
    }
    $card
}
# writes the saved keys and reads them back; the values the card then has go to the log
function Restore-NvCard($Card) {
    if (-not $Card) { return }
    $keys = Get-NvCardKeys
    foreach ($p in $Card.PSObject.Properties) {
        try {
            if (-not (Test-Path -LiteralPath $keys[$p.Name])) { New-Item -Path $keys[$p.Name] -Force | Out-Null }
            # SelectiveSuspendEnabled is the only binary one
            if ($p.Name -eq 'SelectiveSuspendEnabled') { Set-ItemProperty -LiteralPath $keys[$p.Name] -Name $p.Name -Value ([byte[]]@($p.Value)) -Type Binary }
            else { Set-ItemProperty -LiteralPath $keys[$p.Name] -Name $p.Name -Value ([int]$p.Value) -Type DWord }
        }
        catch { }   # the check below names it
    }
    $now = Read-NvCard
    Write-Host ('Kart: ' + (@($now.Keys | ForEach-Object { "$_ $($now[$_])" }) -join ', '))
    foreach ($p in $Card.PSObject.Properties) { if ($now[$p.Name] -ne [int]$p.Value) { throw "$($p.Name) tutmadı." } }
}
# the driver reads those keys and P0 state only when it starts, so the card restarts once (the screen goes black for a
# moment); $false when it does not come back that way: then the PC has to restart
function Restart-NvCard {
    pnputil /restart-device (Get-NvGpu | Select-Object -First 1).PNPDeviceID | Out-Null
    $code = $LASTEXITCODE
    if ($code -eq 0) { for ($i = 0; $i -lt 60 -and -not (Test-NvDriverReady); $i++) { Start-Sleep -Seconds 1 } }
    $back = $code -eq 0 -and (Test-NvDriverReady)
    # the screen comes back a little after the driver (on a laptop it can hang on the other card: not longer than this)
    if ($back) { for ($i = 0; $i -lt 15 -and -not $(try { Initialize-NvApi; [void][NvPanel]::GetScaling(); $true } catch { $false }); $i++) { Start-Sleep -Seconds 1 } }
    Write-Host "Ekran kartı yeniden $(if ($back) { 'başlatıldı' } else { 'başlatılamadı' }) (pnputil $code)."
    $back
}

# ---------- the driver settings (the same ones the setup writes)

# -Reload: the new driver runs already and has to start again to read the keys
function Set-NvSettings([switch]$Reload) {
    Get-ChildItem -Path "$env:ProgramData\NVIDIA Corporation\Drs" -Recurse -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
    $tweak = 'HKLM:\SYSTEM\ControlSet001\Services\nvlddmkm\Parameters\Global\NVTweak'
    if (-not (Test-Path $tweak)) { New-Item -Path $tweak -Force | Out-Null }
    Set-ItemProperty $tweak -Name NvCplPhysxAuto -Value 0 -Type DWord        # PhysX on the GPU
    Set-ItemProperty $tweak -Name NvDevToolsVisible -Value 1 -Type DWord     # developer settings
    Set-ItemProperty $tweak -Name RmProfilingAdminOnly -Value 0 -Type DWord  # GPU performance counters for every user
    Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^\d{4}$' } | ForEach-Object {
            Set-ItemProperty -Path $_.PSPath -Name RmProfilingAdminOnly -Value 0 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $_.PSPath -Name DisableDynamicPstate -Value 1 -Type DWord -ErrorAction SilentlyContinue   # P0 state
        }
    if (-not (Test-Path 'HKCU:\Software\NVIDIA Corporation\NvTray')) { New-Item -Path 'HKCU:\Software\NVIDIA Corporation\NvTray' -Force | Out-Null }
    Set-ItemProperty 'HKCU:\Software\NVIDIA Corporation\NvTray' -Name StartOnLogin -Value 0 -Type DWord   # no tray icon
    foreach ($k in 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\FTS', 'HKLM:\SYSTEM\ControlSet001\Services\nvlddmkm\Parameters\FTS', 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\FTS') {
        if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
        Set-ItemProperty $k -Name EnableGR535 -Value 0 -Type DWord           # legacy sharpen
    }
    # Profile Inspector: the copy the setup left, or the same pinned build again
    if (-not (Test-Path -LiteralPath $Inspector)) {
        $dl = Join-Path $Work 'inspector.exe'
        Invoke-WebRequest 'https://github.com/cullewie/cullewie-s-progress/releases/download/files/inspector.exe' -OutFile $dl -UseBasicParsing -TimeoutSec 120
        if ((Get-FileHash $dl -Algorithm SHA256).Hash -ne '071F38BFEEC4FAB0A33261F7FA010940E2C3C96FB21F03D18D490110DDB90B03') { Remove-Item $dl -Force -ErrorAction SilentlyContinue; throw 'Profile Inspector dosyası tutmadı.' }
        New-Item -ItemType Directory -Path $InspectorDir -Force | Out-Null
        Copy-Item -LiteralPath $dl -Destination $Inspector -Force
        Remove-Item -LiteralPath $dl -Force -ErrorAction SilentlyContinue
    }
    Set-Content -Path $NipPath -Value $Nip -Force
    $importArgs = "-silentImport -silent `"$NipPath`""
    # right after the install the driver may not be loaded until a restart; Profile Inspector then crashes, so the
    # import waits for the next sign-in (HKLM RunOnce runs elevated)
    if (($Reload -and -not (Restart-NvCard)) -or -not (Test-NvDriverReady)) { Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name 'CullewieNvidiaProfile' -Value "`"$Inspector`" $importArgs"; return $false }
    $p = Start-Process -Wait -PassThru -FilePath $Inspector -ArgumentList $importArgs
    if ($p.ExitCode -ne 0) { throw "Profiller yüklenemedi (Profile Inspector $($p.ExitCode))." }
    $true
}

# ---------- what the update changes for a while, and puts back afterwards

$Keys = @(
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching'; Name = 'SearchOrderConfig'; Value = 0 }          # no Windows Update driver between DDU and the new one
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; Name = 'ExcludeWUDriversInQualityUpdate'; Value = 1 }
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device'; Name = 'DevicePasswordLessBuildVersion'; Value = 0 }   # safe mode has no PIN: the password option at sign-in
)
function Save-Keys {
    foreach ($k in $Keys) {
        $old = $null
        if (Test-Path $k.Path) { $old = (Get-Item $k.Path).GetValue($k.Name) } else { New-Item -Path $k.Path -Force | Out-Null }
        [pscustomobject]@{ Path = $k.Path; Name = $k.Name; Old = $old }
        Set-ItemProperty -Path $k.Path -Name $k.Name -Value $k.Value -Type DWord
    }
}
function Restore-Keys($Saved) {
    foreach ($k in @($Saved)) {
        try {
            if ($null -eq $k.Old) { Remove-ItemProperty -Path $k.Path -Name $k.Name -ErrorAction SilentlyContinue }
            else { Set-ItemProperty -Path $k.Path -Name $k.Name -Value ([int]$k.Old) -Type DWord }
        }
        catch { }
    }
}
function Resume-Locker($State) {
    if ($State.BitLocker -and (Get-Command Resume-BitLocker -ErrorAction SilentlyContinue)) { Resume-BitLocker -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue | Out-Null }
}
function Remove-Pending {
    Unregister-ScheduledTask -TaskName $Task -Confirm:$false -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name $RunOnceName -ErrorAction SilentlyContinue
    cmd /c "bcdedit /deletevalue {current} safeboot >nul 2>&1"
}
function Register-NvTask([string]$Arguments) {
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute $ps -Argument $Arguments
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $Task -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}

# 7-Zip only to unpack the driver: installed when missing (the setup's pinned build) and removed again right after
function Expand-Driver([string]$File, [string]$To) {
    $7z = "$env:ProgramFiles\7-Zip\7z.exe"
    $had = Test-Path -LiteralPath $7z
    if (-not $had) {
        $setup = Join-Path $Work '7zip.exe'
        Invoke-WebRequest 'https://github.com/cullewie/cullewie-s-progress/releases/download/files/7zip.exe' -OutFile $setup -UseBasicParsing -TimeoutSec 120
        if ((Get-FileHash $setup -Algorithm SHA256).Hash -ne '0859C524B8A63551848F0C246ABDDCB1D0B7B656B0FBFE879F8D85E61A9E6EDD') { Remove-Item $setup -Force -ErrorAction SilentlyContinue; throw '7-Zip dosyası tutmadı.' }
        Start-Process -Wait $setup -ArgumentList '/S'
        Remove-Item $setup -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $7z)) { throw '7-Zip kurulamadı, sürücü açılamıyor.' }
    }
    try {
        if (Test-Path -LiteralPath $To) { Remove-Item -LiteralPath $To -Recurse -Force }
        & $7z x $File "-o$To" -y | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Sürücü paketi açılamadı (7-Zip $LASTEXITCODE)." }
    }
    finally { if (-not $had) { Start-Process -Wait "$env:ProgramFiles\7-Zip\Uninstall.exe" -ArgumentList '/S' -ErrorAction SilentlyContinue } }
    if (-not (Test-Path -LiteralPath (Join-Path $To 'setup.exe')) -or -not (Test-Path -LiteralPath (Join-Path $To 'Display.Driver'))) { throw 'Sürücü paketinin içi beklenenden farklı.' }
    # the same parts the setup leaves out (NVIDIA App, Control Panel, telemetry, HD audio, PhysX ...)
    foreach ($rel in 'Display.Nview', 'FrameViewSDK', 'HDAudio', 'MSVCRT', 'NvApp.MessageBus', 'NvBackend', 'NvContainer', 'NvCpl', 'NvDLISR', 'NVPCF', 'NvTelemetry', 'NvVAD', 'PhysX', 'PPC', 'ShadowPlay',
                     'NvApp\CEF', 'NvApp\osc', 'NvApp\Plugins', 'NvApp\UpgradeConsent', 'NvApp\www', 'NvApp\7z.dll', 'NvApp\7z.exe', 'NvApp\DarkModeCheck.exe', 'NvApp\InstallerExtension.dll',
                     'NvApp\NvApp.nvi', 'NvApp\NvAppApi.dll', 'NvApp\NvAppExt.dll', 'NvApp\NvConfigGenerator.dll') {
        $p = Join-Path $To $rel
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
# DDU's own settings: no update check, no offer, no safe-mode question, no restore point
function Set-DduSettings {
    $dir = Join-Path (Split-Path -Parent $Ddu) 'Settings'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $file = Join-Path $dir 'Settings.xml'
    if (Test-Path -LiteralPath $file) { Set-ItemProperty -LiteralPath $file -Name IsReadOnly -Value $false }
    Set-Content -LiteralPath $file -Force -Value @'
<?xml version="1.0" encoding="utf-8"?>
<DisplayDriverUninstaller Version="18.1.4.2">
	<Settings>
		<SelectedLanguage>en-US</SelectedLanguage>
		<RemoveMonitors>True</RemoveMonitors>
		<RemoveNvidiaDirs>True</RemoveNvidiaDirs>
		<RemovePhysX>True</RemovePhysX>
		<Remove3DTVPlay>True</Remove3DTVPlay>
		<RemoveGFE>True</RemoveGFE>
		<RemoveNVBROADCAST>True</RemoveNVBROADCAST>
		<RemoveNVCP>True</RemoveNVCP>
		<UseRoamingConfig>False</UseRoamingConfig>
		<CheckUpdates>False</CheckUpdates>
		<CreateRestorePoint>False</CreateRestorePoint>
		<SaveLogs>False</SaveLogs>
		<RemoveVulkan>True</RemoveVulkan>
		<ShowOffer>False</ShowOffer>
		<EnableSafeModeDialog>False</EnableSafeModeDialog>
		<PreventWinUpdate>True</PreventWinUpdate>
		<UsedBCD>False</UsedBCD>
		<KeepNVCPopt>False</KeepNVCPopt>
		<RememberLastChoice>False</RememberLastChoice>
		<LastSelectedGPUIndex>0</LastSelectedGPUIndex>
		<LastSelectedTypeIndex>0</LastSelectedTypeIndex>
	</Settings>
</DisplayDriverUninstaller>
'@
    Set-ItemProperty -LiteralPath $file -Name IsReadOnly -Value $true
}

# the Base Profile and Counter-strike 2 profiles, the same as the setup's
$Nip = @'
<?xml version="1.0" encoding="utf-16"?>
<ArrayOfProfile>
  <Profile>
    <ProfileName>Base Profile</ProfileName>
    <Executables/>
    <Settings>
      <ProfileSetting>
        <SettingNameInfo>Frame Rate Limiter V3</SettingNameInfo>
        <SettingID>277041154</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>GSYNC - Application Mode</SettingNameInfo>
        <SettingID>294973784</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>GSYNC - Application State</SettingNameInfo>
        <SettingID>279476687</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>GSYNC - Global Feature</SettingNameInfo>
        <SettingID>278196567</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>GSYNC - Global Mode</SettingNameInfo>
        <SettingID>278196727</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>GSYNC - Indicator Overlay</SettingNameInfo>
        <SettingID>268604728</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Maximum Pre-Rendered Frames</SettingNameInfo>
        <SettingID>8102046</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Ultra Low Latency - CPL State</SettingNameInfo>
        <SettingID>390467</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Ultra Low Latency - Enabled</SettingNameInfo>
        <SettingID>277041152</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Preferred Refresh Rate</SettingNameInfo>
        <SettingID>6600001</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Vertical Sync</SettingNameInfo>
        <SettingID>11041231</SettingID>
        <SettingValue>138504007</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Vertical Sync - Smooth AFR Behavior</SettingNameInfo>
        <SettingID>270198627</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Vertical Sync - Tear Control</SettingNameInfo>
        <SettingID>5912412</SettingID>
        <SettingValue>2525368439</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Vulkan/OpenGL Present Method</SettingNameInfo>
        <SettingID>550932728</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Gamma Correction</SettingNameInfo>
        <SettingID>276652957</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Mode</SettingNameInfo>
        <SettingID>276757595</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Setting</SettingNameInfo>
        <SettingID>282555346</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Anisotropic Filter - Optimization</SettingNameInfo>
        <SettingID>8703344</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Anisotropic Filter - Sample Optimization</SettingNameInfo>
        <SettingID>15151633</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Anisotropic Filtering - Mode</SettingNameInfo>
        <SettingID>282245910</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Anisotropic Filtering - Setting</SettingNameInfo>
        <SettingID>270426537</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture Filtering - Negative LOD Bias</SettingNameInfo>
        <SettingID>1686376</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture Filtering - Quality</SettingNameInfo>
        <SettingID>13510289</SettingID>
        <SettingValue>20</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture Filtering - Trilinear Optimization</SettingNameInfo>
        <SettingID>3066610</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>CUDA - Force P2 State</SettingNameInfo>
        <SettingID>1343646814</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>CUDA - Sysmem Fallback Policy</SettingNameInfo>
        <SettingID>283962569</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Power Management - Mode</SettingNameInfo>
        <SettingID>274197361</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Shader Cache - Cache Size</SettingNameInfo>
        <SettingID>11306135</SettingID>
        <SettingValue>4294967295</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Threaded Optimization</SettingNameInfo>
        <SettingID>549528094</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>OpenGL GDI Compatibility</SettingNameInfo>
        <SettingID>544392611</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>rBAR - Enable</SettingNameInfo>
        <SettingID>983226</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Driver Controlled LOD Bias</SettingNameInfo>
        <SettingID>6524559</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Raytracing - (DXR) Enabled</SettingNameInfo>
        <SettingID>14566042</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>NVIDIA Predefined FXAA Usage</SettingNameInfo>
        <SettingID>271895433</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>NVIDIA Predefined Ansel Usage</SettingNameInfo>
        <SettingID>271965065</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Enable FXAA</SettingNameInfo>
        <SettingID>276089202</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Enable Ansel</SettingNameInfo>
        <SettingID>276158834</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Frame Rate Limiter for NVCPL</SettingNameInfo>
        <SettingID>277041162</SettingID>
        <SettingValue>500</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>G-SYNC</SettingNameInfo>
        <SettingID>279476652</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Variable refresh Rate</SettingNameInfo>
        <SettingID>279476686</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Line gamma</SettingNameInfo>
        <SettingID>545898348</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Raytracing - (Vulkan RT) Enabled</SettingNameInfo>
        <SettingID>549198379</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Triple buffering</SettingNameInfo>
        <SettingID>553505273</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Smooth Motion - Enabled APIs</SettingNameInfo>
        <SettingID>2966161525</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
    </Settings>
  </Profile>
  <Profile>
    <ProfileName>Counter-strike 2</ProfileName>
    <Executeables>
      <string>csgos2.exe</string>
      <string>cs2.exe</string>
    </Executeables>
    <Settings>
      <ProfileSetting>
        <SettingNameInfo>Ultra Low Latency - CPL State</SettingNameInfo>
        <SettingID>390467</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>rBAR - Enable</SettingNameInfo>
        <SettingID>983226</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Negative LOD bias</SettingNameInfo>
        <SettingID>1686376</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Trilinear optimization</SettingNameInfo>
        <SettingID>3066610</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Vertical Sync Tear Control</SettingNameInfo>
        <SettingID>5912412</SettingID>
        <SettingValue>2525368439</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Driver Controlled LOD Bias</SettingNameInfo>
        <SettingID>6524559</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Preferred refresh rate</SettingNameInfo>
        <SettingID>6600001</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Maximum pre-rendered frames</SettingNameInfo>
        <SettingID>8102046</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Anisotropic filter optimization</SettingNameInfo>
        <SettingID>8703344</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Vertical Sync</SettingNameInfo>
        <SettingID>11041231</SettingID>
        <SettingValue>138504007</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Shader disk cache maximum size</SettingNameInfo>
        <SettingID>11306135</SettingID>
        <SettingValue>4294967295</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Quality</SettingNameInfo>
        <SettingID>13510289</SettingID>
        <SettingValue>20</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Raytracing - (DXR) Enabled</SettingNameInfo>
        <SettingID>14566042</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Texture filtering - Anisotropic sample optimization</SettingNameInfo>
        <SettingID>15151633</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Flag to control smooth AFR behavior</SettingNameInfo>
        <SettingID>270198627</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Anisotropic filtering setting</SettingNameInfo>
        <SettingID>270426537</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>NVIDIA Predefined FXAA Usage</SettingNameInfo>
        <SettingID>271895433</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>NVIDIA Predefined Ansel Usage</SettingNameInfo>
        <SettingID>271965065</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Power management mode</SettingNameInfo>
        <SettingID>274197361</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Enable FXAA</SettingNameInfo>
        <SettingID>276089202</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Enable Ansel</SettingNameInfo>
        <SettingID>276158834</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Gamma correction</SettingNameInfo>
        <SettingID>276652957</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Mode</SettingNameInfo>
        <SettingID>276757595</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>FRL Low Latency</SettingNameInfo>
        <SettingID>277041152</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Frame Rate Limiter</SettingNameInfo>
        <SettingID>277041154</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Frame Rate Limiter for NVCPL</SettingNameInfo>
        <SettingID>277041162</SettingID>
        <SettingValue>500</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Toggle the VRR global feature</SettingNameInfo>
        <SettingID>278196567</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>VRR requested state</SettingNameInfo>
        <SettingID>278196727</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>G-SYNC</SettingNameInfo>
        <SettingID>279476652</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Variable refresh Rate</SettingNameInfo>
        <SettingID>279476686</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>G-SYNC</SettingNameInfo>
        <SettingID>279476687</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Anisotropic filtering mode</SettingNameInfo>
        <SettingID>282245910</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Enable G-SYNC globally</SettingNameInfo>
        <SettingID>294973784</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Antialiasing - Line gamma</SettingNameInfo>
        <SettingID>545898348</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Raytracing - (Vulkan RT) Enabled</SettingNameInfo>
        <SettingID>549198379</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Threaded optimization</SettingNameInfo>
        <SettingID>549528094</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Triple buffering</SettingNameInfo>
        <SettingID>553505273</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>CUDA - Force P2 State</SettingNameInfo>
        <SettingID>1343646814</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Smooth Motion - Enabled APIs</SettingNameInfo>
        <SettingID>2966161525</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
    </Settings>
  </Profile>
</ArrayOfProfile>
'@

# ---------- main

if ($Info) {
    $gpus = @(Get-NvGpu)
    if ($gpus.Count -ne 1) { return }
    $row = [ordered]@{ Name = $RowName; Installed = (Get-NvInstalled); Updates = $true; Signer = 'NVIDIA Corporation'; Newest = $null; Newer = $false; Error = $null }
    if ($Online) {
        try { $l = Resolve-NvLatest $gpus[0]; $row.Newest = $l.Version; $row.Newer = Test-NvNewer $row.Installed $l.Version }
        catch { $row.Error = $_.Exception.Message }
    }
    return [pscustomobject]$row
}

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Step 'HATA' 'Yönetici olarak çalışmalı.' -Fail
    exit 1
}

if ($Start) {
    $state = $null
    try {
        $gpus = @(Get-NvGpu)
        if ($gpus.Count -ne 1) { throw 'Tek bir NVIDIA ekran kartı bulunamadı.' }
        if (-not (Test-Path -LiteralPath $Ddu)) { throw 'DDU kurulu değil.' }
        Write-Host "$RowName indiriliyor..."
        $latest = Resolve-NvLatest $gpus[0]
        $have = Get-NvInstalled
        New-Item -ItemType Directory -Path $Work -Force | Out-Null
        $file = Join-Path $Work 'driver.exe'
        Invoke-WebRequest -Uri $latest.Url -Headers $Headers -UseBasicParsing -OutFile $file -TimeoutSec 3600
        $sig = Get-AuthenticodeSignature -LiteralPath $file
        if ($sig.Status -ne 'Valid' -or -not $sig.SignerCertificate -or $sig.SignerCertificate.Subject -notmatch '(^|, )CN=NVIDIA Corporation(,|$)') {
            Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
            throw "İmza tutmadı ($($sig.Status)); dosya çalıştırılmadı."
        }
        Expand-Driver $file (Join-Path $Work 'pkg')
        Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
        Set-DduSettings
        $state = [ordered]@{ Version = $latest.Version; Had = $have; Display = (Read-NvDisplay); Card = (Read-NvCard); Keys = @(); BitLocker = $false }
        $state.Keys = @(Save-Keys)
        # BitLocker can ask for the recovery key when the boot settings change: suspended until the update is over
        if (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue) {
            $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
            if ($bl -and [string]$bl.ProtectionStatus -eq 'On') { Suspend-BitLocker -MountPoint $env:SystemDrive -RebootCount 0 | Out-Null; $state.BitLocker = $true }
        }
        [IO.File]::WriteAllText($StatePath, (ConvertTo-Json -InputObject $state -Depth 6), (New-Object Text.UTF8Encoding($false)))
        # safe mode runs DDU (RunOnce, the * makes it run there); the sign-in after it opens the apps window, which installs
        Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name $RunOnceName -Value "$ps -NoProfile -ExecutionPolicy Bypass -WindowStyle Maximized -File `"$PSCommandPath`" -Safe"
        Register-NvTask "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Apps.ps1')`" -Resume"
        cmd /c "bcdedit /set {current} safeboot minimal >nul 2>&1"
        if ($LASTEXITCODE -ne 0) { throw 'Güvenli mod açılamadı.' }
    }
    catch {
        $msg = $_.Exception.Message
        Remove-Pending
        if ($state) { Restore-Keys $state.Keys; Resume-Locker $state }
        Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
        Write-Step 'HATA' $msg -Fail
        exit 1
    }
    Write-Host '##reboot'
    shutdown -r -t 20
    exit 0
}

if ($Safe) {
    try {
        # out of safe mode first: if anything below hangs or the power goes, the next start is normal Windows
        cmd /c "bcdedit /deletevalue {current} safeboot >nul 2>&1"
        Write-Host 'NVIDIA sürücüsü kaldırılıyor. Bilgisayar bitince kendiliğinden yeniden başlayacak.'
        if (Test-Path -LiteralPath $Ddu) {
            $p = Start-Process -FilePath $Ddu -ArgumentList $DduArgs -PassThru
            if (-not $p.WaitForExit(900000)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        }
    }
    finally {
        cmd /c "bcdedit /deletevalue {current} safeboot >nul 2>&1"
        shutdown -r -t 5
    }
    exit 0
}

if ($Resume) {
    Unregister-ScheduledTask -TaskName $Task -Confirm:$false -ErrorAction SilentlyContinue
    $state = $null
    try {
        if (-not (Test-Path -LiteralPath $StatePath)) { throw 'Güncellemenin kayıtları bulunamadı.' }
        $state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
        $pkg = Join-Path $Work 'pkg'
        if (-not (Test-Path -LiteralPath (Join-Path $pkg 'setup.exe'))) { throw 'İndirilen sürücü bulunamadı.' }
        Write-Host "$RowName kuruluyor..."
        # NVIDIA's documented switches: -s silent, -n no restart (exit code 1 = done, restart needed), -clean clean install
        $p = Start-Process -FilePath (Join-Path $pkg 'setup.exe') -ArgumentList @('-s', '-n', '-clean') -WorkingDirectory $pkg -PassThru
        $null = $p.Handle
        if (-not $p.WaitForExit(1800000)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; throw 'Sürücü kurulumu 30 dakikada bitmedi.' }
        if ($p.ExitCode -notin 0, 1) { throw "Sürücü kurulumu hata koduyla bitti: $($p.ExitCode)" }
        $problems = @()
        try { Restore-NvCard $state.Card } catch { $problems += 'kartın kendi ayarları' }
        $ready = Set-NvSettings -Reload:($p.ExitCode -eq 0)
        Restore-Keys $state.Keys
        Resume-Locker $state
        Remove-Item -LiteralPath $pkg -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $env:SystemDrive 'NVIDIA') -Recurse -Force -ErrorAction SilentlyContinue
        if ($p.ExitCode -eq 0 -and $ready) {
            $problems += @(Restore-NvDisplay $state.Display)
            # the owner's overclock: a new driver starts without it (on every other PC this does nothing)
            try { [void](& (Join-Path $PSScriptRoot 'Gpu-Oc.ps1') -Run) } catch { $problems += 'GPU OC' }
            Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
        }
        else {
            # the driver loads at the next start: the display settings are written at the sign-in after it
            Register-NvTask "-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Display"
            Write-Host '##restart'
        }
        if ($problems.Count) { Write-Host ("##note`tYeniden yazılamayan ekran ayarı: " + ($problems -join ', ') + '.') }
        $installed = Get-NvInstalled
        Write-Step $(if ($state.Had) { 'güncellendi' } else { 'kuruldu' }) $(if ($installed) { $installed } else { $state.Version })
    }
    catch {
        $msg = $_.Exception.Message
        if ($state) { Restore-Keys $state.Keys; Resume-Locker $state }
        Write-Step 'HATA' $msg -Fail
        exit 1
    }
    exit 0
}

if ($Display) {
    Unregister-ScheduledTask -TaskName $Task -Confirm:$false -ErrorAction SilentlyContinue
    try {
        $state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
        # the driver's own start first
        Start-Sleep -Seconds 20
        [void](Restore-NvDisplay $state.Display)
    }
    catch { }
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
    exit 0
}
