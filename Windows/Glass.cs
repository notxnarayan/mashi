using System;
using System.Numerics;
using System.Runtime.InteropServices;
using Windows.UI.Composition;
using Windows.UI.Composition.Desktop;
using Windows.UI.ViewManagement;

namespace Mashi;

/// The blurred view of what lies behind a panel, cut to its shape. Windows does the blurring, so Mashi never sees the screen.
public sealed unsafe class Glass : IDisposable {
    [StructLayout(LayoutKind.Sequential)] struct Options { public int Size, Thread, Apartment; }
    [DllImport("coremessaging")] static extern int CreateDispatcherQueueController(Options o, out IntPtr c);
    static Compositor maker; static IntPtr queue; static UISettings ui; static bool failed;
    /// Whether Windows is set to show transparency and can.
    public static bool Force;
    public static bool On { get { if (Force) return !failed; if (failed) return false; try { ui ??= new UISettings(); return ui.AdvancedEffectsEnabled && Win32.RealGraphics; } catch { return false; } } }

    DesktopWindowTarget target; SpriteVisual pane;
    public static Glass Make(IntPtr window) {
        if (failed) return null;
        try {
            if (maker == null) { CreateDispatcherQueueController(new Options { Size = sizeof(Options), Thread = 2, Apartment = 0 }, out queue); maker = new Compositor(); }
            int yes = 1; Win32.DwmSetWindowAttribute(window, 17, ref yes, 4); Win32.Blur(window, 5, 0);
            var id = new Guid("29E691FA-4567-4DCA-B319-D0F207EB6807"); var own = ((WinRT.IWinRTObject)maker).NativeObject.ThisPtr; Marshal.ThrowExceptionForHR(Marshal.QueryInterface(own, in id, out var desk));
            IntPtr t; int r = ((delegate* unmanaged[Stdcall]<IntPtr, IntPtr, int, IntPtr*, int>)(*(void***)desk)[3])(desk, window, 1, &t); Marshal.Release(desk); Marshal.ThrowExceptionForHR(r);
            var g = new Glass { target = DesktopWindowTarget.FromAbi(t), pane = maker.CreateSpriteVisual() }; Marshal.Release(t); g.pane.Brush = maker.CreateHostBackdropBrush(); g.target.Root = g.pane; return g;
        } catch (Exception e) { failed = true; Program.Log(e); return null; }
    }
    public void Shape(float w, float h, float round, bool circle) {
        pane.Size = new(w, h); CompositionGeometry g;
        if (circle) { var e = maker.CreateEllipseGeometry(); e.Center = new(w / 2, h / 2); e.Radius = new(w / 2, h / 2); g = e; } else { var r = maker.CreateRoundedRectangleGeometry(); r.Size = new(w, h); r.CornerRadius = new(round, round); g = r; }
        pane.Clip = maker.CreateGeometricClip(g);
    }
    public void Dispose() { pane?.Dispose(); target?.Dispose(); }
}
