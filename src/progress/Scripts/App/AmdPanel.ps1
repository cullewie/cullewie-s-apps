# ADL (atiadlxx.dll, AMD Software's own driver library) for the display screen (Web.ps1 dot-sources this file for the
# AmdPanel type) and the sign-in task:
#   -Reapply -Bright <n> -Contrast <n> -Saturation <n>   AMD Software's Display Color values again, in the driver's own
#                units. The screen copies this file to C:\ProgramData\cullewie\AmdPanel.ps1 for the task
#                cullewie-vibrance (the same task name NVIDIA's vibrance uses; whichever wrote it last keeps it)
# Every call works on each connected display that shows the desktop; a read gives the first one. ADL's return codes:
# 0 and above = done (1..4 are ADL_OK_WARNING, _MODE_CHANGE, _RESTART, _WAIT), below 0 = an error (adl_defines.h).
param([switch]$Reapply, [int]$Bright = 0, [int]$Contrast = 100, [int]$Saturation = 100)

if (-not ('AmdPanel' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class AmdPanel {
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] public delegate IntPtr AdlAlloc(int size);
    static readonly AdlAlloc alloc = new AdlAlloc(delegate(int size) { return Marshal.AllocCoTaskMem(size); });
    [StructLayout(LayoutKind.Sequential)] public struct ADLDisplayProperty { public int iSize, iPropertyType, iExpansionMode, iSupport, iCurrent, iDefault; }
    [DllImport("atiadlxx.dll")] static extern int ADL2_Main_Control_Create(AdlAlloc callback, int connectedOnly, out IntPtr context);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Adapter_NumberOfAdapters_Get(IntPtr context, out int count);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Adapter_AdapterInfo_Get(IntPtr context, IntPtr info, int size);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Display_DisplayInfo_Get(IntPtr context, int adapter, out int count, out IntPtr info, int forceDetect);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Display_Color_Get(IntPtr context, int adapter, int display, int type, out int cur, out int def, out int min, out int max, out int step);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Display_Color_Set(IntPtr context, int adapter, int display, int type, int value);
    [DllImport("atiadlxx.dll")] static extern int ADL2_DFP_GPUScalingEnable_Get(IntPtr context, int adapter, int display, out int support, out int cur, out int def);
    [DllImport("atiadlxx.dll")] static extern int ADL2_DFP_GPUScalingEnable_Set(IntPtr context, int adapter, int display, int enable);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Display_Property_Get(IntPtr context, int adapter, int display, ref ADLDisplayProperty p);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Display_Property_Set(IntPtr context, int adapter, int display, ref ADLDisplayProperty p);
    [DllImport("atiadlxx.dll")] static extern int ADL2_Flush_Driver_Data(IntPtr context, int adapter);

    // AdapterInfo: index @4, PCI vendor @276 (ADL gives the decimal number 1002, not 0x1002), present @792
    const int ADAPTERINFO_SIZE = 1572, INDEX_OFFSET = 4, VENDOR_OFFSET = 276, PRESENT_OFFSET = 792;
    // ADLDisplayInfo: logical display index @0, owning adapter index @8, flags @548 (1 connected, 2 mapped to a desktop)
    const int DISPLAYINFO_SIZE = 552, OWNER_OFFSET = 8, INFOVALUE_OFFSET = 548;

    static IntPtr ctx = IntPtr.Zero;
    static List<int[]> found;   // adapter index, display index

    static void Load() {
        if (found != null) return;
        if (ctx == IntPtr.Zero) {
            int rc = ADL2_Main_Control_Create(alloc, 1, out ctx);
            if (rc != 0) { ctx = IntPtr.Zero; throw new Exception("ADL2_Main_Control_Create: " + rc); }
        }
        List<int[]> list = new List<int[]>();
        int count;
        if (ADL2_Adapter_NumberOfAdapters_Get(ctx, out count) != 0 || count <= 0) throw new Exception("no AMD adapter");
        IntPtr buf = Marshal.AllocCoTaskMem(ADAPTERINFO_SIZE * count);
        try {
            for (int b = 0; b < ADAPTERINFO_SIZE * count; b++) Marshal.WriteByte(buf, b, 0);
            int rc = ADL2_Adapter_AdapterInfo_Get(ctx, buf, ADAPTERINFO_SIZE * count);
            if (rc != 0) throw new Exception("ADL2_Adapter_AdapterInfo_Get: " + rc);
            HashSet<string> done = new HashSet<string>();
            for (int a = 0; a < count; a++) {
                IntPtr p = new IntPtr(buf.ToInt64() + (long)a * ADAPTERINFO_SIZE);
                int index = Marshal.ReadInt32(p, INDEX_OFFSET), vendor = Marshal.ReadInt32(p, VENDOR_OFFSET);
                if ((vendor != 1002 && vendor != 0x1002) || Marshal.ReadInt32(p, PRESENT_OFFSET) == 0) continue;
                int displays; IntPtr info;
                if (ADL2_Display_DisplayInfo_Get(ctx, index, out displays, out info, 0) != 0 || info == IntPtr.Zero) continue;
                try {
                    for (int d = 0; d < displays; d++) {
                        IntPtr q = new IntPtr(info.ToInt64() + (long)d * DISPLAYINFO_SIZE);
                        int logical = Marshal.ReadInt32(q, 0), owner = Marshal.ReadInt32(q, OWNER_OFFSET);
                        if ((Marshal.ReadInt32(q, INFOVALUE_OFFSET) & 3) != 3 || owner != index || !done.Add(owner + ":" + logical)) continue;
                        list.Add(new int[] { index, logical });
                    }
                }
                finally { Marshal.FreeCoTaskMem(info); }
            }
        }
        finally { Marshal.FreeCoTaskMem(buf); }
        if (list.Count == 0) throw new Exception("no connected AMD display");
        found = list;
    }
    // "adapter 2 display 0, ..." for the log
    public static string Displays() {
        Load();
        List<string> s = new List<string>();
        foreach (int[] d in found) s.Add("adapter " + d[0] + " display " + d[1]);
        return string.Join(", ", s.ToArray());
    }

    // Display Color: 1 brightness, 2 contrast, 4 saturation (ADL_DISPLAY_COLOR_*). rc, current, default, min, max, step
    public static int[] GetColor(int type) {
        Load();
        int cur, def, min, max, step;
        int rc = ADL2_Display_Color_Get(ctx, found[0][0], found[0][1], type, out cur, out def, out min, out max, out step);
        return new int[] { rc, cur, def, min, max, step };
    }
    // the worst return code of all displays
    public static int SetColor(int type, int value) {
        Load();
        int worst = 0;
        foreach (int[] d in found) worst = Math.Min(worst, ADL2_Display_Color_Set(ctx, d[0], d[1], type, value));
        return worst;
    }

    // GPU scaling (AMD Software: Display > GPU Scaling). rc, supported, current, default
    public static int[] GetGpuScaling() {
        Load();
        int support, cur, def;
        int rc = ADL2_DFP_GPUScalingEnable_Get(ctx, found[0][0], found[0][1], out support, out cur, out def);
        return new int[] { rc, support, cur, def };
    }
    public static int SetGpuScaling(int on) {
        Load();
        int worst = 0;
        foreach (int[] d in found) worst = Math.Min(worst, ADL2_DFP_GPUScalingEnable_Set(ctx, d[0], d[1], on));
        return worst;
    }

    // a display property: 1 = the scaling mode (iExpansionMode 0 center, 1 full panel, 2 preserve aspect ratio),
    // 12 = integer scaling. rc, iExpansionMode, iSupport, iCurrent, iDefault
    public static int[] GetProperty(int type) {
        Load();
        ADLDisplayProperty p = new ADLDisplayProperty();
        p.iSize = Marshal.SizeOf(typeof(ADLDisplayProperty)); p.iPropertyType = type;
        int rc = ADL2_Display_Property_Get(ctx, found[0][0], found[0][1], ref p);
        return new int[] { rc, p.iExpansionMode, p.iSupport, p.iCurrent, p.iDefault };
    }
    // the value goes in iExpansionMode (where ADL reads the mode and its on/off properties) and iCurrent
    public static int SetProperty(int type, int value) {
        Load();
        int worst = 0;
        foreach (int[] d in found) {
            ADLDisplayProperty p = new ADLDisplayProperty();
            p.iSize = Marshal.SizeOf(typeof(ADLDisplayProperty)); p.iPropertyType = type;
            ADL2_Display_Property_Get(ctx, d[0], d[1], ref p);
            p.iSize = Marshal.SizeOf(typeof(ADLDisplayProperty)); p.iPropertyType = type;
            p.iExpansionMode = value; p.iCurrent = value;
            worst = Math.Min(worst, ADL2_Display_Property_Set(ctx, d[0], d[1], ref p));
        }
        return worst;
    }

    // ADL keeps a setting after a restart only when its data is flushed (ADL2_Flush_Driver_Data)
    public static int Flush() {
        Load();
        int worst = 0;
        HashSet<int> done = new HashSet<int>();
        foreach (int[] d in found) if (done.Add(d[0])) worst = Math.Min(worst, ADL2_Flush_Driver_Data(ctx, d[0]));
        return worst;
    }
}
'@
}

# the sign-in task: the driver's own startup first, then AMD Software's color values again
if ($Reapply) {
    Start-Sleep -Seconds 15
    try {
        [void][AmdPanel]::SetColor(1, $Bright)
        [void][AmdPanel]::SetColor(2, $Contrast)
        [void][AmdPanel]::SetColor(4, $Saturation)
        [void][AmdPanel]::Flush()
    }
    catch { }
    exit
}
