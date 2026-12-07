# cullewie's apps: what the Bilgisayar panel of the apps window shows, read now. Only reads.
#   donanım       Windows, işlemci, bellek, ekran kartı, monitör, sistem diski
#   BIOS          anakart, BIOS sürümü, UEFI, Secure Boot, TPM, sanallaştırma, bellek hızı (WMI; every PC)
#   BIOS ayarları the settings themselves from UEFI NVRAM (Nvram.ps1), only on a board and BIOS version whose
#                 offsets are known (ROG STRIX X870-A GAMING WIFI, BIOS 2503 and 2604: cullewie/cs2-bios-settings;
#                 PRIME H610M-R D4, BIOS 3801: cullewie/bios-checker)
#   kurulum       what the setup set, as it is now (the same checks as the setup's Sistem page)
# A value that cannot be read is left out of the panel; the reason goes in "errors", which is written with the rest to
# C:\ProgramData\Cullewie\Work\pcinfo.json, so it reaches the developer with the logs (Send-Logs.ps1).
#   -Out <file>   the result as JSON (UTF-8), for Apps.ps1
param([string]$Out = '')

$ErrorActionPreference = 'Stop'
$tr = [Globalization.CultureInfo]'tr-TR'
$inv = [Globalization.CultureInfo]::InvariantCulture
$errors = New-Object System.Collections.Generic.List[string]
function Get-Safe([string]$What, [scriptblock]$Do) {
    try { & $Do } catch { $errors.Add("${What}: $($_.Exception.Message)"); $null }
}
function Cell([string]$Icon, [string]$Key, [string]$Value, [string]$Sub = '') {
    if (-not $Value) { return }
    [ordered]@{ i = $Icon; k = $Key; v = $Value; s = $Sub }
}

# ---------- donanım ----------
function ConvertTo-NvidiaVersion([string]$Version) {
    $d = $Version -replace '\D', ''
    if ($d.Length -lt 5) { return $Version }
    $n = $d.Substring($d.Length - 5)
    "$([int]$n.Substring(0, 3)).$($n.Substring(3))"
}
$hw = @()
$hw += Get-Safe 'windows' {
    $os = Get-CimInstance Win32_OperatingSystem
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $boot = (Get-Date) - $os.LastBootUpTime
    $up = if ($boot.TotalDays -ge 1) { "$([int][math]::Floor($boot.TotalDays)) gün $($boot.Hours) sa" } else { "$($boot.Hours) sa $($boot.Minutes) dk" }
    Cell 'windows' 'Windows' ($os.Caption -replace '^Microsoft ', '') "$($cv.DisplayVersion) · $($cv.CurrentBuild).$($cv.UBR) · $up açık"
}
$hw += Get-Safe 'cpu' {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    # "AMD Ryzen 7 9800X3D 8-Core Processor" -> "AMD Ryzen 7 9800X3D"
    $name = ($cpu.Name -replace '\(R\)|\(TM\)|\b\d+-Core\b|\bProcessor\b|\bCPU\b|with Radeon.*$|@.*$', '' -replace '\s+', ' ').Trim()
    Cell 'cpu' 'İşlemci' $name "$($cpu.NumberOfCores) çekirdek · $($cpu.NumberOfLogicalProcessors) iş parçacığı"
}
$hw += Get-Safe 'memory' {
    $mods = @(Get-CimInstance Win32_PhysicalMemory)
    $gb = [math]::Round(($mods | Measure-Object Capacity -Sum).Sum / 1GB)
    $speed = ($mods | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
    Cell 'ram' 'Bellek' "$gb GB" "$($mods.Count) modül$(if ($speed) { " · $speed MT/s" })"
}
$mode = ''
$hw += Get-Safe 'gpu' {
    $gpu = @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -like 'PCI\*' }) | Select-Object -First 1
    if (-not $gpu) { throw 'no PCI display adapter' }
    $script:mode = if ($gpu.CurrentHorizontalResolution) { "$($gpu.CurrentHorizontalResolution) × $($gpu.CurrentVerticalResolution) · $($gpu.CurrentRefreshRate) Hz" } else { '' }
    $ver = if ($gpu.PNPDeviceID -like 'PCI\VEN_10DE*') { ConvertTo-NvidiaVersion $gpu.DriverVersion } else { $gpu.DriverVersion }
    Cell 'gpu' 'Ekran kartı' $gpu.Name "sürücü $ver"
}
$hw += Get-Safe 'monitor' {
    $id = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID | Where-Object Active | Select-Object -First 1
    $name = -join ($id.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })
    $make = -join ($id.ManufacturerName | Where-Object { $_ } | ForEach-Object { [char]$_ })
    Cell 'monitor' 'Monitör' $(if ($make -and $name -notmatch "^$make") { "$make $name" } else { $name }) $mode
}
$hw += Get-Safe 'disk' {
    $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    Cell 'disk' 'Sistem diski' "$([math]::Round($c.FreeSpace / 1GB)) GB boş" "$([math]::Round($c.Size / 1GB)) GB içinde · $env:SystemDrive"
}

# ---------- BIOS (WMI) ----------
$board = Get-Safe 'board' { Get-CimInstance Win32_BaseBoard }
$bios = Get-Safe 'bios' { Get-CimInstance Win32_BIOS }
$fw = @()
# the maker's short name ("ASUSTeK COMPUTER INC." -> ASUS)
$makers = [ordered]@{ 'ASUSTeK' = 'ASUS'; 'Micro-Star' = 'MSI'; 'Gigabyte' = 'Gigabyte'; 'ASRock' = 'ASRock'; 'Dell' = 'Dell'; 'Hewlett' = 'HP'; 'Lenovo' = 'Lenovo'; 'Biostar' = 'Biostar' }
$maker = if ($board) { [string]$board.Manufacturer } else { '' }
foreach ($m in $makers.Keys) { if ($maker -like "*$m*") { $maker = $makers[$m]; break } }
if ($board) { $fw += Cell 'board' 'Anakart' (("$maker $($board.Product)" -replace '\s+', ' ').Trim()) $(if ($board.Version -and $board.Version -notmatch '^(Rev X\.0x|Default string|To be filled)') { "rev $($board.Version)" }) }
if ($bios) { $fw += Cell 'gear' 'BIOS' $bios.SMBIOSBIOSVersion "$($bios.Manufacturer) · $(if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('d MMMM yyyy', $tr) })" }
$fw += Get-Safe 'firmware type' {
    $t = [string]$env:firmware_type
    if (-not $t) { throw 'firmware_type is empty' }
    Cell 'power' 'Önyükleme' $(if ($t -eq 'UEFI') { 'UEFI' } else { "$t (eski BIOS)" }) $(if ($t -eq 'UEFI') { 'CSM kapalı' } else { 'CSM açık' })
}
$fw += Get-Safe 'secure boot' { Cell 'shield' 'Secure Boot' $(if (Confirm-SecureBootUEFI) { 'açık' } else { 'kapalı' }) }
$fw += Get-Safe 'tpm' {
    $t = Get-Tpm
    if (-not $t.TpmPresent) { return Cell 'lock' 'TPM' 'yok' 'BIOS''ta fTPM / PTT kapalı olabilir' }
    $spec = ''
    try { $spec = ((Get-CimInstance -Namespace root\cimv2\Security\MicrosoftTpm -ClassName Win32_Tpm).SpecVersion -split ',')[0].Trim() } catch { }
    Cell 'lock' 'TPM' "$(if ($spec) { "$spec " })$(if ($t.TpmReady) { 'hazır' } else { 'hazır değil' })"
}
$fw += Get-Safe 'virtualization' {
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    # with a hypervisor running (VBS, Hyper-V) Windows reports the firmware switch as off: it is on then
    $on = $cs.HypervisorPresent -or $cpu.VirtualizationFirmwareEnabled
    $vbs = ''
    try { $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard; if ($dg.VirtualizationBasedSecurityStatus -eq 2) { $vbs = 'VBS çalışıyor' } } catch { }
    Cell 'cpu' 'Sanallaştırma' $(if ($on) { 'açık' } else { 'kapalı' }) $(if ($vbs) { $vbs } elseif (-not $on) { 'BIOS''ta SVM / VT-x kapalı' })
}
$fw += Get-Safe 'memory speed' {
    $mods = @(Get-CimInstance Win32_PhysicalMemory)
    $cur = ($mods | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
    $rated = ($mods | Measure-Object Speed -Maximum).Maximum
    if (-not $cur) { throw 'ConfiguredClockSpeed is empty' }
    Cell 'ram' 'Bellek hızı' "$cur MT/s" $(if ($rated -and $rated -ne $cur) { "modülün varsayılanı $rated MT/s" })
}

# ---------- BIOS settings (NVRAM), only where the offsets are known ----------
# a value: num (a number; 0 = Auto), volt (DRAM voltage code: 0.79 + 0.01 x code), or a table of known raw values
# (only the values cs2-bios-settings saw are named; any other shows as "değer N")
$known = @{
    'ROG STRIX X870-A GAMING WIFI|2503' = @{
        Vars = @{
            OCMR  = @{ Name = 'VARSTORE_OCMR_SETTINGS_NAME'; Guid = '{A3A3B874-7636-4182-BA1E-F52C584494E3}'; Size = 10398 }
            AOD   = @{ Name = 'AodSetupRpl'; Guid = '{5ED15DC0-EDEF-4161-9151-6014C4CC630C}'; Size = 800 }
            CBS   = @{ Name = 'AmdSetupRPL'; Guid = '{3A997502-647A-4C82-998E-52EF9486A247}'; Size = 2016 }
            SETUP = @{ Name = 'Setup'; Guid = '{EC87D643-EBA4-4BB5-A1E5-3F3E36B20DA9}'; Size = 359 }
        }
        Rows = @(
            @('Bellek', 'Ai Overclock Tuner', 'OCMR', 0x0000, 1, @{ 1 = 'Manual' }),
            @('Bellek', 'Bellek frekansı', 'OCMR', 0x085E, 4, 'MT/s'),
            @('Bellek', 'FCLK', 'OCMR', 0x0862, 4, 'MHz'),
            @('Bellek', 'DRAM VDD', 'OCMR', 0x080E, 2, 'volt'),
            @('Bellek', 'DRAM VDDQ', 'OCMR', 0x0810, 2, 'volt'),
            @('Bellek', 'tCL', 'OCMR', 0x086A, 2, 'num'),
            @('Bellek', 'tRCD (okuma)', 'OCMR', 0x086E, 2, 'num'),
            @('Bellek', 'tRP', 'OCMR', 0x0870, 2, 'num'),
            @('Bellek', 'tRAS', 'OCMR', 0x0872, 2, 'num'),
            @('Bellek', 'tRFC1', 'OCMR', 0x087A, 2, 'num'),
            @('Bellek', 'Memory Context Restore', 'OCMR', 0x08C3, 1, @{ 1 = 'Enabled' }),
            @('İşlemci', 'Precision Boost Overdrive', 'AOD', 0x009A, 1, @{ 2 = 'Advanced' }),
            @('İşlemci', 'Boost Clock Override', 'AOD', 0x00AE, 1, '+MHz'),
            @('İşlemci', 'Curve Optimizer', 'AOD', 0x00B6, 1, @{ 0 = 'Disabled'; 1 = 'All Cores' }),
            @('İşlemci', 'SMT', 'CBS', 0x0035, 1, @{ 1 = 'Auto' }),
            @('İşlemci', 'Global C-state', 'CBS', 0x0029, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
            @('Sistem', 'SVM (sanallaştırma)', 'SETUP', 0x00F1, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
            @('Sistem', 'Launch CSM', 'SETUP', 0x00BF, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
            @('Sistem', 'Above 4G Decoding', 'SETUP', 0x0090, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
            @('Sistem', 'Resize BAR', 'SETUP', 0x0091, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
            @('Sistem', 'Firmware TPM', 'SETUP', 0x00E1, 1, @{ 0 = 'Enable Firmware TPM' }),
            @('Sistem', 'Dahili grafik', 'SETUP', 0x00EC, 1, @{ 0 = 'Disabled' })
        )
    }
}
# BIOS 2604 keeps the 2503 layout: the same variable sizes, and 20 of 21 checked settings read the values set in 2503
# (checked on the developer's PC; the one other is a setting changed after the update)
$known['ROG STRIX X870-A GAMING WIFI|2604'] = $known['ROG STRIX X870-A GAMING WIFI|2503']
# ASUS PRIME H610M-R D4 (Intel), BIOS 3801: offsets and option names from the BIOS's own IFR (cullewie/bios-checker),
# checked against a dump of this board's NVRAM
$known['PRIME H610M-R D4|3801'] = @{
    Vars = @{
        SETUP = @{ Name = 'Setup'; Guid = '{EC87D643-EBA4-4BB5-A1E5-3F3E36B20DA9}'; Size = 3364 }
        CPU = @{ Name = 'CpuSetup'; Guid = '{B08F97FF-E6E8-4193-A997-5E9E9B0ADB32}'; Size = 962 }
        SA = @{ Name = 'SaSetup'; Guid = '{72C5E28C-7783-43A1-8767-FAD73FCCAFA4}'; Size = 1434 }
        PCH = @{ Name = 'PchSetup'; Guid = '{4570B7F1-ADE8-4943-8DC3-406472842384}'; Size = 2065 }
        OCMR = @{ Name = 'VARSTORE_OCMR_SETTINGS_NAME'; Guid = '{A3A3B874-7636-4182-BA1E-F52C584494E3}'; Size = 19953 }
    }
    Rows = @(
        @('Bellek', 'Ai Overclock Tuner', 'OCMR', 0x0000, 1, @{ 0 = 'Auto'; 1 = 'Manual'; 5 = 'XMP I'; 6 = 'XMP II' }),
        @('Bellek', 'Power Down Mode', 'SA', 0x01A4, 1, @{ 0 = 'No Power Down'; 1 = 'APD'; 6 = 'PPD-DLLoff'; 255 = 'Auto' }),
        @('İşlemci', 'Hyper-Threading', 'CPU', 0x0006, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Turbo Mode', 'CPU', 0x0017, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Intel(R) SpeedStep(tm)', 'CPU', 0x000A, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Intel(R) Speed Shift Technology', 'CPU', 0x000C, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'CPU C-states', 'CPU', 0x0015, 1, @{ 0 = 'Disabled'; 1 = 'Enabled'; 255 = 'Auto' }),
        @('İşlemci', 'Enhanced C-states', 'CPU', 0x0016, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Package C State Limit', 'CPU', 0x004C, 1, @{ 0 = 'C0/C1'; 1 = 'C2'; 2 = 'C3'; 3 = 'C6'; 4 = 'C7'; 5 = 'C7S'; 6 = 'C8'; 7 = 'C9'; 8 = 'C10'; 254 = 'Cpu Default'; 255 = 'Auto' }),
        @('İşlemci', 'C-State Auto Demotion', 'CPU', 0x003F, 1, @{ 0 = 'Disabled'; 1 = 'C1' }),
        @('İşlemci', 'C-State Un-demotion', 'CPU', 0x0040, 1, @{ 0 = 'Disabled'; 1 = 'C1' }),
        @('İşlemci', 'Race To Halt (RTH)', 'CPU', 0x000B, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Energy Efficient Turbo', 'CPU', 0x01D6, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Thermal Velocity Boost', 'CPU', 0x02E4, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Ring Down Bin', 'CPU', 0x01E9, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Hardware Prefetcher', 'CPU', 0x00C0, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'Adjacent Cache Line Prefetch', 'CPU', 0x00C1, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('İşlemci', 'CFG Lock', 'CPU', 0x0044, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('FACEIT', 'Intel (VMX) Virtualization Technology', 'CPU', 0x00BA, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('FACEIT', 'VT-d', 'SA', 0x007E, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('FACEIT', 'Security Device Support', 'SETUP', 0x0010, 1, @{ 0 = 'Disable'; 1 = 'Enable' }),
        @('FACEIT', 'Launch CSM', 'SETUP', 0x0CBD, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('Sistem', 'Native ASPM', 'SETUP', 0x0051, 1, @{ 0 = 'Disabled'; 1 = 'Enabled'; 2 = 'Auto' }),
        @('Sistem', 'DMI Link ASPM Control', 'PCH', 0x0518, 1, @{ 0 = 'Disabled'; 2 = 'L1'; 4 = 'Auto' }),
        @('Sistem', 'PEG - ASPM', 'SA', 0x037B, 1, @{ 0 = 'Disabled'; 1 = 'L0s'; 2 = 'L1'; 3 = 'L0sL1' }),
        @('Sistem', 'PCH PCIe ASPM (Root Port 1)', 'PCH', 0x011C, 1, @{ 0 = 'Disabled'; 2 = 'L1'; 4 = 'Auto' }),
        @('Sistem', 'PCH PCIe L1 Substates (Root Port 1)', 'PCH', 0x02C0, 1, @{ 0 = 'Disabled'; 1 = 'L1.1'; 2 = 'L1.1 & L1.2' }),
        @('Sistem', 'Above 4G Decoding', 'SETUP', 0x0C90, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('Sistem', 'Re-Size BAR Support', 'SETUP', 0x0C91, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('Sistem', 'Primary Display', 'SA', 0x00B2, 1, @{ 0 = 'CPU Graphics'; 1 = 'PEG Slot'; 2 = 'PCIE'; 3 = 'Auto' }),
        @('Sistem', 'iGPU Multi-Monitor', 'SA', 0x00B3, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('Sistem', 'Fast Boot', 'SETUP', 0x0002, 1, @{ 0 = 'Disabled'; 1 = 'Enabled' }),
        @('Sistem', 'ErP Ready', 'SETUP', 0x0D21, 1, @{ 0 = 'Disabled'; 1 = 'Enable(S4+S5)'; 2 = 'Enable(S5)' })
    )
}
$biosSet = $null
if ($board -and $bios) {
    $key = "$(([string]$board.Product).Trim())|$(([string]$bios.SMBIOSBIOSVersion).Trim())"
    $k = $known[$key]
    if ($k) {
        $data = @{}
        try {
            . (Join-Path $PSScriptRoot 'Nvram.ps1')
            foreach ($n in $k.Vars.Keys) {
                $v = $k.Vars[$n]
                try {
                    $b = Read-Nvram $v.Name $v.Guid
                    # another layout (a setting moved): its offsets are wrong, so nothing from it is shown
                    if ($b.Length -ne $v.Size) { $errors.Add("bios $($v.Name): size $($b.Length), expected $($v.Size)") } else { $data[$n] = $b }
                }
                catch { $errors.Add("bios $($v.Name): $($_.Exception.Message)") }
            }
        }
        catch { $errors.Add("bios nvram: $($_.Exception.Message)") }
        $groups = [ordered]@{}
        foreach ($r in $k.Rows) {
            $g, $name, $var, $off, $size, $fmt = $r
            $b = $data[$var]
            if (-not $b) { continue }
            [int64]$raw = 0
            for ($i = $size - 1; $i -ge 0; $i--) { $raw = $raw * 256 + $b[$off + $i] }
            $text = if ($fmt -is [hashtable]) { if ($fmt.ContainsKey([int]$raw)) { $fmt[[int]$raw] } else { "değer $raw" } }
                    elseif ($raw -eq 0 -or ($size -eq 2 -and $raw -eq 65535 -and $fmt -ne 'num')) { 'Auto' }
                    elseif ($fmt -eq 'volt') { (0.79 + 0.01 * $raw).ToString('0.000', $inv) + ' V' }
                    elseif ($fmt -eq '+MHz') { "+$raw MHz" }
                    elseif ($fmt -eq 'num') { [string]$raw }
                    else { "$raw $fmt" }
            if (-not $groups.Contains($g)) { $groups[$g] = @() }
            $groups[$g] += , [ordered]@{ k = $name; v = $text }
        }
        if ($groups.Count) {
            $biosSet = [ordered]@{ title = "$(([string]$board.Product).Trim()) · BIOS $(([string]$bios.SMBIOSBIOSVersion).Trim())"
                groups = @(foreach ($g in $groups.Keys) { [ordered]@{ g = $g; rows = @($groups[$g]) } }) }
        }
    }
    # no offset table for this board or BIOS version: nothing is shown; the log says which one, so a table can be made
    else { $errors.Add("bios settings: no offset table for '$key'") }
}

# ---------- what the setup set ----------
# the newest full setup's mode (Logs\yyyyMMdd-HHmmss-full-<apps>): which value each check expects
$modeNames = @{ 'full-off' = 'All-in'; 'full-store' = 'Only Store Mode'; 'full-xbox' = 'Xbox & Store'; 'vanilla' = 'Vanilla Mode' }
$apps = ''; $last = ''
Get-Safe 'last run' {
    $run = Get-ChildItem -LiteralPath (Join-Path $env:ProgramData 'Cullewie\Logs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d{8}-\d{6}-full-' } | Sort-Object Name -Descending | Select-Object -First 1
    if ($run) {
        $m = [regex]::Match($run.Name, '^(\d{8}-\d{6})-(full-(.+))$')
        $script:apps = $m.Groups[3].Value
        $when = [datetime]::ParseExact($m.Groups[1].Value, 'yyyyMMdd-HHmmss', $inv)
        $script:last = "Son kurulum: $($when.ToString('d MMMM yyyy, HH:mm', $tr)) · $(if ($modeNames.ContainsKey($m.Groups[2].Value)) { $modeNames[$m.Groups[2].Value] } else { $m.Groups[2].Value })"
    }
    else { $script:last = 'Bu bilgisayarda kurulum çalışmamış' }
} | Out-Null
$has = [bool]$apps
$checks = @()
function Check([string]$Name, [string]$Value, [string]$Kind, [string]$Detail) { [ordered]@{ n = $Name; v = $Value; kind = $Kind; d = $Detail } }
$checks += Get-Safe 'power plan' {
    $out = (& "$env:SystemRoot\System32\powercfg.exe" /getactivescheme) -join ' '
    $plan = if ($out -match '\(([^)]+)\)') { $Matches[1] } else { throw "powercfg: $out" }
    # by its GUID (Power-Plan.ps1 always makes 99999999-...)
    $ours = $out -match '99999999-9999-9999-9999-999999999999'
    Check 'Güç planı' $plan $(if ($ours) { 'ok' } elseif ($has) { 'warn' } else { 'info' }) $(if ($ours) { 'Düşük gecikme için kurulumun planı etkin.' } else { 'Kurulumun planı (CULLEWIE999) etkin değil.' })
}
$checks += Get-Safe 'timer resolution' {
    $svc = Get-Service -Name 'Set Timer Resolution Service' -ErrorAction SilentlyContinue
    Check 'Timer Resolution' $(if (-not $svc) { 'kurulu değil' } elseif ($svc.Status -eq 'Running') { 'çalışıyor' } else { 'durmuş' }) $(if ($svc -and $svc.Status -eq 'Running') { 'ok' } elseif ($has) { 'warn' } else { 'info' }) 'Zamanlayıcı çözünürlüğünü sabitleyen hizmet.'
}
$checks += Get-Safe 'windows update' {
    $wu = Get-Service -Name wuauserv
    $want = if ($apps -eq 'off') { 'Disabled' } elseif ($has) { 'Manual' } else { '' }
    Check 'Windows Update' (@{ Disabled = 'kapalı'; Manual = 'elle'; Automatic = 'açık' }[[string]$wu.StartType]) $(if (-not $want) { 'info' } elseif ([string]$wu.StartType -eq $want) { 'ok' } else { 'warn' }) $(if ($apps -eq 'off') { 'All-in, güncellemeleri kapatır.' } elseif ($has) { 'Yalnızca aylık güncelleme; yeni Windows sürümü ve sürücü gelmez.' } else { '' })
}
$checks += Get-Safe 'store' {
    $store = [bool](Get-AppxPackage -Name Microsoft.WindowsStore)
    Check 'Microsoft Store' $(if ($store) { 'kurulu' } else { 'kaldırılmış' }) $(if (-not $has) { 'info' } elseif ($store -eq ($apps -ne 'off')) { 'ok' } else { 'warn' }) ''
}
$checks += Get-Safe 'xbox' {
    $xbox = [bool](Get-AppxPackage -Name Microsoft.GamingApp)
    Check 'Xbox uygulaması' $(if ($xbox) { 'kurulu' } else { 'kaldırılmış' }) $(if (-not $has) { 'info' } elseif ($xbox -eq ($apps -eq 'xbox')) { 'ok' } else { 'warn' }) ''
}
$checks += Get-Safe 'defender' {
    $rt = (Get-MpComputerStatus).RealTimeProtectionEnabled
    Check 'Defender gerçek zamanlı koruma' $(if ($rt) { 'açık' } else { 'kapalı' }) $(if ($rt) { 'ok' } elseif ($has) { 'warn' } else { 'info' }) 'Kurulum Defender''ı hafifletir ama korumayı açık bırakır.'
}
$checks += Get-Safe 'vibrance' {
    $task = Get-ScheduledTask -TaskName 'cullewie-vibrance' -ErrorAction SilentlyContinue
    $lvl = if ($task -and ([string]$task.Actions[0].Arguments -match '-Level (\d+)')) { $Matches[1] } else { '' }
    Check 'Dijital canlılık' $(if ($lvl) { "%$lvl" } else { 'varsayılan' }) 'info' $(if ($lvl) { 'Her oturum açılışında yeniden uygulanır.' } else { 'Sürücünün kendi değeri; Ekran ayarlarından değişir.' })
}
$checks += Get-Safe 'transparency' {
    $tp = (Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name EnableTransparency -ErrorAction SilentlyContinue).EnableTransparency
    Check 'Saydamlık efektleri' $(if ($tp -eq 0) { 'kapalı' } else { 'açık' }) $(if ($tp -eq 0) { 'ok' } elseif ($has) { 'warn' } else { 'info' }) 'Masaüstü efektleri, kurulumda kapatılır.'
}

$result = [ordered]@{
    at = (Get-Date).ToString('s'); hw = @($hw | Where-Object { $_ }); bios = @($fw | Where-Object { $_ }); biosSet = $biosSet
    checks = @($checks | Where-Object { $_ }); last = $last; errors = @($errors)
}
$json = ConvertTo-Json -InputObject $result -Depth 8 -Compress
$utf8 = New-Object Text.UTF8Encoding($false)
if ($Out) { [IO.File]::WriteAllText($Out, $json, $utf8) }
# for the developer: with the logs (Send-Logs.ps1 sends Work\*.json)
try {
    $work = Join-Path $env:ProgramData 'Cullewie\Work'
    if (Test-Path -LiteralPath $work) { [IO.File]::WriteAllText((Join-Path $work 'pcinfo.json'), $json, $utf8) }
}
catch { }
if (-not $Out) { $json }
