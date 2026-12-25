# The owner's overclock of their own graphics card (GIGABYTE RTX 5070 Ti AERO OC), without MSI Afterburner: the driver's
# nvml.dll takes the values. The driver forgets them at every restart, so the task "GPU OC" writes them again 30 seconds
# after each sign-in (as SYSTEM) and ends; nothing stays open. To stop it: delete that task and restart the PC.
#   -Info      the row for the apps list (Install.ps1); nothing on any other card
#   -Install   makes the task, runs it once and returns the values the driver then has; on a failure the task goes again
#   -Run       runs the task once more (Nvidia.ps1, after a new driver) and returns the values; without the task nothing
#   -Apply     writes the values (the task runs this); the result goes to C:\ProgramData\Cullewie\Work\gpu-oc.log
param([switch]$Info, [switch]$Install, [switch]$Run, [switch]$Apply)
$ErrorActionPreference = 'Stop'
$TaskName = 'GPU OC'
$Core = 425; $Memory = 3000; $Watts = 350   # MHz as MSI Afterburner counts them; 350 W is its 116 %
$Wanted = "+$Core / +$Memory / $Watts W"
$Log = Join-Path $env:ProgramData 'Cullewie\Work\gpu-oc.log'

# only the owner's own card: this model with this serial number (the last part of its device ID, the same after every
# format), because every card takes a different overclock. Of the serial only the first five digits of its SHA-256 are here.
function Test-OwnCard {
    $cards = @(Get-CimInstance Win32_VideoController | ForEach-Object { [string]$_.PNPDeviceID } | Where-Object { $_ -like 'PCI\VEN_10DE&*' })
    if ($cards.Count -ne 1 -or $cards[0] -notmatch '^PCI\\VEN_10DE&DEV_2C05&SUBSYS_417F1458&REV_[0-9A-F]{2}\\([0-9A-F]+)$') { return $false }
    $serial = [Text.Encoding]::ASCII.GetBytes($Matches[1].ToUpperInvariant())
    $sha = [Security.Cryptography.SHA256]::Create()
    ([BitConverter]::ToString($sha.ComputeHash($serial)) -replace '-').StartsWith('F6107')
}

if ($Info) {
    if (Test-OwnCard) {
        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        @{ Name = $TaskName; GpuOc = $true; Installed = $(if ($task) { $Wanted } else { $null }) }
    }
    return
}
if ($Run -and -not ((Test-OwnCard) -and (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue))) { return }

if (-not ('GpuOc' -as [type])) {
# -IgnoreWarnings: Windows PowerShell takes a compiler warning as an error
Add-Type -IgnoreWarnings -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

public static class GpuOc {
    // nvmlClockOffset_v1_t: type 0 is the core, 2 the memory; the offset belongs to P-state 0
    [StructLayout(LayoutKind.Sequential)] public struct ClockOffset { public uint Version; public int Type; public int PState; public int Mhz; public int Min; public int Max; }
    [DllImport("nvml.dll")] static extern int nvmlInit_v2();
    [DllImport("nvml.dll")] static extern IntPtr nvmlErrorString(int result);
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetCount_v2(out uint count);
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetHandleByIndex_v2(uint index, out IntPtr device);
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetClockOffsets(IntPtr device, ref ClockOffset offset);
    [DllImport("nvml.dll")] static extern int nvmlDeviceSetClockOffsets(IntPtr device, ref ClockOffset offset);
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetPowerManagementLimit(IntPtr device, out uint milliwatts);
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetPowerManagementDefaultLimit(IntPtr device, out uint milliwatts);
    [DllImport("nvml.dll")] static extern int nvmlDeviceSetPowerManagementLimit(IntPtr device, uint milliwatts);
    static IntPtr card;
    static void Check(int result, string call) {
        if (result != 0) throw new Exception(call + ": " + Marshal.PtrToStringAnsi(nvmlErrorString(result)));
    }

    // the driver may still be starting: waits for it, at most this many seconds. Without the driver's own file Windows
    // would look for the name in other folders too, and this runs as SYSTEM
    public static void Open(int seconds) {
        if (!File.Exists(Path.Combine(Environment.SystemDirectory, "nvml.dll"))) throw new Exception("nvml.dll is not in System32");
        int result;
        while ((result = nvmlInit_v2()) != 0 && seconds-- > 0) Thread.Sleep(1000);
        Check(result, "nvmlInit");
        uint count;
        Check(nvmlDeviceGetCount_v2(out count), "nvmlDeviceGetCount");
        if (count != 1) throw new Exception("one NVIDIA card expected, found " + count);
        Check(nvmlDeviceGetHandleByIndex_v2(0, out card), "nvmlDeviceGetHandleByIndex");
    }
    static ClockOffset New(int type) {
        ClockOffset o = new ClockOffset();
        o.Version = 0x1000018;   // version 1, 24 bytes
        o.Type = type;
        return o;
    }
    static int GetOffset(int type) {
        ClockOffset o = New(type);
        Check(nvmlDeviceGetClockOffsets(card, ref o), "nvmlDeviceGetClockOffsets " + type);
        return o.Mhz;
    }
    static void SetOffset(int type, int mhz) {
        ClockOffset o = New(type);
        o.Mhz = mhz;
        Check(nvmlDeviceSetClockOffsets(card, ref o), "nvmlDeviceSetClockOffsets " + type);
        int now = GetOffset(type);
        if (now != mhz) throw new Exception("clock offset " + type + ": wrote " + mhz + ", the driver has " + now);
    }
    // NVML counts the memory offset double: +3000 in MSI Afterburner is +6000 here
    public static int Core() { return GetOffset(0); }
    public static int Memory() { return GetOffset(2) / 2; }
    public static int Watts() {
        uint now;
        Check(nvmlDeviceGetPowerManagementLimit(card, out now), "nvmlDeviceGetPowerManagementLimit");
        return (int)now / 1000;
    }
    public static void Set(int core, int memory, int watts) {
        Check(nvmlDeviceSetPowerManagementLimit(card, (uint)watts * 1000), "nvmlDeviceSetPowerManagementLimit");
        if (Watts() != watts) throw new Exception("power limit: wrote " + watts + " W, the driver has " + Watts() + " W");
        SetOffset(0, core);
        SetOffset(2, memory * 2);
    }
    // the card's own values
    public static void Reset() {
        uint own;
        Check(nvmlDeviceGetPowerManagementDefaultLimit(card, out own), "nvmlDeviceGetPowerManagementDefaultLimit");
        Set(0, 0, (int)own / 1000);
    }
}
'@
}
function Get-Values { "+$([GpuOc]::Core()) / +$([GpuOc]::Memory()) / $([GpuOc]::Watts()) W" }
# runs the task now, as it runs at every sign-in; its line in the log says how it went
function Invoke-OcTask {
    $seen = @(Get-Content -LiteralPath $Log -ErrorAction SilentlyContinue).Count
    $line = $null
    Start-ScheduledTask -TaskName $TaskName
    for ($i = 0; $i -lt 60 -and -not $line; $i++) {
        Start-Sleep -Seconds 1
        $line = @(Get-Content -LiteralPath $Log -Encoding UTF8 -ErrorAction SilentlyContinue) | Select-Object -Skip $seen | Select-Object -Last 1
    }
    if (-not $line) { throw 'Görev 60 saniyede bitmedi.' }
    $parts = $line -split "`t"
    if ($parts[1] -ne 'OK') { throw "Sürücü değerleri almadı ($($parts[2]))." }
    $now = Get-Values
    if ($now -ne $Wanted) { throw "Sürücüdeki değerler tutmuyor: $now" }
    $now
}

if ($Apply) {
    $code = 0; $open = $false
    try {
        [GpuOc]::Open(120)
        if (-not (Test-OwnCard)) { throw 'another card' }
        $open = $true
        [GpuOc]::Set($Core, $Memory, $Watts)
        $line = "OK`t" + (Get-Values)
    }
    catch {
        $code = 1
        $line = "FAIL`t" + $_.Exception.GetBaseException().Message
        # nothing half-done stays: back to the card's own values
        if ($open) { try { [GpuOc]::Reset() } catch { $line += '; not reset: ' + $_.Exception.GetBaseException().Message } }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Log) | Out-Null
    Add-Content -LiteralPath $Log -Value ((Get-Date -Format 'yyyy-MM-ddTHH:mm:ss') + "`t" + $line) -Encoding UTF8
    exit $code
}

if ($Install) {
    if (-not (Test-OwnCard)) { throw 'Bu hız aşırtma başka bir ekran kartı için.' }
    try { [GpuOc]::Open(0) } catch { throw "Ekran kartı sürücüsü cevap vermedi ($($_.Exception.GetBaseException().Message))." }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action = New-ScheduledTaskAction -Execute $ps -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Apply"
    $trigger = New-ScheduledTaskTrigger -AtLogOn
    $trigger.Delay = 'PT30S'
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    # the task itself writes the values now, as it will at every sign-in
    try { return Invoke-OcTask }
    catch {
        $why = $_
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        try { [GpuOc]::Reset() } catch { }
        throw $why
    }
}

# a new driver starts without the values, and at this sign-in the task ran before there was a driver
if ($Run) {
    [GpuOc]::Open(120)
    # that run may still be waiting for the driver, and a second start beside it would be ignored
    for ($i = 0; $i -lt 150 -and (Get-ScheduledTask -TaskName $TaskName).State -eq 'Running'; $i++) { Start-Sleep -Seconds 1 }
    return Invoke-OcTask
}
