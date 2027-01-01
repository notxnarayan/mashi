using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;
using static Mashi.Win32;
using Brush = System.Windows.Media.Brush;
using Color = System.Windows.Media.Color;
using FontFamily = System.Windows.Media.FontFamily;
using Path = System.Windows.Shapes.Path;
using Point = System.Windows.Point;
using Size = System.Windows.Size;
using Cursors = System.Windows.Input.Cursors;
using Orientation = System.Windows.Controls.Orientation;
using HorizontalAlignment = System.Windows.HorizontalAlignment;
using MouseEventArgs = System.Windows.Input.MouseEventArgs;

namespace Mashi;

/// Near black, with the logo's blue kept for what is chosen and for the sliders. Everything else is neutral, so glass can show through it.
public static class Tone {
    static SolidColorBrush B(byte r, byte g, byte b, double a = 1) { var x = new SolidColorBrush(Color.FromArgb((byte)(a * 255), r, g, b)); x.Freeze(); return x; }
    public static readonly Color Night = Color.FromRgb(0x0B, 0x0D, 0x0F);
    public static readonly Brush Text = B(240, 240, 240), Soft = B(179, 184, 188), Line = B(255, 255, 255, 0.11), Lift = B(0x3C, 0x62, 0x75, 0.62), Steel = B(0x3C, 0x62, 0x75, 0.9), Sky = B(0x94, 0xB3, 0xC1), Faint = B(255, 255, 255, 0.065), Edge = B(255, 255, 255, 0.13), Hover = B(255, 255, 255, 0.1), Track = B(255, 255, 255, 0.16), White = B(255, 255, 255), Clear = B(0, 0, 0, 0.004);
    public static Brush Of(uint c, double a = 1) => B((byte)(c >> 16), (byte)(c >> 8), (byte)c, a);
    public static readonly FontFamily Face = new(new Uri("pack://application:,,,/"), "./Assets/#Baloo Chettan 2, Segoe UI");
}

/// Every icon, drawn for Mashi on a 24 by 24 square.
public static class Icons {
    static readonly Dictionary<string, string> all = new() {
        ["Pen.Pen"] = "M12 3 L7.6 12.4 L9.6 17.5 H14.4 L16.4 12.4 Z M12 3 V11.5 M9.8 20.8 H14.2", ["Pen.Pencil"] = "M4 20 L5.1 15.4 L16 4.5 A1.8 1.8 0 0 1 18.6 4.5 L19.5 5.4 A1.8 1.8 0 0 1 19.5 8 L8.6 18.9 Z M14 6.5 L17.5 10",
        ["Pen.Brush"] = "M20 4 C15 5.5 11.2 9.3 9.6 12.6 L11.6 14.5 C15 12.8 18.6 9 20 4 Z M8.6 13.8 C6.2 13.8 5.6 16 5.6 17.5 C5.6 19 4.2 19.8 3.2 19.8 C6 21.4 10.8 20.8 10.8 16.3", ["Pen.Airbrush"] = "M5 12 H5.01 M9 8.6 H9.01 M9 15.4 H9.01 M13 5.6 H13.01 M13 10.2 H13.01 M13 14.4 H13.01 M13 18.6 H13.01 M17.5 7.8 H17.51 M17.5 12.2 H17.51 M17.5 16.6 H17.51",
        ["Pen.Highlighter"] = "M9 13.6 L16.2 4.4 L20 7.4 L12.8 16.6 Z M9 13.6 L7.6 17.2 L9.2 18.5 L12.8 16.6 M4 21 H14", ["Pen.Fading"] = "M12 4 A8 8 0 1 1 4.8 8.4 M12 8 V12.4 L15 14.4 M4.6 4.2 V8.4 H8.8",
        ["Shape.Line"] = "M5 19 L19 5", ["Shape.Arrow"] = "M6 18 L18 6 M9 6 H18 V15", ["Shape.DoubleArrow"] = "M3 12 H21 M7 8 L3 12 L7 16 M17 8 L21 12 L17 16", ["Shape.Rectangle"] = "M4 6 H20 V18 H4 Z", ["Shape.Ellipse"] = "M3 12 A9 6.6 0 1 0 21 12 A9 6.6 0 1 0 3 12 Z", ["Shape.Triangle"] = "M12 5 L20.4 19 H3.6 Z", ["Shape.Diamond"] = "M12 3.5 L20.5 12 L12 20.5 L3.5 12 Z", ["Shape.Star"] = "M12 3.5 L14.6 9 L20.6 9.8 L16.2 14 L17.3 20 L12 17 L6.7 20 L7.8 14 L3.4 9.8 L9.4 9 Z",
        ["Eraser.Precise"] = "M8.6 19.5 L4 15 A1.6 1.6 0 0 1 4 12.7 L12.7 4 A1.6 1.6 0 0 1 15 4 L20 9 A1.6 1.6 0 0 1 20 11.3 L11.8 19.5 Z M8.3 8.5 L15.6 15.7 M11.8 19.5 H20", ["Eraser.Soft"] = "M12 4 H12.01 M17.6 6.4 H17.61 M20 12 H20.01 M17.6 17.6 H17.61 M12 20 H12.01 M6.4 17.6 H6.41 M4 12 H4.01 M6.4 6.4 H6.41", ["Eraser.Stroke"] = "M3.6 16 C6.5 4 10 5.5 9 12 C8 18.4 12 18.4 14 11 C15.5 6 18 8 17 12 C16.3 15.2 18.4 16 20.4 13.6", ["Eraser.Area"] = "M4 8 V4 H8 M16 4 H20 V8 M20 16 V20 H16 M8 20 H4 V16 M9 9 L15 15 M15 9 L9 15",
        ["Lasso"] = "M12 4 C7 4 3.5 6.5 3.5 10 C3.5 13.5 7 16 12 16 C17 16 20.5 13.5 20.5 10 C20.5 6.5 17 4 12 4 Z M8 15.2 C6.4 16 6.5 18 8 18.3 C9.6 18.6 10.2 17 9 15.8 M8 18.3 C8 20 7 21 5.4 21", ["Text"] = "M5 7.5 V5 H19 V7.5 M12 5 V19 M9.5 19 H14.5", ["Laser"] = "M12 9.5 A2.5 2.5 0 1 0 12.01 9.5 M12 3 V5.5 M12 18.5 V21 M3 12 H5.5 M18.5 12 H21 M5.6 5.6 L7.4 7.4 M16.6 16.6 L18.4 18.4 M5.6 18.4 L7.4 16.6 M16.6 7.4 L18.4 5.6",
        ["Point"] = "M6 3.5 L18.6 13.8 L12.6 14.5 L15.7 20.5 L13 21.8 L9.9 15.8 L6 19.6 Z", ["More"] = "M6 12 H6.01 M12 12 H12.01 M18 12 H18.01", ["Undo"] = "M8 5 L4 9 L8 13 M4 9 H14 A5.5 5.5 0 0 1 14 20 H10", ["Redo"] = "M16 5 L20 9 L16 13 M20 9 H10 A5.5 5.5 0 0 0 10 20 H14", ["Clear"] = "M5 7 H19 M9.5 7 V4.5 H14.5 V7 M7 7 L8 20 H16 L17 7 M10.5 10.5 V16.5 M13.5 10.5 V16.5",
        ["Board"] = "M6 3.5 H14 L18.5 8 V20.5 H6 Z M14 3.5 V8 H18.5", ["Save"] = "M12 4 V14.5 M8 10.5 L12 14.5 L16 10.5 M5 15.5 V19.5 H19 V15.5", ["Settings"] = "M4 7 H7 M11 7 H20 M4 12 H13 M17 12 H20 M4 17 H6 M10 17 H20 M9 5 V9 M15 10 V14 M8 15 V19", ["Quit"] = "M6 6 L18 18 M18 6 L6 18", ["SizeUp"] = "M12 5 V19 M5 12 H19", ["SizeDown"] = "M5 12 H19", ["EraserUp"] = "M7 20 L3.5 16.5 L12 8 L17 13 L10 20 Z M10 20 H16 M18 3 V9 M15 6 H21", ["EraserDown"] = "M7 20 L3.5 16.5 L12 8 L17 13 L10 20 Z M10 20 H16 M15 6 H21",
        ["Dial"] = "M12 4 A8 8 0 1 0 12.01 4 M12 12 L16 7.6", ["EraserDial"] = "M12 4 A8 8 0 1 0 12.01 4 M8 12 H16", ["HideInk"] = "M3 12 C6 6.5 9 5.5 12 5.5 C15 5.5 18 6.5 21 12 C18 17.5 15 18.5 12 18.5 C9 18.5 6 17.5 3 12 Z M12 9 A3 3 0 1 0 12.01 9", ["Ruler"] = "M3.5 15.5 L15.5 3.5 L20.5 8.5 L8.5 20.5 Z M7 12 L9 14 M10 9 L12.5 11.5 M13 6 L15 8", ["Shot"] = "M4 8 H8 L9.5 5.5 H14.5 L16 8 H20 V19 H4 Z M12 10 A3.3 3.3 0 1 0 12.01 10", ["Copy"] = "M9 9 H20 V20 H9 Z M15 9 V4 H4 V15 H9", ["Paste"] = "M8 5 H5 V20.5 H19 V5 H16 M8 3.5 H16 V7 H8 Z",
        ["Duplicate"] = "M8 8 H20 V20 H8 Z M14 11 V17 M11 14 H17 M16 8 V4 H4 V16 H8", ["Discard"] = "M5 7 H19 M9.5 7 V4.5 H14.5 V7 M7 7 L8 20 H16 L17 7", ["LetGo"] = "M12 4 A8 8 0 1 0 12.01 4 M9 9 L15 15 M15 9 L9 15", ["Flip"] = "M12 4 V20 M9 7 L4 17 H9 Z M15 7 L20 17 H15 Z", ["PageBack"] = "M15 5 L8 12 L15 19", ["PageNext"] = "M9 5 L16 12 L9 19", ["PageNew"] = "M6 3.5 H14 L18.5 8 V20.5 H6 Z M12.2 10 V17 M8.7 13.5 H15.7", ["PageDrop"] = "M6 3.5 H14 L18.5 8 V20.5 H6 Z M8.7 13.5 H15.7",
        ["Hand"] = "M8 12.5 V6.6 A1.4 1.4 0 0 1 10.8 6.6 V11 M10.8 6.6 V5 A1.4 1.4 0 0 1 13.6 5 V11 M13.6 6.2 A1.4 1.4 0 0 1 16.4 6.2 V11.4 M16.4 8.4 A1.4 1.4 0 0 1 19.2 8.4 V14 C19.2 18 17 20.5 13.5 20.5 C10.5 20.5 9.2 19.4 8 17.5 L5 13.6 A1.5 1.5 0 0 1 7.3 11.7 L8 12.5", ["ZoomIn"] = "M10.5 4 A6.5 6.5 0 1 0 10.51 4 M15.4 15.4 L20 20 M10.5 7.7 V13.3 M7.7 10.5 H13.3", ["ZoomOut"] = "M10.5 4 A6.5 6.5 0 1 0 10.51 4 M15.4 15.4 L20 20 M7.7 10.5 H13.3", ["ZoomFit"] = "M10.5 4 A6.5 6.5 0 1 0 10.51 4 M15.4 15.4 L20 20 M9.3 8.6 L10.7 7.8 V13.2", ["Pdf"] = "M6 3.5 H14 L18.5 8 V20.5 H6 Z M9 12 H15.5 M9 15 H15.5 M9 18 H13", ["Overview"] = "M4 4 H10.4 V10.4 H4 Z M13.6 4 H20 V10.4 H13.6 Z M4 13.6 H10.4 V20 H4 Z M13.6 13.6 H20 V20 H13.6 Z", ["BoardSize"] = "M14 4 H20 V10 M20 4 L13.5 10.5 M10 20 H4 V14 M4 20 L10.5 13.5", ["Toggle"] = "M12 3.5 V11 M7.5 6.6 A7.5 7.5 0 1 0 16.5 6.6",
        ["Keys"] = "M3 7 H21 V17.5 H3 Z M6.5 10.4 H6.51 M10 10.4 H10.01 M13.5 10.4 H13.51 M17 10.4 H17.01 M8 14 H16", ["Rings"] = "M12 3.6 A2.6 2.6 0 1 0 12.01 3.6 M12 15.2 A2.6 2.6 0 1 0 12.01 15.2 M6.2 9.4 A2.6 2.6 0 1 0 6.21 9.4 M17.8 9.4 A2.6 2.6 0 1 0 17.81 9.4", ["Extras"] = "M12 4 L13.8 10.2 L20 12 L13.8 13.8 L12 20 L10.2 13.8 L4 12 L10.2 10.2 Z", ["Shortcuts"] = "M4 5 H20 V19 H4 Z M8 15 L12 8 L16 15 M9.4 12.7 H14.6", ["Search"] = "M10.5 4 A6.5 6.5 0 1 0 10.51 4 M15.4 15.4 L20 20", ["Down"] = "M6 9.5 L12 15.5 L18 9.5", ["Study"] = "M12 6.5 C9.5 4.8 6.5 4.6 3.5 5.2 V18.4 C6.5 17.8 9.5 18 12 19.6 C14.5 18 17.5 17.8 20.5 18.4 V5.2 C17.5 4.6 14.5 4.8 12 6.5 Z M12 6.5 V19.6", ["Teaching"] = "M3.5 4.5 H20.5 V15.5 H3.5 Z M12 15.5 V20.5 M8 20.5 H16 M7.5 11.5 L10.5 8.5 L13 10.5 L16.5 7.5" };
    public static Geometry Shape(string n) => Geometry.Parse(all.TryGetValue(n.StartsWith("Saved.") ? "Pen." + (App.S.Saved.Find(p => p.Id == n[6..])?.Kind ?? PenKind.Pen) : n.StartsWith("Ring.") ? "Rings" : n == "Drawing" ? "Pen.Brush" : n, out var g) ? g : all["Rings"]);
    public static bool Has(string n) => all.ContainsKey(n);
    public static FrameworkElement Of(string n, double size, Brush b = null) {
        if (n.StartsWith("Colour.")) { int i = int.Parse(n[7..]); return new Ellipse { Width = size * 1.15, Height = size * 1.15, Fill = Tone.Of(App.S.Palette[i]), Stroke = Tone.Edge, StrokeThickness = 1 }; }
        bool dots = n is "More" or "Pen.Airbrush" or "Eraser.Soft"; var p = new Path { Data = Shape(n), Stroke = b ?? Tone.Soft, StrokeThickness = dots ? 2.6 : 1.55, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round, Width = 24, Height = 24 };
        return new Viewbox { Width = size * 1.28, Height = size * 1.28, Child = p, IsHitTestVisible = false };
    }
    public static void Ink(FrameworkElement icon, Brush b) { if (icon is Viewbox { Child: Path p }) p.Stroke = b; }
}

/// The surface everything lies on. Plain is dark with a fine edge. The glass looks lie over a blurred view of what is behind, with light along the rim.
public class Plate : FrameworkElement {
    public Func<Look> Look = () => App.S.HubLook; public double Round = 20, Pad = Panel.Room; public Func<Size, Geometry> Form;
    protected override void OnRender(DrawingContext d) {
        var l = Look(); double w = ActualWidth, h = ActualHeight; if (w < 2 * Pad + 2 || h < 2 * Pad + 2) return; var r = new Rect(Pad, Pad, w - 2 * Pad, h - 2 * Pad); double k = Math.Min(Round, Math.Min(r.Width, r.Height) / 2);
        Geometry G(double less) { if (Form != null) return Form(new Size(w, h)); var q = r; q.Inflate(-less, -less); return new RectangleGeometry(q, Math.Max(0, k - less), Math.Max(0, k - less)); }
        for (int i = 7; i >= 1; i--) { var s = new Pen(new SolidColorBrush(Color.FromArgb((byte)(13 - i), 0, 0, 0)), i * 3.4); if (Form != null) d.DrawGeometry(null, s, G(0)); else { var q = r; q.Offset(0, 2.5); d.DrawRoundedRectangle(null, s, q, k, k); } }
        bool glass = l.Style != LookStyle.Plain; d.DrawGeometry(new SolidColorBrush(Color.FromArgb((byte)((Glass.On || l.Style == LookStyle.Plain ? l.Opacity : Math.Max(0.96, l.Opacity)) * 255), Tone.Night.R, Tone.Night.G, Tone.Night.B)), null, G(0));
        if (!glass) { d.DrawGeometry(null, new Pen(new SolidColorBrush(Color.FromArgb(42, 255, 255, 255)), 1), G(0.5)); return; }
        bool thick = l.Style == LookStyle.Thick;
        // Light falls in from the upper left, runs round the rim and gathers again at the lower right.
        var shine = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(0, 1), MappingMode = BrushMappingMode.RelativeToBoundingBox }; shine.GradientStops.Add(new(Color.FromArgb((byte)(thick ? 34 : 20), 255, 255, 255), 0)); shine.GradientStops.Add(new(Color.FromArgb(5, 255, 255, 255), Math.Min(0.5, 46 / r.Height))); shine.GradientStops.Add(new(Color.FromArgb(0, 255, 255, 255), 0.75)); shine.GradientStops.Add(new(Color.FromArgb((byte)(thick ? 14 : 8), 255, 255, 255), 1)); d.DrawGeometry(shine, null, G(0));
        LinearGradientBrush Rim(byte a, byte b, byte c) { var g = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(1, 1) }; g.GradientStops.Add(new(Color.FromArgb(a, 255, 255, 255), 0)); g.GradientStops.Add(new(Color.FromArgb(b, 255, 255, 255), 0.35)); g.GradientStops.Add(new(Color.FromArgb(b, 255, 255, 255), 0.65)); g.GradientStops.Add(new(Color.FromArgb(c, 255, 255, 255), 1)); return g; }
        if (thick) { d.DrawGeometry(null, new Pen(Rim(40, 9, 30), 5), G(3)); d.DrawGeometry(null, new Pen(Rim(52, 14, 40), 2.4), G(2)); }
        d.DrawGeometry(null, new Pen(Rim(190, 58, 140), 1.1), G(0.6)); d.DrawGeometry(null, new Pen(new SolidColorBrush(Color.FromArgb(70, 0, 0, 0)), 0.8), G(-0.4));
    }
}

/// A floating piece of Mashi. It never takes the keyboard from the app you are in.
public class Panel : Window {
    public const double Room = 22; public readonly Plate Plate = new(); public readonly Grid Body = new(); readonly List<Action> live = new(); IntPtr back, hwnd; WndProc backProc; public Func<Size, Point?> Spot; bool typing; public bool Shown; public bool Circle; Glass glass; public Display On;
    public Panel(UIElement content, double round, bool typing = false) {
        this.typing = typing; WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = System.Windows.Media.Brushes.Transparent; ShowInTaskbar = false; Topmost = true; ResizeMode = ResizeMode.NoResize; ShowActivated = typing; SizeToContent = SizeToContent.WidthAndHeight; Title = "Mashi"; UseLayoutRounding = true;
        FontFamily = Tone.Face; Foreground = Tone.Text; FontSize = 13; Opacity = 0; WindowStartupLocation = WindowStartupLocation.Manual; Left = Top = -4000; Stylus.SetIsPressAndHoldEnabled(this, false); Stylus.SetIsFlicksEnabled(this, false); Stylus.SetIsTapFeedbackEnabled(this, false);
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Ideal); Plate.Round = round; var g = new Grid(); g.Children.Add(Plate); Body.Margin = new(Room); if (content != null) Body.Children.Add(content); g.Children.Add(Body); Content = g;
        SourceInitialized += (_, _) => { hwnd = new WindowInteropHelper(this).Handle; SetEx(hwnd, ExTool | (typing ? 0 : ExNoActivate) | (IsHitTestVisible ? 0 : ExTransparent), true); HwndSource.FromHwnd(hwnd).AddHook(Hook); };
        SizeChanged += (_, _) => Place(); Closed += (_, _) => { Conductor.Me.Refresh -= Renew; glass?.Dispose(); glass = null; if (back != IntPtr.Zero) DestroyWindow(back); back = IntPtr.Zero; }; Conductor.Me.Refresh += Renew;
    }
    IntPtr Hook(IntPtr h, int m, IntPtr w, IntPtr l, ref bool done) { if ((m == 0x21 || m == 0x24B) && !typing) { done = true; return new(3); } if (m == 0x47 || m == 0x2E0) Dispatcher.BeginInvoke(DispatcherPriority.Render, new Action(Glass)); return IntPtr.Zero; }
    public IntPtr Hwnd => hwnd;
    /// Something to do now and after every change.
    public void Live(Action a) { live.Add(a); a(); }
    protected int LiveCount => live.Count; protected void RunFirst(int n) { for (int i = 0; i < n && i < live.Count; i++) live[i](); } protected void TrimLive(int n) { if (live.Count > n) live.RemoveRange(n, live.Count - n); }
    public void Raise() { if (Shown && hwnd != IntPtr.Zero) { SetWindowPos(hwnd, TopMost, 0, 0, 0, 0, NoMove | NoSize | NoAct); Glass(); } }
    void Renew() { if (!Shown) return; foreach (var a in live.ToArray()) a(); Plate.InvalidateVisual(); Glass(); }
    public void Rebuild(UIElement content) { live.Clear(); Body.Children.Clear(); Body.Children.Add(content); }
    public float Scale => On?.Scale ?? Conductor.Me.Home?.Scale ?? 1;
    /// Measured in real pixels, so it lands right on screens of any sharpness. Spot gives the corner of the plate itself.
    public void Place() {
        if (hwnd == IntPtr.Zero || Spot == null || ActualWidth < 1) return; float z = Scale; var p = Spot(new((ActualWidth - 2 * Room) * z, (ActualHeight - 2 * Room) * z)); if (p is not Point q) return; SetWindowPos(hwnd, IntPtr.Zero, (int)Math.Round(q.X - Room * z), (int)Math.Round(q.Y - Room * z), 0, 0, NoSize | NoZ | NoAct); Glass();
    }
    public void Appear(bool slide = true) {
        if (!Shown) { Shown = true; Show(); UpdateLayout(); Place(); SetWindowPos(hwnd, TopMost, 0, 0, 0, 0, NoMove | NoSize | NoAct); foreach (var a in live) a(); } Glass(); BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(150)));
    }
    public void Vanish(bool close = true) { if (!Shown) { if (close) Close(); return; } Shown = false; Glass(); var a = new DoubleAnimation(0, TimeSpan.FromMilliseconds(120)); a.Completed += (_, _) => { if (Shown) return; if (close) Close(); else Hide(); }; BeginAnimation(OpacityProperty, a); }
    public void Veil(bool on) { if (!Shown) return; BeginAnimation(OpacityProperty, null); Opacity = on ? 0 : 1; if (back != IntPtr.Zero) ShowWindow(back, on ? 0 : 4); if (!on) Glass(); UpdateLayout(); }
    string madeFor = "";
    void Glass() {
        if (hwnd == IntPtr.Zero) return; var l = Plate.Look(); bool want = Shown && l.Style != LookStyle.Plain && ActualWidth > 1 && Mashi.Glass.On; if (!want) { if (back != IntPtr.Zero) ShowWindow(back, 0); return; }
        if (back == IntPtr.Zero) { backProc = (h, m, w, lp) => m == 0x84 ? new(-1) : m == 0x14 ? new(1) : DefWindowProcW(h, m, w, lp); back = Create("MashiGlass", backProc, ExTool | ExNoActivate | ExTop | ExTransparent | 0x200000, -3000, -3000, 10, 10); glass = Mashi.Glass.Make(back); } if (glass == null) { ShowWindow(back, 0); return; }
        if (!GetWindowRect(hwnd, out var r)) return; float z = (float)(r.Width / Math.Max(1, ActualWidth)); int e = (int)Math.Round(Room * z) + 1, w = r.Width - 2 * e, hh = r.Height - 2 * e; if (w < 4 || hh < 4) return; string key = $"{w} {hh} {l.Style} {Plate.Round}";
        if (key != madeFor) { madeFor = key; glass.Shape(w, hh, (float)Math.Min(Plate.Round * z, Math.Min(w, hh) / 2.0), Circle); }
        SetWindowPos(back, hwnd, r.Left + e, r.Top + e, w, hh, NoAct | (IsWindowVisible(back) ? 0 : Win32.Show));
    }
    public RECT Box { get { GetWindowRect(hwnd, out var r); int e = (int)(Room * Scale); r.Left += e; r.Top += e; r.Right -= e; r.Bottom -= e; return r; } }
    public IntPtr BackHwnd => back;
}

/// The small parts that panels are made of.
public static class Ui {
    /// A thin scroll bar that suits the dark panels.
    public static ResourceDictionary Slim => (ResourceDictionary)System.Windows.Markup.XamlReader.Parse("""
        <ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Style TargetType="ScrollBar"><Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/><Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar"><Grid Background="Transparent"><Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
              <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="3" Margin="2,1" Background="#3DFFFFFF"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
            </Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
        </ResourceDictionary>
        """);
    public static TextBlock Text(string s, double size = 13, Brush b = null, FontWeight? w = null) => new() { Text = s, FontSize = size, Foreground = b ?? Tone.Text, FontFamily = Tone.Face, FontWeight = w ?? FontWeights.Medium, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
    public static TextBlock Note(string s, double width = 0) { var t = Text(s, 12, Tone.Soft); t.TextWrapping = TextWrapping.Wrap; t.TextTrimming = TextTrimming.None; if (width > 0) t.MaxWidth = width; t.HorizontalAlignment = HorizontalAlignment.Left; return t; }
    public static StackPanel Col(double gap, params UIElement[] c) => Stack(Orientation.Vertical, gap, c); public static StackPanel Row(double gap, params UIElement[] c) => Stack(Orientation.Horizontal, gap, c);
    static StackPanel Stack(Orientation o, double gap, UIElement[] c) { var s = new StackPanel { Orientation = o }; bool first = true; foreach (var e in c) { if (e == null) continue; if (!first && e is FrameworkElement f) { var m = f.Margin; f.Margin = o == Orientation.Vertical ? new(m.Left, m.Top + gap, m.Right, m.Bottom) : new(m.Left + gap, m.Top, m.Right, m.Bottom); } first = false; s.Children.Add(e); } return s; }
    public static DockPanel Ends(UIElement left, UIElement right) { var d = new DockPanel { LastChildFill = true }; DockPanel.SetDock(right, Dock.Right); d.Children.Add(right); d.Children.Add(left); return d; }
    public static Border Rule(double w = double.NaN) => new() { Height = 1, Width = w, Background = Tone.Line, HorizontalAlignment = double.IsNaN(w) ? HorizontalAlignment.Stretch : HorizontalAlignment.Center };
    /// Anything that can be pressed. It answers on the press itself with a small dip.
    public static Border Press(UIElement inside, Action go, double round = 10, Func<bool> on = null, Panel live = null, Brush rest = null, Brush edge = null, Func<bool> enabled = null) {
        var b = new Border { Child = inside, CornerRadius = new(round), Background = rest ?? Tone.Clear, BorderBrush = edge, BorderThickness = new(edge == null ? 0 : 1), RenderTransformOrigin = new(0.5, 0.5), Cursor = Cursors.Arrow, Focusable = false }; var t = new ScaleTransform(1, 1); b.RenderTransform = t; bool over = false, down = false;
        void Look() { b.Background = on?.Invoke() == true ? Tone.Lift : over && b.IsEnabled ? Tone.Hover : rest ?? Tone.Clear; b.Opacity = b.IsEnabled ? 1 : 0.34; } void Dip(double v) { var a = new DoubleAnimation(v, TimeSpan.FromMilliseconds(90)); t.BeginAnimation(ScaleTransform.ScaleXProperty, a); t.BeginAnimation(ScaleTransform.ScaleYProperty, a); }
        b.MouseEnter += (_, _) => { over = true; Look(); }; b.MouseLeave += (_, _) => { over = false; if (down) { down = false; Dip(1); } Look(); }; b.MouseLeftButtonDown += (_, e) => { down = true; Dip(0.93); Names.Hide(); e.Handled = true; }; b.MouseLeftButtonUp += (_, e) => { if (!down) return; down = false; Dip(1); e.Handled = true; go(); Look(); };
        live?.Live(() => { b.IsEnabled = enabled?.Invoke() ?? true; Look(); }); System.Windows.Automation.AutomationProperties.SetName(b, ""); return b;
    }
    public static Border Button(string t, Action go, Panel live = null, Func<bool> enabled = null, double size = 12.5) { var x = Text(t, size); x.Margin = new(12, 3.5, 12, 3.5); x.HorizontalAlignment = HorizontalAlignment.Center; return Press(x, go, 14, null, live, Tone.Faint, Tone.Edge, enabled); }
    public static Border Icon(string n, Action go, double cell = 34, double size = 15, string name = null, Func<bool> on = null, Panel live = null, Func<bool> enabled = null, Names.Side side = Names.Side.Above) { var i = Icons.Of(n, size); i.HorizontalAlignment = HorizontalAlignment.Center; i.VerticalAlignment = VerticalAlignment.Center; var b = Press(i, go, cell / 2, on, live, null, null, enabled); b.Width = b.Height = cell; if (on != null) live?.Live(() => Icons.Ink(i, on() ? Tone.Text : Tone.Soft)); if (name != null) Named(b, () => name, side); return b; }
    public static void Named(FrameworkElement e, Func<string> n, Names.Side s = Names.Side.Above) { System.Windows.Automation.AutomationProperties.SetName(e, n().Split("  ")[0]); e.MouseEnter += (_, _) => Names.Enter(e, n, s); e.MouseLeave += (_, _) => Names.Leave(e); }
    public static string Key(string a) => App.S.Keys.TryGetValue(a, out var k) && k.Key != 0 ? "  (" + k.Label + ")" : "";
    /// One of a few.
    public static Border Choice<T>(Panel p, (T, string)[] options, Func<T> get, Action<T> set, double width = 250) {
        var g = new UniformGrid { Rows = 1 }; foreach (var (v, t) in options) { var x = Text(t, 12); x.HorizontalAlignment = HorizontalAlignment.Center; var b = new Border { Child = x, CornerRadius = new(7), Padding = new(4, 3, 4, 3), Background = Tone.Clear }; b.MouseLeftButtonDown += (_, e) => { e.Handled = true; set(v); }; p.Live(() => { bool on = EqualityComparer<T>.Default.Equals(get(), v); b.Background = on ? Tone.Steel : Tone.Clear; x.Foreground = on ? Tone.Text : Tone.Soft; }); g.Children.Add(b); }
        return new Border { Child = g, CornerRadius = new(8), Background = Tone.Faint, Width = width, Padding = new(1) };
    }
    public static FrameworkElement Tick(Panel p, string title, Func<bool> get, Action<bool> set) {
        var knob = new Border { Width = 21, Height = 15, CornerRadius = new(7.5), Background = Tone.White, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(2, 0, 2, 0) }; var track = new Border { Width = 38, Height = 19, CornerRadius = new(9.5), Child = knob }; var d = Ends(Text(title), track); d.Background = Tone.Clear; System.Windows.Automation.AutomationProperties.SetName(d, title);
        p.Live(() => { track.Background = get() ? Tone.Sky : Tone.Track; knob.HorizontalAlignment = get() ? HorizontalAlignment.Right : HorizontalAlignment.Left; }); d.MouseLeftButtonDown += (_, e) => { e.Handled = true; set(!get()); }; return d;
    }
    /// A slider with its name and value above it. `bend` gives small values more room.
    public static FrameworkElement Bar(Panel p, string title, double lo, double hi, Func<double> get, Action<double> set, Func<double, string> show, double width = 250, double bend = 1) {
        var v = Text("", 12.5); v.HorizontalAlignment = HorizontalAlignment.Right; var fill = new Border { Height = 4, CornerRadius = new(2), Background = Tone.Sky, HorizontalAlignment = HorizontalAlignment.Left }; var knob = new Border { Width = 20, Height = 14, CornerRadius = new(7), Background = Tone.White, HorizontalAlignment = HorizontalAlignment.Left };
        var g = new Grid { Height = 20, Width = width, Background = Tone.Clear }; g.Children.Add(new Border { Height = 4, CornerRadius = new(2), Background = Tone.Track }); g.Children.Add(fill); g.Children.Add(knob); double room = width - 20;
        p.Live(() => { double k = Math.Pow(Math.Clamp((get() - lo) / (hi - lo), 0, 1), 1 / bend); knob.Margin = new(k * room, 0, 0, 0); fill.Width = k * room + 8; v.Text = show(get()); }); void To(MouseEventArgs e) => set(lo + Math.Pow(Math.Clamp((e.GetPosition(g).X - 10) / room, 0, 1), bend) * (hi - lo));
        g.MouseLeftButtonDown += (_, e) => { g.CaptureMouse(); To(e); e.Handled = true; }; g.MouseMove += (_, e) => { if (g.IsMouseCaptured) To(e); }; g.MouseLeftButtonUp += (_, _) => g.ReleaseMouseCapture(); var all = Col(1, Ends(Text(title, 12.5), v), g); all.Width = width; System.Windows.Automation.AutomationProperties.SetName(all, title); return all;
    }
    public static TextBox Box(string t, Action<string> set, double width, string hint = "") { var b = new TextBox { Text = t, Width = width, Background = Tone.Faint, Foreground = Tone.Text, CaretBrush = Tone.Text, BorderThickness = new(0), FontFamily = Tone.Face, FontSize = 12.5, Padding = new(8, 3, 8, 3), VerticalContentAlignment = VerticalAlignment.Center }; b.TextChanged += (_, _) => set(b.Text); return b; }
    public static string Points(double v) => v < 10 ? v.ToString("0.0") : Math.Round(v).ToString(); public static string Percent(double v) => Math.Round(v * 100) + "%"; public static string Seconds(double v) => v.ToString("0.0") + " s";
}

/// The name of a tool, beside it while the pointer rests there.
public static class Names {
    public enum Side { Right, Above } static Panel panel; static TextBlock name, key; static FrameworkElement on; static DispatcherTimer wait; static double last = -9; public static string Shown => panel is { Shown: true } ? name.Text : "";
    public static void Enter(FrameworkElement e, Func<string> n, Side side) { on = e; wait?.Stop(); wait = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(panel is { Shown: true } || Item.Now - last < 0.35 ? 20 : 380) }; wait.Tick += (_, _) => { wait.Stop(); if (on == e) Show(e, n(), side); }; wait.Start(); }
    public static void Leave(FrameworkElement e) { if (on != e) return; on = null; wait?.Stop(); Application.Current.Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => { if (on == null) Hide(); })); }
    public static void Hide() { wait?.Stop(); if (panel is { Shown: true }) { last = Item.Now; panel.Vanish(false); } }
    static void Show(FrameworkElement e, string t, Side side) {
        if (t == "" || PresentationSource.FromVisual(e) == null) return; if (panel == null) { name = Ui.Text("", 12); key = Ui.Text("", 12, Tone.Soft); var r = Ui.Row(7, name, key); r.Margin = new(10, 3, 10, 3); panel = new(r, 12) { IsHitTestVisible = false }; }
        int cut = t.IndexOf("  ("); name.Text = cut < 0 ? t : t[..cut]; key.Text = cut < 0 ? "" : t[(cut + 3)..^1]; key.Visibility = cut < 0 ? Visibility.Collapsed : Visibility.Visible; var a = e.PointToScreen(new(0, 0)); var b = e.PointToScreen(new(e.ActualWidth, e.ActualHeight)); panel.On = Conductor.Me.Here; var f = panel.On.Area; float z = panel.Scale;
        panel.Spot = s => { double x = side == Side.Right ? b.X + 12 * z : (a.X + b.X - s.Width) / 2, y = side == Side.Right ? (a.Y + b.Y - s.Height) / 2 : a.Y - s.Height - 7 * z; if (y < f.Top + 4) y = b.Y + 7 * z; return new(Math.Clamp(x, f.Left + 6, Math.Max(f.Left + 6, f.Right - s.Width - 6)), y); }; panel.Appear(); panel.Place();
    }
}
