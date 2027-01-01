using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace Mashi;

/// The parts of Windows that .NET has no words for.
public static unsafe class Win32 {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int W, H; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; public readonly int Width => Right - Left; public readonly int Height => Bottom - Top; public readonly bool Has(int x, int y) => x >= Left && x < Right && y >= Top && y < Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct MSG { public IntPtr Hwnd; public uint Message; public IntPtr W, L; public uint Time; public POINT P; }
    public delegate IntPtr WndProc(IntPtr h, uint m, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct WNDCLASSEX { public int Size; public uint Style; public IntPtr Proc; public int A, B; public IntPtr Inst, Icon, Cursor, Brush; public string Menu, Name; public IntPtr Small; }
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern ushort RegisterClassExW(ref WNDCLASSEX c);
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern IntPtr CreateWindowExW(int ex, string cls, string name, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr p);
    [DllImport("user32")] public static extern bool DestroyWindow(IntPtr h);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern IntPtr DefWindowProcW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern IntPtr GetModuleHandleW(string n);
    [DllImport("user32")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
    [DllImport("user32")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32")] public static extern IntPtr GetWindowLongPtrW(IntPtr h, int i);
    [DllImport("user32")] public static extern IntPtr SetWindowLongPtrW(IntPtr h, int i, IntPtr v);
    [DllImport("user32")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32")] public static extern IntPtr SetCursor(IntPtr c);
    [DllImport("user32")] public static extern IntPtr LoadCursorW(IntPtr i, IntPtr n);
    [DllImport("user32")] public static extern IntPtr SetCapture(IntPtr h);
    [DllImport("user32")] public static extern bool ReleaseCapture();
    [DllImport("user32")] public static extern short GetAsyncKeyState(int k);
    [DllImport("user32")] public static extern uint MapVirtualKey(uint c, uint t);
    [DllImport("user32", SetLastError = true)] public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    [DllImport("user32")] public static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32")] public static extern IntPtr GetMessageExtraInfo();
    [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, char* s, int n);
    [DllImport("user32")] public static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("user32")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern uint RegisterWindowMessageW(string n);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern bool SetPropW(IntPtr h, string n, IntPtr v);
    [DllImport("user32")] static extern bool SetWindowFeedbackSetting(IntPtr h, int kind, uint f, uint size, int* v);
    [DllImport("gdi32")] public static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32")] public static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32")] public static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32")] public static extern bool DeleteObject(IntPtr o);
    [DllImport("gdi32")] public static extern bool BitBlt(IntPtr d, int x, int y, int w, int h, IntPtr s, int sx, int sy, uint op);
    [DllImport("gdi32")] public static extern IntPtr CreateRoundRectRgn(int l, int t, int r, int b, int w, int h);
    [DllImport("gdi32")] public static extern IntPtr CreateEllipticRgn(int l, int t, int r, int b);
    [DllImport("gdi32")] public static extern int CombineRgn(IntPtr d, IntPtr a, IntPtr b, int mode);
    [DllImport("user32")] public static extern int SetWindowRgn(IntPtr h, IntPtr rgn, bool redraw);
    [DllImport("dwmapi")] public static extern int DwmFlush();
    [DllImport("dwmapi")] public static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int size);
    [DllImport("shcore")] static extern int GetDpiForMonitor(IntPtr m, int kind, out uint x, out uint y);

    public const int ExTransparent = 0x20, ExTool = 0x80, ExLayered = 0x80000, ExNoActivate = 0x08000000, ExTop = 8;
    public static readonly IntPtr TopMost = new(-1);
    public const uint NoSize = 1, NoMove = 2, NoZ = 4, NoAct = 0x10, Show = 0x40, Hide = 0x80;

    static readonly HashSet<string> classes = new(); static readonly List<Delegate> kept = new();
    public static IntPtr Create(string cls, WndProc proc, int ex, int x, int y, int w, int h, bool message = false, uint style = 0) {
        kept.Add(proc);
        if (classes.Add(cls)) { var c = new WNDCLASSEX { Size = Marshal.SizeOf<WNDCLASSEX>(), Proc = Marshal.GetFunctionPointerForDelegate(First), Inst = GetModuleHandleW(null), Name = cls }; RegisterClassExW(ref c); }
        pending = proc; var n = CreateWindowExW(ex, cls, "Mashi", 0x80000000 | style, x, y, w, h, message ? new IntPtr(-3) : IntPtr.Zero, IntPtr.Zero, GetModuleHandleW(null), IntPtr.Zero); pending = null; procs[n] = proc; return n;
    }
    static WndProc pending; static readonly Dictionary<IntPtr, WndProc> procs = new();
    static readonly WndProc First = (h, m, w, l) => { var p = procs.TryGetValue(h, out var q) ? q : pending; var r = p != null ? p(h, m, w, l) : DefWindowProcW(h, m, w, l); if (m == 0x82) procs.Remove(h); return r; };

    public static void SetEx(IntPtr h, int bit, bool on) { long v = GetWindowLongPtrW(h, -20); long n = on ? v | (uint)bit : v & ~(long)(uint)bit; if (n != v) SetWindowLongPtrW(h, -20, new(n)); }
    public static string ClassOf(IntPtr h) { var b = stackalloc char[128]; int n = GetClassNameW(h, b, 128); return new string(b, 0, n); }

    // Screens

    public class Display { public IntPtr Handle; public RECT Area, Free; public float Scale; public string Name; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct MONITORINFOEX { public int Size; public RECT Area, Free; public uint Flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name; }
    delegate bool EnumProc(IntPtr m, IntPtr dc, IntPtr r, IntPtr p);
    [DllImport("user32")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr r, EnumProc f, IntPtr p);
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfoW(IntPtr m, ref MONITORINFOEX i);
    public static List<Display> Displays() {
        var l = new List<Display>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (m, _, _, _) => { var i = new MONITORINFOEX { Size = Marshal.SizeOf<MONITORINFOEX>() }; if (GetMonitorInfoW(m, ref i)) { GetDpiForMonitor(m, 0, out var x, out _); l.Add(new() { Handle = m, Area = i.Area, Free = i.Free, Scale = Math.Max(96, x) / 96f, Name = i.Name }); } return true; }, IntPtr.Zero);
        return l;
    }

    // A window whose every pixel has its own transparency

    [StructLayout(LayoutKind.Sequential)] struct BITMAPINFOHEADER { public int Size, W, H; public short Planes, Bits; public int Comp, Image, X, Y, Used, Imp; }
    [DllImport("gdi32")] static extern IntPtr CreateDIBSection(IntPtr dc, ref BITMAPINFOHEADER i, uint u, out IntPtr bits, IntPtr s, uint o);
    public static IntPtr Dib(int w, int h, out IntPtr bits) { var i = new BITMAPINFOHEADER { Size = 40, W = w, H = -h, Planes = 1, Bits = 32 }; return CreateDIBSection(IntPtr.Zero, ref i, 0, out bits, IntPtr.Zero, 0); }
    [StructLayout(LayoutKind.Sequential)] struct UPDATELAYEREDWINDOWINFO { public int Size; public IntPtr Dst; public POINT* At; public SIZE* Z; public IntPtr Src; public POINT* From; public uint Key; public uint* Blend; public uint Flags; public RECT* Dirty; }
    [DllImport("user32", SetLastError = true)] static extern bool UpdateLayeredWindowIndirect(IntPtr h, UPDATELAYEREDWINDOWINFO* i);
    public static bool Present(IntPtr h, IntPtr dc, int x, int y, int w, int hh, byte alpha, RECT? dirty) {
        POINT at = new() { X = x, Y = y }, from = default; SIZE z = new() { W = w, H = hh }; uint blend = (uint)alpha << 16 | 1u << 24; RECT d = dirty ?? default;
        var i = new UPDATELAYEREDWINDOWINFO { Size = sizeof(UPDATELAYEREDWINDOWINFO), At = &at, Z = &z, Src = dc, From = &from, Blend = &blend, Flags = 2, Dirty = dirty == null ? null : &d };
        return UpdateLayeredWindowIndirect(h, &i);
    }

    // Glass: Windows blurs what is behind the window

    [StructLayout(LayoutKind.Sequential)] struct Accent { public int State, Flags; public uint Colour; public int Anim; }
    [StructLayout(LayoutKind.Sequential)] struct AccentData { public int Attr; public Accent* Data; public int Size; }
    [DllImport("user32")] static extern int SetWindowCompositionAttribute(IntPtr h, ref AccentData d);
    /// 3 is a light blur, 4 a deep one. The colour is alpha, blue, green, red.
    public static void Blur(IntPtr h, int state, uint abgr) { var a = new Accent { State = state, Flags = 0, Colour = abgr }; var d = new AccentData { Attr = 19, Data = &a, Size = sizeof(Accent) }; SetWindowCompositionAttribute(h, ref d); }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct DISPLAY_DEVICE { public int Size; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Words; public int Flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Id, Key; }
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevicesW(string n, uint i, ref DISPLAY_DEVICE d, uint f);
    static string card; public static string Card { get { if (card != null) return card; card = ""; for (uint i = 0; ; i++) { var d = new DISPLAY_DEVICE { Size = Marshal.SizeOf<DISPLAY_DEVICE>() }; if (!EnumDisplayDevicesW(null, i, ref d, 0)) break; if ((d.Flags & 1) != 0) card += (card == "" ? "" : ", ") + d.Words; } return card; } }
    /// Without a graphics card Windows paints glass as a flat block.
    public static bool RealGraphics => Card != "" && !Card.StartsWith("Microsoft Basic") && !Card.StartsWith("Microsoft Hyper-V");

    // Pens

    [StructLayout(LayoutKind.Sequential)] public struct POINTER_INFO { public int Type; public uint Id, Frame, Flags; public IntPtr Device, Target; public POINT Pixel, Himetric, PixelRaw, HimetricRaw; public uint Time, Count; public int Data; public uint Keys; public ulong Perf; public int Change; }
    [StructLayout(LayoutKind.Sequential)] public struct POINTER_PEN_INFO { public POINTER_INFO I; public uint PenFlags, Mask, Pressure, Rotation; public int TiltX, TiltY; }
    [DllImport("user32")] public static extern bool GetPointerType(uint id, out int type);
    [DllImport("user32")] public static extern bool GetPointerPenInfo(uint id, out POINTER_PEN_INFO p);
    [DllImport("user32")] public static extern bool GetPointerPenInfoHistory(uint id, ref uint n, [Out] POINTER_PEN_INFO[] p);
    [DllImport("user32")] public static extern bool GetPointerInfo(uint id, out POINTER_INFO p);
    [DllImport("user32")] public static extern bool GetPointerDeviceRects(IntPtr d, out RECT device, out RECT display);
    public const int Touch = 2, Pen = 3;
    /// Windows holds a resting pen for a right click and draws rings round it. Neither belongs on a drawing.
    public static void QuietPen(IntPtr h) { SetPropW(h, "MicrosoftTabletPenServiceProperty", new(0x1 | 0x8 | 0x100 | 0x200 | 0x10000)); int off = 0; for (int i = 1; i <= 11; i++) SetWindowFeedbackSetting(h, i, 0, 4, &off); }
    public static bool FromPen() => ((uint)GetMessageExtraInfo().ToInt64() & 0xFFFFFF00) == 0xFF515700;

    // Which app is in front

    public delegate void WinEvent(IntPtr hook, uint e, IntPtr h, int obj, int child, uint thread, uint time);
    [DllImport("user32")] public static extern IntPtr SetWinEventHook(uint lo, uint hi, IntPtr mod, WinEvent f, uint pid, uint tid, uint flags);

    // Hearing the pen while another app is in front. Only pens and mice are asked for, never keys.

    [StructLayout(LayoutKind.Sequential)] struct RAWINPUTDEVICE { public ushort Page, Usage; public uint Flags; public IntPtr Target; }
    [DllImport("user32", SetLastError = true)] static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] d, int n, int size);
    public static bool Listen(IntPtr h) { const uint sink = 0x100; var d = new RAWINPUTDEVICE[] { new() { Page = 0x0D, Usage = 2, Flags = sink, Target = h }, new() { Page = 0x0D, Usage = 1, Flags = sink, Target = h }, new() { Page = 1, Usage = 2, Flags = sink, Target = h } }; return RegisterRawInputDevices(d, d.Length, sizeof(RAWINPUTDEVICE)); }
    [DllImport("user32")] static extern uint GetRawInputData(IntPtr h, uint cmd, byte* p, ref uint size, uint head);
    [DllImport("user32")] static extern uint GetRawInputDeviceInfoW(IntPtr d, uint cmd, byte* p, ref uint size);
    [DllImport("hid")] static extern int HidP_GetUsages(int type, ushort page, ushort link, ushort* list, ref uint n, byte* pre, byte* report, uint len);
    [DllImport("hid")] static extern int HidP_GetUsageValue(int type, ushort page, ushort link, ushort usage, out uint v, byte* pre, byte* report, uint len);
    static readonly Dictionary<IntPtr, byte[]> known = new();
    public struct Heard { public bool Pen, InRange, Down; public int X, Y; public bool Mouse; public int Dx, Dy; }
    public static Heard? Hear(IntPtr l) {
        uint size = 0; GetRawInputData(l, 0x10000003, null, ref size, 24); if (size == 0 || size > 8192) return null; var b = stackalloc byte[(int)size]; if (GetRawInputData(l, 0x10000003, b, ref size, 24) != size) return null;
        int type = *(int*)b; var dev = *(IntPtr*)(b + 8);
        if (type == 0) { var p = b + 24; if ((*(ushort*)p & 1) != 0 || *(uint*)(p + 20) != 0 && (*(uint*)(p + 20) & 0xFFFFFF00) == 0xFF515700) return null; int x = *(int*)(p + 12), y = *(int*)(p + 16); return new Heard { Mouse = true, Dx = x, Dy = y, Down = *(ushort*)(p + 4) != 0 }; }
        if (type != 2) return null;
        if (!known.TryGetValue(dev, out var pre)) { uint n = 0; GetRawInputDeviceInfoW(dev, 0x20000005, null, ref n); pre = new byte[n]; fixed (byte* q = pre) if (n > 0) GetRawInputDeviceInfoW(dev, 0x20000005, q, ref n); known[dev] = pre; }
        if (pre.Length == 0) return null; uint len = *(uint*)(b + 24); var rep = b + 32; var h = new Heard { Pen = true };
        fixed (byte* q = pre) { var u = stackalloc ushort[32]; uint n = 32; if (HidP_GetUsages(0, 0x0D, 0, u, ref n, q, rep, len) < 0) return null; for (int i = 0; i < n; i++) { if (u[i] == 0x32) h.InRange = true; if (u[i] == 0x42) h.Down = h.InRange = true; }
            if (HidP_GetUsageValue(0, 1, 0, 0x30, out var x, q, rep, len) >= 0) h.X = (int)x; if (HidP_GetUsageValue(0, 1, 0, 0x31, out var y, q, rep, len) >= 0) h.Y = (int)y; }
        return h;
    }

    // A small ring as the pointer

    [StructLayout(LayoutKind.Sequential)] struct ICONINFO { public int Icon, X, Y; public IntPtr Mask, Colour; }
    [DllImport("user32")] static extern IntPtr CreateIconIndirect(ref ICONINFO i); [DllImport("gdi32")] static extern IntPtr CreateBitmap(int w, int h, uint p, uint b, IntPtr d);
    public static IntPtr RingCursor(float scale) {
        int n = (int)(24 * scale); var bmp = Dib(n, n, out var bits); using (var s = SkiaSharp.SKSurface.Create(new SkiaSharp.SKImageInfo(n, n, SkiaSharp.SKColorType.Bgra8888, SkiaSharp.SKAlphaType.Premul), bits, n * 4)) {
            var c = s.Canvas; c.Clear(); c.Scale(scale); using var p = new SkiaSharp.SKPaint { IsAntialias = true, Style = SkiaSharp.SKPaintStyle.Stroke, StrokeWidth = 3, Color = new(0, 0, 0, 150) }; c.DrawCircle(12, 12, 4.5f, p); p.StrokeWidth = 1.4f; p.Color = SkiaSharp.SKColors.White; c.DrawCircle(12, 12, 4.5f, p); s.Flush(); }
        var mask = CreateBitmap(n, n, 1, 1, IntPtr.Zero); var i = new ICONINFO { X = n / 2, Y = n / 2, Mask = mask, Colour = bmp }; var k = CreateIconIndirect(ref i); DeleteObject(bmp); DeleteObject(mask); return k;
    }

    /// A picture of part of the screen, with everything that shows on it.
    public static SkiaSharp.SKImage Shoot(RECT r) {
        int w = r.Width, h = r.Height; if (w < 1 || h < 1) return null; var bmp = Dib(w, h, out var bits); var screen = GetDC(IntPtr.Zero); var dc = CreateCompatibleDC(screen); var old = SelectObject(dc, bmp);
        BitBlt(dc, 0, 0, w, h, screen, r.Left, r.Top, 0x00CC0020); SelectObject(dc, old); DeleteDC(dc); ReleaseDC(IntPtr.Zero, screen);
        var i = SkiaSharp.SKImage.FromPixelCopy(new SkiaSharp.SKImageInfo(w, h, SkiaSharp.SKColorType.Bgra8888, SkiaSharp.SKAlphaType.Opaque), bits, w * 4); DeleteObject(bmp); return i;
    }
}
