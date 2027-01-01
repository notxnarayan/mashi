#if SELFTEST
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using SkiaSharp;
using static Mashi.Win32;

namespace Mashi;

/// Draws, clicks and types like a person would, over a made-up page, and keeps pictures of it.
public static class Tests {
    static string folder; static readonly List<string> log = new(); static int bad; static Conductor C => Conductor.Me;
    static void Check(string n, bool ok, object got = null) { if (!ok) bad++; log.Add((ok ? "ok    " : "FAIL  ") + n + (got == null ? "" : "   [" + got + "]")); Save(); }
    static void Save() => File.WriteAllLines(Path.Combine(folder, "results.txt"), log);
    [StructLayout(LayoutKind.Sequential)] struct MI { public uint Type; int pad; public int X, Y; public uint Data, Flags, Time; public IntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] struct KI { public uint Type; int pad; public ushort Vk, Scan; public uint Flags, Time; public IntPtr Extra; ulong tail; }
    [DllImport("user32")] static extern IntPtr SendMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32", SetLastError = true)] static extern unsafe uint SendInput(uint n, void* p, int size);
    [DllImport("user32", SetLastError = true)] static extern IntPtr CreateSyntheticPointerDevice(int type, uint max, int feedback);
    [StructLayout(LayoutKind.Sequential)] unsafe struct PT { public int Type; int pad; public POINTER_PEN_INFO Pen; fixed byte rest[24]; }
    [DllImport("user32", SetLastError = true)] static extern unsafe bool InjectSyntheticPointerInput(IntPtr d, PT* p, uint n);
    static unsafe void Mouse(uint f) { var i = new MI { Flags = f }; SendInput(1, &i, 40); }
    static unsafe void K(ushort v, bool up) { var i = new KI { Type = 1, Vk = v, Flags = up ? 2u : 0 }; SendInput(1, &i, 40); }
    static async Task Key(ushort k, bool ctrl = false, bool alt = false, bool shift = false) { if (ctrl) K(0x11, false); if (alt) K(0x12, false); if (shift) K(0x10, false); K(k, false); await Task.Delay(60); K(k, true); if (shift) K(0x10, true); if (alt) K(0x12, true); if (ctrl) K(0x11, true); await Task.Delay(160); }
    static async Task Drag(IEnumerable<(double X, double Y)> p, int hold = 0) { bool f = true; foreach (var (x, y) in p) { SetCursorPos((int)x, (int)y); if (f) { await Task.Delay(40); Mouse(2); f = false; } await Task.Delay(9); } if (hold > 0) await Task.Delay(hold); Mouse(4); await Task.Delay(120); }
    static unsafe void Nudge(int d) { var i = new MI { X = d, Flags = 1 }; SendInput(1, &i, 40); }
    static async Task Click(double x, double y) { SetCursorPos((int)x, (int)y); Nudge(4); await Task.Delay(30); Nudge(-4); await Task.Delay(120); Mouse(2); await Task.Delay(50); Mouse(4); await Task.Delay(160); }
    static IntPtr pen;
    static unsafe bool Pen(double x, double y, double hard, uint flags) { PT p = default; p.Type = 3; p.Pen.I.Type = 3; p.Pen.I.Flags = flags; p.Pen.I.Pixel = new() { X = (int)x, Y = (int)y }; p.Pen.Mask = 1; p.Pen.Pressure = (uint)(hard * 1024); return InjectSyntheticPointerInput(pen, &p, 1); }
    static async Task<bool> PenStroke(IEnumerable<(double X, double Y, double P)> q) { bool f = true, ok = true; (double X, double Y, double P) l = default; foreach (var a in q) { l = a; if (f) { ok &= Pen(a.X, a.Y, 0, 0x2 | 0x20000); await Task.Delay(20); ok &= Pen(a.X, a.Y, a.P, 0x2 | 0x4 | 0x10000); f = false; } else ok &= Pen(a.X, a.Y, a.P, 0x2 | 0x4 | 0x20000); await Task.Delay(9); } Pen(l.X, l.Y, 0, 0x2 | 0x40000); await Task.Delay(20); Pen(l.X, l.Y, 0, 0x20000); await Task.Delay(120); return ok; }
    static int shots; static async Task Shot(string n) { await Task.Delay(320); var d = C.Home; using var i = Shoot(d.Area); using var e = i.Encode(SKEncodedImageFormat.Png, 90); File.WriteAllBytes(Path.Combine(folder, $"{++shots:00} {n}.png"), e.ToArray()); }
    static IEnumerable<(double, double)> Line(double x, double y, double x2, double y2, int n = 24) => Enumerable.Range(0, n + 1).Select(i => (x + (x2 - x) * i / n, y + (y2 - y) * i / n));
    static IEnumerable<(double, double)> Round(double x, double y, double r, int n = 50) => Enumerable.Range(0, n + 1).Select(i => (x + Math.Cos(i * 6.2 / n) * r * (1 + 0.05 * Math.Sin(i * 0.5)), y + Math.Sin(i * 6.2 / n) * r * 0.94));
    static (double X, double Y) Mid(FrameworkElement e) { var p = e.PointToScreen(new(e.ActualWidth / 2, e.ActualHeight / 2)); return (p.X, p.Y); }

    public static async void Run(string to) {
        folder = to; Directory.CreateDirectory(folder); try { await All(); } catch (Exception e) { Check("finished without stopping", false, e); } log.Add(bad == 0 ? "All good" : bad + " failed"); Save(); C.Quit(); Environment.Exit(bad == 0 ? 0 : 1);
    }
    /// A rough shape, held still, becomes a clean one drawn by the same pen.
    static async Task Tidy() {
        var s = App.S; var sh = C.Sheets[0]; var tool = s.Tool; bool snap = s.SnapShapes; sh.Page.Items.Clear(); sh.Rebuild();
        static IEnumerable<SKPoint> Along(params (double X, double Y)[] v) { for (int i = 1; i < v.Length; i++) for (int j = 0; j <= 24; j++) { double t = j / 24.0; yield return new((float)(v[i - 1].X + (v[i].X - v[i - 1].X) * t + Math.Sin(j * 0.9) * 1.2), (float)(v[i - 1].Y + (v[i].Y - v[i - 1].Y) * t + Math.Cos(j * 0.7) * 1.2)); } }
        async Task<Item> Rest(IEnumerable<SKPoint> p, bool tidy = true) { s.SnapShapes = tidy; int was = sh.Page.Items.Count; bool f = true; foreach (var q in p) { if (f) sh.Begin(q, 0.5f, true, false, false, 0); else sh.Move(q, 0.5f, 0); f = false; } if (tidy) await Task.Delay(620); sh.End(); return sh.Page.Items.Count == was + 1 ? sh.Page.Items[^1] : null; }
        static (double Ink, double Grain) Look(Item i) {
            var b = i.Bounds; using var m = new SKBitmap(new SKImageInfo((int)b.Width + 2, (int)b.Height + 2, SKColorType.Bgra8888, SKAlphaType.Premul)); using (var c = new SKCanvas(m)) { c.Clear(); c.Translate(-b.Left, -b.Top); i.Draw(c, b); }
            var v = m.Pixels.Select(p => p.Alpha / 255.0).Where(a => a > 0.02).ToList(); double e = v.Average(); return (e, Math.Sqrt(v.Average(a => (a - e) * (a - e))));
        }
        int row = 0; foreach (var k in new[] { PenKind.Pencil, PenKind.Brush, PenKind.Highlighter, PenKind.Pen }) {
            s.Tool = Tool.Of(k); double y = 130 + 140 * row++; IEnumerable<SKPoint> Ring(double x) => Round(x, y, 48).Select(q => new SKPoint((float)q.Item1, (float)q.Item2));
            var rough = await Rest(Ring(190), false); var all = new Dictionary<string, Item> { ["circle"] = await Rest(Ring(310)), ["box"] = await Rest(Along((390, y - 45), (510, y - 45), (510, y + 45), (390, y + 45), (390, y - 43))), ["triangle"] = await Rest(Along((560, y + 45), (680, y + 45), (620, y - 45), (562, y + 43))), ["line"] = await Rest(Along((720, y + 30), (840, y - 30))), ["arrow"] = await Rest(Along((870, y + 35), (985, y - 15), (950, y - 27), (980, y - 13), (963, y + 22))) };
            var odd = all.Where(x => x.Value == null || k == PenKind.Pen != (x.Value.Kind == ItemKind.Shape) || x.Value.Kind == ItemKind.Ink && (x.Value.Style.Texture != rough.Style.Texture || x.Value.Style.Nib != rough.Style.Nib || x.Value.Style.Opacity != rough.Style.Opacity || x.Value.S.Select(q => q.R).Distinct().Count() != 1)).Select(x => x.Key + (x.Value == null ? " missing" : " " + x.Value.Kind)).ToList();
            Check(k + ": clean shapes keep the pen", odd.Count == 0, string.Join(", ", odd)); if (all["circle"] == null) continue;
            var (i0, g0) = Look(rough); var (i1, g1) = Look(all["circle"]); Check(k + ": as strong and as grainy as the rough stroke", Math.Abs(i0 - i1) < 0.07 && Math.Abs(g0 - g1) < 0.06, $"{i1:0.00} {g1:0.00}, was {i0:0.00} {g0:0.00}");
        }
        await Shot("clean shapes"); s.Tool = tool; s.SnapShapes = snap; C.Tell();
    }
    static async Task All() {
        log.Add(Environment.OSVersion + " screen " + C.Home.Area.Width + "x" + C.Home.Area.Height + " at " + C.Home.Scale + ", card " + Card + ", glass " + Glass.On); int clicks = 0;
        var under = new Window { Title = "Lesson", WindowState = WindowState.Maximized, Background = new LinearGradientBrush(Color.FromRgb(246, 246, 242), Color.FromRgb(206, 222, 230), 35) }; var canvas = new Canvas(); under.Content = canvas; void Put(UIElement e, double x, double y) { Canvas.SetLeft(e, x); Canvas.SetTop(e, y); canvas.Children.Add(e); }
        Put(new TextBlock { Text = "Differentiation: the chain rule", FontSize = 30, FontFamily = new("Georgia"), FontWeight = FontWeights.Bold }, 120, 40); for (int i = 0; i < 9; i++) Put(new TextBlock { Text = "If y is a function of u, and u is a function of x, then dy/dx is the product of dy/du and du/dx.", FontSize = 17, FontFamily = new("Georgia") }, 120, 100 + i * 60); Put(new System.Windows.Shapes.Rectangle { Width = 260, Height = 190, Fill = new SolidColorBrush(Color.FromRgb(45, 110, 170)) }, 30, 260); Put(new System.Windows.Shapes.Ellipse { Width = 220, Height = 220, Fill = new SolidColorBrush(Color.FromRgb(214, 132, 48)) }, 560, 330);
        var b = new Button { Content = "Check answer", FontSize = 18, Width = 180, Height = 44 }; b.Click += (_, _) => clicks++; Put(b, 620, 40); under.Show(); under.Activate(); await Task.Delay(1500); for (int i = 0; i < 12 && (C.KeysOn.Count < 5 || GetForegroundWindow() != new WindowInteropHelper(under).Handle); i++) { await Key(0x1B); under.Activate(); SetForegroundWindow(new WindowInteropHelper(under).Handle); await Task.Delay(600); }
        double z = C.Home.Scale; double X(double v) => C.Home.Area.Left + v * z; double Y(double v) => C.Home.Area.Top + v * z; IEnumerable<(double, double)> At(IEnumerable<(double, double)> l) => l.Select(p => (X(p.Item1), Y(p.Item2))); Sheet sheet() => C.Active; int n() => sheet().Page.Items.Count; var s = App.S;

        Check("drawing is on", C.Drawing); Check("strip is there", C.Strip.Shown && C.Strip.Box.Width > 20, C.Strip.Box.Width + "x" + C.Strip.Box.Height); var keys = C.KeysOn.Count; Check("keys are taken", keys > 10 && C.TakenElsewhere.Count == 0, keys + " on, refused: " + string.Join(" ", C.TakenElsewhere)); await Shot("start");
        await Drag(At(Enumerable.Range(0, 60).Select(i => (320 + i * 4.0, 180 + Math.Sin(i * 0.3) * 22)))); Check("mouse draws", n() == 1, n());
        { IntPtr At2(double x, double y) => new(((int)(y * z) << 16) | ((int)(x * z) & 0xFFFF)); var h = sheet().Hwnd; SendMessageW(h, 0x201, new(1), At2(400, 300)); SendMessageW(h, 0x200, new(1), At2(430, 300)); SendMessageW(h, 0x202, IntPtr.Zero, At2(480, 300)); float end = sheet().Page.Items.Last().Bounds.Right; Check("a fast flick reaches where it was let go", n() == 2 && end > 475, end); await Key('Z'); await Task.Delay(100); }
        pen = CreateSyntheticPointerDevice(3, 1, 1); Check("test pen made", pen != IntPtr.Zero, Marshal.GetLastWin32Error());
        if (pen != IntPtr.Zero) { bool sent = await PenStroke(Enumerable.Range(0, 60).Select(i => (X(320 + i * 4.0), Y(250), 0.1 + 0.9 * i / 60))); Check("pen input accepted", sent, Marshal.GetLastWin32Error()); var k = sheet().Page.Items.LastOrDefault(); Check("pen draws", n() == 2, n()); if (n() == 2) { float thin = k.S[4].R, wide = k.S[^5].R; Check("pressure changes the width", wide > thin * 1.8f, $"{thin:0.00} to {wide:0.00}"); } Check("only the pen drew, not its mouse shadow", n() == 2, n()); Check("a found pen hands clicks back to the mouse", !s.MouseDraws && s.MouseChosen); s.MouseChosen = true; s.MouseDraws = true; await Task.Delay(1900); C.Route(); C.Tell(); }
        int before = n(); await Drag(At(Round(480, 400, 62)), 650); var last = sheet().Page.Items.LastOrDefault(); Check("rough circle held still becomes clean", n() == before + 1 && last?.Kind == ItemKind.Shape && last.Shape == ShapeKind.Ellipse, last?.Kind + " " + last?.Shape);
        await Key('E'); Check("E takes the eraser", s.Tool == Tool.Of(EraserKind.Precise), s.Tool.Id); await Drag(At(Line(420, 150, 420, 300))); await Key('P'); Check("P takes the pen", s.Tool == Tool.Of(PenKind.Pen), s.Tool.Id); await Shot("ink and eraser");
        await Key('Z'); Check("Z goes back", sheet().Page.CanRedo); await Key('Z', shift: true); Check("Shift Z goes on again", !sheet().Page.CanRedo);

        C.SetMore(true); await Task.Delay(200); await Key('H'); Check("H takes the highlighter", s.Tool == Tool.Of(PenKind.Highlighter), s.Tool.Id); await Drag(At(Line(130, 172, 560, 172, 40))); foreach (var (k, y) in new[] { ('N', 470.0), ('B', 520.0), ('G', 575.0) }) { await Key(k); await Drag(At(Enumerable.Range(0, 50).Select(i => (330 + i * 5.0, y + Math.Sin(i * 0.25) * 12)))); } await Key('A'); await Drag(At(Line(720, 420, 600, 300))); await Key('R'); await Drag(At(Line(620, 480, 760, 560))); await Shot("all pens");
        foreach (var f in new[] { "pens", "shapes", "erasers", "colour", "save" }) { C.StripTap(f); await Shot("panel " + f); Check(f + " panel is on the screen", C.Flyout != null && C.Flyout.Box.Bottom <= C.Home.Free.Bottom && C.Flyout.Box.Top >= C.Home.Free.Top, C.Flyout?.Box.Height); C.CloseFlyout(); await Task.Delay(200); }

        await Key('V'); await Drag(At(Round(480, 400, 100))); Check("lasso picks", sheet().Picked.Count > 0, sheet().Picked.Count); Check("bar beside the selection", C.Bar?.Shown == true); await Shot("lasso"); if (sheet().Frame != null) { var o = sheet().Frame.Center; await Drag(Line(C.Home.Area.Left + o.X * z, C.Home.Area.Top + o.Y * z, C.Home.Area.Left + (o.X + 90) * z, C.Home.Area.Top + (o.Y + 30) * z)); var q = sheet().Frame?.Center ?? default; Check("selection moves", Math.Abs(q.X - o.X - 90) < 4, q.X - o.X); await Key(0x2E); Check("Delete removes it", sheet().Picked.Count == 0); await Key('Z'); }

        await Key('Q'); await Task.Delay(500); Check("circle menu opens", C.RingOpen); if (C.RingOpen) { var r = C.RingNow; SetCursorPos(r.Center.X + (int)(r.Diameter / 2 * z * 0.7), r.Center.Y + 4); await Shot("circle menu"); Check("it points at the third thing", r.HotAt == 2, r.HotAt); Mouse(2); await Task.Delay(50); Mouse(4); await Task.Delay(200); Check("click chooses", !C.RingOpen && s.Tool == Tool.Of(ShapeKind.Arrow), s.Tool.Id); }
        await Key('P'); await Key(0xDC); await Task.Delay(300); Check("size dial opens", C.RingOpen); await Shot("dial"); await Key(0x1B); Check("Esc closes it", !C.RingOpen);
        await Key('L', shift: true); var beam = Drag(At(Enumerable.Range(0, 70).Select(i => (340 + i * 5.0, 330 + Math.Sin(i * 0.2) * 40)))); await Task.Delay(520); using (var i = Shoot(C.Home.Area)) using (var e = i.Encode(SKEncodedImageFormat.Png, 90)) File.WriteAllBytes(Path.Combine(folder, $"{++shots:00} laser.png"), e.ToArray()); await beam; C.Do(Act.Ruler); await Key('P'); await Shot("ruler"); C.Do(Act.Ruler);

        C.Write(sheet(), new(330, 620), null); await Task.Delay(300); Check("text box has the keyboard", C.WritingBox?.IsKeyboardFocused == true); foreach (char c in "HELLO") await Key(c); Check("typing goes into it", C.WritingBox?.Text.ToUpper() == "HELLO", C.WritingBox?.Text); before = n(); C.CommitWriting(); Check("text lands on the page", n() == before + 1 && sheet().Page.Items[^1].Kind == ItemKind.Text); under.Activate(); await Task.Delay(300);

        var (bx, by) = Mid(b); await Click(bx, by); Check("while drawing, the page is not clicked", clicks == 0, clicks); await Key('M', true, true); Check("pointer on", C.Pointing); await Click(bx, by); Check("pointer clicks the page", clicks == 1, clicks); await Shot("pointer"); await Key('M', true, true); Check("pointer off", !C.Pointing);
        before = n(); s.MouseDraws = false; C.Route(); await Click(bx, by); Check("with a pen set up, the mouse clicks the page", clicks == 2 && n() == before, clicks); C.PenHere(false, 0, false); if (pen != IntPtr.Zero) { await PenStroke(Enumerable.Range(0, 40).Select(i => (X(560 + i * 4.0), Y(620), 0.6))); Check("and the pen still draws", n() == before + 1, n() - before); } await Task.Delay(2200); Check("the pen's turn ends", !C.PenNear); await Click(bx, by); Check("then the mouse clicks again", clicks == 3, clicks); s.MouseDraws = true; C.Route();

        before = n(); await Key('D', true, true); Check("Ctrl Alt D stops", !C.Drawing); await Shot("off"); await Key('D', true, true); Check("and starts again with everything there", C.Drawing && n() == before); C.Do(Act.HideInk); await Shot("hidden"); C.Do(Act.HideInk);
        await Key('K'); Check("board opens", C.BoardOn && C.Pane != null); await Task.Delay(300); var a = C.Pane.Area; await Drag(Line(a.Left + 60 * z, a.Top + 90 * z, a.Left + 260 * z, a.Top + 150 * z)); Check("the board takes ink", C.Pane.Page.Items.Count == 1, C.Pane.Page.Items.Count); await Shot("board"); await Drag(Line(a.Left + a.Width / 2, a.Top + 12 * z, a.Left + a.Width / 2 - 80, a.Top + 40 * z)); Check("the board moves like a window", C.Pane.Area.Left < a.Left - 40, C.Pane.Area.Left - a.Left); a = C.Pane.Area; await Drag(Line(a.Right - 4, a.Bottom - 4, a.Right - 90, a.Bottom - 70)); Check("and changes size", C.Pane.Area.Width < a.Width - 50, C.Pane.Area.Width - a.Width);
        C.Do(Act.PageNew); Check("new page", C.PageCount == 2 && C.PageAt == 1, C.PageCount); C.ToggleTray(); await Shot("all pages"); C.ToggleTray(); C.Do(Act.PageBack); C.StripTap("board"); await Shot("panel board"); C.CloseFlyout(); C.Do(Act.BoardSize); Check("board fills the screen", C.BoardFull); C.SavePdf(); await Shot("full board"); C.Do(Act.Board); Check("board closes", !C.BoardOn);
        C.SavePicture(false); C.SavePicture(true); await Task.Delay(300); var desk = new DirectoryInfo(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)).GetFiles("Mashi *"); Check("pictures and PDF saved", desk.Count(f => f.Extension == ".png") == 2 && desk.Count(f => f.Extension == ".pdf") == 1, string.Join(", ", desk.Select(f => f.Length))); foreach (var f in desk) f.CopyTo(Path.Combine(folder, "saved " + f.Name), true);

        foreach (var t in SettingsWindow.Tabs) { C.OpenSettings(t); await Shot("settings " + t); } Check("typing is free while Settings is open", C.KeysOn.Count == 1, C.KeysOn.Count); C.Settings.Take("Pen.Brush", new('Y')); Check("a new key is kept", s.Keys["Pen.Brush"].Key == 'Y'); C.Settings.Take("Pen.Brush", new('B')); C.Settings.Close(); await Task.Delay(300); Glass.Force = true; s.HubLook.Dark = 0.3; C.Tell(); C.StripTap("pens"); await Shot("glass"); C.CloseFlyout(); s.HubLook.Dark = 0.62; Glass.Force = false; C.Tell(); under.Activate(); await Task.Delay(300);
        C.Welcome(); await Shot("welcome"); C.StartTour(); await Shot("tutorial"); await Drag(At(Enumerable.Range(0, 30).Select(i => (330 + i * 5.0, 660 + Math.Sin(i * 0.6) * 12)))); Check("tutorial sees writing", Tour.Step == 2, Tour.Step); await Drag(At(Round(700, 620, 45)), 650); Check("tutorial sees the circle", Tour.Step == 3, Tour.Step); await Key('D', true, true); await Key('D', true, true); Check("tutorial finishes", Tour.Step == 5, Tour.Step); C.CloseHelp();
        foreach (var l in new[] { LookStyle.Clear, LookStyle.Plain }) { s.HubLook.Style = l; C.Tell(); C.StripTap("pens"); await Shot("look " + l); C.CloseFlyout(); } s.HubLook.Style = LookStyle.Thick; C.Tell(); s.Simple = false; C.SetMore(false); await Shot("full strip"); s.Simple = true; C.SetMore(false);

        await Tidy();
        // A page with a great deal on it still keeps up.
        var rnd = new Random(4); for (int i = 0; i < 400; i++) { var bld = new StrokeBuilder(new() { Color = 0x2F62C9 }, 4, 0.5, 0, 0.3); float x = rnd.Next(300, 900), y = rnd.Next(80, 660); for (int j = 0; j < 60; j++) bld.Add(new(x += rnd.Next(-3, 5), y += rnd.Next(-4, 5)), 0.6f); bld.Finish(); sheet().Page.Items.Add(Item.OfInk(bld.Style, bld.Samples)); } sheet().Rebuild(); sheet().Begin(new(330, 300), 0.6f, false, false, false, 0); var w = Stopwatch.StartNew(); double worst = 0; for (int i = 0; i < 300; i++) { double t = w.Elapsed.TotalMilliseconds; sheet().Move(new(330 + i * 1.5f, 300 + MathF.Sin(i * 0.1f) * 60), 0.6f, 0); worst = Math.Max(worst, w.Elapsed.TotalMilliseconds - t); } sheet().End(); double each = w.Elapsed.TotalMilliseconds / 300; Check("quick on a full page", each < 8, $"{each:0.00} ms each, worst {worst:0.0}");
        int items = n(); var bytes = typeof(Conductor).GetMethod("SaveNow", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance); bytes.Invoke(C, null); var back = Session.Read(); var got = back.Screens.Values.Max(v => v.Glass.Items.Count); Check("drawings come back from disk", got == items && back.Board.Count == 2, $"{got} of {items}"); Check("no errors were written", !File.Exists(Path.Combine(Settings.Folder, "problems.txt"))); if (File.Exists(Path.Combine(Settings.Folder, "problems.txt"))) log.Add(File.ReadAllText(Path.Combine(Settings.Folder, "problems.txt")));
    }
}
#endif
