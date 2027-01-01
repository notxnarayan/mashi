using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;
using SkiaSharp;
using HorizontalAlignment = System.Windows.HorizontalAlignment;
using Orientation = System.Windows.Controls.Orientation;
using TextBox = System.Windows.Controls.TextBox;
using KeyEventArgs = System.Windows.Input.KeyEventArgs;

namespace Mashi;

/// Settings. Everything takes effect at once.
public class SettingsWindow : Panel {
    public static readonly string[] Tabs = { "Shortcuts", "All keys", "Circle menus", "Pen", "Extras", "General" };
    static readonly string[] glyphs = { "Shortcuts", "Keys", "Rings", "Pen.Pen", "Extras", "Settings" };
    const double Wide = 470; static string tab = "Shortcuts"; readonly Border page = new(); string search = "", say = ""; string ringOpen; bool advanced; readonly Conductor me = Conductor.Me; static Settings S => App.S; TextBlock status; public string TabNow => tab;

    /// Where each thing lives, so searching for it leads there.
    static readonly (string Name, string Tab, string Also)[] places = {
        ("Simple or full strip", "General", "tools hub minimal beginner"), ("Tutorial", "General", "help how learn"), ("Starting setups", "General", "study teaching drawing"), ("Strip position", "General", "hub top middle bottom"), ("Strip size", "General", "hub small large"),
        ("Mouse draws", "General", "trackpad tablet pen"), ("Open when Windows starts", "General", "login startup"), ("Looks and glass", "General", "transparent opacity dark theme"), ("Icons grow under the pointer", "General", "dock wave"), ("Suggestions by the strip", "General", "tips hints"), ("Free the keyboard", "General", "typing keys"),
        ("Pen pressure", "Pen", "firm light curve"), ("Pen button", "Pen", "side barrel erase"), ("Tilt", "Pen", "pencil shade"), ("Circle menus", "Circle menus", "ring radial wheel"), ("Clean shapes", "Extras", "snap circle straight"), ("Borrow a tool", "Extras", "hold key"), ("Drawing for each app", "Extras", "separate"), ("Saved pens", "Extras", "presets favourites") };

    public SettingsWindow() : base(null, 24, true) {
        Plate.Look = () => S.SettingsLook; Spot = z => { var f = On.Free; return new(f.Left + (f.Width - z.Width) / 2, f.Top + (f.Height - z.Height) / 2); };
        var side = new StackPanel { Width = 168, Margin = new(0, 0, 14, 0) };
        for (int i = 0; i < Tabs.Length; i++) { string t = Tabs[i]; var ic = Icons.Of(glyphs[i], 14); var x = Ui.Text(t, 13.5); var r = Ui.Row(10, ic, x); r.Margin = new(10, 5, 8, 5); var b = Ui.Press(r, () => Go(t), 11, () => tab == t && search == "", this); Live(() => { bool on = tab == t && search == ""; x.Foreground = on ? Tone.Text : Tone.Soft; Icons.Ink(ic, on ? Tone.Text : Tone.Soft); }); b.Margin = new(0, 0, 0, 3); side.Children.Add(b); }
        var hint = Ui.Text("Search", 12.5, Tone.Soft); hint.Margin = new(10, 0, 0, 0); hint.IsHitTestVisible = false; var box = Ui.Box("", t => { search = t.Trim(); hint.Visibility = t == "" ? Visibility.Visible : Visibility.Collapsed; Fill(); }, 168); var find = new Grid { Margin = new(0, 0, 0, 12) }; find.Children.Add(new Border { CornerRadius = new(9), Background = Tone.Faint, Child = box }); box.Background = Brushes.Transparent; find.Children.Add(hint); side.Children.Insert(0, find);
        var title = Ui.Text("Settings", 17); var close = Ui.Icon("Quit", Close, 28, 11, "Close settings"); var head = Ui.Ends(title, close); head.Background = Tone.Clear; head.Margin = new(4, 0, 0, 12); head.MouseLeftButtonDown += (_, _) => { try { DragMove(); } catch { } };
        var body = new DockPanel { Height = 500 }; DockPanel.SetDock(side, Dock.Left); body.Children.Add(side); body.Children.Add(page); page.Width = Wide + 16; var all = Ui.Col(0, head, body); all.Margin = new(18, 14, 14, 16); Body.Children.Add(all);
        PreviewKeyDown += Keyed; Activated += (_, _) => me.RefreshKeys(); Deactivated += (_, _) => { if (me.Recording != null) Stop(); else me.RefreshKeys(); }; fixedLive = LiveCount; Fill();
    }
    readonly int fixedLive;
    public void Go(string t) { tab = t; if (me.Recording != null) Stop(); say = ""; ringOpen = null; search = ""; var b = FindBox(this); if (b != null && b.Text != "") b.Text = ""; Fill(); }
    static TextBox FindBox(DependencyObject o) { for (int i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) { var c = VisualTreeHelper.GetChild(o, i); if (c is TextBox t) return t; if (FindBox(c) is { } f) return f; } return null; }
    void Fill(bool keep = false) {
        double at = keep && page.Child is ScrollViewer v ? v.VerticalOffset : 0; TrimLive(fixedLive); var c = new StackPanel { Width = Wide, HorizontalAlignment = HorizontalAlignment.Left };
        if (search != "") Found(c); else switch (tab) { case "Shortcuts": Shortcuts(c); break; case "All keys": AllKeys(c); break; case "Circle menus": Circles(c); break; case "Pen": PenPage(c); break; case "Extras": Extras(c); break; default: General(c); break; }
        var s = new ScrollViewer { Resources = Ui.Slim, Content = c, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled }; page.Child = s; RunFirst(fixedLive); if (at > 0) { s.UpdateLayout(); s.ScrollToVerticalOffset(at); }
    }
    void Found(StackPanel c) {
        var w = search.ToLowerInvariant(); var hits = places.Where(p => (p.Name + " " + p.Also).ToLowerInvariant().Contains(w)).Select(p => (p.Name, p.Tab)).Concat(Act.All.Where(a => Act.Title(a).ToLowerInvariant().Contains(w)).Select(a => (Act.Title(a) + (S.Keys.TryGetValue(a, out var k) && k.Key != 0 ? "   " + k.Label : ""), "Shortcuts"))).Take(14).ToList();
        if (hits.Count == 0) { c.Children.Add(Ui.Text("Nothing found", 13, Tone.Soft)); return; } foreach (var (n, t) in hits) { var r = Ui.Ends(Ui.Text(n), Ui.Text(t, 12, Tone.Soft)); r.Margin = new(10, 6, 10, 6); c.Children.Add(Ui.Press(r, () => Go(t), 10)); }
    }
    static TextBlock Head(string t) { var x = Ui.Text(t, 12, Tone.Soft); x.Margin = new(2, 14, 0, 5); return x; }
    static void Add(StackPanel c, FrameworkElement e, double top = 10) { var m = e.Margin; e.Margin = new(m.Left, m.Top + top, m.Right, m.Bottom); c.Children.Add(e); }

    // Keys

    Border KeyButton(string a) {
        var t = Ui.Text("", 12); t.HorizontalAlignment = HorizontalAlignment.Center; var b = Ui.Press(new Border { Child = t, Padding = new(10, 3, 10, 3), MinWidth = 74 }, () => { if (me.Recording == a) Stop(); else { me.Recording = a; say = ""; me.RefreshKeys(); me.Tell(); Focus(); } }, 9, () => me.Recording == a, this, Tone.Faint, Tone.Edge);
        Live(() => { bool has = S.Keys.TryGetValue(a, out var k) && k.Key != 0; t.Text = me.Recording == a ? "Press key" : has ? k.Label : "None"; t.Foreground = has || me.Recording == a ? Tone.Text : Tone.Soft; }); return b;
    }
    FrameworkElement KeyRow(string a) { var r = Ui.Ends(Ui.Row(10, Icons.Of(a, 13), Ui.Text(Act.Title(a))), KeyButton(a)); r.Margin = new(4, 0, 4, 0); r.Height = 34; return r; }
    void Stop() { me.Recording = null; me.RefreshKeys(); me.Tell(); }
    void Keyed(object o, KeyEventArgs e) {
        if (me.Recording is not string a) { if (e.Key == Key.Escape) { e.Handled = true; Close(); } return; } e.Handled = true; var key = e.Key == Key.System ? e.SystemKey : e.Key == Key.ImeProcessed ? e.ImeProcessedKey : e.Key; if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin or Key.CapsLock) return;
        int mods = 0; var m = Keyboard.Modifiers; if (m.HasFlag(ModifierKeys.Alt)) mods |= KeyCombo.Alt; if (m.HasFlag(ModifierKeys.Control)) mods |= KeyCombo.Ctrl; if (m.HasFlag(ModifierKeys.Shift)) mods |= KeyCombo.Shift; if (m.HasFlag(ModifierKeys.Windows)) mods |= KeyCombo.Win; Take(a, new(KeyInterop.VirtualKeyFromKey(key), mods));
    }
    public void Take(string a, KeyCombo k) {
        if (k.Mods == 0 && k.Key == 0x1B && a != Act.LetGo) { Stop(); return; }
        if (k.Mods == 0 && k.Key == 0x2E && a != Act.Discard) { if (a == Act.Toggle) say = "Drawing on / off always needs a shortcut."; else S.Keys.Remove(a); Stop(); return; }
        if (a is Act.Toggle or Act.Point && !k.SafeEverywhere) { say = "Add Ctrl or Alt to this one. It works in every app, so a plain key would stop you typing it."; me.Tell(); return; }
        if (k.Key == 0xBC && k.Mods == 0 && a != Act.Settings || k.Key == 0) { } var other = S.Keys.FirstOrDefault(x => x.Value == k && x.Key != a).Key; if (other == Act.Toggle) { say = k.Label + " already turns drawing on and off."; me.Tell(); return; }
        if (other != null) S.Keys.Remove(other); S.Keys[a] = k; say = other != null ? $"{k.Label} was used by {Act.Title(other)}, which has no key now." : ""; Stop();
    }
    void Status(StackPanel c, string normal) { status = Ui.Note("", Wide); var t = status; Live(() => t.Text = me.Recording != null && say == "" ? "Press the new key. Esc cancels, Delete removes the shortcut." : say != "" ? say : normal); c.Children.Add(t); }
    void Shortcuts(StackPanel c) {
        Status(c, "Click a key, then press the one you want."); var top = Ui.Ends(Ui.Col(0, Ui.Text("Drawing on / off", 14), Ui.Text("Works in every app. The keys below work once drawing is on.", 12, Tone.Soft)), KeyButton(Act.Toggle)); var card = new Border { Child = top, CornerRadius = new(13), Background = Tone.Faint, Padding = new(12, 9, 12, 9) }; Add(c, card);
        foreach (var (n, list) in Act.Groups) { c.Children.Add(Head(n)); foreach (var a in list) c.Children.Add(KeyRow(a)); } var back = Ui.Button("Restore defaults", () => { S.Keys = KeyCombo.Defaults(); say = "Every shortcut is back to how it came."; Stop(); }, this); back.HorizontalAlignment = HorizontalAlignment.Left; Add(c, back, 16);
    }
    void AllKeys(StackPanel c) {
        Status(c, "Everything that has a key right now. Click one to change it."); void Part(string name, IEnumerable<string> list) { var l = list.Where(a => S.Keys.TryGetValue(a, out var k) && k.Key != 0).ToList(); if (l.Count == 0) return; c.Children.Add(Head(name)); var g = new System.Windows.Controls.Primitives.UniformGrid { Columns = 2 }; foreach (var a in l) { var r = KeyRow(a); r.Margin = new(2, 0, 12, 0); g.Children.Add(r); } c.Children.Add(g); }
        Part("Everywhere", new[] { Act.Toggle }); foreach (var (n, list) in Act.Groups.Take(4)) Part(n, list); Part("Saved pens", S.Saved.Select(p => "Saved." + p.Id)); Part("Circle menus", S.Rings.Select(r => "Ring." + r.Id)); Part("Page", Act.Groups[5].List); Part("While something is selected", new[] { Act.Duplicate, Act.Discard, Act.LetGo, Act.Copy }); Part("While the board is open", Act.BoardOnly.Append(Act.Paste)); Part("Colours", Act.Groups[7].List);
    }

    // Circle menus

    void Circles(StackPanel c) {
        c.Children.Add(Ui.Note("Hold the key, move towards something, let go. A short press keeps the menu open until you click.", Wide));
        foreach (var r in S.Rings.ToList()) {
            string id = "Ring." + r.Id; bool open = ringOpen == r.Id; var box = new StackPanel(); var head = Ui.Ends(Ui.Row(10, Icons.Of("Rings", 15), Ui.Text(r.Name == "" ? "Circle menu" : r.Name, 14)), Ui.Row(8, KeyButton(id), Ui.Button(open ? "Done" : "Edit", () => { ringOpen = open ? null : r.Id; Fill(true); }))); box.Children.Add(head);
            if (open) {
                Add(box, Ui.Row(10, Ui.Text("Name", 12.5, Tone.Soft), Ui.Box(r.Name, t => { r.Name = t; S.Write(); }, 200))); var chips = new WrapPanel(); for (int i = 0; i < r.Items.Count; i++) { int k = i; string a = r.Items[i]; var x = Ui.Row(6, Icons.Of(a, 11.5), Ui.Text(Act.Title(a), 12), Ui.Icon("Quit", () => { r.Items.RemoveAt(k); S.Write(); Fill(true); }, 20, 7.5, "Take out")); x.Margin = new(8, 1, 3, 1); chips.Children.Add(new Border { Child = x, CornerRadius = new(12), Background = Tone.Faint, Margin = new(0, 0, 6, 6) }); } Add(box, chips);
                Add(box, Ui.Tick(this, "As large as it needs to be", () => r.Radius == 0, v => { r.Radius = v ? 0 : Math.Round(r.Size / 2); me.Tell(); Fill(true); })); if (r.Radius > 0) Add(box, Ui.Bar(this, "Radius", 80, 220, () => r.Radius, v => { r.Radius = Math.Round(v); me.Tell(); }, Ui.Points, Wide - 24));
                if (r.Items.Count < 16) { Add(box, Ui.Text("Add", 12, Tone.Soft)); var more = new WrapPanel(); foreach (var a in Act.All.Concat(S.Saved.Select(p => "Saved." + p.Id)).Where(a => !r.Items.Contains(a) && a != Act.Toggle)) { var b = Ui.Icon(a, () => { r.Items.Add(a); S.Write(); Fill(true); }, 31, 12.5, Act.Title(a)); more.Children.Add(b); } Add(box, more, 4); }
                if (S.Rings.Count > 1) { var del = Ui.Button("Delete this menu", () => { S.Rings.Remove(r); S.Keys.Remove(id); ringOpen = null; me.RefreshKeys(); me.Tell(); Fill(true); }); del.HorizontalAlignment = HorizontalAlignment.Left; Add(box, del); }
            }
            Add(c, new Border { Child = box, CornerRadius = new(13), Background = Tone.Faint, Padding = new(12, 9, 12, 9) });
        }
        if (S.Rings.Count < 6) { var b = Ui.Button("+  New circle menu", () => { var r = new RingMenu { Name = "Menu " + (S.Rings.Count + 1), Items = { "Pen.Pen", "Eraser.Precise", Act.Undo } }; S.Rings.Add(r); ringOpen = r.Id; me.Tell(); Fill(true); }); b.HorizontalAlignment = HorizontalAlignment.Left; Add(c, b, 12); }
    }

    // Pen

    bool feeling;
    void PenPage(StackPanel c) {
        var t = Ui.Note("", Wide); c.Children.Add(t); Live(() => t.Text = feeling ? "Write in the box: first as lightly as you ever would, then as hard as is comfortable. Then press Finish." : me.PenHeard || me.PenHigh >= 0 ? "Your pen is connected." : "No pen seen yet. Bring one to the screen or tablet and it will be picked up."); var pad = new Pad(); Add(c, pad);
        var b = Ui.Button(feeling ? "Finish" : "Set by feel", () => { if (!feeling) { me.PenLow = 9; me.PenHigh = -1; feeling = true; say = ""; } else { feeling = false; if (me.PenHigh - me.PenLow > 0.15) { S.Curve.Low = Math.Clamp(me.PenLow, 0, 0.3); S.Curve.High = Math.Clamp(me.PenHigh, 0.35, 1); me.Say("Set to your hand"); } else me.Say("Too little between light and hard. Try again.", 3); me.Tell(); } Fill(true); });
        Add(c, Ui.Row(8, b, Ui.Button("Wipe", pad.Wipe), Ui.Button("Reset pressure", () => { S.Curve = new(); me.Tell(); }))); Add(c, Ui.Bar(this, "Feel", -1, 1, () => S.Curve.Firmness, v => { S.Curve.Firmness = Math.Abs(v) < 0.06 ? 0 : v; me.Tell(); }, v => v == 0 ? "Even" : v < 0 ? "Lighter touch" : "Firmer touch", Wide), 14);
        Add(c, Ui.Bar(this, "Ignore pressure below", 0, 0.3, () => S.Curve.Low, v => { S.Curve.Low = v; me.Tell(); }, Ui.Percent, Wide)); Add(c, Ui.Bar(this, "Full ink at", 0.35, 1, () => S.Curve.High, v => { S.Curve.High = v; me.Tell(); }, Ui.Percent, Wide)); Add(c, Ui.Rule(), 14);
        Add(c, Ui.Text("Button on the pen", 13)); Add(c, Ui.Choice(this, new[] { (PenButton.Erase, "Erase"), (PenButton.Menu, "Circle menu"), (PenButton.Hand, "Move board"), (PenButton.Undo, "Undo"), (PenButton.Nothing, "Nothing") }, () => S.SideButton, v => { S.SideButton = v; me.Tell(); }, Wide), 5); Add(c, Ui.Tick(this, "Lean the pencil to shade", () => S.Tilt, v => { S.Tilt = v; me.Tell(); }), 14); Add(c, Ui.Note("The other end of the pen always erases, if yours has an eraser.", Wide), 6);
    }
    /// A little paper to try the pen on, with the real ink.
    class Pad : Image {
        const int W = (int)Wide, H = 130; readonly WriteableBitmap map = new(W * 2, H * 2, 192, 192, PixelFormats.Pbgra32, null); readonly List<(List<Sample> S, InkStyle St)> done = new(); StrokeBuilder now;
        public Pad() {
            Source = map; Width = W; Height = H; Clip = new RectangleGeometry(new(0, 0, W, H), 12, 12); Paint(); Stylus.SetIsPressAndHoldEnabled(this, false);
            StylusDown += (_, e) => { CaptureStylus(); var p = e.GetStylusPoints(this)[0]; Down(p.ToPoint(), p.PressureFactor); e.Handled = true; }; StylusMove += (_, e) => { foreach (var p in e.GetStylusPoints(this)) To(p.ToPoint(), p.PressureFactor); e.Handled = true; }; StylusUp += (_, e) => { ReleaseStylusCapture(); Up(); e.Handled = true; };
            MouseLeftButtonDown += (_, e) => { if (e.StylusDevice != null) return; CaptureMouse(); Down(e.GetPosition(this), -1); e.Handled = true; }; MouseMove += (_, e) => { if (e.StylusDevice == null && IsMouseCaptured) To(e.GetPosition(this), -1); }; MouseLeftButtonUp += (_, e) => { if (e.StylusDevice != null) return; ReleaseMouseCapture(); Up(); };
        }
        float Hard(float p) { if (p < 0) return 0.7f; Conductor.Me.PenHere(true, p, false); return (float)S.Curve.Map(p); }
        void Down(Point p, float f) { var l = S.Pens[PenKind.Pen]; now = new(new() { Color = 0x94B3C1 }, 9, 1, 0, l.Smoothing); To(p, f); } void To(Point p, float f) { if (now == null) return; now.Add(new((float)p.X, (float)p.Y), Hard(f)); Paint(); } void Up() { if (now == null) return; now.Finish(); done.Add((now.Samples, now.Style)); now = null; Paint(); } public void Wipe() { done.Clear(); Paint(); }
        void Paint() { map.Lock(); using (var s = SKSurface.Create(new SKImageInfo(W * 2, H * 2, SKColorType.Bgra8888, SKAlphaType.Premul), map.BackBuffer, map.BackBufferStride)) { var c = s.Canvas; c.Clear(new SKColor(0, 0, 0, 90)); c.Scale(2); var r = new SKRect(0, 0, W, H); foreach (var (x, st) in done) Ink.Draw(c, x, st, r); if (now != null) Ink.Draw(c, now.All, now.Style, r); s.Flush(); } map.AddDirtyRect(new(0, 0, W * 2, H * 2)); map.Unlock(); }
    }

    // Extras and general

    void Extras(StackPanel c) {
        void T(string n, string note, Func<bool> g, Action<bool> s) { Add(c, Ui.Tick(this, n, g, v => { s(v); me.Tell(); }), c.Children.Count == 0 ? 0 : 16); Add(c, Ui.Note(note, Wide - 60), 2); }
        T("Draw and hold for clean shapes", "Rest at the end of a rough circle, box, triangle, line or arrow, and it straightens.", () => S.SnapShapes, v => S.SnapShapes = v); T("Hold a tool key to borrow it", "Hold the eraser's key, rub something out, let go, and your pen is back. A quick press still switches.", () => S.HoldKeys, v => S.HoldKeys = v); T("A separate drawing for each app", "Notes you make over one app wait there and come back with it.", () => S.PerApp, v => { S.PerApp = v; me.Dress(); });
        c.Children.Add(Head("Saved pens")); if (S.Saved.Count == 0) c.Children.Add(Ui.Note("A saved pen remembers its colour, size and feel. Give it a key, or put it in a circle menu.", Wide));
        foreach (var p in S.Saved.ToList()) { string id = "Saved." + p.Id; var ic = Conductor.Sample(p.Kind, p.Look, 62, 30); var r = Ui.Ends(Ui.Row(8, ic, Ui.Box(p.Name, t => { p.Name = t; S.Write(); }, 170)), Ui.Row(6, Ui.Button("Use", () => me.Do(id)), KeyButton(id), Ui.Icon(Act.Clear, () => { S.Saved.Remove(p); S.Keys.Remove(id); foreach (var m in S.Rings) m.Items.Remove(id); me.RefreshKeys(); me.Tell(); Fill(true); }, 28, 12, "Remove this pen"))); Add(c, r, 6); }
        if (S.Saved.Count < SavedPen.Most) { var b = Ui.Button("+  Keep the pen in use", () => { S.Saved.Add(SavedPen.Of(S.LastPen, S.Pens[S.LastPen])); me.Tell(); Fill(true); }); b.HorizontalAlignment = HorizontalAlignment.Left; Add(c, b, 10); }
    }
    const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    static bool Starts { get { using var k = Registry.CurrentUser.OpenSubKey(Run); return k?.GetValue("Mashi") != null; } set { using var k = Registry.CurrentUser.CreateSubKey(Run); if (value) k.SetValue("Mashi", "\"" + Environment.ProcessPath + "\""); else k.DeleteValue("Mashi", false); } }
    void General(StackPanel c) {
        FrameworkElement Line(string n, FrameworkElement e) { var d = Ui.Ends(Ui.Text(n), e); return d; } var help = Ui.Row(8, Ui.Button("Starting setups", me.Welcome), Ui.Button("Show the tutorial", me.StartTour)); c.Children.Add(Line("New to Mashi?", help)); Add(c, Ui.Rule(), 12);
        Add(c, Line("Tools on the strip", Ui.Choice(this, new[] { (true, "Simple"), (false, "Full") }, () => S.Simple, v => { S.Simple = v; me.SetMore(false); }, 210)), 12); Add(c, Ui.Note("Simple shows a few tools. The three dots bring the rest, and their shortcuts.", Wide), 2);
        Add(c, Line("Strip position", Ui.Choice(this, new[] { (StripPosition.Top, "Top"), (StripPosition.Middle, "Middle"), (StripPosition.Bottom, "Bottom") }, () => S.Position, v => { S.Position = v; me.Tell(); me.PlaceAll(); }, 210)), 12); Add(c, Line("Strip size", Ui.Choice(this, new[] { (false, "Small"), (true, "Large") }, () => S.LargeStrip, v => { S.LargeStrip = v; me.Tell(); me.PlaceAll(); }, 210)), 10);
        Add(c, Ui.Tick(this, "Show suggestions by the strip", () => S.Suggestions, v => { S.Suggestions = v; me.Tell(); me.PlaceNote(); }), 14); Add(c, Ui.Note("Small words that say when drawing is on and which key does the same as a click.", Wide), 2);
        Add(c, Ui.Tick(this, "Let the mouse draw too", () => S.MouseDraws, v => { S.MouseDraws = v; S.MouseChosen = true; me.Route(); me.Tell(); }), 12); Add(c, Ui.Note("Off: the pen draws and the mouse keeps clicking your apps.", Wide), 2); Add(c, Ui.Tick(this, "Open Mashi when Windows starts", () => Starts, v => { Starts = v; me.Tell(); }), 12); Add(c, Ui.Rule(), 14);
        var more = Ui.Press(Ui.Ends(Ui.Text("Advanced", 13.5), Icons.Of(advanced ? "Down" : Act.PageNext, 11)), () => { advanced = !advanced; Fill(true); }, 9); ((FrameworkElement)more.Child).Margin = new(4, 4, 6, 4); Add(c, more, 8); if (!advanced) return;
        foreach (var (n, l) in new[] { ("Strip look", S.HubLook), ("Settings look", S.SettingsLook) }) { Add(c, Line(n, Ui.Choice(this, new[] { (LookStyle.Plain, "Plain"), (LookStyle.Clear, "Clear glass"), (LookStyle.Thick, "Thick glass") }, () => l.Style, v => { l.Style = v; me.Tell(); }, 270)), 12); Add(c, Ui.Bar(this, "Darkness", 0.2, 1, () => l.Opacity, v => { l.Opacity = Math.Max(l.Least, v); me.Tell(); }, Ui.Percent, Wide), 6); }
        Add(c, Ui.Note("The strip's look also goes to its panels, the circle menus and the page bar. Glass needs Transparency effects on in Windows Settings.", Wide), 6); var same = Ui.Button("Make both look the same", () => { S.SettingsLook = S.HubLook.Copy(); me.Tell(); Fill(true); }, this, () => !S.SettingsLook.Same(S.HubLook)); same.HorizontalAlignment = HorizontalAlignment.Left; Add(c, same, 8);
        Add(c, Ui.Tick(this, "Icons grow under the pointer", () => S.Wave, v => { S.Wave = v; me.Tell(); }), 14); Add(c, Ui.Tick(this, "Free the keyboard when I go to another app", () => S.FreeKeysOnClick, v => { S.FreeKeysOnClick = v; me.Tell(); }), 12); Add(c, Ui.Note("The tool keys pause until the pen comes back, so you can type.", Wide), 2);
    }
}
