using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;
using SkiaSharp;

namespace Mashi;

public enum PenKind { Pen, Pencil, Brush, Airbrush, Highlighter, Fading }
public enum ShapeKind { Line, Arrow, DoubleArrow, Rectangle, Ellipse, Triangle, Diamond, Star }
public enum EraserKind { Precise, Soft, Stroke, Area }
public enum ToolKind { Pen, Shape, Eraser, Lasso, Text, Laser }
public enum LineStyle { Solid, Dashed, Dotted }
public enum FillStyle { Outline, Tint, Solid }
public enum TextFace { Plain, Serif, Mono }
public enum BoardTone { Dark, Light }
public enum BoardPattern { Plain, Dots, Lines, Grid }
public enum LookStyle { Plain, Clear, Thick }
public enum StripPosition { Top, Middle, Bottom }
public enum PenButton { Erase, Menu, Hand, Undo, Nothing }
public enum Setup { Study, Teaching, Drawing }

/// The tool in hand. Written as "Pen.Highlighter", which is also how its shortcut is saved.
public readonly record struct Tool(ToolKind Kind, int Which = 0) {
    public static Tool Of(PenKind k) => new(ToolKind.Pen, (int)k);
    public static Tool Of(ShapeKind k) => new(ToolKind.Shape, (int)k);
    public static Tool Of(EraserKind k) => new(ToolKind.Eraser, (int)k);
    public static readonly Tool Lasso = new(ToolKind.Lasso), Text = new(ToolKind.Text), Laser = new(ToolKind.Laser);
    public PenKind Pen => (PenKind)Which;
    public ShapeKind Shape => (ShapeKind)Which;
    public EraserKind Eraser => (EraserKind)Which;
    public string Id => Kind switch { ToolKind.Pen => "Pen." + Pen, ToolKind.Shape => "Shape." + Shape, ToolKind.Eraser => "Eraser." + Eraser, _ => Kind.ToString() };
    public string Title => Kind switch {
        ToolKind.Pen => Pen == PenKind.Fading ? "Fading ink" : Pen.ToString(),
        ToolKind.Shape => Shape == ShapeKind.DoubleArrow ? "Double arrow" : Shape.ToString(),
        ToolKind.Eraser => Eraser switch { EraserKind.Precise => "Precise eraser", EraserKind.Soft => "Soft eraser", EraserKind.Stroke => "Whole stroke eraser", _ => "Area eraser" },
        ToolKind.Laser => "Laser pointer", _ => Kind.ToString() };
    public static Tool? Parse(string s) {
        foreach (var t in All) if (t.Id == s) return t;
        return null;
    }
    public static readonly Tool[] All = Enum.GetValues<PenKind>().Select(Of).Concat(Enum.GetValues<ShapeKind>().Select(Of)).Concat(Enum.GetValues<EraserKind>().Select(Of)).Concat(new[] { Lasso, Text, Laser }).ToArray();
}

public class PenLook {
    public uint Color { get; set; }
    public double Size { get; set; }
    public double Opacity { get; set; } = 1;
    public double PressureSize { get; set; } = 0.7;
    public double PressureOpacity { get; set; }
    public double Smoothing { get; set; } = 0.35;
    public double Texture { get; set; }
    public double Angle { get; set; } = 45;
    public double Flow { get; set; } = 0.3;
    public double FadeAfter { get; set; } = 1.5;
    public double FadeTime { get; set; } = 0.6;
    public PenLook Copy() => (PenLook)MemberwiseClone();
    public static PenLook Standard(PenKind k) => k switch {
        PenKind.Pen => new() { Color = 0xE5303A, Size = 5 },
        PenKind.Pencil => new() { Color = 0xE5303A, Size = 4, Opacity = 0.95, PressureSize = 0.35, PressureOpacity = 0.7, Smoothing = 0.2, Texture = 0.7 },
        PenKind.Brush => new() { Color = 0x2F62C9, Size = 18, PressureSize = 0.95, Smoothing = 0.45, Texture = 0.1 },
        PenKind.Airbrush => new() { Color = 0x2F62C9, Size = 46, Opacity = 0.9, PressureSize = 0.3, PressureOpacity = 0.8, Smoothing = 0.2 },
        PenKind.Highlighter => new() { Color = 0xF2DC3D, Size = 20, Opacity = 0.4, PressureSize = 0, Smoothing = 0.4 },
        _ => new() { Color = 0xE5303A, Size = 6, PressureSize = 0.5 } };
}
public class ShapeLook {
    public uint Color { get; set; } = 0xE5303A;
    public double Size { get; set; } = 4;
    public double Opacity { get; set; } = 1;
    public LineStyle Line { get; set; }
    public FillStyle Fill { get; set; }
    public bool Regular { get; set; }
    public ShapeLook Copy() => (ShapeLook)MemberwiseClone();
}
public class EraserLook { public double Size { get; set; } = 28; public double PressureSize { get; set; } = 0.4; public double Strength { get; set; } = 0.35; }
public class TextLook {
    public uint Color { get; set; } = 0xE5303A; public double Size { get; set; } = 24; public TextFace Face { get; set; } public bool Bold { get; set; }
    public TextLook Copy() => (TextLook)MemberwiseClone();
}
public class LaserLook { public uint Color { get; set; } = 0xFF2B2B; public double Size { get; set; } = 9; public double Stays { get; set; } = 0.9; }

public class PressureCurve {
    public double Firmness { get; set; }
    public double Low { get; set; } = 0.02;
    public double High { get; set; } = 0.95;
    public double Map(double p) => Math.Pow(Math.Clamp((p - Low) / Math.Max(0.05, High - Low), 0, 1), Math.Pow(2.6, Firmness));
}
/// What a surface is made of. Plain and glass each remember how dark they were.
public class Look {
    public LookStyle Style { get; set; } = LookStyle.Thick;
    public double Solid { get; set; } = 0.94;
    public double Dark { get; set; } = 0.62;
    [JsonIgnore] public double Least => Style == LookStyle.Plain ? 0.75 : 0.2;
    [JsonIgnore] public double Opacity { get => Math.Clamp(Style == LookStyle.Plain ? Solid : Dark, Least, 1); set { if (Style == LookStyle.Plain) Solid = value; else Dark = value; } }
    public Look Copy() => (Look)MemberwiseClone();
    public bool Same(Look o) => Style == o.Style && Solid == o.Solid && Dark == o.Dark;
}
public class SavedPen {
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string Name { get; set; } = "";
    public PenKind Kind { get; set; }
    public PenLook Look { get; set; } = new();
    public const int Most = 12;
    public static SavedPen Of(PenKind k, PenLook l) {
        double usual = PenLook.Standard(k).Size;
        var w = new[] { l.Size < usual * 0.7 ? "Thin" : l.Size > usual * 1.5 ? "Wide" : "", Ink.Word(l.Color), Tool.Of(k).Title.ToLowerInvariant() }.Where(x => x != "");
        var n = string.Join(" ", w);
        return new() { Kind = k, Look = l.Copy(), Name = char.ToUpper(n[0]) + n[1..] };
    }
}
public class RingMenu {
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string Name { get; set; } = "";
    public List<string> Items { get; set; } = new();
    public double Radius { get; set; }          // 0: as large as its icons need
    [JsonIgnore] public double Size => 2 * (Radius > 0 ? Radius : Math.Max(92, 46 + Items.Count * 9.5));
    public static List<RingMenu> Defaults => new() {
        new() { Id = "tools", Name = "Tools", Items = { "Pen.Pen", "Pen.Highlighter", "Shape.Arrow", "Shape.Rectangle", "Lasso", "Eraser.Precise", "Undo", "Pen.Brush" } },
        new() { Id = "colours", Name = "Colours", Items = { "Colour.0", "Colour.1", "Colour.2", "Colour.3", "Colour.4", "Colour.5", "Colour.6", "Colour.7" } } };
}

/// Everything a key, a button or a circle menu can do, by name.
public static class Act {
    public const string Toggle = "Toggle", Point = "Point", More = "More", Undo = "Undo", Redo = "Redo", Clear = "Clear", Board = "Board", Save = "Save", Settings = "Settings", Quit = "Quit",
        SizeUp = "SizeUp", SizeDown = "SizeDown", EraserUp = "EraserUp", EraserDown = "EraserDown", Dial = "Dial", EraserDial = "EraserDial", HideInk = "HideInk", Ruler = "Ruler", Shot = "Shot", Copy = "Copy", Paste = "Paste",
        Discard = "Discard", Duplicate = "Duplicate", LetGo = "LetGo", PageBack = "PageBack", PageNext = "PageNext", PageNew = "PageNew", PageDrop = "PageDrop", Hand = "Hand", ZoomIn = "ZoomIn", ZoomOut = "ZoomOut", ZoomFit = "ZoomFit",
        Pdf = "Pdf", Overview = "Overview", BoardSize = "BoardSize";
    public static readonly string[] BoardOnly = { BoardSize, Overview, PageBack, PageNext, PageNew, PageDrop, Hand, ZoomOut, ZoomIn, ZoomFit, Pdf };
    public static readonly (string Name, string[] List)[] Groups = {
        ("Pens", Tool.All.Where(t => t.Kind == ToolKind.Pen).Select(t => t.Id).ToArray()),
        ("Shapes", Tool.All.Where(t => t.Kind == ToolKind.Shape).Select(t => t.Id).ToArray()),
        ("Erasers", Tool.All.Where(t => t.Kind == ToolKind.Eraser).Select(t => t.Id).Concat(new[] { EraserDown, EraserUp, EraserDial }).ToArray()),
        ("Text and pointing", new[] { Point, "Text", "Laser", Ruler }),
        ("Lasso", new[] { "Lasso", Duplicate, Discard, LetGo, Copy, Paste }),
        ("Page", new[] { Undo, Redo, Clear, HideInk, Board, Save, Settings, Quit, SizeDown, SizeUp, Dial }),
        ("Board", BoardOnly.Concat(new[] { Shot }).ToArray()),
        ("Colours", Enumerable.Range(0, 6).Select(i => "Colour." + i).ToArray()) };
    public static readonly string[] All = new[] { Toggle }.Concat(Groups.SelectMany(g => g.List)).ToArray();
    public static bool NeedsSelection(string a) => a is Discard or Duplicate or LetGo or Copy;
    public static bool NeedsBoard(string a) => a == Paste || BoardOnly.Contains(a);
    public static bool Repeats(string a) => a is SizeUp or SizeDown or EraserUp or EraserDown or ZoomIn or ZoomOut or Undo or Redo;
    public static string Title(string a) {
        if (Tool.Parse(a) is Tool t) return t.Title;
        if (a.StartsWith("Colour.")) return "Colour " + (int.Parse(a[7..]) + 1);
        if (a.StartsWith("Ring.")) return App.S.Rings.Find(r => r.Id == a[5..])?.Name ?? "Circle menu";
        if (a.StartsWith("Saved.")) return App.S.Saved.Find(p => p.Id == a[6..])?.Name ?? "Saved pen";
        return a switch {
            Toggle => "Drawing on / off", Point => "Pointer", More => "More tools", Clear => "Clear all", Save => "Save picture", Quit => "Quit Mashi", SizeUp => "Thicker", SizeDown => "Thinner", EraserUp => "Eraser bigger",
            EraserDown => "Eraser smaller", Dial => "Size dial", EraserDial => "Eraser dial", HideInk => "Hide drawings", Shot => "Screenshot", Discard => "Delete", LetGo => "Deselect", PageBack => "Page back", PageNext => "Next page",
            PageNew => "New page", PageDrop => "Delete page", Hand => "Move board", ZoomIn => "Zoom in", ZoomOut => "Zoom out", ZoomFit => "Actual size", Pdf => "Save PDF", Overview => "All pages", BoardSize => "Full screen", _ => a };
    }
}

public readonly record struct KeyCombo(int Key, int Mods = 0) {
    public const int Alt = 1, Ctrl = 2, Shift = 4, Win = 8;
    [JsonIgnore] public bool SafeEverywhere => (Mods & (Alt | Ctrl | Win)) != 0 || Key is >= 0x70 and <= 0x87;
    [JsonIgnore] public string Label => string.Join(" + ", new[] { (Mods & Ctrl) != 0 ? "Ctrl" : null, (Mods & Alt) != 0 ? "Alt" : null, (Mods & Shift) != 0 ? "Shift" : null, (Mods & Win) != 0 ? "Win" : null, Name(Key) }.Where(x => x != null));
    private static string Name(int k) {
        if (k is >= 0x70 and <= 0x87) return "F" + (k - 0x6F);
        switch (k) { case 0x20: return "Space"; case 0x0D: return "Enter"; case 0x09: return "Tab"; case 0x08: return "Backspace"; case 0x2E: return "Delete"; case 0x1B: return "Esc"; case 0x25: return "←"; case 0x26: return "↑"; case 0x27: return "→"; case 0x28: return "↓"; case 0x21: return "Page Up"; case 0x22: return "Page Down"; case 0x23: return "End"; case 0x24: return "Home"; }
        uint c = Win32.MapVirtualKey((uint)k, 2) & 0x7FFF;
        return c > 32 ? char.ToUpper((char)c).ToString() : "Key " + k;
    }
    public static Dictionary<string, KeyCombo> Defaults() {
        const int S = Shift;
        var d = new Dictionary<string, KeyCombo> {
            [Act.Toggle] = new('D', Ctrl | Alt), [Act.Point] = new('M', Ctrl | Alt), ["Pen.Pen"] = new('P'), ["Pen.Pencil"] = new('N'), ["Pen.Brush"] = new('B'), ["Pen.Airbrush"] = new('G'), ["Pen.Highlighter"] = new('H'), ["Pen.Fading"] = new('F'),
            ["Shape.Line"] = new('L'), ["Shape.Arrow"] = new('A'), ["Shape.DoubleArrow"] = new('A', S), ["Shape.Rectangle"] = new('R'), ["Shape.Ellipse"] = new('O'), ["Shape.Triangle"] = new('T'), ["Shape.Diamond"] = new('D'), ["Shape.Star"] = new('S'),
            ["Eraser.Precise"] = new('E'), ["Eraser.Soft"] = new('E', S), ["Eraser.Stroke"] = new('X'), ["Eraser.Area"] = new('X', S), ["Lasso"] = new('V'), [Act.Duplicate] = new('V', S), [Act.Discard] = new(0x2E), [Act.LetGo] = new(0x1B),
            [Act.Undo] = new('Z'), [Act.Redo] = new('Z', S), [Act.Clear] = new('C'), [Act.Board] = new('K'), [Act.Save] = new('S', S), [Act.Settings] = new(0xBC), ["Ring.tools"] = new('Q'), ["Ring.colours"] = new('W'),
            [Act.SizeDown] = new(0xDB), [Act.SizeUp] = new(0xDD), [Act.Dial] = new(0xDC), [Act.EraserDial] = new(0xDC, S), [Act.PageBack] = new(0x25), [Act.PageNext] = new(0x27), [Act.PageNew] = new('N', S), [Act.Hand] = new(0x20),
            [Act.ZoomOut] = new(0xBD), [Act.ZoomIn] = new(0xBB), [Act.ZoomFit] = new('0'), ["Text"] = new('T', S), ["Laser"] = new('L', S), [Act.Ruler] = new('R', S), [Act.Overview] = new('P', S), [Act.BoardSize] = new('F', S), [Act.HideInk] = new('H', S),
            [Act.Shot] = new('K', S), [Act.Copy] = new('C', Ctrl), [Act.Paste] = new('V', Ctrl) };
        for (int i = 0; i < 6; i++) d["Colour." + i] = new('1' + i);
        return d;
    }
}

public class Settings {
    public Dictionary<PenKind, PenLook> Pens { get; set; } = Enum.GetValues<PenKind>().ToDictionary(k => k, PenLook.Standard);
    public ShapeLook Shape { get; set; } = new();
    public EraserLook Eraser { get; set; } = new();
    public TextLook Text { get; set; } = new();
    public LaserLook Laser { get; set; } = new();
    public PressureCurve Curve { get; set; } = new();
    public List<uint> Palette { get; set; } = new() { 0xE5303A, 0x2F62C9, 0x5C8A4A, 0xE0A526, 0x111111, 0xFFFFFF, 0x2F8F8B, 0x8A4B7D, 0xF2DC3D, 0xEE8FA6, 0x7FB4D9, 0x888888 };
    public Dictionary<string, KeyCombo> Keys { get; set; } = KeyCombo.Defaults();
    public List<RingMenu> Rings { get; set; } = RingMenu.Defaults;
    public List<SavedPen> Saved { get; set; } = new();
    public string ToolId { get; set; } = "Pen.Pen";
    public PenKind LastPen { get; set; }
    public ShapeKind LastShape { get; set; } = ShapeKind.Arrow;
    public EraserKind LastEraser { get; set; }
    public BoardTone BoardTone { get; set; }
    public BoardPattern BoardPattern { get; set; }
    public double[] BoardSpot { get; set; }
    public StripPosition Position { get; set; } = StripPosition.Middle;
    public bool LargeStrip { get; set; }
    public bool Wave { get; set; } = true;
    public Look HubLook { get; set; } = new();
    public Look SettingsLook { get; set; } = new();
    public bool MouseDraws { get; set; } = true;        // until a pen is found, when the pen takes over
    public bool MouseChosen { get; set; }
    public bool FreeKeysOnClick { get; set; }
    public PenButton SideButton { get; set; } = PenButton.Erase;
    public bool Tilt { get; set; } = true;
    public bool HoldKeys { get; set; }
    public bool SnapShapes { get; set; } = true;
    public bool PerApp { get; set; }
    public bool Simple { get; set; } = true;
    public Setup Setup { get; set; }
    public bool Welcomed { get; set; }
    public bool Suggestions { get; set; } = true;
    public List<string> Hinted { get; set; } = new();

    [JsonIgnore] public Tool Tool { get => Tool.Parse(ToolId) ?? Tool.Of(PenKind.Pen); set => ToolId = value.Id; }
    [JsonIgnore] public Tool Extra => Setup switch { Setup.Study => Tool.Of(PenKind.Highlighter), Setup.Teaching => Tool.Laser, _ => Tool.Of(PenKind.Brush) };

    public static string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Mashi");
    public static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Converters = { new JsonStringEnumConverter() } };
    public static Settings Read() {
        try {
            var f = Path.Combine(Folder, "settings.json");
            if (!File.Exists(f)) return new();
            var s = JsonSerializer.Deserialize<Settings>(File.ReadAllText(f), Json) ?? new();
            foreach (var k in Enum.GetValues<PenKind>()) s.Pens.TryAdd(k, PenLook.Standard(k));
            if (s.Palette.Count < 12) s.Palette = new Settings().Palette;
            return s;
        } catch { return new(); }
    }
    public void Write() {
        try { Files.Put(Path.Combine(Folder, "settings.json"), JsonSerializer.SerializeToUtf8Bytes(this, Json)); } catch { }
    }
}
public static class Files {
    /// Written beside the old file first, so a crash never leaves half a file.
    public static void Put(string path, byte[] data) {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var t = path + ".new"; File.WriteAllBytes(t, data); File.Move(t, path, true);
    }
}
