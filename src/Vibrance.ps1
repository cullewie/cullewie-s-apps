# NVAPI for the display page (Ekran.ps1 dot-sources this file for the NvPanel type) and the sign-in task:
#   -Level <n>   digital vibrance n again (NVIDIA Control Panel's percent, 0..100); the driver forgets it at restart.
#                The page copies this file to C:\ProgramData\cullewie\Vibrance.ps1 for the task cullewie-vibrance
#                (the same task Display-Options.ps1 makes; whichever wrote it last keeps it)
param([int]$Level = -1)

if (-not ('NvPanel' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class NvPanel {
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)] static extern IntPtr QI(uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int D0();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DEnum(int index, out IntPtr handle);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDvc(IntPtr handle, uint outputId, IntPtr info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DGet(ref uint count, IntPtr paths);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSet(uint count, IntPtr paths, uint flags);
    static T F<T>(uint id) where T : class {
        IntPtr p = QI(id);
        if (p == IntPtr.Zero) throw new Exception("NVAPI function 0x" + id.ToString("X8") + " not found");
        return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T));
    }
    static bool ready;
    public static void Init() {
        if (ready) return;
        int r = F<D0>(0x0150E828)();
        if (r != 0) throw new Exception("NvAPI_Initialize: " + r);
        ready = true;
    }

    // NV_DISPLAYCONFIG_PATH_INFO_V2 (48 bytes, version 2; version 3 is refused), NV_DISPLAYCONFIG_PATH_TARGET_INFO_V2 (24),
    // NV_DISPLAYCONFIG_PATH_ADVANCED_TARGET_INFO (128, version 1), NV_DISPLAYCONFIG_SOURCE_MODE_INFO (32); 64-bit layout
    const int PATH = 48, TGT = 24, DET = 128, SRC = 32;
    static readonly List<IntPtr> blocks = new List<IntPtr>();
    static IntPtr Alloc(int n) { IntPtr p = Marshal.AllocHGlobal(n); for (int i = 0; i < n; i++) Marshal.WriteByte(p, i, 0); blocks.Add(p); return p; }
    static void FreeAll() { foreach (IntPtr p in blocks) Marshal.FreeHGlobal(p); blocks.Clear(); }
    // the three calls NVAPI wants: how many paths, how many targets each, then everything
    static void Load(out uint count, out IntPtr paths) {
        Init(); FreeAll();
        DGet get = F<DGet>(0x11ABCCF8);
        count = 0; paths = IntPtr.Zero;
        int rc = get(ref count, IntPtr.Zero);
        if (rc != 0) throw new Exception("NvAPI_DISP_GetDisplayConfig: " + rc);
        paths = Alloc(PATH * (int)count);
        for (int i = 0; i < count; i++) Marshal.WriteInt32(paths, i * PATH, PATH | (2 << 16));
        rc = get(ref count, paths);
        if (rc != 0) throw new Exception("NvAPI_DISP_GetDisplayConfig: " + rc);
        for (int i = 0; i < count; i++) {
            IntPtr pi = paths + i * PATH;
            int tc = Marshal.ReadInt32(pi, 8);
            IntPtr tg = Alloc(TGT * Math.Max(tc, 1));
            for (int t = 0; t < tc; t++) {
                IntPtr det = Alloc(DET);
                Marshal.WriteInt32(det, 0, DET | (1 << 16));
                Marshal.WriteIntPtr(tg + t * TGT, 8, det);
            }
            Marshal.WriteIntPtr(pi, 16, tg);
            Marshal.WriteIntPtr(pi, 24, Alloc(SRC));
        }
        rc = get(ref count, paths);
        if (rc != 0) throw new Exception("NvAPI_DISP_GetDisplayConfig: " + rc);
    }
    // NV_SCALING of the first display
    public static int GetScaling() {
        uint count; IntPtr paths;
        Load(out count, out paths);
        if (count == 0 || Marshal.ReadInt32(paths, 8) == 0) throw new Exception("NVIDIA display not found");
        IntPtr det = Marshal.ReadIntPtr(Marshal.ReadIntPtr(paths, 16), 8);
        return Marshal.ReadInt32(det, 8);
    }
    // NV_SCALING on every display: checked first (VALIDATE_ONLY), then saved (SAVE_TO_PERSISTENCE). 0 = done
    public static int SetScaling(int scaling) {
        uint count; IntPtr paths;
        Load(out count, out paths);
        for (int i = 0; i < count; i++) {
            IntPtr pi = paths + i * PATH;
            int tc = Marshal.ReadInt32(pi, 8);
            IntPtr tg = Marshal.ReadIntPtr(pi, 16);
            for (int t = 0; t < tc; t++) Marshal.WriteInt32(Marshal.ReadIntPtr(tg + t * TGT, 8), 8, scaling);
        }
        DSet set = F<DSet>(0x5D8CF8DE);
        int rc = set(count, paths, 1);
        if (rc != 0) return rc;
        return set(count, paths, 2);
    }

    // NV_DVC_INFO_EX (20 bytes): version, current, min, max, default; the level is the percent NVIDIA Control Panel shows
    public static int[] GetVibrance() {
        Init();
        IntPtr h;
        int rc = F<DEnum>(0x9ABDD40D)(0, out h);
        if (rc != 0) return new int[] { rc, 0, 0, 0, 0 };
        IntPtr b = Marshal.AllocHGlobal(20);
        try {
            for (int i = 0; i < 20; i++) Marshal.WriteByte(b, i, 0);
            Marshal.WriteInt32(b, 0, 20 | (1 << 16));
            rc = F<DDvc>(0x0E45002D)(h, 0, b);
            return new int[] { rc, Marshal.ReadInt32(b, 4), Marshal.ReadInt32(b, 8), Marshal.ReadInt32(b, 12), Marshal.ReadInt32(b, 16) };
        }
        finally { Marshal.FreeHGlobal(b); }
    }
    // the level on every NVIDIA display; 0 = set on at least one
    public static int SetVibrance(int level) {
        Init();
        DEnum en = F<DEnum>(0x9ABDD40D); DDvc getEx = F<DDvc>(0x0E45002D); DDvc setEx = F<DDvc>(0x4A82C2B1);
        int done = 0, last = -1;
        for (int i = 0; i < 16; i++) {
            IntPtr h;
            if (en(i, out h) != 0) break;
            IntPtr b = Marshal.AllocHGlobal(20);
            try {
                for (int k = 0; k < 20; k++) Marshal.WriteByte(b, k, 0);
                Marshal.WriteInt32(b, 0, 20 | (1 << 16));
                int rc = getEx(h, 0, b);
                if (rc != 0) { last = rc; continue; }
                Marshal.WriteInt32(b, 4, Math.Max(Marshal.ReadInt32(b, 8), Math.Min(Marshal.ReadInt32(b, 12), level)));
                rc = setEx(h, 0, b);
                if (rc == 0) done++; else last = rc;
            }
            finally { Marshal.FreeHGlobal(b); }
        }
        return done > 0 ? 0 : last;
    }
}
'@
}

# the sign-in task: the driver's own startup first, then the level
if ($Level -ge 0) {
    Start-Sleep -Seconds 15
    try { [void][NvPanel]::SetVibrance($Level) } catch { }
    exit
}
