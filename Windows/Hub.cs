using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;
using SkiaSharp;
using static Mashi.Win32;
using Brush = System.Windows.Media.Brush;
using Color = System.Windows.Media.Color;
using Point = System.Windows.Point;
using Size = System.Windows.Size;
using Rectangle = System.Windows.Shapes.Rectangle;
using HorizontalAlignment = System.Windows.HorizontalAlignment;
using Orientation = System.Windows.Controls.Orientation;

namespace Mashi;

/// The strip and everything that opens from it.
public partial class Conductor {
    Panel strip, flyout, note, toast, bar, pager, trayPanel, help; string flyoutName, tip; DispatcherTimer tipEnds, toastEnds; readonly Dictionary<string, double> tops = new(); readonly Dictionary<string, int> clicks = new(); double stripHeight; public string Tip => tip;
    public Panel Strip => strip; public Panel Flyout => flyout; public Panel Note => note; public Panel Bar => bar; public Panel Pager => pager; public Panel Help => help; public Panel Tray => trayPanel;
    static double Cell => App.S.LargeStrip ? 42 : 34; static double IconSize => App.S.LargeStrip ? 17 : 14;
    string[][] Rows { get {
        var s = App.S; if (Compact) return new[] { new[] { "pens", s.Extra.Id, "erasers", Act.Point }, new[] { "colour" }, new[] { Act.Undo }, new[] { Act.More, Act.Quit } };
        return new[] { new[] { "pens", "shapes", "erasers", "Lasso", Act.Point }, new[] { "colour" }, new[] { Act.Undo, Act.Redo, Act.Clear }, new[] { "board", "save" }, s.Simple ? new[] { Act.More, Act.Settings, Act.Quit } : new[] { Act.Settings, Act.Quit } }; } }
    string made = ""; PenKind PenFace => Compact && App.S.Extra == Tool.Of(App.S.LastPen) ? PenKind.Pen : App.S.LastPen;

    void BuildHub() { strip = new Panel(null, 22) { Spot = StripSpot }; FillStrip(); Refresh += () => { if (made != Shape()) { FillStrip(); PlaceAll(); } }; }
    string Shape() => string.Join("|", Rows.Select(r => string.Join(",", r))) + App.S.LargeStrip;
    Point? StripSpot(Size z) { var f = Home.Free; float k = Home.Scale; double y = App.S.Position switch { StripPosition.Top => f.Top + 44 * k, StripPosition.Bottom => f.Bottom - z.Height - 12 * k, _ => f.Top + (f.Height - z.Height) / 2 }; return new(f.Left + 8 * k, y); }
    void FillStrip() {
        made = Shape(); tops.Clear(); var col = new StackPanel { Margin = new(5), Background = Tone.Clear }; double y = 5; bool first = true; var all = new List<(FrameworkElement E, double Mid, ScaleTransform T)>();
        foreach (var g in Rows) {
            if (!first) { col.Children.Add(new Border { Height = 11, Child = new Border { Height = 1, Width = Cell - 14, Background = Tone.Line, VerticalAlignment = VerticalAlignment.Center } }); y += 11; } first = false;
            foreach (var n in g) { tops[n] = y; var (e, icon) = StripCell(n); var t = new ScaleTransform(1, 1); icon.RenderTransformOrigin = new(0.5, 0.5); icon.RenderTransform = t; all.Add((e, y - 5 + Cell / 2, t)); col.Children.Add(e); y += Cell; }
        }
        stripHeight = y + 5; strip.Plate.Round = (Cell + 10) / 2;
        // The icons swell under the pointer, as along a Dock.
        void Wave(double? at) { foreach (var (_, mid, t) in all) { double k = at is double a && App.S.Wave ? 1 + 0.42 * Math.Exp(-Math.Pow((a - mid) / (Cell * 0.95), 2)) : 1; var d = new DoubleAnimation(k, TimeSpan.FromMilliseconds(at == null ? 160 : 60)); t.BeginAnimation(ScaleTransform.ScaleXProperty, d); t.BeginAnimation(ScaleTransform.ScaleYProperty, d); } }
        col.MouseMove += (_, e) => Wave(e.GetPosition(col).Y); col.MouseLeave += (_, _) => Wave(null); strip.Rebuild(col);
        // Live parts are bound after the old ones are gone.
        foreach (var b in binds) strip.Live(b); binds.Clear();
    }
    readonly List<Action> binds = new();
    (FrameworkElement, FrameworkElement) StripCell(string n) {
        var hold = new Grid { Width = Cell, Height = Cell }; var mark = new Border { Width = 2.5, Height = Cell * 0.34, CornerRadius = new(1.25), HorizontalAlignment = HorizontalAlignment.Left, Margin = new(4, 0, 0, 0), IsHitTestVisible = false }; FrameworkElement icon = null; var spot = new Grid { IsHitTestVisible = false }; hold.Children.Add(spot); hold.Children.Add(mark); string was = null;
        string Glyph() { var s = App.S; return n switch { "pens" => "Pen." + PenFace, "shapes" => s.Tool.Kind is ToolKind.Text or ToolKind.Laser && s.Extra != s.Tool ? s.Tool.Id : "Shape." + s.LastShape, "erasers" => "Eraser." + s.LastEraser, "board" => Act.Board, "save" => Act.Save, _ => n }; }
        bool On() { var s = App.S; if (n == "board") return BoardOn; if (n == Act.Point) return Pointing; if (Pointing) return false; if (Compact && s.Tool == s.Extra) return n == s.Extra.Id; return n switch { "pens" => s.Tool.Kind == ToolKind.Pen, "shapes" => s.Tool.Kind is ToolKind.Shape or ToolKind.Text or ToolKind.Laser, "erasers" => s.Tool.Kind == ToolKind.Eraser, _ => n == s.Tool.Id }; }
        Brush Ink() { var s = App.S; return n switch { "pens" => Tone.Of(s.Pens[PenFace].Color), "shapes" => Tone.Of(s.Tool == Tool.Text ? s.Text.Color : s.Tool == Tool.Laser ? s.Laser.Color : s.Shape.Color), "Lasso" => Tone.Of(0x4DA3FF), Act.Point => Tone.Sky, "Laser" => Tone.Of(s.Laser.Color), _ when Tool.Parse(n) is { Kind: ToolKind.Pen } t => Tone.Of(s.Pens[t.Pen].Color), _ => Tone.Soft }; }
        string Name() { var s = App.S; return n switch { "pens" => "Pens" + Ui.Key("Pen." + PenFace), "shapes" => "Shapes" + Ui.Key("Shape." + s.LastShape), "erasers" => "Erasers" + Ui.Key("Eraser." + s.LastEraser), "colour" => "Colour", "board" => "Board" + Ui.Key(Act.Board), "save" => "Save" + Ui.Key(Act.Save), Act.More => MoreOpen ? "Fewer tools" : "More tools", _ => Act.Title(n) + Ui.Key(n) }; }
        var b = Ui.Press(hold, () => StripTap(n), Cell / 2); Ui.Named(b, () => flyoutName == n ? "" : Name(), Names.Side.Right);
        binds.Add(() => {
            bool on = On(); b.Background = on || flyoutName == n ? Tone.Lift : Tone.Clear; b.IsEnabled = n switch { Act.Undo => Active?.Page.CanUndo == true || dropped != null && BoardOn, Act.Redo => Active?.Page.CanRedo == true, Act.Clear => Active?.Page.Items.Count > 0, _ => true }; b.Opacity = b.IsEnabled ? 1 : 0.34; mark.Background = Ink(); mark.Visibility = on && n != "board" ? Visibility.Visible : Visibility.Hidden;
            string g = n == "colour" ? "c" + Colour + App.S.LargeStrip : Glyph(); if (g != was) { was = g; spot.Children.Clear(); icon = n == "colour" ? new Ellipse { Width = IconSize + 4, Height = IconSize + 4, Fill = Tone.Of(Colour), Stroke = Tone.Track, StrokeThickness = 1.2 } : Icons.Of(g, IconSize + 1); icon.HorizontalAlignment = HorizontalAlignment.Center; icon.VerticalAlignment = VerticalAlignment.Center; spot.Children.Add(icon); } Icons.Ink(icon, on ? Tone.Text : Tone.Soft);
        });
        return (b, spot);
    }
    public void StripTap(string n) {
        Names.Hide(); var s = App.S;
        switch (n) {
            case "pens": case "shapes": case "erasers": case "colour": case "board": case "save":
                if (flyoutName == n) { CloseFlyout(); return; }
                if (n == "pens") { Select(Tool.Of(PenFace)); Learn("Pen." + PenFace); } else if (n == "shapes") { if (s.Tool != Tool.Text && s.Tool != Tool.Laser) Select(Tool.Of(s.LastShape)); } else if (n == "erasers") { Select(Tool.Of(s.LastEraser)); Learn("Eraser." + s.LastEraser); } else if (n == "board" && !BoardOn) SetBoard(true, false);
                ShowFlyout(n); break;
            default: CloseFlyout(); Do(n); Learn(n); break;
        }
    }
    /// A tool clicked for the third time has a key worth knowing. Said once for each.
    void Learn(string a) { clicks[a] = clicks.GetValueOrDefault(a) + 1; var s = App.S; if (!s.Suggestions || !Live(a) || clicks[a] != 3 || s.Hinted.Contains(a) || !s.Keys.TryGetValue(a, out var k) || k.Key == 0) return; s.Hinted.Add(a); PlaceNote($"Tip: press {k.Label} for {Act.Title(a)}"); }
    void ShowHub(bool on) { if (on) { strip.On = Home; strip.Appear(); } else { strip.Vanish(false); Names.Hide(); HideTray(); bar?.Vanish(false); pager?.Vanish(false); } }
    public void PlaceAll() { strip.On = Home; strip.UpdateLayout(); strip.Place(); if (flyout is { Shown: true }) flyout.Place(); PlaceNote(); PlacePager(); PlaceBar(); }
    void RaiseAll() { foreach (var p in new[] { pager, trayPanel, bar, strip, note, toast, flyout, help, settings as Panel }) p?.Raise(); }
    public void HideForShot(bool on) { foreach (var p in new[] { strip, flyout, note, toast, bar, pager, trayPanel, help, settings as Panel }) p?.Veil(on); }

    // A few quiet words by the strip

    public void PlaceNote(string t = null) {
        if (t != null) { tip = t; tipEnds?.Stop(); tipEnds = new DispatcherTimer { Interval = TimeSpan.FromSeconds(5) }; tipEnds.Tick += (_, _) => { tipEnds.Stop(); tip = null; PlaceNote(); }; tipEnds.Start(); } var s = App.S; string K(string a) => s.Keys.TryGetValue(a, out var k) ? k.Label : "";
        string say = !s.Suggestions ? null : tip ?? (Pointing ? $"Pointer   {K(Act.Point)} to draw" : $"Drawing is on   {K(Act.Toggle)} stops"); bool crowded = flyoutName != null && (s.Position == StripPosition.Top || s.Position == StripPosition.Bottom && Compact);
        if (!Drawing || say == null || crowded) { note?.Vanish(false); return; } if (note == null) { var x = Ui.Text("", 11, Tone.Soft); x.Margin = new(10, 2.5, 10, 2.5); note = new(x, 11) { IsHitTestVisible = false }; note.Spot = z => { var r = StripSpot(new(0, stripHeight * Home.Scale)).Value; return new(r.X, App.S.Position == StripPosition.Top ? r.Y + stripHeight * Home.Scale + 8 * Home.Scale : r.Y - z.Height - 8 * Home.Scale); }; }
        ((TextBlock)note.Body.Children[0]).Text = say; note.On = Home; note.Appear(); note.UpdateLayout(); note.Place();
    }
    public void Say(string t, double seconds = 1.8) {
        if (Home == null) return; toast?.Vanish(); var x = Ui.Text(t, 12.5); x.Margin = new(13, 6, 13, 6); toast = new(x, 16) { IsHitTestVisible = false, On = Home, Spot = z => { var r = StripSpot(new(0, stripHeight * Home.Scale)).Value; return new(r.X + (Cell + 20) * Home.Scale, r.Y + stripHeight * Home.Scale - z.Height); } };
        var me = toast; toast.Appear(); toastEnds?.Stop(); toastEnds = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) }; toastEnds.Tick += (_, _) => { toastEnds.Stop(); if (toast == me) { toast.Vanish(); toast = null; } }; toastEnds.Start();
    }

    // Flyouts

    public void CloseFlyout() { if (flyoutName == null) return; flyoutName = null; flyout?.Vanish(); flyout = null; PlaceNote(); Refresh?.Invoke(); }
    public void ShowFlyout(string n) {
        flyout?.Vanish(); flyoutName = n; flyout = new Panel(null, 20) { On = Home }; var p = flyout; var c = n switch { "pens" => Pens(p), "shapes" => Shapes(p), "erasers" => Erasers(p), "colour" => Colours(p), "board" => Boards(p), _ => Saves(p) }; var box = new Border { Child = c, Padding = new(14) }; p.Body.Children.Add(box);
        p.Spot = z => { var s = StripSpot(new(0, stripHeight * Home.Scale)).Value; float k = Home.Scale; double y = s.Y + (tops.GetValueOrDefault(n, 5) - 6) * k; return new(s.X + (Cell + 20) * k, Math.Max(Home.Free.Top + 8 * k, Math.Min(y, Home.Free.Bottom - z.Height - 8 * k))); }; p.Appear(); PlaceNote(); Refresh?.Invoke();
    }
    static UIElement Grid(int cols, IEnumerable<UIElement> e) { var g = new System.Windows.Controls.Primitives.UniformGrid { Columns = cols }; foreach (var x in e) g.Children.Add(x); return g; }
    /// A stroke drawn with the real ink, so what you see is what you get.
    public static Image Sample(PenKind k, PenLook l, int w, int h) {
        using var s = SKSurface.Create(new SKImageInfo(w * 2, h * 2, SKColorType.Bgra8888, SKAlphaType.Premul)); var c = s.Canvas; c.Scale(2); var st = new InkStyle { Color = l.Color, Opacity = (float)l.Opacity, Texture = (float)l.Texture }; if (k == PenKind.Highlighter) { st.Nib = Nib.Chisel; st.Nibs = -(float)(l.Angle * Math.PI / 180); } if (k == PenKind.Airbrush) { st.Nib = Nib.Spray; st.Nibs = (float)l.Flow; }
        var b = new StrokeBuilder(st, Math.Min(l.Size, h * 0.55), l.PressureSize, l.PressureOpacity, 0); for (int i = 0; i <= 40; i++) { float t = i / 40f; b.Add(new(w * 0.14f + w * 0.72f * t, h / 2f + MathF.Sin(t * 2 * MathF.PI) * -h * 0.2f), 0.35f + 0.65f * MathF.Sin(t * MathF.PI)); } b.Finish(); Ink.Draw(c, b.Samples, st, new(0, 0, w, h)); using var i2 = s.Snapshot(); return new Image { Source = Wpf(i2), Width = w, Height = h, IsHitTestVisible = false };
    }
    FrameworkElement Pens(Panel p) {
        PenLook L() => App.S.Pens[App.S.LastPen]; var col = new StackPanel { Width = 268 }; var more = new StackPanel { Margin = new(0, 8, 0, 0) }; int shown = -1; var tiles = Enum.GetValues<PenKind>().Select(k => { var hold = new Border { Height = 42 }; var t = Ui.Text(Tool.Of(k).Title, 12); t.HorizontalAlignment = HorizontalAlignment.Center; var b = Ui.Press(Ui.Col(0, hold, t), () => { Select(Tool.Of(k)); More(); }, 12, () => App.S.Tool == Tool.Of(k), p); b.Padding = new(2, 4, 2, 6); string was = null; p.Live(() => { var l = App.S.Pens[k]; var now = $"{l.Color} {l.Size} {l.Opacity} {l.Texture} {l.Angle} {l.PressureSize}"; if (now != was) { was = now; hold.Child = Sample(k, l, 76, 38); } }); return (UIElement)b; });
        col.Children.Add(Grid(3, tiles)); col.Children.Add(more);
        void More() { if (shown == (int)App.S.LastPen) return; shown = (int)App.S.LastPen; more.Children.Clear(); void A(FrameworkElement e) { e.Margin = new(0, 5, 0, 0); more.Children.Add(e); } var k = App.S.LastPen;
            A(Ui.Bar(p, "Thickness", 1, 150, () => L().Size, v => { L().Size = v < 10 ? Math.Round(v, 1) : Math.Round(v); Tell(); }, Ui.Points, 268, 2.2)); A(Ui.Bar(p, "Opacity", 0.05, 1, () => L().Opacity, v => { L().Opacity = v; Tell(); }, Ui.Percent, 268));
            if (k != PenKind.Highlighter) { A(Ui.Bar(p, "Pressure on thickness", 0, 1, () => L().PressureSize, v => { L().PressureSize = v; Tell(); }, Ui.Percent, 268)); A(Ui.Bar(p, "Pressure on opacity", 0, 1, () => L().PressureOpacity, v => { L().PressureOpacity = v; Tell(); }, Ui.Percent, 268)); }
            A(Ui.Bar(p, "Smoothing", 0, 1, () => L().Smoothing, v => { L().Smoothing = v; Tell(); }, Ui.Percent, 268)); if (k == PenKind.Highlighter) A(Ui.Bar(p, "Nib angle", 0, 180, () => L().Angle, v => { L().Angle = Math.Round(v); Tell(); }, v => Math.Round(v) + "°", 268)); else if (k != PenKind.Fading) A(Ui.Bar(p, "Paper grain", 0, 1, () => L().Texture, v => { L().Texture = v; Tell(); }, Ui.Percent, 268));
            if (k == PenKind.Airbrush) A(Ui.Bar(p, "Flow", 0.05, 1, () => L().Flow, v => { L().Flow = v; Tell(); }, Ui.Percent, 268)); if (k == PenKind.Fading) A(Ui.Bar(p, "Fades after", 0.2, 6, () => L().FadeAfter, v => { L().FadeAfter = v; Tell(); }, Ui.Seconds, 268));
            A(Ui.Ends(Ui.Text("Keep this pen to use it again", 12, Tone.Soft), Ui.Button("+  Keep", () => { App.S.Saved.Add(SavedPen.Of(App.S.LastPen, L())); Tell(); Say("Kept. It is in Settings, under Extras.", 3); }, p, () => App.S.Saved.Count < SavedPen.Most))); }
        More(); return col;
    }
    FrameworkElement Shapes(Panel p) {
        var l = App.S.Shape; var tiles = Enum.GetValues<ShapeKind>().Select(k => (UIElement)Tile(p, Tool.Of(k), Tool.Of(k).Title)); var extra = new UIElement[] { Tile(p, Tool.Text, "Text"), Tile(p, Tool.Laser, "Laser"), TileOf(p, Act.Ruler, "Ruler", () => Do(Act.Ruler), () => RulerOn) }; var col = Ui.Col(8, Grid(4, tiles), Ui.Rule(), Grid(4, extra)); col.Width = 268; var more = new StackPanel(); col.Children.Add(more); string was = null;
        p.Live(() => { string now = App.S.Tool.Kind.ToString(); if (now == was) return; was = now; more.Children.Clear(); void A(FrameworkElement e) { e.Margin = new(0, 7, 0, 0); more.Children.Add(e); } var s = App.S;
            if (s.Tool == Tool.Text) { A(Ui.Bar(p, "Size", 8, 150, () => s.Text.Size, v => { s.Text.Size = Math.Round(v); Tell(); }, Ui.Points, 268, 1.8)); A(Ui.Choice(p, Enum.GetValues<TextFace>().Select(x => (x, x.ToString())).ToArray(), () => s.Text.Face, v => { s.Text.Face = v; Tell(); }, 268)); A(Ui.Tick(p, "Bold", () => s.Text.Bold, v => { s.Text.Bold = v; Tell(); })); }
            else if (s.Tool == Tool.Laser) { A(Ui.Bar(p, "Size", 3, 60, () => s.Laser.Size, v => { s.Laser.Size = Math.Round(v, 1); Tell(); }, Ui.Points, 268, 1.6)); A(Ui.Bar(p, "Stays for", 0.1, 4, () => s.Laser.Stays, v => { s.Laser.Stays = v; Tell(); }, Ui.Seconds, 268)); }
            else { A(Ui.Bar(p, "Thickness", 1, 40, () => l.Size, v => { l.Size = Math.Round(v, 1); Tell(); }, Ui.Points, 268, 1.8)); A(Ui.Bar(p, "Opacity", 0.05, 1, () => l.Opacity, v => { l.Opacity = v; Tell(); }, Ui.Percent, 268)); A(Ui.Choice(p, Enum.GetValues<LineStyle>().Select(x => (x, x.ToString())).ToArray(), () => l.Line, v => { l.Line = v; Tell(); }, 268)); A(Ui.Choice(p, Enum.GetValues<FillStyle>().Select(x => (x, x.ToString())).ToArray(), () => l.Fill, v => { l.Fill = v; Tell(); }, 268)); A(Ui.Tick(p, "Even sides and straight angles", () => l.Regular, v => { l.Regular = v; Tell(); })); } });
        return col;
    }
    Border Tile(Panel p, Tool t, string name) => TileOf(p, t.Id, name, () => Select(t), () => App.S.Tool == t);
    Border TileOf(Panel p, string icon, string name, Action go, Func<bool> on) { var i = Icons.Of(icon, 16); i.HorizontalAlignment = HorizontalAlignment.Center; var t = Ui.Text(name, 11, Tone.Soft); t.HorizontalAlignment = HorizontalAlignment.Center; var b = Ui.Press(Ui.Col(3, i, t), go, 11, on, p); b.Padding = new(1, 7, 1, 5); p.Live(() => Icons.Ink(i, on() ? Tone.Text : Tone.Soft)); return b; }
    FrameworkElement Erasers(Panel p) {
        var e = App.S.Eraser; var say = Ui.Note("", 268); p.Live(() => say.Text = App.S.LastEraser switch { EraserKind.Precise => "Rubs out exactly what it touches.", EraserKind.Soft => "Feathered edge. Fades ink gradually.", EraserKind.Stroke => "Removes a whole stroke or shape at once.", _ => "Circle a region to clear it." });
        var c = Ui.Col(8, Grid(4, new[] { ("Precise", EraserKind.Precise), ("Soft", EraserKind.Soft), ("Stroke", EraserKind.Stroke), ("Area", EraserKind.Area) }.Select(x => (UIElement)Tile(p, Tool.Of(x.Item2), x.Item1))), say, Ui.Bar(p, "Size", 4, 150, () => e.Size, v => { e.Size = Math.Round(v); Tell(); }, Ui.Points, 268, 1.6), Ui.Bar(p, "Pressure on size", 0, 1, () => e.PressureSize, v => { e.PressureSize = v; Tell(); }, Ui.Percent, 268), Ui.Bar(p, "Softness strength", 0.05, 1, () => e.Strength, v => { e.Strength = v; Tell(); }, Ui.Percent, 268)); c.Width = 268; return c;
    }
    FrameworkElement Colours(Panel p) {
        float h = 0, s = 0, v = 0; void Load() => Colour.Sk().ToHsv(out h, out s, out v); Load(); const double W = 236, H = 138;
        var field = new Grid { Width = W, Height = H, Cursor = System.Windows.Input.Cursors.Cross }; var hue = new Rectangle { RadiusX = 9, RadiusY = 9 }; field.Children.Add(hue); field.Children.Add(new Rectangle { RadiusX = 9, RadiusY = 9, Fill = new LinearGradientBrush(Color.FromArgb(0, 0, 0, 0), Colors.Black, 90) }); var knob = new Ellipse { Width = 13, Height = 13, Stroke = Tone.White, StrokeThickness = 1.8, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, IsHitTestVisible = false }; field.Children.Add(knob);
        var rail = new Grid { Width = W, Height = 16 }; var rb = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(1, 0) }; for (int i = 0; i <= 6; i++) { var c = SKColor.FromHsv(i * 60 % 360, 82, 88); rb.GradientStops.Add(new(Color.FromRgb(c.Red, c.Green, c.Blue), i / 6.0)); } rail.Children.Add(new Rectangle { RadiusX = 8, RadiusY = 8, Fill = rb }); var hk = new Border { Width = 5, Height = 20, CornerRadius = new(2.5), Background = Tone.White, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(0, -2, 0, -2), IsHitTestVisible = false }; rail.Children.Add(hk); bool mine = false;
        void Set() { var c = SKColor.FromHsv(h, s, v); mine = true; SetColour((uint)(c.Red << 16 | c.Green << 8 | c.Blue), true); mine = false; Show(); } void Show() { var c = SKColor.FromHsv(h, 100, 100); hue.Fill = new LinearGradientBrush(Colors.White, Color.FromRgb(c.Red, c.Green, c.Blue), 0); knob.Margin = new(s / 100 * (W - 13), (1 - v / 100) * (H - 13), 0, 0); hk.Margin = new(h / 360 * (W - 5), -2, 0, -2); }
        void Drag(FrameworkElement e, Action<Point> f) { e.MouseLeftButtonDown += (_, m) => { e.CaptureMouse(); f(m.GetPosition(e)); m.Handled = true; }; e.MouseMove += (_, m) => { if (e.IsMouseCaptured) f(m.GetPosition(e)); }; e.MouseLeftButtonUp += (_, _) => { e.ReleaseMouseCapture(); foreach (var x in All) x.Page.EndStep(); }; }
        Drag(field, q => { s = (float)Math.Clamp(q.X / W, 0, 1) * 100; v = (float)(1 - Math.Clamp(q.Y / H, 0, 1)) * 100; Set(); }); Drag(rail, q => { h = (float)Math.Clamp(q.X / W, 0, 0.9999) * 360; Set(); }); p.Live(() => { if (!mine) { float oh = h; Load(); if (s < 1) h = oh; Show(); } });
        var swatches = new System.Windows.Controls.Primitives.UniformGrid { Columns = 6, Width = W }; for (int i = 0; i < 12; i++) { int k = i; var dot = new Ellipse { Width = 24, Height = 24, StrokeThickness = 2 }; var b = Ui.Press(dot, () => SetColour(App.S.Palette[k]), 16); b.Padding = new(4); b.HorizontalAlignment = HorizontalAlignment.Center; b.MouseRightButtonUp += (_, _) => { App.S.Palette[k] = Colour; Tell(); Say("Colour kept here"); }; Ui.Named(b, () => "Colour " + (k + 1) + (k < 6 ? Ui.Key("Colour." + k) : "") + ""); p.Live(() => { dot.Fill = Tone.Of(App.S.Palette[k]); dot.Stroke = App.S.Palette[k] == Colour ? Tone.White : Tone.Edge; }); swatches.Children.Add(b); }
        Show(); return Ui.Col(10, swatches, field, rail, Ui.Note("Right-click a dot to keep the colour there.", W));
    }
    FrameworkElement Boards(Panel p) {
        Border Row(string icon, string t, Action go, Func<string> name = null) { var x = Ui.Text(t, 13); var r = Ui.Row(10, Icons.Of(icon, 14), x); r.Margin = new(6, 4, 6, 4); var b = Ui.Press(r, go, 10); if (name != null) p.Live(() => x.Text = name()); return b; } void Then(string a) { CloseFlyout(); Do(a); }
        var c = Ui.Col(8, Ui.Choice(p, new[] { (BoardTone.Dark, "Dark"), (BoardTone.Light, "Light") }, () => App.S.BoardTone, v => { App.S.BoardTone = v; PaperChanged(); }, 236), Ui.Choice(p, Enum.GetValues<BoardPattern>().Select(x => (x, x.ToString())).ToArray(), () => App.S.BoardPattern, v => { App.S.BoardPattern = v; PaperChanged(); }, 236), Ui.Rule(),
            Row(Act.PageNew, "New page", () => Then(Act.PageNew)), Row(Act.Overview, "All pages", () => Then(Act.Overview)), Row(Act.BoardSize, "", () => Then(Act.BoardSize), () => BoardFull ? "Make it small" : "Fill the screen"), Row(Act.Shot, "Put a screenshot on it", () => Then(Act.Shot)), Row(Act.Pdf, "Save all pages as PDF", () => Then(Act.Pdf)), Row(Act.Quit, "Close the board", () => { CloseFlyout(); if (BoardOn) Do(Act.Board); })); c.Width = 236; return c;
    }
    FrameworkElement Saves(Panel p) { Border R(string t, Action go) { var x = Ui.Text(t, 13); x.Margin = new(8, 5, 8, 5); return Ui.Press(x, go, 10); } var c = Ui.Col(2, R("Only the drawing", () => SavePicture(false)), R("With the screen behind it", () => SavePicture(true)), R("Copy the drawing", () => { CloseFlyout(); CopyPage(); }), BoardOn ? R("All board pages as PDF", SavePdf) : null); c.Width = 200; return c; }
    void CopyPage() { var a = Active; if (a == null) return; using var i = Picture(a.Page, 2, a.Board, a.Board ? BoardArea(a.Page) : null); if (i == null) { Say("There is nothing to copy yet"); return; } try { using var png = i.Encode(SKEncodedImageFormat.Png, 100); var o = new DataObject(); o.SetData("PNG", new System.IO.MemoryStream(png.ToArray())); o.SetImage(Wpf(i)); Clipboard.SetDataObject(o, true); Say("Copied"); } catch { Say("Couldn't copy"); } }

    // Beside a selection

    void PlaceBar() {
        var a = Active; if (!Drawing || a?.Frame == null || a.Busy) { bar?.Vanish(false); return; }
        if (bar == null) {
            bar = new Panel(null, 19); var p = bar; var r = new StackPanel { Orientation = Orientation.Horizontal, Margin = new(5, 2, 5, 2) }; void B(string icon, string name, Action go) => r.Children.Add(Ui.Icon(icon, go, 34, 14, name)); for (int i = 0; i < 6; i++) { int k = i; var dot = new Ellipse { Width = 15, Height = 15, Stroke = Tone.Track, StrokeThickness = 1 }; var b = Ui.Press(dot, () => SetColour(App.S.Palette[k]), 12); b.Padding = new(4); b.VerticalAlignment = VerticalAlignment.Center; p.Live(() => dot.Fill = Tone.Of(App.S.Palette[k])); r.Children.Add(b); }
            r.Children.Add(new Border { Width = 1, Height = 16, Background = Tone.Line, Margin = new(5, 0, 5, 0) }); B(Act.SizeDown, "Thinner", () => Do(Act.SizeDown)); B(Act.SizeUp, "Thicker", () => Do(Act.SizeUp)); B(Act.Duplicate, "Duplicate" + Ui.Key(Act.Duplicate), () => Do(Act.Duplicate)); B("Flip", "Flip", () => { if (Active is { Frame: not null } s) { var m = s.Frame.Flip; s.Alter(i => i.Moved(m), s.Frame); } }); B(Act.Copy, "Copy" + Ui.Key(Act.Copy), () => Do(Act.Copy)); B(Act.Discard, "Delete" + Ui.Key(Act.Discard), () => Do(Act.Discard)); p.Body.Children.Add(r);
            p.Spot = z => { var s = Active; if (s?.Frame == null) return null; var c = Geo.Frame(s.Frame.Then(s.Board ? s.Page.Sight : SKMatrix.Identity).Corners); float k = s.Scale; var f = displays.Find(d => d.Area.Has(s.Area.Left + 20, s.Area.Top + 20))?.Free ?? Home.Free; double x = s.Area.Left + c.MidX * k - z.Width / 2, y = s.Area.Top + (c.Bottom + 22) * k; if (y + z.Height > f.Bottom - 8) y = s.Area.Top + (c.Top - 48) * k - z.Height; return new(Math.Clamp(x, f.Left + 8, Math.Max(f.Left + 8, f.Right - z.Width - 8)), Math.Clamp(y, f.Top + 8, Math.Max(f.Top + 8, f.Bottom - z.Height - 8))); };
        }
        bar.On = Home; bar.Appear(); bar.Place();
    }

    // Under the board

    void PlacePager() {
        if (!Drawing || !BoardOn || BoardSheet == null) { pager?.Vanish(false); return; }
        if (pager == null) {
            pager = new Panel(null, 19); var p = pager; var r = new StackPanel { Orientation = Orientation.Horizontal, Margin = new(5, 2, 5, 2) }; void B(string a, string name, Func<bool> on = null, Func<bool> can = null) => r.Children.Add(Ui.Icon(a, () => Do(a), 32, 13.5, name + Ui.Key(a), on, p, can)); void Gap() => r.Children.Add(new Border { Width = 1, Height = 16, Background = Tone.Line, Margin = new(4, 0, 4, 0) }); var at = Ui.Text("", 12.5); at.MinWidth = 42; at.TextAlignment = TextAlignment.Center; var zoom = Ui.Text("", 12.5); zoom.MinWidth = 42; zoom.TextAlignment = TextAlignment.Center; p.Live(() => { at.Text = $"{PageAt + 1} / {PageCount}"; zoom.Text = Math.Round((BoardSheet?.Page.Zoom ?? 1) * 100) + "%"; });
            B(Act.PageBack, "Page back", null, () => PageAt > 0); r.Children.Add(at); B(Act.PageNext, "Next page"); B(Act.PageNew, "New page"); B(Act.Overview, "All pages", () => trayPanel is { Shown: true }); Gap(); B(Act.Hand, "Move the page", () => BoardSheet?.Hand == true); B(Act.ZoomOut, "Zoom out"); r.Children.Add(Ui.Press(zoom, () => Do(Act.ZoomFit), 8)); B(Act.ZoomIn, "Zoom in"); Gap(); B(Act.BoardSize, "Full screen or small"); r.Children.Add(Ui.Icon(Act.Quit, () => Do(Act.Board), 32, 12, "Close the board" + Ui.Key(Act.Board))); p.Body.Children.Add(r);
            p.Spot = z => { var s = BoardSheet; if (s == null) return null; var f = Home.Free; float k = s.Scale; double x = (s.Area.Left + s.Area.Right) / 2.0 - z.Width / 2, y = s.Pane ? s.Area.Bottom + 9 * k : f.Bottom - z.Height - 14 * k; if (y + z.Height > f.Bottom) y = f.Bottom - z.Height - 6 * k; return new(Math.Clamp(x, f.Left + 6, Math.Max(f.Left + 6, f.Right - z.Width - 6)), y); };
        }
        pager.On = Home; pager.Appear(); pager.Place();
    }
    public void ToggleTray() { if (trayPanel is { Shown: true }) HideTray(); else ShowTray(); }
    void HideTray() { if (trayPanel == null) return; trayPanel.Vanish(); trayPanel = null; }
    void ShowTray() {
        if (!BoardOn) return; HideTray(); var p = trayPanel = new Panel(null, 20) { On = Home }; var wrap = new WrapPanel { MaxWidth = Math.Min(760, Home.Free.Width / Home.Scale - 160) }; string was = null;
        void Fill() { wrap.Children.Clear(); for (int i = 0; i < PageCount; i++) { int k = i; var pg = session.Board[i]; if (!thumbs.TryGetValue(pg, out var img)) { var r = BoardArea(pg); using var x = Picture(pg, MathF.Min(0.4f, 320 / r.Width), true, r); thumbs[pg] = img = Wpf(x); }
                var pic = new Border { Width = 148, Height = 104, CornerRadius = new(8), Background = new ImageBrush(img) { Stretch = Stretch.UniformToFill, AlignmentY = AlignmentY.Top }, BorderThickness = new(2), BorderBrush = i == PageAt ? Tone.Sky : Tone.Edge }; var n = Ui.Text((i + 1).ToString(), 12, Tone.Soft); n.Margin = new(4, 0, 4, 0); var tools = Ui.Row(0, n, Ui.Icon(Act.PageBack, () => MovePage(k, -1), 24, 10, "Move back"), Ui.Icon(Act.PageNext, () => MovePage(k, 1), 24, 10, "Move on"), Ui.Icon(Act.Discard, () => DropPage(k), 24, 11, "Delete page")); tools.HorizontalAlignment = HorizontalAlignment.Center; var b = Ui.Press(pic, () => { Turn(k); Fill(); }, 9); var c = Ui.Col(2, b, tools); c.Margin = new(6); wrap.Children.Add(c); } }
        p.Body.Children.Add(new Border { Padding = new(10), Child = new ScrollViewer { Resources = Ui.Slim, Content = wrap, MaxHeight = 380, VerticalScrollBarVisibility = ScrollBarVisibility.Auto } }); p.Live(() => { string now = PageAt + " " + string.Join(",", session.Board.Select(x => x.GetHashCode())); if (now != was) { was = now; Fill(); } }); p.Spot = z => { var f = Home.Free; var g = pager?.Box ?? default; return new(f.Left + (f.Width - z.Width) / 2, Math.Max(f.Top + 20, (pager is { Shown: true } ? g.Top : f.Bottom) - z.Height - 10 * Home.Scale)); }; p.Appear();
    }

    // Circle menus

    Ring ring; public bool RingOpen => ring != null; public Ring RingNow => ring;
    public void OpenRing(int i) { if (!Drawing || i >= App.S.Rings.Count || ring != null) return; CloseFlyout(); ring = new Ring(App.S.Rings[i], null, Here); Route(); RefreshKeys(); }
    void OpenDial(bool eraser) { if (!Drawing || ring != null) return; CloseFlyout(); var s = App.S; bool e = eraser || s.Tool.Kind == ToolKind.Eraser; double top = e ? 150 : s.Tool.Kind switch { ToolKind.Shape => 40, ToolKind.Laser => 60, _ => 150 }; ring = new Ring(new() { Name = "Size", Radius = 105 }, new(e ? s.Eraser.Size : Size, e ? 4 : s.Tool.Kind == ToolKind.Text ? 8 : 1, top, e ? 1.6 : 2, e ? null : Colour, v => { if (e) { s.Eraser.Size = v; Tell(); } else Size = v; }), Here); Route(); RefreshKeys(); }
    public void CloseRing(string pick) { if (ring == null) return; var r = ring; ring = null; r.Close(); Route(); RefreshKeys(); if (pick != null) Do(pick); }
    /// The key or the pen's button was let go: what it points at is chosen. A short press leaves the menu open.
    public void RingLet() { if (ring == null) return; if (ring.Dial != null) { if (ring.Turned) CloseRing(null); return; } if (ring.Hot != null) CloseRing(ring.Hot); }

    // Typed text

    class Writing { public Window W; public TextBox B; public Sheet S; public SKPoint At; public Item Old; public SKMatrix T; public TextLook Look; } Writing writing; public bool IsWriting => writing != null; public TextBox WritingBox => writing?.B;
    public void Write(Sheet s, SKPoint at, Item old) {
        CommitWriting(); var look = (old?.Font ?? App.S.Text).Copy(); if (old != null) { at = old.A; s.Page.Remember(); s.Page.Items.Remove(old); s.Rebuild(); } float zoom = s.Board ? s.Page.Zoom : 1; var v = (s.Board ? s.Page.Sight : SKMatrix.Identity).MapPoint((old?.T ?? SKMatrix.Identity).MapPoint(at));
        var b = new TextBox { Text = old?.Words.Replace("\n", "\r\n") ?? "", AcceptsReturn = true, Background = new SolidColorBrush(Color.FromArgb(70, 11, 13, 15)), Foreground = Tone.Of(look.Color), CaretBrush = Tone.Of(look.Color), BorderThickness = new(1), BorderBrush = Tone.Track, FontFamily = new(Notes.Family(look.Face)), FontSize = look.Size * zoom, FontWeight = look.Bold ? FontWeights.Bold : FontWeights.Normal, MinWidth = 60, Padding = new(2, 0, 6, 0) }; TextBlock.SetLineHeight(b, look.Size * zoom * 1.33);
        var w = new Window { WindowStyle = WindowStyle.None, AllowsTransparency = true, Background = System.Windows.Media.Brushes.Transparent, ShowInTaskbar = false, Topmost = true, SizeToContent = SizeToContent.WidthAndHeight, Content = b, ResizeMode = ResizeMode.NoResize, Title = "Mashi", Left = -3000, Top = -3000 }; writing = new() { W = w, B = b, S = s, At = at, Old = old, T = old?.T ?? SKMatrix.Identity, Look = look }; var me = writing;
        w.Show(); var h = new WindowInteropHelper(w).Handle; SetEx(h, ExTool, true); SetWindowPos(h, TopMost, s.Area.Left + (int)((v.X - 5) * s.Scale), s.Area.Top + (int)((v.Y - 1) * s.Scale), 0, 0, NoSize); w.Activate(); b.Focus(); b.CaretIndex = b.Text.Length; b.PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; CommitWriting(); } }; w.Deactivated += (_, _) => { if (writing == me) CommitWriting(); }; RefreshKeys();
    }
    public void CommitWriting() {
        if (writing is not { } w) return; writing = null; var t = w.B.Text.Replace("\r", "").TrimEnd(); w.W.Close(); if (t != "") { var i = Item.OfText(t, w.Look, w.At); if (!w.T.IsIdentity) i = i.Moved(w.T); if (w.Old != null) { w.S.Page.Items.Add(i); w.S.Rebuild(); Changed(w.S); } else w.S.Commit(i); } else if (w.Old != null) Changed(w.S); RefreshKeys();
    }

    // The first minutes

    public FrameworkElement SetupPicker(Panel p) {
        var g = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 }; foreach (var (u, t) in new[] { (Setup.Study, "Notes and working\nover lessons"), (Setup.Teaching, "Pointing things out\nto others"), (Setup.Drawing, "Sketching, with the\nbrush to hand") }) { var i = Icons.Of(u.ToString(), 18); i.HorizontalAlignment = HorizontalAlignment.Center; var a = Ui.Text(u.ToString(), 14); a.HorizontalAlignment = HorizontalAlignment.Center; var n = Ui.Text(t, 11, Tone.Soft); n.TextAlignment = TextAlignment.Center; n.HorizontalAlignment = HorizontalAlignment.Center; var b = Ui.Press(Ui.Col(5, i, a, n), () => { var s = App.S; s.Setup = u; s.Simple = true; s.SnapShapes = u != Setup.Drawing; MoreOpen = false; Select(Tool.Of(PenKind.Pen)); RefreshKeys(); }, 14, () => App.S.Setup == u && App.S.Simple, p); b.Padding = new(6, 12, 6, 12); b.Margin = new(4); g.Children.Add(b); } return g;
    }
    void ShowHelp(Panel p, bool top) { help?.Vanish(); help = p; p.On = Home; p.Spot = z => { var f = Home.Free; return new(f.Left + (f.Width - z.Width) / 2, top ? f.Top + 20 * Home.Scale : f.Top + (f.Height - z.Height) / 2); }; p.Appear(); }
    public void CloseHelp() { Tour.End(); help?.Vanish(); help = null; }
    public void Welcome() {
        settings?.Close(); CloseFlyout(); var p = new Panel(null, 24); void Done(bool tour) { App.S.Welcomed = true; Tell(); if (tour) StartTour(); else CloseHelp(); } var buttons = Ui.Row(8, Ui.Button("Not now", () => Done(false)), Ui.Button("Show me how", () => Done(true))); buttons.HorizontalAlignment = HorizontalAlignment.Right;
        var c = Ui.Col(14, Ui.Col(2, Ui.Text("Welcome to Mashi", 21), Ui.Text("What will you use it for most? You can change this later in Settings.", 13, Tone.Soft)), SetupPicker(p), buttons); c.Margin = new(22); c.Width = 440; p.Body.Children.Add(c); ShowHelp(p, false);
    }
    public void StartTour() {
        App.S.Welcomed = true; settings?.Close(); CloseFlyout(); SetDrawing(true); Select(Tool.Of(PenKind.Pen)); var p = new Panel(null, 24); var dots = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center }; for (int i = 0; i < 3; i++) dots.Children.Add(new Ellipse { Width = 7, Height = 7, Margin = new(0, 0, 5, 0) }); var a = Ui.Text("", 15.5); var b = Ui.Text("", 12.5, Tone.Soft); var x = Ui.Text("Skip", 12.5); x.Margin = new(12, 3.5, 12, 3.5); var skip = Ui.Press(x, CloseHelp, 14, null, null, Tone.Faint, Tone.Edge); skip.VerticalAlignment = VerticalAlignment.Center; var r = Ui.Ends(Ui.Row(16, dots, Ui.Col(1, a, b)), skip); r.Width = 540; r.Margin = new(20, 13, 18, 13); p.Body.Children.Add(r);
        void Show() { if (Tour.Step == 0) { Tour.Moved -= Show; return; } var k = App.S.Keys[Act.Toggle].Label; (a.Text, b.Text) = Tour.Step switch { 1 => ("Write something, anywhere", App.S.MouseDraws ? "Hold the mouse button and move, or use your pen." : "Use your pen."), 2 => ("Now draw a rough circle", "Hold still before you let go, and it turns into a clean one."), 3 => ("Press " + k, "Mashi and your drawing step out of the way."), 4 => ($"Press {k} again", "Everything comes back just as you left it."), _ => ("That's all you need", "To click on something, press the arrow on the strip. Pick any tool to draw again.") }; x.Text = Tour.Step == 5 ? "Done" : "Skip"; for (int i = 0; i < 3; i++) ((Ellipse)dots.Children[i]).Fill = i + 1 < Math.Min(3, Tour.Step) || Tour.Step == 5 ? Tone.Steel : i + 1 == Math.Min(3, Tour.Step) ? Tone.Sky : Tone.Track; }
        ShowHelp(p, true); Tour.Moved += Show; Tour.Begin();
    }
    SettingsWindow settings; public SettingsWindow Settings => settings;
    public void OpenSettings(string tab = null) { CloseFlyout(); if (settings == null) { settings = new SettingsWindow(); settings.Closed += (_, _) => { settings = null; Recording = null; RefreshKeys(); }; settings.On = Home; settings.Appear(); } if (tab != null) settings.Go(tab); settings.Activate(); }
}

/// Press the key, move towards a slot, let go.
public class Ring {
    public class Dialed { public double First, Lo, Hi, Bend, Place; public uint? Colour; public Action<double> Set; public Dialed(double v, double lo, double hi, double bend, uint? c, Action<double> set) { First = v; Lo = lo; Hi = hi; Bend = bend; Colour = c; Set = set; Place = Math.Pow(Math.Clamp((v - lo) / (hi - lo), 0, 1), 1 / bend); } public double Value { get { double v = Lo + Math.Pow(Place, Bend) * (Hi - Lo); return v < 10 ? Math.Round(v, 1) : Math.Round(v); } } public const double Sweep = 5.2; public static readonly double Start = Math.PI / 2 + (2 * Math.PI - Sweep) / 2; public double Angle => Start + Place * Sweep; }
    const double Thick = 50, Out = 8; readonly RingMenu menu; readonly Panel panel; readonly POINT center; readonly float z; readonly double d; double angle = -Math.PI / 2, near; public int? HotAt; public readonly Dialed Dial; double? grip; public bool Turned; bool pressed; readonly Face face;
    public string Hot => HotAt is int i && i < menu.Items.Count ? menu.Items[i] : null; public Panel Panel => panel; public POINT Center => center; public double Diameter => d;
    public Ring(RingMenu m, Dialed dial, Display on) {
        menu = m; Dial = dial; d = m.Size; z = on.Scale; GetCursorPos(out center); int half = (int)((d / 2 + Out + 4) * z); center.X = Math.Clamp(center.X, on.Area.Left + half, Math.Max(on.Area.Left + half, on.Area.Right - half)); center.Y = Math.Clamp(center.Y, on.Area.Top + half, Math.Max(on.Area.Top + half, on.Area.Bottom - half));
        face = new Face(this) { Width = d + 2 * Out + 4, Height = d + 2 * Out + 4 }; panel = new Panel(face, 0) { On = on, IsHitTestVisible = false }; panel.Plate.Form = s => Band(s.Width / 2, s.Height / 2, 0); panel.Spot = s => new(center.X - s.Width / 2, center.Y - s.Height / 2);
        panel.Circle = true; panel.Appear(); CompositionTarget.Rendering += Step;
    }
    public void Close() { CompositionTarget.Rendering -= Step; panel.Vanish(); }
    double Swell(double t) { double w = Math.Min(0.72, Math.Max(0.4, 2 * Math.PI / Math.Max(1, menu.Items.Count) * 0.8)), x = Math.IEEERemainder(t - angle, 2 * Math.PI) / w; return near * Math.Exp(-x * x); }
    double Middle(double k) => d / 2 - Thick / 2 + 3 * k;
    Geometry Band(double cx, double cy, double less) { var g = new StreamGeometry { FillRule = FillRule.EvenOdd }; using (var c = g.Open()) foreach (bool outer in new[] { true, false }) for (int i = 0; i <= 150; i++) { double t = i / 150.0 * 2 * Math.PI, k = Swell(t), r = outer ? d / 2 + Out * k - less : d / 2 - Thick - 2 * k + less; var p = new Point(cx + Math.Cos(t) * r, cy + Math.Sin(t) * r); if (i == 0) c.BeginFigure(p, true, true); else c.LineTo(p, true, true); } g.Freeze(); return g; }
    void Step(object o, EventArgs e) { GetCursorPos(out var p); Point_((p.X - center.X) / z, (p.Y - center.Y) / z); double to = HotAt != null || Dial != null ? 1 : 0; near += (to - near) * 0.3; panel.Plate.InvalidateVisual(); face.InvalidateVisual(); }
    void Point_(double x, double y) {
        double r = Math.Sqrt(x * x + y * y), t = Math.Atan2(y, x);
        if (Dial != null) { if (r < 22) { grip = null; return; } if (grip is double g) { double by = Math.IEEERemainder(t - g, 2 * Math.PI), was = Dial.Value; Dial.Place = Math.Clamp(Dial.Place + by / Dialed.Sweep, 0, 1); if (Dial.Value != was) { Dial.Set(Dial.Value); Turned = true; } } grip = t; angle = Dial.Angle; return; }
        int n = menu.Items.Count; HotAt = r < 26 || n == 0 ? null : ((int)Math.Round((t + Math.PI / 2) / (2 * Math.PI) * n) % n + n) % n; if (HotAt != null) angle = near < 0.1 ? t : angle + Math.IEEERemainder(t - angle, 2 * Math.PI) * 0.45;
    }
    public void Press() => pressed = true;
    public void Release() { if (!pressed) return; pressed = false; GetCursorPos(out var p); Point_((p.X - center.X) / z, (p.Y - center.Y) / z); Conductor.Me.CloseRing(Dial != null ? null : Hot); }
    class Face : FrameworkElement {
        readonly Ring r; readonly List<Visual> none = new(); public Face(Ring r) { this.r = r; }
        void Word(DrawingContext c, string t, double x, double y, double size, Brush b) { var f = new FormattedText(t, System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface(Tone.Face, FontStyles.Normal, FontWeights.Medium, FontStretches.Normal), size, b, 1.5); double w = f.Width + 20, h = f.Height + 6; c.DrawRoundedRectangle(new SolidColorBrush(Color.FromArgb(225, 11, 13, 15)), new Pen(Tone.Edge, 1), new(x - w / 2, y - h / 2, w, h), h / 2, h / 2); c.DrawText(f, new(x - f.Width / 2, y - f.Height / 2)); }
        protected override void OnRender(DrawingContext c) {
            double m = ActualWidth / 2; int n = r.menu.Items.Count;
            if (r.Dial is { } q) { for (int i = 0; i < 25; i++) { double k = i / 24.0, t = Dialed.Start + k * Dialed.Sweep, s = (2.5 + 7.5 * k) / 2; c.DrawEllipse(k <= q.Place + 0.001 ? Tone.Text : Tone.Track, null, new(m + Math.Cos(t) * r.Middle(0), m + Math.Sin(t) * r.Middle(0)), s, s); } c.DrawEllipse(Tone.White, new Pen(Tone.Of(0, 0.4), 1), new(m + Math.Cos(q.Angle) * r.Middle(1), m + Math.Sin(q.Angle) * r.Middle(1)), 8.5, 8.5); double size = Math.Min(r.d - Thick * 2 - 22, q.Value) / 2; c.DrawEllipse(q.Colour is uint u ? Tone.Of(u) : Tone.Lift, new Pen(Tone.Text, 1.2), new(m, m), size, size); Word(c, Ui.Points(q.Value), m, m + r.d / 2 - Thick - 6, 13, Tone.Text); return; }
            var line = new Pen(Tone.Track, 1); for (int i = 0; n > 1 && i < n; i++) { double t = (i + 0.5) / n * 2 * Math.PI - Math.PI / 2, k = r.Swell(t), a = r.d / 2 - Thick - 2 * k + 9, b = r.d / 2 + Out * k - 9; c.DrawLine(line, new(m + Math.Cos(t) * a, m + Math.Sin(t) * a), new(m + Math.Cos(t) * b, m + Math.Sin(t) * b)); }
            for (int i = 0; i < n; i++) { double t = (double)i / n * 2 * Math.PI - Math.PI / 2, k = r.Swell(t), s = 1 + 0.3 * k, x = m + Math.Cos(t) * r.Middle(k), y = m + Math.Sin(t) * r.Middle(k); string a = r.menu.Items[i]; if (a.StartsWith("Colour.")) { c.DrawEllipse(Tone.Of(App.S.Palette[int.Parse(a[7..])]), new Pen(r.HotAt == i ? Tone.White : Tone.Track, 1.2), new(x, y), 10.5 * s, 10.5 * s); continue; } c.PushTransform(new TranslateTransform(x, y)); c.PushTransform(new ScaleTransform(0.88 * s, 0.88 * s)); c.PushTransform(new TranslateTransform(-12, -12)); bool dots = a is "More" or "Pen.Airbrush" or "Eraser.Soft"; c.DrawGeometry(null, new Pen(r.HotAt == i ? Tone.White : Tone.Soft, dots ? 2.6 : 1.6) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round, LineJoin = PenLineJoin.Round }, Icons.Shape(a)); c.Pop(); c.Pop(); c.Pop(); }
            if (r.Hot is string h) Word(c, Act.Title(h), m, m, 12.5, Tone.Text);
        }
    }
}

/// Drag over a part of the screen.
public class RegionPicker : Window {
    public event Action<RECT> Done; readonly Display on; Point from; bool down; readonly Rectangle box = new() { Stroke = Tone.White, StrokeThickness = 1.4, Visibility = Visibility.Hidden }; readonly System.Windows.Shapes.Path dim = new() { Fill = new SolidColorBrush(Color.FromArgb(105, 0, 0, 0)) };
    public RegionPicker(Display d) {
        on = d; WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = new SolidColorBrush(Color.FromArgb(1, 0, 0, 0)); ShowInTaskbar = false; Topmost = true; ResizeMode = ResizeMode.NoResize; Left = Top = -4000; Width = Height = 10; Cursor = System.Windows.Input.Cursors.Cross; var c = new Canvas(); c.Children.Add(dim); c.Children.Add(box); var t = Ui.Text("Drag over what you want on the board. Esc cancels.", 14); t.Margin = new(0, 40, 0, 0); var g = new Grid(); g.Children.Add(c); t.HorizontalAlignment = HorizontalAlignment.Center; t.VerticalAlignment = VerticalAlignment.Top; g.Children.Add(t); Content = g;
        SourceInitialized += (_, _) => { var h = new WindowInteropHelper(this).Handle; SetEx(h, ExTool, true); SetWindowPos(h, TopMost, d.Area.Left, d.Area.Top, d.Area.Width, d.Area.Height, 0); }; SizeChanged += (_, _) => Shade(default); KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
        MouseLeftButtonDown += (_, e) => { from = e.GetPosition(this); down = true; CaptureMouse(); }; MouseMove += (_, e) => { if (down) Shade(new Rect(from, e.GetPosition(this))); }; MouseRightButtonUp += (_, _) => Close();
        MouseLeftButtonUp += (_, e) => { if (!down) return; down = false; ReleaseMouseCapture(); var r = new Rect(from, e.GetPosition(this)); Close(); if (r.Width < 6 || r.Height < 6) return; float z = on.Scale; var q = new RECT { Left = on.Area.Left + (int)(r.Left * z), Top = on.Area.Top + (int)(r.Top * z), Right = on.Area.Left + (int)(r.Right * z), Bottom = on.Area.Top + (int)(r.Bottom * z) }; Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => Done?.Invoke(q))); };
    }
    void Shade(Rect r) { var all = new RectangleGeometry(new(0, 0, ActualWidth, ActualHeight)); dim.Data = r.Width > 0 ? new CombinedGeometry(GeometryCombineMode.Exclude, all, new RectangleGeometry(r)) : all; box.Visibility = r.Width > 0 ? Visibility.Visible : Visibility.Hidden; if (r.Width > 0) { Canvas.SetLeft(box, r.Left); Canvas.SetTop(box, r.Top); box.Width = r.Width; box.Height = r.Height; } }
}
