# Read-only diagnosis, changes nothing:
#   1. why Display Options finds no AMD display (raw ADL adapter and display list)
#   2. where the Widgets policies (Policies\Microsoft\Dsh, Windows Feeds) went
# Run: irm <raw url of this file> | iex
if (-not ('AdlDiag' -as [type])) { Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class AdlDiag {
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] public delegate IntPtr AdlAlloc(int size);
    static readonly AdlAlloc alloc = new AdlAlloc(delegate(int size) { return Marshal.AllocCoTaskMem(size); });
    [DllImport("atiadlxx.dll")] static extern int ADL2_Main_Control_Create(AdlAlloc callback, int connectedOnly, out IntPtr context);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Main_Control_Destroy(IntPtr context);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Adapter_NumberOfAdapters_Get(IntPtr context, out int count);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Adapter_AdapterInfo_Get(IntPtr context, IntPtr info, int size);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Adapter_Active_Get(IntPtr context, int adapter, out int active);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Display_DisplayInfo_Get(IntPtr context, int adapter, out int count, out IntPtr info, int forceDetect);
    public static List<string> Dump(int connectedOnly, int forceDetect) {
        List<string> o = new List<string>();
        IntPtr ctx; int r = ADL2_Main_Control_Create(alloc, connectedOnly, out ctx);
        o.Add("connectedOnly=" + connectedOnly + " forceDetect=" + forceDetect + " create=" + r);
        if (r != 0) return o;
        try {
            int count; r = ADL2_Adapter_NumberOfAdapters_Get(ctx, out count); o.Add("adapters=" + count + " (r=" + r + ")");
            if (count <= 0) return o;
            const int SZ = 1572;
            IntPtr buf = Marshal.AllocCoTaskMem(SZ * count);
            try {
                for (int b = 0; b < SZ * count; b++) Marshal.WriteByte(buf, b, 0);
                r = ADL2_Adapter_AdapterInfo_Get(ctx, buf, SZ * count); o.Add("AdapterInfo_Get r=" + r);
                for (int a = 0; a < count; a++) {
                    IntPtr p = new IntPtr(buf.ToInt64() + (long)a * SZ);
                    int index = Marshal.ReadInt32(p, 4), bus = Marshal.ReadInt32(p, 264), vendor = Marshal.ReadInt32(p, 276);
                    string name = Marshal.PtrToStringAnsi(new IntPtr(p.ToInt64() + 280));
                    string disp = Marshal.PtrToStringAnsi(new IntPtr(p.ToInt64() + 536));
                    int present = Marshal.ReadInt32(p, 792), exist = Marshal.ReadInt32(p, 796), active;
                    int ra = ADL2_Adapter_Active_Get(ctx, index, out active);
                    o.Add(string.Format("  adapter[{0}] index={1} bus={2} vendor=0x{3:x} present={4} exist={5} active={6}(r={7}) name='{8}' display='{9}'", a, index, bus, vendor, present, exist, active, ra, name, disp));
                    int displays; IntPtr dinfo;
                    r = ADL2_Display_DisplayInfo_Get(ctx, index, out displays, out dinfo, forceDetect);
                    o.Add("    DisplayInfo_Get r=" + r + " displays=" + displays);
                    if (r != 0 || dinfo == IntPtr.Zero) continue;
                    try {
                        for (int d = 0; d < displays; d++) {
                            IntPtr q = new IntPtr(dinfo.ToInt64() + (long)d * 552);
                            o.Add(string.Format("    display[{0}] logical={1} physical={2} logicalAdapter={3} physicalAdapter={4} controller={5} type={6} output={7} connector={8} mask=0x{9:x} value=0x{10:x} name='{11}'",
                                d, Marshal.ReadInt32(q, 0), Marshal.ReadInt32(q, 4), Marshal.ReadInt32(q, 8), Marshal.ReadInt32(q, 12), Marshal.ReadInt32(q, 16),
                                Marshal.ReadInt32(q, 532), Marshal.ReadInt32(q, 536), Marshal.ReadInt32(q, 540), Marshal.ReadInt32(q, 544), Marshal.ReadInt32(q, 548),
                                Marshal.PtrToStringAnsi(new IntPtr(q.ToInt64() + 20))));
                        }
                    }
                    finally { Marshal.FreeCoTaskMem(dinfo); }
                }
            }
            finally { Marshal.FreeCoTaskMem(buf); }
        }
        finally { ADL2_Main_Control_Destroy(ctx); }
        return o;
    }
}
'@ }
Write-Host '== AMD ADL' -ForegroundColor Cyan
foreach ($mode in @(@(1, 0), @(0, 1))) {
    try { [AdlDiag]::Dump($mode[0], $mode[1]) | Write-Host } catch { Write-Host "ADL failed: $($_.Exception.Message)" }
}
Get-CimInstance Win32_VideoController | ForEach-Object { Write-Host "  wmi: $($_.Name) | $($_.PNPDeviceID) | $($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution) $($_.CurrentRefreshRate) Hz | $($_.Status)" }

Write-Host '== Widgets policies' -ForegroundColor Cyan
foreach ($k in 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh', 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds', 'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\NewsAndInterests\AllowNewsAndInterests', 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\NewsAndInterests') {
    if (Test-Path -LiteralPath $k) {
        $v = Get-ItemProperty -LiteralPath $k
        $vals = ($v.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join '; '
        Write-Host "  $k : exists; $vals"
    }
    else { Write-Host "  $k : missing" }
}
Write-Host "  HKLM:\SOFTWARE\Policies\Microsoft subkeys: $((Get-ChildItem 'HKLM:\SOFTWARE\Policies\Microsoft' -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName }) -join ', ')"
Write-Host "  HKLM:\SOFTWARE\Policies\Microsoft\Windows subkeys: $((Get-ChildItem 'HKLM:\SOFTWARE\Policies\Microsoft\Windows' -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName }) -join ', ')"
$pol = "$env:SystemRoot\System32\GroupPolicy\Machine\Registry.pol"
if (Test-Path $pol) {
    $text = [Text.Encoding]::Unicode.GetString([IO.File]::ReadAllBytes($pol))
    Write-Host "  local Group Policy file: $((Get-Item $pol).Length) bytes, written $((Get-Item $pol).LastWriteTime); mentions Dsh: $($text -match 'Dsh'), Windows Feeds: $($text -match 'Windows Feeds')"
}
else { Write-Host '  local Group Policy file: none' }
Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-GroupPolicy/Operational'; StartTime = (Get-Date).AddDays(-1) } -MaxEvents 400 -ErrorAction SilentlyContinue |
    Where-Object { $_.Id -in 4004, 4016, 5016, 7016, 8004 -or $_.LevelDisplayName -match 'Error|Hata|Warning|Uyar' } | Select-Object -First 15 |
    ForEach-Object { Write-Host "  gp $($_.TimeCreated) $($_.Id) $(($_.Message -split "`n")[0])" }
Write-Host "  Widgets package: $((Get-AppxPackage -AllUsers -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction SilentlyContinue | ForEach-Object { $_.PackageFullName }) -join ', ')"
Write-Host "  last boot: $((Get-CimInstance Win32_OperatingSystem).LastBootUpTime); OS build: $([Environment]::OSVersion.Version) UBR $((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR)"
