using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows.Threading;
using SkiaSharp;
using static Mashi.Win32;

namespace Mashi;

/// A straightedge on the glass. Lines started beside it run along it.
public class Ruler {
    public const float Long = 640, Wide = 54, End = 90; public SKPoint At; public float Angle, Mm = 3.78f; public bool Held;
    SKPoint Dir => new(MathF.Cos(Angle), MathF.Sin(Angle));
    public (float U, float V) Place(SKPoint p) { var d = Dir; float x = p.X - At.X, y = p.Y - At.Y; return (x * d.X + y * d.Y, -x * d.Y + y * d.X); }
    public int Part(SKPoint p) { var (u, v) = Place(p); return MathF.Abs(v) > Wide / 2 || MathF.Abs(u) > Long / 2 ? 0 : MathF.Abs(u) > Long / 2 - End ? 2 : 1; }
    /// The nearest place on the edge beside a point, as far off it as the nib is wide.
    public Func<SKPoint, SKPoint> Guide(SKPoint p, float within, float off) {
        var (u, v) = Place(p); float gap = MathF.Abs(v) - Wide / 2; if (gap < 0 || gap > within || MathF.Abs(u) > Long / 2 + 12) return null;
        var d = Dir; float s = v > 0 ? 1 : -1; var c = At; var n = new SKPoint(-d.Y * s, d.X * s); return q => { float t = (q.X - c.X) * d.X + (q.Y - c.Y) * d.Y, o = Wide / 2 + off; return new(c.X + d.X * t + n.X * o, c.Y + d.Y * t + n.Y * o); };
    }
    public SKRect Bounds => new SKRect(At.X, At.Y, At.X, At.Y).Grow(Long / 2 + 40);
    public void Draw(SKCanvas c) {
        c.Save(); c.Translate(At.X, At.Y); c.RotateRadians(Angle); var r = new SKRect(-Long / 2, -Wide / 2, Long / 2, Wide / 2);
        using var p = new SKPaint { IsAntialias = true, Color = new(0x0B, 0x0D, 0x0F, 190) }; c.DrawRoundRect(r, 9, 9, p); p.Style = SKPaintStyle.Stroke; p.Color = new(255, 255, 255, 60); c.DrawRoundRect(r.Grow(-0.5f), 9, 9, p);
        int n = (int)((Long - 28) / Mm); using var f = Notes.Font(new TextLook { Size = 10 }); using var t = new SKPaint { IsAntialias = true, Color = new(0xB3, 0xB8, 0xBB) };
        for (int i = 0; i <= n; i++) { float x = -Long / 2 + 14 + i * Mm, l = i % 10 == 0 ? 13 : i % 5 == 0 ? 9 : 5; p.Color = new(240, 240, 240, (byte)(i % 10 == 0 ? 215 : 105)); p.StrokeWidth = i % 10 == 0 ? 1 : 0.75f; foreach (float s in new[] { -1f, 1f }) c.DrawLine(x, s * (Wide / 2 - 2), x, s * (Wide / 2 - 2 - l), p); if (i % 10 == 0 && i > 0 && MathF.Abs(x) > 30) c.DrawText((i / 10).ToString(), x, 4, SKTextAlign.Center, f, t); }
        int deg = (int)MathF.Round(-Angle * 180 / MathF.PI) % 180; if (deg < 0) deg += 180; using var big = Notes.Font(new TextLook { Size = 13 }); t.Color = SKColors.White; c.DrawText(deg + "°", 0, 5, SKTextAlign.Center, big, t); c.Restore();
    }
}

/// One clear sheet over a screen, or the small board. It takes the pen, draws the ink and shows it.
public class Sheet {
    public readonly IntPtr Hwnd; public RECT Area; public float Scale; public readonly bool Pane; public bool Board; public string Name; public Page Page; public bool Catches { get; private set; }
    int w, h; IntPtr dc, bmp, bits, was; SKSurface screen; SKBitmap store; SKCanvas ink; SKImage inkImage; byte alpha = 255; SKRect dirty;
    public Ruler Ruler; static IntPtr ring; public static bool Hidden; readonly DispatcherTimer clock;

    public Sheet(RECT area, float scale, bool pane) {
        Area = area; Scale = scale; Pane = pane;
        Hwnd = Create(pane ? "MashiBoard" : "MashiSheet", Proc, ExLayered | ExTool | ExNoActivate | ExTop | (pane ? 0 : ExTransparent), area.Left, area.Top, area.Width, area.Height); QuietPen(Hwnd);
        Catches = pane; clock = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(15) }; clock.Tick += (_, _) => Tick(); Size();
    }
    void Size() {
        Free(); w = Math.Max(1, Area.Width); h = Math.Max(1, Area.Height); dc = CreateCompatibleDC(IntPtr.Zero); bmp = Dib(w, h, out bits); was = SelectObject(dc, bmp);
        var i = new SKImageInfo(w, h, SKColorType.Bgra8888, SKAlphaType.Premul); screen = SKSurface.Create(i, bits, w * 4); store = new SKBitmap(i); store.Erase(SKColors.Transparent); ink = new SKCanvas(store); inkImage = SKImage.FromPixels(i, store.GetPixels(), store.RowBytes);
    }
    void Free() { if (dc == IntPtr.Zero) return; screen.Dispose(); inkImage.Dispose(); ink.Dispose(); store.Dispose(); SelectObject(dc, was); DeleteObject(bmp); DeleteDC(dc); dc = IntPtr.Zero; }
    public void Close() { clock.Stop(); DestroyWindow(Hwnd); Free(); }
    public void Show(bool on) { if (on) { Rebuild(); SetWindowPos(Hwnd, TopMost, 0, 0, 0, 0, NoMove | NoSize | NoAct | Win32.Show); } else ShowWindow(Hwnd, 0); }
    public void Fade(double a) { alpha = (byte)Math.Clamp(a * 255, 0, 255); Present(Hwnd, dc, Area.Left, Area.Top, w, h, alpha, new RECT { Right = 1, Bottom = 1 }); }
    public void Catch(bool on) { if (Pane || Catches == on) return; Catches = on; SetEx(Hwnd, ExTransparent, !on); if (!on) Hover(null); }

    public SKRect View => new(0, 0, w / Scale, h / Scale);
    public SKPoint ToView(float x, float y) => new((x - Area.Left) / Scale, (y - Area.Top) / Scale);
    SKMatrix Sight => Board ? Page.Sight : SKMatrix.Identity;
    public SKPoint ToPage(SKPoint v) => Sight.Inverse().MapPoint(v);
    SKRect OnView(SKRect page) => Sight.MapRect(page).Grow(1);
    float Near(float d) => d / Sight.Scale();

    // Showing

    public void Rebuild() { Paint(new(-1e7f, -1e7f, 1e7f, 1e7f)); Redraw(View); Flush(); }
    /// Draws the page again inside one area of it.
    void Paint(SKRect page) {
        var v = SKRect.Intersect(OnView(page), View.Grow(1)); if (v.IsEmpty) return; var px = new SKRectI((int)MathF.Floor(v.Left * Scale), (int)MathF.Floor(v.Top * Scale), (int)MathF.Ceiling(v.Right * Scale), (int)MathF.Ceiling(v.Bottom * Scale));
        ink.Save(); ink.ClipRect(px); ink.Clear(SKColors.Transparent); ink.Scale(Scale); var m = Sight; ink.Concat(in m); var clip = m.Inverse().MapRect(new SKRect(px.Left / Scale, px.Top / Scale, px.Right / Scale, px.Bottom / Scale));
        foreach (var i in Page.Items) if (!lifted || !Picked.Contains(i.Id)) i.Draw(ink, clip); ink.Restore(); Redraw(v);
    }
    void Stamp(Item i) { ink.Save(); ink.Scale(Scale); var m = Sight; ink.Concat(in m); i.Draw(ink, i.Bounds); ink.Restore(); Redraw(OnView(i.Bounds)); }
    public void Redraw(SKRect view) { dirty = dirty.Or(view); }
    public void Flush() {
        if (dirty.IsEmpty) return; var d = new RECT { Left = Math.Clamp((int)MathF.Floor(dirty.Left * Scale) - 1, 0, w), Top = Math.Clamp((int)MathF.Floor(dirty.Top * Scale) - 1, 0, h), Right = Math.Clamp((int)MathF.Ceiling(dirty.Right * Scale) + 1, 0, w), Bottom = Math.Clamp((int)MathF.Ceiling(dirty.Bottom * Scale) + 1, 0, h) };
        dirty = SKRect.Empty; if (d.Width <= 0 || d.Height <= 0) return; var c = screen.Canvas; var px = new SKRect(d.Left, d.Top, d.Right, d.Bottom); var v = new SKRect(px.Left / Scale, px.Top / Scale, px.Right / Scale, px.Bottom / Scale);
        // Almost clear rather than clear: fully clear pixels would let the pen through.
        c.Save(); c.ClipRect(px); c.Clear(Board && !Pane ? SKColors.Transparent : new SKColor(0, 0, 0, 1)); var s = App.S; SKPath round = null;
        if (Pane) { round = new SKPath(); round.AddRoundRect(new SKRect(0, 0, w, h), 14 * Scale, 14 * Scale); c.ClipPath(round, SKClipOperation.Intersect, true); }
        if (Board) { c.Save(); c.Scale(Scale); Texture.DrawPaper(c, v, s.BoardTone, s.BoardPattern, Page.Zoom, Page.At); c.Restore(); }
        bool rubs = live is StrokeBuilder { Style.Erases: true }, seen = Board || !Hidden; var m = Sight; var clip = m.Inverse().MapRect(v);
        if (seen) {
            if (rubs) c.SaveLayer(px, null); c.DrawImage(inkImage, px, px, new SKSamplingOptions(SKFilterMode.Nearest));
            if (rubs) { c.Save(); c.Scale(Scale); c.Concat(in m); var e = (StrokeBuilder)live; Ink.Draw(c, e.All, e.Style, clip); c.Restore(); c.Restore(); }
        }
        c.Scale(Scale);
        if (seen) {
            c.Save(); c.Concat(in m); if (!rubs && live is StrokeBuilder b) Ink.Draw(c, b.All, b.Style, clip);
            foreach (var f in fades) { float k = f.Now; if (k <= 0) continue; var st = f.Style.Copy(); st.Opacity *= k; Ink.Draw(c, f.S, st, clip); }
            if (live is Shaped z) { if (z.Snapped) z.Made.Draw(c, clip); else ShapeInk.Draw(c, z.Kind, z.Look, z.A, z.B, z.T, clip); }
            if (lifted && carried != null) { var t = move; c.Concat(in t); c.DrawImage(carried, carriedAt, new SKSamplingOptions(SKFilterMode.Linear)); }
            c.Restore();
        }
        Chrome(c); c.Restore(); round?.Dispose();
        if (Pane) { c.Save(); c.ClipRect(px); using var p = new SKPaint { IsAntialias = true, Style = SKPaintStyle.Stroke, StrokeWidth = Scale, Color = (s.BoardTone == BoardTone.Dark ? SKColors.White : SKColors.Black).WithAlpha(50) }; c.DrawRoundRect(new SKRect(0, 0, w, h).Grow(-Scale / 2), 14 * Scale, 14 * Scale, p); p.Style = SKPaintStyle.Fill; p.Color = p.Color.WithAlpha(90); c.DrawRoundRect(w / 2f - 22 * Scale, 8 * Scale, 44 * Scale, 4 * Scale, 2 * Scale, 2 * Scale, p); c.Restore(); }
        screen.Flush(); Present(Hwnd, dc, Area.Left, Area.Top, w, h, alpha, d);
    }
    static readonly SKColor blue = new(0x4D, 0xA3, 0xFF);
    /// Everything that belongs to the tools and not to the drawing.
    void Chrome(SKCanvas c) {
        using var p = new SKPaint { IsAntialias = true, Style = SKPaintStyle.Stroke, StrokeJoin = SKStrokeJoin.Round, StrokeCap = SKStrokeCap.Round };
        void Line(SKPath q, float over = 1.2f) { p.Style = SKPaintStyle.Stroke; p.StrokeWidth = over + 1.5f; p.Color = new(0, 0, 0, 140); c.DrawPath(q, p); p.StrokeWidth = over; p.Color = new(255, 255, 255, 240); c.DrawPath(q, p); }
        if (live is List<SKPoint> l && l.Count > 1) { using var q = new SKPath(); q.AddPoly(l.Select(Sight.MapPoint).ToArray(), false); using var f = new SKPath(q); p.Style = SKPaintStyle.Fill; p.Color = blue.WithAlpha(26); c.DrawPath(f, p); Line(q, 1.4f); }
        if (Frame != null) {
            var f = Frame.Then(move).Then(Sight); var k = f.Corners; using var q = new SKPath(); q.AddPoly(k, true); var (from, at) = f.Knob(View); q.MoveTo(from); q.LineTo(at); Line(q);
            foreach (var g in k.Append(at)) { p.Style = SKPaintStyle.Fill; p.Color = SKColors.White; float r = g == at ? 6 : 4.5f; c.DrawCircle(g, r, p); p.Style = SKPaintStyle.Stroke; p.StrokeWidth = 1; p.Color = new(0, 0, 0, 180); c.DrawCircle(g, r, p); }
        }
        Ruler?.Draw(c); DrawLaser(c);
        if (hover is SKPoint o && App.S.Tool.Kind == ToolKind.Eraser && App.S.Tool.Eraser != EraserKind.Area) { using var q = new SKPath(); q.AddCircle(o.X, o.Y, (float)App.S.Eraser.Size / 2); Line(q, 1); }
    }
    SKPoint? hover;
    void Hover(SKPoint? v) { void R() { if (hover is SKPoint p) Redraw(new SKRect(p.X, p.Y, p.X, p.Y).Grow((float)App.S.Eraser.Size / 2 + 4)); } if (App.S.Tool.Kind != ToolKind.Eraser && hover == null) return; R(); hover = App.S.Tool.Kind == ToolKind.Eraser ? v : null; R(); Flush(); }

    // Laser and fading ink

    class Fading { public List<Sample> S; public InkStyle Style; public double From; public double After, Time; public float Now => (float)Math.Clamp(1 - (Item.Now - From - After) / Math.Max(0.05, Time), 0, 1); public SKRect Box; }
    readonly List<Fading> fades = new(); readonly List<(SKPoint P, double At, bool New)> beam = new(); bool beaming;
    void DrawLaser(SKCanvas c) {
        if (beam.Count == 0) return; double now = Item.Now, life = App.S.Laser.Stays; float r = (float)App.S.Laser.Size / 2; var col = App.S.Laser.Color; var run = new List<Sample>();
        void Out() { if (run.Count == 0) return; foreach (var (k, color) in new[] { (1.9f, col.Sk(0.28f)), (0.9f, col.Sk()), (0.34f, new SKColor((byte)(col.Sk().Red * 0.35 + 166), (byte)(col.Sk().Green * 0.35 + 166), (byte)(col.Sk().Blue * 0.35 + 166))) }) { using var m = Ink.Shape(run.Select(s => new Sample(s.X, s.Y, s.R * k, 1)).ToList(), 0, run.Count - 1, new InkStyle(), new(-1e6f, -1e6f, 1e6f, 1e6f)); using var p = new SKPaint { IsAntialias = true, Color = color }; c.DrawPath(m, p); } run.Clear(); }
        foreach (var b in beam) { if (b.New) Out(); run.Add(new(b.P.X, b.P.Y, r * (float)Math.Clamp(1 - (now - b.At - life) / 0.45, 0.02, 1), 1)); } Out();
    }
    SKRect BeamBox => beam.Count == 0 ? SKRect.Empty : Geo.Frame(beam.Select(b => b.P)).Grow((float)App.S.Laser.Size * 1.2f + 4);
    public bool Busy => live != null || grip != Pose.Grip.None;

    // Work that goes on by itself

    (SKPoint At, double Since) rest; List<SKPoint> trail;
    void Tick() {
        double now = Item.Now; bool more = false;
        if (beam.Count > 0) { Redraw(BeamBox); if (beaming) beam[^1] = (beam[^1].P, now, beam[^1].New); beam.RemoveAll(b => now - b.At > App.S.Laser.Stays + 0.45); more = true; }
        if (fades.Count > 0) { foreach (var f in fades) if (now - f.From > f.After - 0.05) Redraw(OnView(f.Box)); fades.RemoveAll(f => f.Now <= 0); more = true; }
        if (trail != null && live is StrokeBuilder b && !b.Style.Erases) {
            more = true;
            if (now - rest.Since > 0.42) { rest.Since = double.MaxValue; if (Snap.Read(trail) is { } f) { Redraw(OnView(Ink.Bounds(b.All))); live = new Shaped { Kind = f.Kind, A = f.A, B = f.B, T = f.T, From = rest.At, By = new(b.All, b.Style) }; ((Shaped)live).Make(); trail = null; Redraw(OnView(((Shaped)live).Box)); } }
        }
        Flush(); if (!more) clock.Stop();
    }

    // Drawing

    class Shaped { public ShapeKind Kind; public ShapeLook Look; public SKPoint A, B, From; public SKMatrix T = SKMatrix.Identity; public Tidied By; public Item Made; public bool Snapped => By != null; public void Make() => Made = By.Made(Kind, A, B, T); public SKRect Box => Snapped ? Made.Bounds : T.MapRect(ShapeInk.Bounds(Kind, Look, A, B)); }
    object live; bool byPen; Func<SKPoint, SKPoint> guide; SKPoint last; bool rubbed, loopCuts; (SKPoint Was, SKPoint At, SKPoint Ruler, float Angle)? pulling; int rulerPart;
    public static Func<bool> Shift = () => (GetAsyncKeyState(0x10) & 0x8000) != 0;

    /// The small board moves by its top and changes size at its edges: 1 left, 2 right, 4 top, 8 bottom, 16 moves.
    int Zone(SKPoint v) {
        if (!Pane) return 0; float W = w / Scale, H = h / Scale; int z = (v.X < 7 ? 1 : v.X > W - 8 ? 2 : 0) | (v.Y < 5 ? 4 : v.Y > H - 8 ? 8 : 0);
        if (v.X < 18 && v.Y < 18) z = 5; else if (v.X > W - 18 && v.Y < 18) z = 6; else if (v.X < 18 && v.Y > H - 18) z = 9; else if (v.X > W - 18 && v.Y > H - 18) z = 10; return z != 0 ? z : v.Y < 24 ? 16 : 0;
    }
    class Shift_ { public int Z; public RECT Was; public POINT From; }
    void Carry(Shift_ m) {
        GetCursorPos(out var p); int dx = p.X - m.From.X, dy = p.Y - m.From.Y, lw = (int)(300 * Scale), lh = (int)(220 * Scale); var r = m.Was; if (m.Z == 16) { r.Left += dx; r.Right += dx; r.Top += dy; r.Bottom += dy; }
        else { if ((m.Z & 1) != 0) r.Left = Math.Min(r.Left + dx, r.Right - lw); if ((m.Z & 2) != 0) r.Right = Math.Max(r.Right + dx, r.Left + lw); if ((m.Z & 4) != 0) r.Top = Math.Min(r.Top + dy, r.Bottom - lh); if ((m.Z & 8) != 0) r.Bottom = Math.Max(r.Bottom + dy, r.Top + lh); }
        SetWindowPos(Hwnd, IntPtr.Zero, r.Left, r.Top, r.Width, r.Height, NoZ | NoAct);
    }

    public bool Hand; // the board moves instead of being drawn on
    public void Begin(SKPoint v, float pressure, bool pen, bool erase, bool hand, float lean) {
        if (Busy) return; var s = App.S; var p = ToPage(v); byPen = pen; last = v; Conductor.Me.Started(this); Hover(null);
        if (Zone(v) is > 0 and var edge) { GetCursorPos(out var at); live = new Shift_ { Z = edge, Was = Area, From = at }; return; }
        if (Ruler is { } r && r.Part(v) is > 0 and var part) { rulerPart = part; r.Held = true; pulling = (v, v, r.At, r.Angle); live = r; return; }
        if (Board && (Hand || hand)) { pulling = (v, v, Page.At, 0); live = "pan"; return; }
        var t = erase && s.Tool.Kind != ToolKind.Eraser ? Tool.Of(s.LastEraser) : s.Tool;
        if (Frame != null) { var f = Frame.Then(Sight); var (g, i) = f.At(v, View); if (g != Pose.Grip.None && t == Tool.Lasso) { Grab(g, i, p); return; } Deselect(); }
        switch (t.Kind) {
            case ToolKind.Pen: {
                var k = t.Pen; var l = s.Pens[k]; var st = new InkStyle { Color = l.Color, Opacity = (float)l.Opacity, Texture = (float)l.Texture };
                if (k == PenKind.Highlighter) { st.Nib = Nib.Chisel; st.Nibs = -(float)(l.Angle * Math.PI / 180); } else if (k == PenKind.Airbrush) { st.Nib = Nib.Spray; st.Nibs = (float)l.Flow; }
                float z = Near(1); var b = new StrokeBuilder(st, l.Size * z, l.PressureSize, l.PressureOpacity, l.Smoothing); guide = Ruler?.Guide(v, 26, (float)l.Size / 2);
                live = b; if (guide == null && (s.SnapShapes || Tour.Step == 2) && k is not (PenKind.Fading or PenKind.Airbrush)) { trail = new() { p }; rest = (v, Item.Now); clock.Start(); }
                Redraw(OnView(b.Add(guide == null ? p : ToPage(guide(v)), pressure, k == PenKind.Pencil ? lean : 0))); break; }
            case ToolKind.Shape: { var look = s.Shape.Copy(); look.Size *= Near(1); guide = ShapeInk.IsOpen(t.Shape) ? Ruler?.Guide(v, 26, (float)s.Shape.Size / 2) : null; if (guide != null) p = ToPage(guide(v)); live = new Shaped { Kind = t.Shape, Look = look, A = p, B = p }; break; }
            case ToolKind.Eraser:
                if (t.Eraser == EraserKind.Area) { live = new List<SKPoint> { p }; loopCuts = true; }
                else if (t.Eraser == EraserKind.Stroke) { live = "strokes"; rubbed = false; Whole(p, p); }
                else { var b = new StrokeBuilder(new InkStyle { Erases = true, Nib = t.Eraser == EraserKind.Soft ? Nib.Spray : Nib.Round, Nibs = (float)s.Eraser.Strength }, s.Eraser.Size * Near(1), s.Eraser.PressureSize, 0, 0.2); live = b; Redraw(OnView(b.Add(p, pressure))); }
                break;
            case ToolKind.Lasso: live = new List<SKPoint> { p }; loopCuts = false; break;
            case ToolKind.Laser: beam.Add((v, Item.Now, true)); beaming = true; live = "laser"; clock.Start(); Redraw(BeamBox); break;
            case ToolKind.Text: Conductor.Me.Write(this, p, Page.Items.FindLast(i => i.Kind == ItemKind.Text && i.Hit(p, 2))); break;
        }
        Flush();
    }
    public void Move(SKPoint v, float pressure, float lean) {
        var p = ToPage(v); if (grip != Pose.Grip.None) { Drag(p); return; }
        switch (live) {
            case StrokeBuilder b:
                if (trail != null) { trail.Add(p); if (Geo.Dist(v, rest.At) > 3.5f) rest = (v, Item.Now); }
                Redraw(OnView(b.Add(guide == null ? p : ToPage(guide(v)), pressure, App.S.Tool == Tool.Of(PenKind.Pencil) ? lean : 0))); break;
            case Shaped z:
                Redraw(OnView(z.Box)); if (z.Snapped) { if (Geo.Dist(v, z.From) > 4) { var f = ToPage(z.From); float dx = p.X - f.X, dy = p.Y - f.Y; if (ShapeInk.IsOpen(z.Kind)) z.B = new(z.B.X + dx, z.B.Y + dy); else z.T = z.T.Then(SKMatrix.CreateTranslation(dx, dy)); z.From = v; z.Make(); } }
                else { if (guide != null) p = ToPage(guide(v)); z.B = z.Look.Regular || Shift() ? ShapeInk.Constrain(z.Kind, z.A, p) : p; } Redraw(OnView(z.Box)); break;
            case List<SKPoint> l: if (Geo.Dist(l[^1], p) > Near(1.5f)) { l.Add(p); Redraw(OnView(Geo.Frame(l)).Grow(4)); } break;
            case Mashi.Ruler r: {
                var (was, _, at, angle) = pulling.Value; Redraw(r.Bounds); if (rulerPart == 1) r.At = new(at.X + v.X - was.X, at.Y + v.Y - was.Y);
                else { float a = angle + MathF.Atan2(v.Y - at.Y, v.X - at.X) - MathF.Atan2(was.Y - at.Y, was.X - at.X), step = MathF.PI / 12, n = MathF.Round(a / step) * step; r.Angle = MathF.Abs(a - n) < 1.3f * MathF.PI / 180 ? n : a; } Redraw(r.Bounds); break; }
            case Shift_ m: Carry(m); return;
            case "pan": Page.At = new(pulling.Value.Ruler.X + v.X - pulling.Value.Was.X, pulling.Value.Ruler.Y + v.Y - pulling.Value.Was.Y); Rebuild(); Conductor.Me.Sighted(); break;
            case "strokes": Whole(ToPage(last), p); break;
            case "laser": if (Geo.Dist(beam.Count > 0 ? beam[^1].P : default, v) > 1) beam.Add((v, Item.Now, beam.Count == 0)); Redraw(BeamBox); break;
        }
        last = v; Flush();
    }
    public void End() {
        if (grip != Pose.Grip.None) { Drop(); return; } var l = live; live = null; trail = null; guide = null; beaming = false;
        switch (l) {
            case StrokeBuilder b: {
                var d = b.Finish(); if (b.Samples.Count == 0) break;
                if (b.Style.Erases) { Rub(Item.OfInk(b.Style, b.Samples)); Redraw(OnView(Ink.Bounds(b.Samples))); }
                else if (App.S.Tool == Tool.Of(PenKind.Fading)) { var k = App.S.Pens[PenKind.Fading]; fades.Add(new() { S = b.Samples, Style = b.Style, From = Item.Now, After = k.FadeAfter, Time = k.FadeTime, Box = Ink.Bounds(b.Samples) }); clock.Start(); }
                else { Commit(Item.OfInk(b.Style, b.Samples)); if (b.Samples.Count > 5) Tour.Drew(false); }
                break; }
            case Shaped z: if (z.Snapped || Geo.Dist(z.A, z.B) > Near(2)) { Commit(z.Snapped ? z.Made : Item.OfShape(z.Kind, z.Look, z.A, z.B, z.T)); if (z.Snapped) Tour.Drew(true); } Redraw(OnView(z.Box)); break;
            case List<SKPoint> q: Redraw(OnView(Geo.Frame(q)).Grow(6)); float far = q.Max(x => Geo.Dist(x, q[0])); if (loopCuts) { if (q.Count > 2) Rub(Item.OfCut(q.ToArray())); } else Choose(far < Near(8) ? SmartLasso.Doodle(q[0], Page.Items) : SmartLasso.Pick(Page.Items, q)); break;
            case Mashi.Ruler r: r.Held = false; break;
            case "pan": Conductor.Me.SaveSoon(); break;
        }
        Flush(); Conductor.Me.Ended(this);
    }
    public void Cancel() { if (live == null && grip == Pose.Grip.None) return; if (grip != Pose.Grip.None) { move = SKMatrix.Identity; Drop(); } live = null; trail = null; beaming = false; Redraw(View); Flush(); }
    public void Commit(Item i) { Page.Remember(); Page.Items.Add(i); Stamp(i); Flush(); Conductor.Me.Changed(this); }
    void Rub(Item e) {
        var hit = Page.Items.Where(i => i.Bounds.Meets(e.Bounds)).ToList(); if (hit.Count == 0) return; var next = new List<Item>(); bool any = false;
        foreach (var i in Page.Items) { if (!hit.Contains(i)) { next.Add(i); continue; } var left = i.Erased(e); any |= left.Count != 1 || left[0] != i; next.AddRange(left); }
        if (!any) return; Page.Remember(); Page.Items = next; Paint(e.Bounds.Grow(2)); foreach (var i in hit) Paint(i.Bounds); Conductor.Me.Changed(this);
    }
    void Whole(SKPoint a, SKPoint b) {
        float r = (float)App.S.Eraser.Size / 2 * Near(1) * 0.5f; int n = Math.Max(1, (int)(Geo.Dist(a, b) / MathF.Max(2, r))); var gone = new HashSet<Item>(); for (int k = 0; k <= n; k++) { var q = new SKPoint(a.X + (b.X - a.X) * k / n, a.Y + (b.Y - a.Y) * k / n); foreach (var i in Page.Items) if (!gone.Contains(i) && i.Hit(q, r)) gone.Add(i); }
        if (gone.Count == 0) return; if (!rubbed) { Page.Remember(); rubbed = true; } Page.Items = Page.Items.Where(i => !gone.Contains(i)).ToList(); foreach (var i in gone) Paint(i.Bounds); Conductor.Me.Changed(this);
    }

    // Selection

    public HashSet<int> Picked = new(); public Pose Frame; Pose.Grip grip; int corner; SKPoint grabbed; SKMatrix move = SKMatrix.Identity; bool lifted; SKImage carried; SKRect carriedAt;
    public List<Item> Chosen => Page.Items.Where(i => Picked.Contains(i.Id)).ToList();
    public void Choose(HashSet<int> ids) { Picked = ids; var c = Chosen; if (c.Count == 0) { Deselect(); return; } Frame = new(c.Aggregate(SKRect.Empty, (r, i) => r.Or(i.Bounds))); Redraw(View); Flush(); Conductor.Me.Selected(this); }
    public void Deselect() { if (Frame == null && Picked.Count == 0) return; Picked = new(); Frame = null; Redraw(View); Flush(); Conductor.Me.Selected(this); }
    void Grab(Pose.Grip g, int i, SKPoint p) {
        grip = g; corner = i; grabbed = p; move = SKMatrix.Identity; var c = Chosen; carriedAt = c.Aggregate(SKRect.Empty, (r, x) => r.Or(x.Bounds)); float z = MathF.Min(Scale * Sight.Scale(), MathF.Sqrt(40e6f / MathF.Max(1, carriedAt.Width * carriedAt.Height)));
        using (var s = SKSurface.Create(new SKImageInfo(Math.Max(1, (int)(carriedAt.Width * z)), Math.Max(1, (int)(carriedAt.Height * z)), SKColorType.Bgra8888, SKAlphaType.Premul))) { s.Canvas.Scale(z); s.Canvas.Translate(-carriedAt.Left, -carriedAt.Top); foreach (var x in c) x.Draw(s.Canvas, carriedAt); carried = s.Snapshot(); }
        lifted = true; Paint(carriedAt); Flush(); Conductor.Me.Selected(this);
    }
    void Drag(SKPoint p) { var d = OnView(move.MapRect(carriedAt)).Grow(50); move = Frame.Change(grip, corner, grabbed, p, Shift()); Redraw(d); Redraw(OnView(Frame.Then(move).T.MapRect(Frame.R)).Grow(50)); Flush(); }
    void Drop() { grip = Pose.Grip.None; lifted = false; var m = move; move = SKMatrix.Identity; carried?.Dispose(); carried = null; if (m.IsIdentity) { Paint(carriedAt); Redraw(View); Flush(); Conductor.Me.Selected(this); } else Alter(i => i.Moved(m), Frame.Then(m)); }
    /// Changes everything that is selected, as one step.
    public void Alter(Func<Item, Item> f, Pose frame = null, string tag = null) {
        if (Picked.Count == 0) return; var r = Chosen.Aggregate(SKRect.Empty, (a, i) => a.Or(i.Bounds)); Page.Remember(tag); Page.Items = Page.Items.Select(i => Picked.Contains(i.Id) ? f(i) : i).ToList(); var n = Chosen.Aggregate(SKRect.Empty, (a, i) => a.Or(i.Bounds));
        Frame = frame ?? (Frame.T.IsIdentity ? new(n) : Frame); Paint(r); Paint(n); Redraw(View); Flush(); Conductor.Me.Changed(this); Conductor.Me.Selected(this);
    }
    public void Discard() { var c = Chosen; if (c.Count == 0) return; Page.Remember(); Page.Items = Page.Items.Where(i => !Picked.Contains(i.Id)).ToList(); foreach (var i in c) Paint(i.Bounds); Deselect(); Flush(); Conductor.Me.Changed(this); }
    public void Duplicate() { var c = Chosen.Select(i => i.Moved(SKMatrix.CreateTranslation(Near(18), Near(18)), true)).ToList(); if (c.Count == 0) return; Page.Remember(); Page.Items.AddRange(c); foreach (var i in c) Stamp(i); Choose(c.Select(i => i.Id).ToHashSet()); Conductor.Me.Changed(this); }

    // The page as a whole

    public void Undo(bool redo) { Deselect(); var r = redo ? Page.Redo() : Page.Undo(); if (r.IsEmpty) return; Paint(r); Flush(); Conductor.Me.Changed(this); }
    public void Clear() { if (Page.Items.Count == 0) return; Deselect(); Page.Remember(); Page.Items = new(); Rebuild(); Conductor.Me.Changed(this); }
    public void Wear(Page p, bool board) { if (Page == p && Board == board) return; Cancel(); Picked = new(); Frame = null; fades.Clear(); beam.Clear(); Page = p; Board = board; Rebuild(); }
    public void Zoom(float f, SKPoint? at = null) { var v = at ?? new(View.MidX, View.MidY); var p = ToPage(v); Page.Zoom = f == 0 ? 1 : Math.Clamp(Page.Zoom * f, 0.2f, 8); if (MathF.Abs(Page.Zoom - 1) < 0.03f) Page.Zoom = 1; Page.At = f == 0 ? default : new(v.X - p.X * Page.Zoom, v.Y - p.Y * Page.Zoom); Rebuild(); }

    // What Windows says

    static SKPoint Exact(in POINTER_INFO i) {
        // Pens know where they are far more finely than in whole pixels.
        if (i.Device != IntPtr.Zero && GetPointerDeviceRects(i.Device, out var d, out var s) && d.Width > 0 && d.Height > 0 && s.Width > 0) { float x = s.Left + (i.HimetricRaw.X - d.Left) * (float)s.Width / d.Width, y = s.Top + (i.HimetricRaw.Y - d.Top) * (float)s.Height / d.Height; if (MathF.Abs(x - i.PixelRaw.X) < 3 && MathF.Abs(y - i.PixelRaw.Y) < 3) return new(x, y); }
        return new(i.PixelRaw.X, i.PixelRaw.Y);
    }
    bool barrel; uint held;
    static float Lean(in POINTER_PEN_INFO p) => !App.S.Tilt || (p.Mask & 0xC) == 0 ? 0 : Math.Clamp((MathF.Sqrt(p.TiltX * p.TiltX + p.TiltY * p.TiltY) - 32) / 40, 0, 1);
    IntPtr Proc(IntPtr n, uint m, IntPtr wp, IntPtr lp) {
        switch (m) {
            case 0x21: case 0x24B: return new(3);                       // a press here never brings Mashi to the front
            case 0x20: if ((lp.ToInt64() & 0xFFFF) != 1) break; if (Pane) { GetCursorPos(out var q); int z = Zone(ToView(q.X, q.Y)); int c = z switch { 1 or 2 => 32644, 4 or 8 => 32645, 5 or 10 => 32642, 6 or 9 => 32643, 16 => 32646, _ => 0 }; if (c != 0) { SetCursor(LoadCursorW(IntPtr.Zero, new(c))); return new(1); } } if (ring == IntPtr.Zero) ring = RingCursor(Scale); SetCursor(App.S.Tool == Tool.Text ? LoadCursorW(IntPtr.Zero, new(32513)) : App.S.Tool.Kind == ToolKind.Lasso && Frame != null ? LoadCursorW(IntPtr.Zero, new(32512)) : ring); return new(1);
            case 0x47 when Pane: if (GetWindowRect(n, out var now) && dc != IntPtr.Zero) { bool sized = now.Width != w || now.Height != h; Area = now; if (sized && now.Width > 10) { Size(); if (Page != null) Rebuild(); } if (Page != null) Conductor.Me?.PaneMoved(); } break;
            case 0x245: case 0x246: case 0x247: {           // pen or finger
                uint id = (uint)(wp.ToInt64() & 0xFFFF); if (!GetPointerType(id, out int type)) break;
                if (type == Win32.Pen) { PenSays(id, m); return IntPtr.Zero; }
                if (type == Win32.Touch) { if (Conductor.Me.PenNear || !Conductor.Me.MouseMayDraw || !GetPointerInfo(id, out var f)) return IntPtr.Zero; if (held != 0 && held != id) return IntPtr.Zero; var v = ToView(f.PixelRaw.X, f.PixelRaw.Y); if (m == 0x246) { held = id; Press(v, 0.7f, false, false, false, 0); } else if (held == id) { if (m == 0x245) Move(v, 0.7f, 0); else { held = 0; Lift(); } } return IntPtr.Zero; }
                break; }
            case 0x24A: Hover(null); break;
            case 0x24C: if (Busy && byPen) End(); held = 0; break;
            case 0x201: if (FromPen() || !Conductor.Me.MouseMayDraw && !Conductor.Me.RingOpen && Ruler?.Part(Mouse(lp)) is null or 0 && !Pane) return IntPtr.Zero; if (!Conductor.Me.MouseMayDraw && !Conductor.Me.RingOpen && Pane && Zone(Mouse(lp)) == 0) return IntPtr.Zero; byPen = false; SetCapture(n); Press(lastMouse = Mouse(lp), 0.7f, false, false, false, 0); return IntPtr.Zero;
            case 0x204: if (FromPen() || !Conductor.Me.MouseMayDraw) return IntPtr.Zero; byPen = false; SetCapture(n); Press(lastMouse = Mouse(lp), 0.7f, false, true, false, 0); return IntPtr.Zero;
            case 0x200: if (FromPen()) return IntPtr.Zero; if (Busy && !byPen) Move(lastMouse = Mouse(lp), 0.7f, 0); else if (!Busy && Conductor.Me.MouseMayDraw) Hover(Mouse(lp)); return IntPtr.Zero;
            case 0x202: case 0x205: ReleaseCapture(); if (!byPen) { var v = Mouse(lp); if (Busy && Geo.Dist(v, lastMouse) > 0.5f) Move(v, 0.7f, 0); Lift(); } return IntPtr.Zero; // Windows can skip the last move of a fast flick
            case 0x20A when Board: { int d = (short)(wp.ToInt64() >> 16 & 0xFFFF); if ((GetAsyncKeyState(0x11) & 0x8000) != 0) Zoom(d > 0 ? 1.12f : 1 / 1.12f, ToView((short)(lp.ToInt64() & 0xFFFF), (short)(lp.ToInt64() >> 16 & 0xFFFF))); else { Page.At = Shift() ? new(Page.At.X + d * 0.5f, Page.At.Y) : new(Page.At.X, Page.At.Y + d * 0.5f); Rebuild(); } Conductor.Me.Sighted(); return IntPtr.Zero; }
        }
        return DefWindowProcW(n, m, wp, lp);
    }
    SKPoint lastMouse; // where the mouse was last heard, in view points
    SKPoint Mouse(IntPtr lp) => new((short)(lp.ToInt64() & 0xFFFF) / Scale, (short)(lp.ToInt64() >> 16 & 0xFFFF) / Scale);
    void Press(SKPoint v, float pressure, bool pen, bool erase, bool hand, float lean) { if (Conductor.Me.Pressed(this, v)) return; Begin(v, pressure, pen, erase, hand, lean); }
    void Lift() { if (Busy) End(); Conductor.Me.Lifted(); }
    void PenSays(uint id, uint m) {
        uint n = 0; GetPointerPenInfoHistory(id, ref n, null); n = Math.Clamp(n, 1, 128); var all = new POINTER_PEN_INFO[n]; if (!GetPointerPenInfoHistory(id, ref n, all)) { if (!GetPointerPenInfo(id, out all[0])) return; n = 1; } var p = all[0]; var s = App.S;
        float Hard(in POINTER_PEN_INFO q) => (q.Mask & 1) != 0 ? (float)s.Curve.Map(q.Pressure / 1024.0) : 0.7f; SKPoint At(in POINTER_PEN_INFO q) { var e = Exact(q.I); return ToView(e.X, e.Y); }
        Conductor.Me.PenHere((p.I.Flags & 4) != 0, p.Pressure / 1024.0, (p.Mask & 0xC) != 0); bool side = (p.PenFlags & 1) != 0, tail = (p.PenFlags & 6) != 0;
        if (side != barrel) { barrel = side; if (s.SideButton == PenButton.Undo && side && !Busy) Conductor.Me.Do(Act.Undo); if (s.SideButton == PenButton.Menu) { if (side && !Busy) Conductor.Me.OpenRing(0); else if (!side) Conductor.Me.RingLet(); } }
        if (m == 0x246) { Press(At(p), Hard(p), true, tail || side && s.SideButton == PenButton.Erase, side && s.SideButton == PenButton.Hand, Lean(p)); }
        else if (m == 0x247) { if (Busy && byPen) End(); Conductor.Me.Lifted(); }
        else if (Busy && byPen && (p.I.Flags & 4) != 0) { for (int i = (int)Math.Min(n, all.Length) - 1; i >= 0; i--) Move(At(all[i]), Hard(all[i]), Lean(all[i])); }
        else if (!Busy) Hover(At(p));
    }
}
