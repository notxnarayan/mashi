using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.Json;
using SkiaSharp;

namespace Mashi;

public enum ItemKind { Ink, Shape, Cut, Photo, Text }

/// One stroke, shape, picture or note. Eraser marks are kept with the ink they cut, so they travel with it.
public class Item {
    static int count;
    public int Id; public ItemKind Kind; public InkStyle Style; public List<Sample> S; public ShapeKind Shape; public ShapeLook Look; public SKPoint A, B; public SKMatrix T = SKMatrix.Identity;
    public SKPoint[] Loop; public SKImage Image; public byte[] Png; public string Words; public TextLook Font; public List<Item> Cuts = new(); public double Born = Now; public SKRect Bounds;
    public static double Now => Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;

    Item() { }
    Item Done(int? id = null) {
        if (id is int i) { Id = i; count = Math.Max(count, i); } else Id = ++count;
        trace = null; near = null;
        Bounds = Kind switch {
            ItemKind.Ink => Ink.Bounds(S), ItemKind.Shape => T.MapRect(ShapeInk.Bounds(Shape, Look, A, B)), ItemKind.Cut => Geo.Frame(Loop).Grow(2),
            ItemKind.Photo => T.MapRect(Box).Grow(1), _ => T.MapRect(Box.Grow(3)).Grow(1) };
        return this;
    }
    public static Item OfInk(InkStyle st, List<Sample> s) => new Item { Kind = ItemKind.Ink, Style = st, S = s }.Done();
    public static Item OfShape(ShapeKind k, ShapeLook st, SKPoint a, SKPoint b, SKMatrix t) => new Item { Kind = ItemKind.Shape, Shape = k, Look = st, A = a, B = b, T = t }.Done();
    public static Item OfCut(SKPoint[] p) => new Item { Kind = ItemKind.Cut, Loop = p }.Done();
    public static Item OfPhoto(SKImage i, SKRect r) => new Item { Kind = ItemKind.Photo, Image = i, A = new(r.Left, r.Top), B = new(r.Right, r.Bottom) }.Done();
    public static Item OfText(string w, TextLook f, SKPoint at) { var i = new Item { Kind = ItemKind.Text, Words = w, Font = f.Copy(), A = at }; i.Measure(); return i.Done(); }
    Item With(Action<Item> f, bool fresh = false) { var i = (Item)MemberwiseClone(); f(i); return i.Done(fresh ? null : Id); }

    public SKRect Box => new(MathF.Min(A.X, B.X), MathF.Min(A.Y, B.Y), MathF.Max(A.X, B.X), MathF.Max(A.Y, B.Y));
    void Measure() { using var f = Notes.Font(Font); float w = 4; var l = Words.Split('\n'); foreach (var t in l) w = MathF.Max(w, f.MeasureText(t)); B = new(A.X + w, A.Y + l.Length * Notes.Line(Font)); }

    public void Draw(SKCanvas c, SKRect clip) {
        if (!Bounds.Meets(clip)) return; var r = SKRect.Intersect(Bounds, clip);
        var mine = Cuts.Where(x => x.Bounds.Meets(r)).ToList();
        if (mine.Count == 0) { Paint(c, r); return; }
        c.Save(); c.ClipRect(r); c.SaveLayer(r, null); Paint(c, r); foreach (var x in mine) x.Paint(c, r); c.Restore(); c.Restore();
    }
    void Paint(SKCanvas c, SKRect r) {
        switch (Kind) {
            case ItemKind.Ink: Ink.Draw(c, S, Style, r); break;
            case ItemKind.Shape: ShapeInk.Draw(c, Shape, Look, A, B, T, r); break;
            case ItemKind.Cut: { using var p = new SKPath(); p.AddPoly(Loop); using var q = new SKPaint { IsAntialias = true, BlendMode = SKBlendMode.Clear }; c.DrawPath(p, q); break; }
            case ItemKind.Photo: c.Save(); c.ClipRect(r); c.Concat(in T); c.DrawImage(Image, Box, new SKSamplingOptions(SKFilterMode.Linear, SKMipmapMode.Linear)); c.Restore(); break;
            case ItemKind.Text: c.Save(); c.ClipRect(r); c.Concat(in T); Notes.Draw(c, Words, Font, A); c.Restore(); break;
        }
    }
    public bool Hit(SKPoint q, float radius) {
        if (!Bounds.Grow(radius).Contains(q) || Cuts.Any(x => x.Covers(q))) return false;
        float z = radius / MathF.Max(0.01f, T.Scale()); var l = T.Inverse().MapPoint(q);
        switch (Kind) {
            case ItemKind.Ink: for (int i = 0; i < S.Count; i++) { var a = S[Math.Max(0, i - 1)]; if (Geo.ToSegment(q, a.P, S[i].P) <= MathF.Max(a.R, S[i].R) + radius) return true; } return false;
            case ItemKind.Shape: {
                using var p = ShapeInk.Path(Shape, A, B); if (Look.Fill != FillStyle.Outline && !ShapeInk.IsOpen(Shape) && p.Contains(l.X, l.Y)) return true;
                using var s = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = (float)Look.Size + z * 2, StrokeCap = SKStrokeCap.Round }; using var o = s.GetFillPath(p); return o != null && o.Contains(l.X, l.Y); }
            case ItemKind.Cut: return false;
            default: return Box.Grow(z).Contains(l);
        }
    }

    // Erasing

    public bool IsSoft => Kind == ItemKind.Ink && Style.Nib == Nib.Spray;
    Dictionary<long, List<int>> near; float cell; SKPath loopPath;
    static long Key(float x, float y, float c) => ((long)(int)MathF.Floor(x / c) << 32) | (uint)(int)MathF.Floor(y / c);
    /// For a hard erasure: is this point fully rubbed out?
    public bool Covers(SKPoint q) {
        if (!Bounds.Contains(q)) return false;
        if (Kind == ItemKind.Cut) { if (loopPath == null) { loopPath = new SKPath(); loopPath.AddPoly(Loop); } return loopPath.Contains(q.X, q.Y); }
        if (Kind != ItemKind.Ink || !Style.Erases || IsSoft) return false;
        if (near == null) {
            cell = MathF.Max(16, S.Max(x => x.R)); near = new();
            for (int i = 0; i < S.Count; i++) { var a = S[Math.Max(0, i - 1)]; var b = S[i]; float r = MathF.Min(a.R, b.R);
                for (float x = MathF.Floor((MathF.Min(a.X, b.X) - r) / cell) * cell; x <= MathF.Max(a.X, b.X) + r; x += cell) for (float y = MathF.Floor((MathF.Min(a.Y, b.Y) - r) / cell) * cell; y <= MathF.Max(a.Y, b.Y) + r; y += cell) {
                    long k = Key(x + cell / 2, y + cell / 2, cell); if (!near.TryGetValue(k, out var l)) near[k] = l = new(); l.Add(i); } }
        }
        if (near.TryGetValue(Key(q.X, q.Y, cell), out var list)) foreach (int i in list) { var a = S[Math.Max(0, i - 1)]; if (Geo.ToSegment(q, a.P, S[i].P) <= MathF.Min(a.R, S[i].R) - 0.4f) return true; }
        return false;
    }
    static readonly SKPoint[] Round = Enumerable.Range(0, 8).Select(i => new SKPoint(MathF.Cos(i * MathF.PI / 4), MathF.Sin(i * MathF.PI / 4))).ToArray();
    /// What is left after an erasure. Nothing if it is all gone, several pieces if it was cut through.
    public List<Item> Erased(Item e) {
        if (!Bounds.Meets(e.Bounds) || Kind == ItemKind.Cut) return new() { this };
        var all = Cuts.Append(e).ToList(); var hard = all.Where(x => !x.IsSoft).ToList(); bool Gone(SKPoint p) => hard.Any(h => h.Covers(p));
        if (e.IsSoft) return new() { With(i => i.Cuts = all) };
        if (Kind != ItemKind.Ink) {
            var probes = Trace.Points.ToList();
            if (Kind != ItemKind.Shape || Look.Fill != FillStyle.Outline && !ShapeInk.IsOpen(Shape)) for (int x = 0; x < 12; x++) for (int y = 0; y < 12; y++) probes.Add(T.MapPoint(new SKPoint(Box.Left + Box.Width * (x + 0.5f) / 12, Box.Top + Box.Height * (y + 0.5f) / 12)));
            return probes.All(Gone) ? new() : new() { With(i => i.Cuts = all) };
        }
        var seen = S.Select(q => !Gone(q.P) || Round.Any(u => !Gone(new(q.X + u.X * q.R, q.Y + u.Y * q.R)))).ToArray(); var o = new List<Item>();
        for (int i = 0; i < S.Count;) {
            if (!seen[i]) { i++; continue; }
            int j = i; while (j + 1 < S.Count && seen[j + 1]) j++;
            // One rubbed-out sample either side, so the eraser's own edge shapes the end.
            int lo = Math.Max(0, i - 1), hi = Math.Min(S.Count - 1, j + 1); var part = S.GetRange(lo, hi - lo + 1); var box = Ink.Bounds(part);
            o.Add(With(x => { x.S = part; x.Cuts = all.Where(c => c.Bounds.Meets(box)).ToList(); }, o.Count > 0)); i = j + 1;
        }
        return o;
    }

    // Changing

    public Item Moved(SKMatrix m, bool fresh = false) => With(i => {
        i.Cuts = Cuts.Select(c => c.Moved(m, fresh)).ToList(); if (fresh) i.Born = Now;
        if (Kind == ItemKind.Ink) {
            i.Style = Style.Copy(); if (Style.Nib == Nib.Chisel) { float c = MathF.Cos(Style.Nibs), s = MathF.Sin(Style.Nibs); i.Style.Nibs = MathF.Atan2(c * m.SkewY + s * m.ScaleY, c * m.ScaleX + s * m.SkewX); }
            i.Style.Grain = Style.Grain.Then(m); float z = m.Scale(); i.S = S.Select(q => { var p = m.MapPoint(q.P); return new Sample(p.X, p.Y, q.R * z, q.A); }).ToList();
        } else if (Kind == ItemKind.Cut) { i.Loop = Loop.Select(m.MapPoint).ToArray(); i.loopPath = null; } else i.T = T.Then(m);
    }, fresh);
    public Item Recoloured(uint c) => Kind switch {
        ItemKind.Ink => With(i => { i.Style = Style.Copy(); i.Style.Color = c; }), ItemKind.Shape => With(i => { i.Look = Look.Copy(); i.Look.Color = c; }), ItemKind.Text => With(i => { i.Font = Font.Copy(); i.Font.Color = c; }), _ => this };
    public Item Thickened(float f) => Kind switch {
        ItemKind.Ink => With(i => i.S = S.Select(q => new Sample(q.X, q.Y, Math.Clamp(q.R * f, 0.3f, 120), q.A)).ToList()), ItemKind.Shape => With(i => { i.Look = Look.Copy(); i.Look.Size = Math.Clamp(Look.Size * f, 0.5, 60); }),
        ItemKind.Text => With(i => { i.Font = Font.Copy(); i.Font.Size = Math.Clamp(Font.Size * f, 6, 400); i.Measure(); }), _ => this };
    public uint? Color => Kind switch { ItemKind.Ink => Style.Color, ItemKind.Shape => Look.Color, ItemKind.Text => Font.Color, _ => null };

    public class Outline { public List<SKPoint> Points = new(); public float Reach = 1, Length; }
    Outline trace;
    /// A light outline of what can be seen, used by the lasso.
    public Outline Trace { get {
        if (trace != null) return trace; var t = new Outline();
        if (Kind == ItemKind.Ink) { int step = Math.Max(1, S.Count / 90); for (int i = 0; i < S.Count; i += step) t.Points.Add(S[i].P); t.Points.Add(S[^1].P); t.Reach = S.Average(q => q.R); }
        else if (Kind == ItemKind.Shape) { using var p = ShapeInk.Path(Shape, A, B); t.Points = Geo.Spaced(p, 90).Select(T.MapPoint).ToList(); t.Reach = (float)Look.Size / 2 * T.Scale(); }
        else if (Kind != ItemKind.Cut) for (int x = 0; x <= 6; x++) for (int y = 0; y <= 6; y++) t.Points.Add(T.MapPoint(new SKPoint(Box.Left + Box.Width * x / 6, Box.Top + Box.Height * y / 6)));
        if (Cuts.Count > 0) t.Points = t.Points.Where(q => !Cuts.Any(c => c.Covers(q))).ToList();
        for (int i = 1; i < t.Points.Count; i++) t.Length += Geo.Dist(t.Points[i - 1], t.Points[i]); t.Length = MathF.Max(t.Length, t.Reach * 2); return trace = t; } }

    // On disk

    public class Saved {
        public ItemKind K { get; set; } public int I { get; set; } public double Age { get; set; } public uint C { get; set; } public float[] St { get; set; } public int N { get; set; } public bool E { get; set; } public byte[] S { get; set; }
        public ShapeKind Sh { get; set; } public ShapeLook L { get; set; } public float[] P { get; set; } public float[] T { get; set; } public byte[] Png { get; set; } public string W { get; set; } public TextLook F { get; set; } public List<Saved> Cuts { get; set; }
    }
    static float[] Six(SKMatrix m) => new[] { m.ScaleX, m.SkewX, m.TransX, m.SkewY, m.ScaleY, m.TransY };
    static SKMatrix Six(float[] v) => v == null ? SKMatrix.Identity : new(v[0], v[1], v[2], v[3], v[4], v[5], 0, 0, 1);
    public Saved Save() {
        var s = new Saved { K = Kind, I = Id, Age = Now - Born, P = new[] { A.X, A.Y, B.X, B.Y }, Cuts = Cuts.Count > 0 ? Cuts.Select(c => c.Save()).ToList() : null };
        if (!T.IsIdentity) s.T = Six(T);
        switch (Kind) {
            case ItemKind.Ink: s.C = Style.Color; s.N = (int)Style.Nib; s.E = Style.Erases; s.St = new[] { Style.Opacity, Style.Texture, Style.Nibs }; if (!Style.Grain.IsIdentity) s.T = Six(Style.Grain); s.S = MemoryMarshal.AsBytes(CollectionsMarshal.AsSpan(S)).ToArray(); break;
            case ItemKind.Shape: s.Sh = Shape; s.L = Look; break;
            case ItemKind.Cut: s.P = Loop.SelectMany(p => new[] { p.X, p.Y }).ToArray(); break;
            case ItemKind.Photo: using (var d = Png == null ? Image.Encode(SKEncodedImageFormat.Png, 100) : null) Png ??= d.ToArray(); s.Png = Png; break;
            case ItemKind.Text: s.W = Words; s.F = Font; break;
        }
        return s;
    }
    public static Item Load(Saved s) {
        var i = new Item { Kind = s.K, Born = Now - s.Age, Cuts = s.Cuts?.Select(Load).Where(x => x != null).ToList() ?? new() };
        switch (s.K) {
            case ItemKind.Ink: i.Style = new() { Color = s.C, Nib = (Nib)s.N, Erases = s.E, Opacity = s.St[0], Texture = s.St[1], Nibs = s.St[2], Grain = Six(s.T) }; i.S = new(MemoryMarshal.Cast<byte, Sample>(s.S).ToArray()); if (i.S.Count == 0) return null; break;
            case ItemKind.Shape: i.Shape = s.Sh; i.Look = s.L; i.T = Six(s.T); break;
            case ItemKind.Cut: i.Loop = Enumerable.Range(0, s.P.Length / 2).Select(k => new SKPoint(s.P[2 * k], s.P[2 * k + 1])).ToArray(); break;
            case ItemKind.Photo: i.Png = s.Png; i.Image = SKImage.FromEncodedData(s.Png); i.T = Six(s.T); if (i.Image == null) return null; break;
            case ItemKind.Text: i.Words = s.W; i.Font = s.F; i.T = Six(s.T); break;
        }
        if (s.K != ItemKind.Cut) { i.A = new(s.P[0], s.P[1]); i.B = new(s.P[2], s.P[3]); }
        return i.Done(s.I);
    }
}

public static class Notes {
    static readonly Dictionary<(TextFace, bool), SKTypeface> faces = new();
    public static string Family(TextFace f) => f switch { TextFace.Serif => "Georgia", TextFace.Mono => "Consolas", _ => "Segoe UI" };
    public static SKFont Font(TextLook t) {
        if (!faces.TryGetValue((t.Face, t.Bold), out var f)) faces[(t.Face, t.Bold)] = f = SKTypeface.FromFamilyName(Family(t.Face), t.Bold ? SKFontStyle.Bold : SKFontStyle.Normal);
        return new SKFont(f, (float)t.Size) { Subpixel = true, Edging = SKFontEdging.Antialias };
    }
    public static float Line(TextLook t) => (float)t.Size * 1.33f;
    public static void Draw(SKCanvas c, string s, TextLook t, SKPoint at) {
        using var f = Font(t); using var p = new SKPaint { IsAntialias = true, Color = t.Color.Sk() }; float y = at.Y + (float)t.Size * 1.03f;
        foreach (var l in s.Split('\n')) { c.DrawText(l, at.X, y, SKTextAlign.Left, f, p); y += Line(t); }
    }
}

/// A drawing and its history.
public class Page {
    public List<Item> Items = new(); public float Zoom = 1; public SKPoint At; public bool Moves; readonly List<List<Item>> past = new(), future = new(); string tag;
    public bool CanUndo => past.Count > 0; public bool CanRedo => future.Count > 0;
    public SKMatrix Sight => new(Zoom, 0, At.X, 0, Zoom, At.Y, 0, 0, 1);
    /// Call before a change. Repeats of the same change, like dragging through colours, are one step.
    public void Remember(string t = null) { if (t != null && t == tag) return; tag = t; past.Add(Items); Items = new(Items); future.Clear(); if (past.Count > 300) past.RemoveAt(0); }
    public void EndStep() => tag = null;
    public SKRect Undo() { if (!CanUndo) return SKRect.Empty; future.Add(Items); var p = past[^1]; past.RemoveAt(past.Count - 1); return Swap(p); }
    public SKRect Redo() { if (!CanRedo) return SKRect.Empty; past.Add(Items); var p = future[^1]; future.RemoveAt(future.Count - 1); return Swap(p); }
    SKRect Swap(List<Item> n) { tag = null; var a = Items.ToHashSet(); var b = n.ToHashSet(); var r = SKRect.Empty; foreach (var i in Items.Where(x => !b.Contains(x)).Concat(n.Where(x => !a.Contains(x)))) r = r.Or(i.Bounds); Items = n; return r.IsEmpty ? new(-1e6f, -1e6f, 1e6f, 1e6f) : r; }
}

/// Works out what someone meant to circle: whole doodles, not the pieces they are made of.
public static class SmartLasso {
    public static HashSet<int> Pick(List<Item> items, IList<SKPoint> loop) {
        using var path = new SKPath(); path.AddPoly(loop.ToArray()); var area = Geo.Frame(loop);
        var near = items.Where(i => i.Bounds.Meets(area.Grow(80)) && i.Trace.Points.Count > 0).ToList();
        var inside = near.Select(i => i.Bounds.Meets(area) ? i.Trace.Points.Count(p => path.Contains(p.X, p.Y)) / (float)i.Trace.Points.Count : 0).ToArray();
        var g = Groups(near); var share = new Dictionary<int, (float In, float All)>();
        for (int n = 0; n < near.Count; n++) { float l = near[n].Trace.Length; share.TryGetValue(g[n], out var o); share[g[n]] = (o.In + l * inside[n], o.All + l); }
        var c = new HashSet<int>(); for (int n = 0; n < near.Count; n++) if (inside[n] >= 0.6f) c.Add(n);
        for (int n = 0; n < near.Count; n++) { var s = share[g[n]]; if (!c.Contains(n) && s.In / s.All >= 0.7f && (inside[n] > 0.04f || near[n].Trace.Length < s.All * 0.2f)) c.Add(n); }
        for (int n = 0; n < near.Count; n++) if (!c.Contains(n) && inside[n] >= 0.35f && c.Any(x => Joined(near[x], near[n]))) c.Add(n);
        if (c.Count == 0 && inside.Length > 0 && inside.Max() >= 0.25f) { float b = inside.Max(); for (int n = 0; n < near.Count; n++) if (inside[n] >= MathF.Max(0.25f, b * 0.7f)) c.Add(n); }
        return c.Select(n => near[n].Id).ToHashSet();
    }
    public static HashSet<int> Doodle(SKPoint p, List<Item> items) {
        int top = items.FindLastIndex(i => i.Hit(p, 7)); if (top < 0) return new(); var g = Groups(items);
        return Enumerable.Range(0, items.Count).Where(i => g[i] == g[top]).Select(i => items[i].Id).ToHashSet();
    }
    static int[] Groups(List<Item> l) {
        var up = Enumerable.Range(0, l.Count).ToArray(); int Root(int i) { while (up[i] != i) i = up[i] = up[up[i]]; return i; }
        for (int a = 0; a < l.Count; a++) for (int b = a + 1; b < l.Count; b++) if (Root(a) != Root(b) && Joined(l[a], l[b])) up[Root(a)] = Root(b);
        return up.Select((_, i) => Root(i)).ToArray();
    }
    static bool Joined(Item a, Item b) {
        if (Holds(a, b) || Holds(b, a)) return true; if (!a.Bounds.Grow(26).Meets(b.Bounds)) return false;
        double pause = Math.Abs(a.Born - b.Born); float small = MathF.Min(MathF.Max(a.Bounds.Width, a.Bounds.Height), MathF.Max(b.Bounds.Width, b.Bounds.Height)), d = float.MaxValue; var q = b.Trace.Points;
        foreach (var p in a.Trace.Points) for (int i = 0; i < q.Count; i++) d = MathF.Min(d, Geo.ToSegment(p, q[Math.Max(0, i - 1)], q[i])); d -= a.Trace.Reach + b.Trace.Reach;
        return d <= 3 ? pause < 30 || a.Color == b.Color : pause < 3 && d <= MathF.Min(26, 8 + small * 0.15f);
    }
    static bool Holds(Item o, Item i) {
        if (o.Id >= i.Id || i.Born - o.Born >= 20 || !o.Bounds.Contains(i.Bounds)) return false; var p = o.Trace.Points; if (p.Count <= 5 || Geo.Dist(p[0], p[^1]) >= o.Trace.Length * 0.2f) return false;
        using var m = new SKPath(); m.AddPoly(p.ToArray()); return i.Trace.Points.All(q => m.Contains(q.X, q.Y));
    }
}

/// The frame round a selection. It has its own rotation, so the handles turn with the drawing.
public class Pose {
    public SKRect R; public SKMatrix T = SKMatrix.Identity; public enum Grip { None, Move, Turn, Corner }
    public Pose(SKRect r) { R = r; }
    public Pose Then(SKMatrix m) => new(R) { T = T.Then(m) };
    public SKPoint[] Corners => new[] { T.MapPoint(new SKPoint(R.Left, R.Top)), T.MapPoint(new SKPoint(R.Right, R.Top)), T.MapPoint(new SKPoint(R.Right, R.Bottom)), T.MapPoint(new SKPoint(R.Left, R.Bottom)) };
    public SKPoint Center => T.MapPoint(new SKPoint(R.MidX, R.MidY));
    static SKPoint Mid(SKPoint a, SKPoint b) => new((a.X + b.X) / 2, (a.Y + b.Y) / 2);
    public (SKPoint From, SKPoint At) Knob(SKRect page) {
        var c = Corners; var top = Mid(c[0], c[1]); var low = Mid(c[2], c[3]); SKPoint Out(SKPoint m, SKPoint o) { float d = MathF.Max(0.01f, Geo.Dist(m, o)); return new(m.X + (m.X - o.X) / d * 26, m.Y + (m.Y - o.Y) / d * 26); }
        var k = Out(top, low); return page.Grow(-12).Contains(k) ? (top, k) : (low, Out(low, top));
    }
    public (Grip G, int I) At(SKPoint p, SKRect page) {
        if (Geo.Dist(Knob(page).At, p) < 16) return (Grip.Turn, 0); var c = Corners; for (int i = 0; i < 4; i++) if (Geo.Dist(c[i], p) < 14) return (Grip.Corner, i);
        return R.Grow(6 / MathF.Max(0.01f, T.Scale())).Contains(T.Inverse().MapPoint(p)) ? (Grip.Move, 0) : (Grip.None, 0);
    }
    public SKMatrix Change(Grip g, int i, SKPoint a, SKPoint b, bool snap) {
        if (g == Grip.Move) return SKMatrix.CreateTranslation(b.X - a.X, b.Y - a.Y); var c = Center;
        if (g == Grip.Turn) { float now = MathF.Atan2(T.SkewY, T.ScaleX), turn = MathF.Atan2(b.Y - c.Y, b.X - c.X) - MathF.Atan2(a.Y - c.Y, a.X - c.X), step = snap ? MathF.PI / 12 : MathF.PI / 2, n = MathF.Round((now + turn) / step) * step; if (snap || MathF.Abs(now + turn - n) < 0.05f) turn = n - now; return SKMatrix.CreateRotation(turn, c.X, c.Y); }
        var k = Corners; var o = k[(i + 2) % 4]; float dx = k[i].X - o.X, dy = k[i].Y - o.Y, l = MathF.Max(1, MathF.Sqrt(dx * dx + dy * dy)), s = MathF.Max(12 / l, 1 + ((b.X - a.X) * dx + (b.Y - a.Y) * dy) / (l * l)); return SKMatrix.CreateScale(s, s, o.X, o.Y);
    }
    public SKMatrix Flip => T.Inverse().Then(SKMatrix.CreateScale(-1, 1, R.MidX, 0)).Then(T);
}

/// Everything that is drawn, per screen: one shared drawing, one for each app, and the board's pages.
public class Sheets { public Page Glass = new(); public Dictionary<string, Page> Apps = new(); }
public class Session {
    public Dictionary<string, Sheets> Screens = new(); public List<Page> Board = new() { NewPage() }; public int At; public bool BoardOn, BoardFull;
    public static Page NewPage() => new() { Moves = true };
    class Leaf { public List<Item.Saved> Items { get; set; } = new(); public float Zoom { get; set; } = 1; public float X { get; set; } public float Y { get; set; } }
    class Screen { public Leaf Glass { get; set; } public Dictionary<string, Leaf> Apps { get; set; } = new(); }
    class Book { public Dictionary<string, Screen> Screens { get; set; } = new(); public List<Leaf> Board { get; set; } = new(); public int At { get; set; } public bool On { get; set; } public bool Full { get; set; } }
    static Leaf Of(Page p) => new() { Items = p.Items.Select(i => i.Save()).ToList(), Zoom = p.Zoom, X = p.At.X, Y = p.At.Y };
    static Page Of(Leaf l, bool moves = false) => new() { Items = l.Items.Select(Item.Load).Where(i => i != null).ToList(), Zoom = l.Zoom, At = new(l.X, l.Y), Moves = moves };
    public static string File => Path.Combine(Settings.Folder, "drawings.json");
    static readonly JsonSerializerOptions json = new() { DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingDefault };
    public byte[] Bytes() => JsonSerializer.SerializeToUtf8Bytes(new Book { Screens = Screens.ToDictionary(x => x.Key, x => new Screen { Glass = Of(x.Value.Glass), Apps = x.Value.Apps.Where(a => a.Value.Items.Count > 0).ToDictionary(a => a.Key, a => Of(a.Value)) }), Board = Board.Select(p => Of(p)).ToList(), At = At, On = BoardOn, Full = BoardFull }, json);
    public static Session Read() {
        foreach (var f in new[] { File, File + ".before" }) try {
            if (!System.IO.File.Exists(f)) continue; var b = JsonSerializer.Deserialize<Book>(System.IO.File.ReadAllBytes(f), json); var s = new Session { At = b.At, BoardOn = b.On, BoardFull = b.Full };
            foreach (var (k, v) in b.Screens) s.Screens[k] = new() { Glass = Of(v.Glass ?? new()), Apps = v.Apps.ToDictionary(a => a.Key, a => Of(a.Value)) };
            if (b.Board.Count > 0) s.Board = b.Board.Select(l => Of(l, true)).ToList(); s.At = Math.Clamp(s.At, 0, s.Board.Count - 1);
            if (f == File) System.IO.File.Copy(File, File + ".before", true); return s;
        } catch { }
        return new();
    }
}
