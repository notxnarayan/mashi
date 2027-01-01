using System;
using System.Collections.Generic;
using System.Linq;
using SkiaSharp;

namespace Mashi;

public struct Sample { public float X, Y, R, A; public Sample(float x, float y, float r, float a) { X = x; Y = y; R = r; A = a; } public readonly SKPoint P => new(X, Y); }
public enum Nib { Round, Chisel, Spray }
public class InkStyle {
    public uint Color; public float Opacity = 1, Texture, Nibs; public Nib Nib; public bool Erases; public SKMatrix Grain = SKMatrix.Identity;
    public InkStyle Copy() => (InkStyle)MemberwiseClone();
}

public static class Geo {
    public static float Dist(SKPoint a, SKPoint b) => MathF.Sqrt((a.X - b.X) * (a.X - b.X) + (a.Y - b.Y) * (a.Y - b.Y));
    public static float ToSegment(SKPoint p, SKPoint a, SKPoint b) {
        float dx = b.X - a.X, dy = b.Y - a.Y, l = dx * dx + dy * dy;
        if (l <= 0) return Dist(p, a);
        float t = Math.Clamp(((p.X - a.X) * dx + (p.Y - a.Y) * dy) / l, 0, 1);
        return Dist(p, new(a.X + t * dx, a.Y + t * dy));
    }
    public static float Scale(this SKMatrix m) => MathF.Sqrt(MathF.Abs(m.ScaleX * m.ScaleY - m.SkewX * m.SkewY));
    /// First this, then that.
    public static SKMatrix Then(this SKMatrix a, SKMatrix b) => SKMatrix.Concat(b, a);
    public static SKMatrix Inverse(this SKMatrix m) => m.TryInvert(out var i) ? i : SKMatrix.Identity;
    public static SKRect Grow(this SKRect r, float d) => new(r.Left - d, r.Top - d, r.Right + d, r.Bottom + d);
    public static SKRect Or(this SKRect a, SKRect b) => a.IsEmpty ? b : b.IsEmpty ? a : SKRect.Union(a, b);
    public static bool Meets(this SKRect a, SKRect b) => a.Left < b.Right && b.Left < a.Right && a.Top < b.Bottom && b.Top < a.Bottom;
    public static SKColor Sk(this uint c, float a = 1) => new((byte)(c >> 16), (byte)(c >> 8), (byte)c, (byte)Math.Clamp(a * 255 + 0.5f, 0, 255));
    public static SKRect Frame(IEnumerable<SKPoint> p) {
        float l = float.MaxValue, t = l, r = float.MinValue, b = r;
        foreach (var q in p) { l = MathF.Min(l, q.X); r = MathF.Max(r, q.X); t = MathF.Min(t, q.Y); b = MathF.Max(b, q.Y); }
        return l > r ? SKRect.Empty : new(l, t, r, b);
    }
    public static List<SKPoint> Spaced(IList<SKPoint> line, int n) {
        if (line.Count < 2) return line.ToList();
        float total = 0; for (int i = 1; i < line.Count; i++) total += Dist(line[i - 1], line[i]);
        float step = MathF.Max(0.01f, total / n), need = step; var o = new List<SKPoint> { line[0] };
        for (int i = 1; i < line.Count; i++) {
            SKPoint a = line[i - 1], b = line[i]; float d = Dist(a, b), at = need;
            while (at <= d) { o.Add(new(a.X + (b.X - a.X) * at / d, a.Y + (b.Y - a.Y) * at / d)); at += step; }
            need = at - d;
        }
        return o;
    }
    public static List<SKPoint> Spaced(SKPath p, int n) {
        var all = new List<SKPoint>();
        using var m = new SKPathMeasure(p, false);
        float total = 0; do total += m.Length; while (m.NextContour());
        if (total <= 0) return all;
        m.SetPath(p, false);
        do { int k = Math.Max(2, (int)(n * m.Length / total)); for (int i = 0; i <= k; i++) if (m.GetPosition(m.Length * i / k, out var q)) all.Add(q); } while (m.NextContour());
        return all;
    }
}

public static class Ink {
    public static SKRect Bounds(IList<Sample> s, int from = 0) {
        if (s.Count <= from) return SKRect.Empty;
        float l = float.MaxValue, t = l, r = float.MinValue, b = r, w = 0;
        for (int i = from; i < s.Count; i++) { var q = s[i]; l = MathF.Min(l, q.X); r = MathF.Max(r, q.X); t = MathF.Min(t, q.Y); b = MathF.Max(b, q.Y); w = MathF.Max(w, q.R); }
        return new SKRect(l, t, r, b).Grow(w + 2);
    }
    const int Levels = 28;
    public static void Draw(SKCanvas c, IList<Sample> s, InkStyle st, SKRect clip) {
        if (s.Count == 0) return;
        c.Save(); c.ClipRect(clip);
        if (st.Nib == Nib.Spray) { Spray(c, s, st, clip); c.Restore(); return; }
        bool varied = false; if (!st.Erases) foreach (var q in s) if (q.A < 0.985f) { varied = true; break; }
        using var p = new SKPaint { IsAntialias = true, Style = SKPaintStyle.Fill };
        if (st.Erases) { p.BlendMode = SKBlendMode.Clear; using var m = Shape(s, 0, s.Count - 1, st, clip); c.DrawPath(m, p); c.Restore(); return; }
        if (!varied && st.Texture <= 0.01f) { p.Color = st.Color.Sk(st.Opacity); using var m = Shape(s, 0, s.Count - 1, st, clip); c.DrawPath(m, p); c.Restore(); return; }
        using (var layer = new SKPaint { Color = SKColors.White.WithAlpha((byte)(st.Opacity * 255)) }) c.SaveLayer(clip, layer);
        if (varied) {
            // From faintest to strongest, replacing rather than adding, so ink that crosses itself never doubles up.
            var runs = new SortedDictionary<int, List<(int, int)>>();
            for (int i = 0; i < s.Count;) {
                int l = (int)MathF.Round(s[i].A * Levels), j = i; while (j + 1 < s.Count && (int)MathF.Round(s[j + 1].A * Levels) == l) j++;
                if (!runs.TryGetValue(l, out var list)) runs[l] = list = new(); list.Add((Math.Max(0, i - 1), Math.Min(s.Count - 1, j + 1))); i = j + 1;
            }
            p.BlendMode = SKBlendMode.Src;
            foreach (var (l, list) in runs) { if (l <= 0) continue; p.Color = st.Color.Sk(l / (float)Levels); using var m = new SKPath(); foreach (var (a, b) in list) Add(m, s, a, b, st, clip); if (!m.IsEmpty) c.DrawPath(m, p); }
        } else { p.Color = st.Color.Sk(); using var m = Shape(s, 0, s.Count - 1, st, clip); c.DrawPath(m, p); }
        if (st.Texture > 0.01f) Grain(c, st, clip);
        c.Restore(); c.Restore();
    }
    static void Grain(SKCanvas c, InkStyle st, SKRect clip) {
        using var sh = SKShader.CreateImage(Texture.Grain(st.Texture), SKShaderTileMode.Repeat, SKShaderTileMode.Repeat, new SKSamplingOptions(SKFilterMode.Linear), st.Grain);
        using var g = new SKPaint { Shader = sh, BlendMode = SKBlendMode.DstIn }; c.DrawRect(clip, g);
    }
    static void Spray(SKCanvas c, IList<Sample> s, InkStyle st, SKRect clip) {
        if (!st.Erases) { using var layer = new SKPaint { Color = SKColors.White.WithAlpha((byte)(st.Opacity * 255)) }; c.SaveLayer(clip, layer); }
        var img = Texture.Stamp(st.Erases ? 0 : st.Color);
        using var p = new SKPaint { BlendMode = st.Erases ? SKBlendMode.DstOut : SKBlendMode.SrcOver };
        foreach (var q in s) {
            if (q.A <= 0.004f) continue; var b = new SKRect(q.X - q.R, q.Y - q.R, q.X + q.R, q.Y + q.R); if (!b.Meets(clip)) continue;
            p.Color = SKColors.White.WithAlpha((byte)Math.Clamp(st.Nibs * q.A * 255, 0, 255)); c.DrawImage(img, b, new SKSamplingOptions(SKFilterMode.Linear), p);
        }
        if (!st.Erases) { if (st.Texture > 0.01f) Grain(c, st, clip); c.Restore(); }
    }
    public static SKPath Shape(IList<Sample> s, int from, int to, InkStyle st, SKRect clip) { var m = new SKPath(); Add(m, s, from, to, st, clip); return m; }
    /// The nib swept along the samples. Every piece winds the same way, so one fill gives one flat, seamless shape.
    static void Add(SKPath m, IList<Sample> s, int lo, int hi, InkStyle st, SKRect clip) {
        if (st.Nib == Nib.Chisel) {
            for (int i = lo; i <= hi; i++) { if (i == lo && hi > lo) continue; var a = s[Math.Max(lo, i - 1)]; if (Touches(a, s[i], clip)) Poly(m, Hull(Flat(a, st.Nibs).Concat(Flat(s[i], st.Nibs)))); }
            return;
        }
        float? last = null;
        for (int i = lo; i <= hi; i++) {
            var b = s[i]; if (i == lo) { if (Touches(b, b, clip)) Circle(m, b); continue; }
            var a = s[i - 1]; float dx = b.X - a.X, dy = b.Y - a.Y, d = MathF.Sqrt(dx * dx + dy * dy);
            if (d <= 0.0001f) { if (Touches(b, b, clip)) Circle(m, b); continue; }
            float dir = MathF.Atan2(dy, dx); bool seen = Touches(a, b, clip);
            if (last is float l && seen) { float t = MathF.Abs(dir - l); if (t > MathF.PI) t = 2 * MathF.PI - t; if (t * a.R > 0.2f) Circle(m, a); }
            last = dir; if (!seen) continue;
            float nx = -dy / d, ny = dx / d, e = i - 1 > lo ? MathF.Min(0.8f, a.R * 0.3f) / d : 0, ax = a.X - dx * e, ay = a.Y - dy * e;
            m.MoveTo(ax - nx * a.R, ay - ny * a.R); m.LineTo(b.X - nx * b.R, b.Y - ny * b.R); m.LineTo(b.X + nx * b.R, b.Y + ny * b.R); m.LineTo(ax + nx * a.R, ay + ny * a.R); m.Close();
            if (i == hi) Circle(m, b);
        }
    }
    static bool Touches(Sample a, Sample b, SKRect c) { float r = MathF.Max(a.R, b.R) * 1.05f + 1; return MathF.Min(a.X, b.X) - r <= c.Right && MathF.Max(a.X, b.X) + r >= c.Left && MathF.Min(a.Y, b.Y) - r <= c.Bottom && MathF.Max(a.Y, b.Y) + r >= c.Top; }
    static void Poly(SKPath m, List<SKPoint> p) { if (p.Count < 3) return; m.MoveTo(p[0]); for (int i = 1; i < p.Count; i++) m.LineTo(p[i]); m.Close(); }
    static readonly Dictionary<int, SKPoint[]> Units = new[] { 12, 24, 48, 80 }.ToDictionary(n => n, n => Enumerable.Range(0, n).Select(i => new SKPoint(MathF.Cos(i * 2 * MathF.PI / n), MathF.Sin(i * 2 * MathF.PI / n))).ToArray());
    static void Circle(SKPath m, Sample s) {
        var u = Units[s.R < 2 ? 12 : s.R < 10 ? 24 : s.R < 35 ? 48 : 80];
        m.MoveTo(s.X + u[0].X * s.R, s.Y + u[0].Y * s.R); for (int i = 1; i < u.Length; i++) m.LineTo(s.X + u[i].X * s.R, s.Y + u[i].Y * s.R); m.Close();
    }
    static IEnumerable<SKPoint> Flat(Sample s, float t) {
        float c = MathF.Cos(t), n = MathF.Sin(t), w = s.R, h = MathF.Max(0.6f, s.R * 0.22f);
        foreach (var (x, y) in new[] { (-w, -h), (w, -h), (w, h), (-w, h) }) yield return new(s.X + x * c - y * n, s.Y + x * n + y * c);
    }
    static List<SKPoint> Hull(IEnumerable<SKPoint> pts) {
        var p = pts.OrderBy(q => q.X).ThenBy(q => q.Y).ToList();
        static float Cross(SKPoint o, SKPoint a, SKPoint b) => (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X);
        static List<SKPoint> Half(IEnumerable<SKPoint> q) { var h = new List<SKPoint>(); foreach (var x in q) { while (h.Count > 1 && Cross(h[^2], h[^1], x) <= 0) h.RemoveAt(h.Count - 1); h.Add(x); } h.RemoveAt(h.Count - 1); return h; }
        return Half(p).Concat(Half(Enumerable.Reverse(p))).ToList();
    }
    /// An everyday name for a colour.
    public static string Word(uint c) {
        c.Sk().ToHsv(out float h, out float s, out float v); s /= 100; v /= 100;
        if (v < 0.17) return "black"; if (s < 0.13) return v > 0.88 ? "white" : "grey";
        if (h is >= 12 and < 46 && v < 0.62) return "brown"; if (s < 0.45 && v > 0.8 && (h > 300 || h < 12)) return "pink";
        return h < 12 ? "red" : h < 40 ? "orange" : h < 66 ? "yellow" : h < 165 ? "green" : h < 195 ? "teal" : h < 255 ? "blue" : h < 290 ? "purple" : h < 338 ? "pink" : "red";
    }
}

/// Turns raw pen points into evenly spaced, smoothed samples while the stroke is being made.
public class StrokeBuilder {
    public readonly InkStyle Style; public readonly List<Sample> Samples = new(); public readonly List<Sample> Tail = new();
    readonly float maxR, sizeP, alphaP, follow; readonly List<Sample> nodes = new();
    SKPoint pos, target; float press, carry, wide = 1, faint = 1;
    public StrokeBuilder(InkStyle st, double size, double pressureSize, double pressureOpacity, double smoothing) {
        Style = st; maxR = (float)size / 2; sizeP = (float)pressureSize; alphaP = (float)pressureOpacity; follow = 1 - (float)Math.Clamp(smoothing, 0, 1) * 0.9f;
    }
    public List<Sample> All { get { var l = new List<Sample>(Samples.Count + 2); l.AddRange(Samples); l.AddRange(Tail); return l; } }
    Sample Node => new(pos.X, pos.Y, MathF.Max(0.3f, maxR * (1 - sizeP * (1 - press)) * wide), (1 - alphaP * (1 - press)) * faint);
    public SKRect Add(SKPoint p, float pressure, float lean = 0) {
        target = p;
        if (lean > 0 || wide != 1) { float k = nodes.Count == 0 ? 1 : 0.3f; wide += (1 + lean * 2.6f - wide) * k; faint += (1 - lean * 0.45f - faint) * k; }
        if (nodes.Count == 0) { pos = p; press = pressure * 0.6f; nodes.Add(Node); Tail.Add(Node); return Ink.Bounds(Tail); }
        press += (pressure - press) * 0.45f; pos = new(pos.X + (p.X - pos.X) * follow, pos.Y + (p.Y - pos.Y) * follow);
        return Push();
    }
    SKRect Push() {
        var dirty = Ink.Bounds(Tail); var n = Node;
        if (Geo.Dist(n.P, nodes[^1].P) < 0.35f) {
            if (nodes.Count == 1) { var f = nodes[0]; f.R = MathF.Max(f.R, n.R); f.A = MathF.Max(f.A, n.A); nodes[0] = f; Tail.Clear(); Tail.Add(f); }
            return dirty.Or(Ink.Bounds(Tail));
        }
        nodes.Add(n); int c = nodes.Count, from = Samples.Count; var end = Mid(nodes[c - 2], n);
        if (c == 2) { Samples.Add(nodes[0]); Curve(nodes[0], Mid(nodes[0], end), end); } else Curve(Mid(nodes[c - 3], nodes[c - 2]), nodes[c - 2], end);
        Tail.Clear(); if (Style.Nib != Nib.Spray) { Tail.Add(Samples.Count > 0 ? Samples[^1] : end); Tail.Add(n); }
        return dirty.Or(Ink.Bounds(Samples, Math.Max(0, from - 1))).Or(Ink.Bounds(Tail));
    }
    static Sample Mid(Sample a, Sample b) => new((a.X + b.X) / 2, (a.Y + b.Y) / 2, (a.R + b.R) / 2, (a.A + b.A) / 2);
    void Curve(Sample a, Sample k, Sample b) {
        float len = (Geo.Dist(a.P, k.P) + Geo.Dist(k.P, b.P) + Geo.Dist(a.P, b.P)) / 2;
        Sample At(float t) { float u = 1 - t, x = u * u, y = 2 * u * t, z = t * t; return new(x * a.X + y * k.X + z * b.X, x * a.Y + y * k.Y + z * b.Y, x * a.R + y * k.R + z * b.R, x * a.A + y * k.A + z * b.A); }
        if (len <= 0.01f) return;
        if (Style.Nib == Nib.Spray) { float step = MathF.Max(0.8f, k.R * 0.16f), d = step - carry; while (d <= len) { Samples.Add(At(d / len)); d += step; } carry = len - (d - step); return; }
        int n = Math.Max(1, (int)MathF.Ceiling(len / MathF.Min(4, MathF.Max(0.8f, k.R * 0.2f)))); for (int i = 1; i <= n; i++) Samples.Add(At(i / (float)n));
    }
    /// Lets the smoothed line catch up with the pen tip.
    public SKRect Finish() {
        var dirty = SKRect.Empty;
        if (follow < 0.95f) for (int i = 0; i < 12 && Geo.Dist(pos, target) > 0.6f; i++) { float f = MathF.Max(0.35f, follow); pos = new(pos.X + (target.X - pos.X) * f, pos.Y + (target.Y - pos.Y) * f); dirty = dirty.Or(Push()); }
        if (Samples.Count == 0) Samples.AddRange(Tail); else if (Tail.Count > 0) Samples.Add(Tail[^1]);
        Tail.Clear(); return dirty.Or(Ink.Bounds(Samples));
    }
}

public static class ShapeInk {
    public static bool IsOpen(ShapeKind k) => k <= ShapeKind.DoubleArrow;
    public static SKPoint Constrain(ShapeKind k, SKPoint a, SKPoint b) {
        float dx = b.X - a.X, dy = b.Y - a.Y;
        if (IsOpen(k)) { float step = MathF.PI / 12, t = MathF.Round(MathF.Atan2(dy, dx) / step) * step, d = Geo.Dist(a, b); return new(a.X + MathF.Cos(t) * d, a.Y + MathF.Sin(t) * d); }
        float m = MathF.Max(MathF.Abs(dx), MathF.Abs(dy)); return new(a.X + (dx < 0 ? -m : m), a.Y + (dy < 0 ? -m : m));
    }
    public static SKPath Path(ShapeKind k, SKPoint a, SKPoint b) {
        var m = new SKPath(); var r = new SKRect(MathF.Min(a.X, b.X), MathF.Min(a.Y, b.Y), MathF.Max(a.X, b.X), MathF.Max(a.Y, b.Y));
        void Poly(params SKPoint[] p) => m.AddPoly(p, true);
        switch (k) {
            case ShapeKind.Rectangle: m.AddRect(r); break;
            case ShapeKind.Ellipse: m.AddOval(r); break;
            case ShapeKind.Triangle: Poly(new(r.Left, r.Bottom), new(r.Right, r.Bottom), new(r.MidX, r.Top)); break;
            case ShapeKind.Diamond: Poly(new(r.MidX, r.Top), new(r.Right, r.MidY), new(r.MidX, r.Bottom), new(r.Left, r.MidY)); break;
            case ShapeKind.Star: Poly(Enumerable.Range(0, 10).Select(i => { float t = -MathF.PI / 2 + i * MathF.PI / 5, q = i % 2 == 0 ? 1 : 0.42f; return new SKPoint(r.MidX + MathF.Cos(t) * q * r.Width / 2, r.MidY + MathF.Sin(t) * q * r.Height / 2); }).ToArray()); break;
            default: m.MoveTo(a); m.LineTo(b); break;
        }
        return m;
    }
    static SKPath Heads(ShapeKind k, double size, SKPoint a, SKPoint b) {
        if (k is not (ShapeKind.Arrow or ShapeKind.DoubleArrow) || Geo.Dist(a, b) <= 1) return null;
        float l = MathF.Min(Geo.Dist(a, b) * 0.6f, 9 + (float)size * 2.6f); var m = new SKPath();
        void Head(SKPoint tip, SKPoint from) { float t = MathF.Atan2(tip.Y - from.Y, tip.X - from.X) + MathF.PI; m.MoveTo(tip.X + MathF.Cos(t + 0.5f) * l, tip.Y + MathF.Sin(t + 0.5f) * l); m.LineTo(tip); m.LineTo(tip.X + MathF.Cos(t - 0.5f) * l, tip.Y + MathF.Sin(t - 0.5f) * l); }
        Head(b, a); if (k == ShapeKind.DoubleArrow) Head(a, b); return m;
    }
    /// The outline as one line, the way a pen would draw it without lifting.
    public static List<SKPoint> Line(ShapeKind k, float width, SKPoint a, SKPoint b) {
        using var p = Path(k, a, b);
        if (k == ShapeKind.Ellipse) { var r = p.TightBounds; int n = Math.Max(72, (int)((r.Width + r.Height) / 2)); return Enumerable.Range(0, n + 1).Select(i => { float t = i % n * 2 * MathF.PI / n; return new SKPoint(r.MidX + MathF.Cos(t) * r.Width / 2, r.MidY + MathF.Sin(t) * r.Height / 2); }).ToList(); }
        if (k == ShapeKind.Rectangle) { var r = p.Bounds; return new() { new(r.Left, r.Top), new(r.Right, r.Top), new(r.Right, r.Bottom), new(r.Left, r.Bottom), new(r.Left, r.Top) }; }
        if (!IsOpen(k)) { var c = p.Points.ToList(); if (c[^1] != c[0]) c.Add(c[0]); return c; }
        using var h = Heads(k, width, a, b); if (h == null) return new() { a, b };
        var q = h.Points; var l = new List<SKPoint>(); if (k == ShapeKind.DoubleArrow) l.AddRange(new[] { q[3], a, q[5] }); l.AddRange(new[] { a, b, q[0], b, q[2] }); return l;
    }
    public static SKRect Bounds(ShapeKind k, ShapeLook st, SKPoint a, SKPoint b) => new SKRect(MathF.Min(a.X, b.X), MathF.Min(a.Y, b.Y), MathF.Max(a.X, b.X), MathF.Max(a.Y, b.Y)).Grow((float)(k is ShapeKind.Arrow or ShapeKind.DoubleArrow ? st.Size * 3.6 + 12 : st.Size * 2.2 + 3));
    public static void Draw(SKCanvas c, ShapeKind k, ShapeLook st, SKPoint a, SKPoint b, SKMatrix t, SKRect clip) {
        using var p = Path(k, a, b); float w = (float)st.Size;
        c.Save(); c.ClipRect(clip); using (var l = new SKPaint { Color = SKColors.White.WithAlpha((byte)(st.Opacity * 255)) }) c.SaveLayer(clip, l);
        c.Concat(in t);
        if (!IsOpen(k) && st.Fill != FillStyle.Outline) { using var f = new SKPaint { IsAntialias = true, Color = st.Color.Sk(st.Fill == FillStyle.Solid ? 1 : 0.22f) }; c.DrawPath(p, f); }
        using var s = new SKPaint { IsAntialias = true, Style = SKPaintStyle.Stroke, StrokeWidth = w, StrokeCap = SKStrokeCap.Round, StrokeJoin = SKStrokeJoin.Round, Color = st.Color.Sk() };
        using (var h = Heads(k, st.Size, a, b)) if (h != null) c.DrawPath(h, s);
        using var dash = st.Line == LineStyle.Dashed ? SKPathEffect.CreateDash(new[] { w * 2.5f + 4, w * 2 + 4 }, 0) : st.Line == LineStyle.Dotted ? SKPathEffect.CreateDash(new[] { 0.01f, w * 1.9f + 1 }, 0) : null;
        s.PathEffect = dash; c.DrawPath(p, s); c.Restore(); c.Restore();
    }
}

/// A clean shape drawn by the pen that drew the rough one: the same grain, nib, width and strength.
public class Tidied {
    readonly InkStyle style; readonly float r, a;
    public Tidied(IList<Sample> rough, InkStyle st) { style = st; r = rough.Count > 0 ? MathF.Max(0.5f, rough.Average(s => s.R)) : 2; a = rough.Count > 0 ? rough.Average(s => s.A) : 1; }
    public Item Made(ShapeKind k, SKPoint from, SKPoint to, SKMatrix t) {
        if (style.Nib == Nib.Round && style.Texture <= 0.01f && a > 0.985f) return Item.OfShape(k, new() { Color = style.Color, Opacity = style.Opacity, Size = Math.Min(60, r * 2) }, from, to, t);     // an even line is the same either way
        var l = ShapeInk.Line(k, r * 2, from, to).Select(t.MapPoint).ToList(); float step = MathF.Max(1.5f, r * 0.5f); var s = new List<Sample> { new(l[0].X, l[0].Y, r, a) };
        for (int i = 1; i < l.Count; i++) { int n = Math.Max(1, (int)MathF.Ceiling(Geo.Dist(l[i - 1], l[i]) / step)); for (int j = 1; j <= n; j++) { float f = j / (float)n; s.Add(new(l[i - 1].X + (l[i].X - l[i - 1].X) * f, l[i - 1].Y + (l[i].Y - l[i - 1].Y) * f, r, a)); } }
        return Item.OfInk(style, s);
    }
}

/// Works out which clean shape a rough stroke was meant to be, or that it was not meant as one.
public static class Snap {
    public class Found { public ShapeKind Kind; public SKPoint A, B; public SKMatrix T = SKMatrix.Identity; }
    public static Found Read(IList<SKPoint> raw) {
        var p = Geo.Spaced(raw, 96); if (p.Count <= 20) return null;
        var f = Geo.Frame(p); float size = MathF.Sqrt(f.Width * f.Width + f.Height * f.Height); if (size <= 24) return null;
        float length = Long(p, 0, p.Count - 1);
        return Line(p, length) ?? Arrow(p) ?? (Geo.Dist(p[0], p[^1]) < MathF.Min(length * 0.2f, size * 0.36f) ? Closed(p, size) : null);
    }
    static float Long(List<SKPoint> p, int a, int b) { float l = 0; for (int i = a + 1; i <= b; i++) l += Geo.Dist(p[i - 1], p[i]); return l; }
    static float Bend(List<SKPoint> p, int lo, int hi) { float m = 0; for (int i = lo; i <= hi; i++) m = MathF.Max(m, Geo.ToSegment(p[i], p[lo], p[hi])); return m / MathF.Max(1, Geo.Dist(p[lo], p[hi])); }
    static SKPoint Level(SKPoint a, SKPoint b) {
        float t = MathF.Atan2(b.Y - a.Y, b.X - a.X), q = MathF.Round(t / (MathF.PI / 2)) * MathF.PI / 2; if (MathF.Abs(t - q) >= 0.075f) return b;
        float d = Geo.Dist(a, b); return new(a.X + MathF.Round(MathF.Cos(q) * d), a.Y + MathF.Round(MathF.Sin(q) * d));
    }
    static Found Line(List<SKPoint> p, float length) => Geo.Dist(p[0], p[^1]) > length * 0.93f && Bend(p, 0, p.Count - 1) < 0.055f ? new() { Kind = ShapeKind.Line, A = p[0], B = Level(p[0], p[^1]) } : null;
    static Found Arrow(List<SKPoint> p) {
        var a = p[0]; int far = 0; for (int i = 1; i < p.Count; i++) if (Geo.Dist(p[i], a) > Geo.Dist(p[far], a)) far = i;
        if (far <= 10 || far >= p.Count - 4) return null;
        var tip = p[far]; float shaft = Geo.Dist(a, tip), head = Long(p, far, p.Count - 1), reach = 0, side = 0;
        if (Bend(p, 0, far) >= 0.07f || head <= shaft * 0.09f || head >= shaft * 1.7f) return null;
        for (int i = far; i < p.Count; i++) { reach = MathF.Max(reach, Geo.Dist(p[i], tip)); side = MathF.Max(side, Geo.ToSegment(p[i], a, tip)); }
        return reach < shaft * 0.55f && side > shaft * 0.035f && side > 4 ? new() { Kind = ShapeKind.Arrow, A = a, B = Level(a, tip) } : null;
    }
    static SKMatrix About(SKPoint c, float t) => SKMatrix.CreateRotation(t, c.X, c.Y);
    static Found Closed(List<SKPoint> p, float size) {
        float best = float.MaxValue; Found found = null; var f = Geo.Frame(p); var c = new SKPoint(f.MidX, f.MidY);
        for (int step = 0; step < 18; step++) {
            float turn = step * MathF.PI / 36 - MathF.PI / 4 + MathF.PI / 36; var t = About(c, turn); var inv = t.Inverse(); var q = p.Select(inv.MapPoint).ToList(); var r = Geo.Frame(q);
            bool near = MathF.Abs(turn) < 0.13f; float cost = near ? 1 : 1.3f; if (r.Width <= 8 || r.Height <= 8) continue;
            var use = near ? SKMatrix.Identity : t; var box = near ? f : r;
            SKRect Square(float within) { if (MathF.Abs(box.Width / box.Height - 1) >= within) return box; float s = (box.Width + box.Height) / 4; return new(box.MidX - s, box.MidY - s, box.MidX + s, box.MidY + s); }
            void Give(ShapeKind k, float miss, float extra, SKRect b, SKMatrix m) { float sc = miss / size * cost * extra; if (sc < best) { best = sc; found = new() { Kind = k, A = new(b.Left, b.Top), B = new(b.Right, b.Bottom), T = m }; } }
            var round = Square(0.16f);
            Give(ShapeKind.Ellipse, Off(q, Enumerable.Range(0, 40).Select(i => new SKPoint(r.MidX + MathF.Cos(i * MathF.PI / 20) * r.Width / 2, r.MidY + MathF.Sin(i * MathF.PI / 20) * r.Height / 2)).ToList()), 1, round, MathF.Abs(round.Width - round.Height) < 0.01f ? SKMatrix.Identity : use);
            Give(ShapeKind.Rectangle, Off(q, new() { new(r.Left, r.Top), new(r.Right, r.Top), new(r.Right, r.Bottom), new(r.Left, r.Bottom) }), 1, Square(0.09f), use);
            if (near) Give(ShapeKind.Diamond, Off(q, new() { new(r.MidX, r.Top), new(r.Right, r.MidY), new(r.MidX, r.Bottom), new(r.Left, r.MidY) }), 1, Square(0.09f), use);
            for (int k = 0; k < 4; k++) { var m = About(new(r.MidX, r.MidY), k * MathF.PI / 2); var mi = m.Inverse(); var v = q.Select(mi.MapPoint).ToList(); var b = Geo.Frame(v); Give(ShapeKind.Triangle, Off(v, new() { new(b.Left, b.Bottom), new(b.Right, b.Bottom), new(b.MidX, b.Top) }), 1.05f, b, m.Then(t)); }
        }
        return best < 0.034f ? found : null;
    }
    static float Off(List<SKPoint> p, List<SKPoint> o) {
        float a = 0, b = 0; int n = 0; foreach (var q in p) { float m = float.MaxValue; for (int i = 0; i < o.Count; i++) m = MathF.Min(m, Geo.ToSegment(q, o[i], o[(i + 1) % o.Count])); a += m; }
        for (int i = 0; i < o.Count; i += o.Count > 8 ? 5 : 1) { float m = float.MaxValue; foreach (var q in p) m = MathF.Min(m, Geo.Dist(q, o[i])); b += m; n++; }
        return a / p.Count + b / n * 0.28f;
    }
}

/// Paper and grain, made once from fixed seeds.
public static class Texture {
    static float[] Noise(int n, int blur, int seed) {
        var g = new Random(seed); var v = new float[n * n]; for (int i = 0; i < v.Length; i++) v[i] = (float)g.NextDouble();
        for (int k = 0; k < (blur > 0 ? 2 : 0); k++) { var o = new float[n * n];
            for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { float t = 0; for (int d = -blur; d <= blur; d++) t += v[y * n + (x + d + n) % n]; o[y * n + x] = t; }
            for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { float t = 0; for (int d = -blur; d <= blur; d++) t += o[(y + d + n) % n * n + x]; v[y * n + x] = t; } }
        float lo = v.Min(), hi = v.Max(); for (int i = 0; i < v.Length; i++) v[i] = (v[i] - lo) / MathF.Max(0.0001f, hi - lo); return v;
    }
    static readonly Dictionary<int, SKImage> grains = new(); static readonly Dictionary<uint, SKImage> stamps = new(); static readonly Dictionary<BoardTone, SKImage> papers = new(); static float[] fine;
    public static SKImage Grain(float amount) {
        int k = (int)MathF.Round(amount * 20); if (grains.TryGetValue(k, out var g)) return g;
        const int n = 128; fine ??= Noise(n, 1, 5).Zip(Noise(n, 0, 7), (a, b) => a * 0.7f + b * 0.3f).ToArray();
        using var b = new SKBitmap(new SKImageInfo(n, n, SKColorType.Bgra8888, SKAlphaType.Premul));
        for (int i = 0; i < n * n; i++) { float a = Math.Clamp(1 - k / 20f * Math.Clamp((0.62f - fine[i]) * 3.4f, 0, 1), 0, 1); byte v = (byte)(a * 255); b.SetPixel(i % n, i / n, new SKColor(255, 255, 255, v)); }
        return grains[k] = SKImage.FromBitmap(b);
    }
    public static SKImage Stamp(uint c) {
        if (stamps.TryGetValue(c, out var i)) return i; if (stamps.Count > 40) stamps.Clear();
        using var s = SKSurface.Create(new SKImageInfo(128, 128, SKColorType.Bgra8888, SKAlphaType.Premul));
        using var sh = SKShader.CreateRadialGradient(new(64, 64), 64, new[] { c.Sk(1), c.Sk(0.72f), c.Sk(0.26f), c.Sk(0.06f), c.Sk(0) }, new[] { 0, 0.25f, 0.55f, 0.8f, 1 }, SKShaderTileMode.Clamp);
        using var p = new SKPaint { Shader = sh }; s.Canvas.DrawRect(0, 0, 128, 128, p); return stamps[c] = s.Snapshot();
    }
    public static SKImage Paper(BoardTone t) {
        if (papers.TryGetValue(t, out var i)) return i; const int n = 256; bool dark = t == BoardTone.Dark; float v0 = dark ? 13 : 239, mottle = dark ? 4 : 7;
        var a = Noise(n, 0, 11); var m = Noise(n, 1, 12); var slow = Noise(n, 10, 13);
        using var b = new SKBitmap(new SKImageInfo(n, n, SKColorType.Bgra8888, SKAlphaType.Opaque));
        for (int k = 0; k < n * n; k++) { byte v = (byte)Math.Clamp(v0 + (a[k] - 0.5f) * 5 + (m[k] - 0.5f) * 7 + (slow[k] - 0.5f) * mottle, 0, 255); b.SetPixel(k % n, k / n, new SKColor(v, v, v)); }
        return papers[t] = SKImage.FromBitmap(b);
    }
    public static void DrawPaper(SKCanvas c, SKRect r, BoardTone t, BoardPattern p, float scale, SKPoint off) {
        using (var sh = SKShader.CreateImage(Paper(t), SKShaderTileMode.Repeat, SKShaderTileMode.Repeat)) using (var f = new SKPaint { Shader = sh }) c.DrawRect(r, f);
        if (p == BoardPattern.Plain) return;
        float gap = (p == BoardPattern.Lines ? 32 : 28) * scale; while (gap < 12) gap *= 2; while (gap > 90) gap /= 2;
        uint ink = t == BoardTone.Dark ? 0xFFFFFFu : 0x202020u; float ox = off.X % gap, oy = off.Y % gap;
        using var s = new SKPaint { IsAntialias = p == BoardPattern.Dots, Color = ink.Sk(p == BoardPattern.Dots ? t == BoardTone.Dark ? 0.24f : 0.3f : t == BoardTone.Dark ? 0.1f : 0.14f), StrokeWidth = 1 };
        float x0 = MathF.Floor((r.Left - ox) / gap) * gap + ox, y0 = MathF.Floor((r.Top - oy) / gap) * gap + oy;
        if (p == BoardPattern.Dots) { for (float y = y0; y <= r.Bottom + 2; y += gap) for (float x = x0; x <= r.Right + 2; x += gap) c.DrawCircle(x, y, 1.2f, s); return; }
        for (float y = y0; y <= r.Bottom; y += gap) c.DrawLine(r.Left, MathF.Round(y) + 0.5f, r.Right, MathF.Round(y) + 0.5f, s);
        if (p == BoardPattern.Grid) for (float x = x0; x <= r.Right; x += gap) c.DrawLine(MathF.Round(x) + 0.5f, r.Top, MathF.Round(x) + 0.5f, r.Bottom, s);
    }
}
