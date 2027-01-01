using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using SkiaSharp;
using static Mashi.Win32;

namespace Mashi;

public static class App { public static Settings S = new(); }

public static class Program {
    [STAThread] public static int Main(string[] args) {
        uint wake = RegisterWindowMessageW("Mashi.Open");
        using var one = new Mutex(true, "Mashi.OneAtATime", out bool first);
        if (!first) { PostMessageW(new(0xFFFF), wake, IntPtr.Zero, IntPtr.Zero); return 0; }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.DispatcherUnhandledException += (_, e) => { Log(e.Exception); e.Handled = true; };
        #if SELFTEST
        Settings.Folder = Path.Combine(args.Length > 0 ? args[0] : Path.GetTempPath(), "data");
        #endif
        App.S = Settings.Read(); var c = new Conductor(wake); c.Start();
        #if SELFTEST
        app.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, new Action(() => Tests.Run(args.Length > 0 ? args[0] : ".")));
        #endif
        int code = app.Run(); GC.KeepAlive(one); return code;
    }
    public static void Log(Exception e) { try { Directory.CreateDirectory(Settings.Folder); File.AppendAllText(Path.Combine(Settings.Folder, "problems.txt"), DateTime.Now + "\n" + e + "\n\n"); } catch { } }
}

/// The three things to try when Mashi is new.
public static class Tour {
    public static int Step { get; private set; }            // 0 off, 1 write, 2 circle, 3 hide, 4 back, 5 done
    public static event Action Moved; static void To(int s) { Step = s; Moved?.Invoke(); }
    public static void Begin() => To(1); public static void End() { if (Step != 0) To(0); }
    public static void Drew(bool snapped) { if (Step == 1) To(2); else if (Step == 2 && snapped) To(3); }
    public static void Turned(bool on) { if (Step == 3 && !on) To(4); else if (Step == 4 && on) To(5); }
}

/// Brings everything together: windows, keys, the pen and the pages.
public partial class Conductor {
    public static Conductor Me; readonly uint wake; IntPtr ear; Session session; public readonly List<Sheet> Sheets = new(); public Sheet Pane; List<Display> displays = new(); public Display Home;
    public bool Drawing { get; private set; } public bool Pointing { get; private set; } public bool MoreOpen { get; private set; } public bool BoardOn => session.BoardOn; public bool BoardFull => session.BoardOn && session.BoardFull; public bool Compact => App.S.Simple && !MoreOpen;
    public event Action Refresh; public Sheet LastUsed; readonly DispatcherTimer saver, beat; System.Windows.Forms.NotifyIcon tray; WinEvent front; public int PageAt => session.At; public int PageCount => session.Board.Count; public List<Page> Pages => session.Board; public bool RulerOn => ruler != null; Ruler ruler;
    public Conductor(uint w) {
        Me = this; wake = w; saver = new DispatcherTimer { Interval = TimeSpan.FromSeconds(0.8) }; saver.Tick += (_, _) => { saver.Stop(); SaveNow(); };
        beat = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(60) }; beat.Tick += (_, _) => Beat();
    }
    public void Start() {
        ear = Create("MashiEar", Hears, ExTool, 0, 0, 0, 0); Listen(ear); session = Session.Read(); BuildSheets(); BuildHub(); BuildTray();
        front = (_, _, h, _, _, _, _) => InFront(h); SetWinEventHook(3, 3, IntPtr.Zero, front, 0, 0, 2); InFront(GetForegroundWindow());
        Application.Current.SessionEnding += (_, _) => SaveNow();
        SetDrawing(true); if (session.BoardOn) { bool f = session.BoardFull; session.BoardOn = false; SetBoard(true, f); }
        #if !SELFTEST
        if (!App.S.Welcomed) Welcome();
        #endif
    }
    void BuildTray() {
        System.Drawing.Icon icon; using (var s = Application.GetResourceStream(new Uri("pack://application:,,,/Assets/Mashi.ico")).Stream) icon = new(s, 32, 32);
        tray = new() { Icon = icon, Text = "Mashi", Visible = true, ContextMenuStrip = new() }; var m = tray.ContextMenuStrip.Items;
        m.Add("Start or stop drawing", null, (_, _) => Do(Act.Toggle)); m.Add("Settings", null, (_, _) => OpenSettings()); m.Add("Tutorial", null, (_, _) => StartTour()); m.Add(new System.Windows.Forms.ToolStripSeparator()); m.Add("Quit Mashi", null, (_, _) => Quit());
        tray.MouseClick += (_, e) => { if (e.Button == System.Windows.Forms.MouseButtons.Left) Do(Act.Toggle); };
    }
    public void Tell() { Refresh?.Invoke(); App.S.Write(); }

    // Screens

    string AppKey = ""; bool guest;
    void BuildSheets() {
        foreach (var s in Sheets) s.Close(); Sheets.Clear(); displays = Displays(); Home = displays.Find(d => d.Area.Has(Cursor().X, d.Area.Top + 1)) ?? displays.FirstOrDefault(); if (Home == null) return;
        foreach (var d in displays) { if (!session.Screens.TryGetValue(d.Name, out var all)) session.Screens[d.Name] = all = new(); var s = new Sheet(d.Area, d.Scale, false) { Name = d.Name }; s.Wear(PageFor(d.Name), false); Sheets.Add(s); }
    }
    Page PageFor(string screen) { var s = session.Screens[screen]; if (!App.S.PerApp || AppKey == "") return s.Glass; if (!s.Apps.TryGetValue(AppKey, out var p)) s.Apps[AppKey] = p = new(); return p; }
    public void Dress() { foreach (var s in Sheets) if (!s.Board && !s.Busy) { if (session.Screens.ContainsKey(s.Name)) s.Wear(PageFor(s.Name), false); } Tell(); }
    static POINT Cursor() { GetCursorPos(out var p); return p; }
    public Display Here { get { var p = Cursor(); return displays.Find(d => d.Area.Has(p.X, p.Y)) ?? Home; } }
    public IEnumerable<Sheet> All => Pane == null ? Sheets : Sheets.Append(Pane);
    public Sheet Active { get { if (Pane != null && (LastUsed == Pane || LastUsed == null)) return Pane; if (LastUsed != null && Sheets.Contains(LastUsed)) return LastUsed; return Sheets.Find(s => Home != null && s.Name == Home.Name) ?? Sheets.FirstOrDefault(); } }
    public Sheet BoardSheet => Pane ?? Sheets.Find(s => s.Board);

    static readonly string[] guests = { "SearchHost", "SearchApp", "StartMenuExperienceHost", "ShellExperienceHost", "LockApp", "consent" };
    void InFront(IntPtr h) {
        GetWindowThreadProcessId(h, out uint pid); if (pid == 0) return; if (pid == Environment.ProcessId) { if (guest) { guest = false; RefreshKeys(); } return; } string n = ""; try { using var p = Process.GetProcessById((int)pid); n = p.ProcessName; } catch { }
        bool g = guests.Contains(n); if (g != guest) { guest = g; RefreshKeys(); } if (g) return;
        if (Drawing && App.S.FreeKeysOnClick && !PenNear && AppKey != "" && AppKey != n && !paused) { paused = true; RefreshKeys(); }
        if (n != AppKey) { AppKey = n; if (App.S.PerApp) Dress(); }
    }

    // Whose turn is it, the pen's or the mouse's?

    public bool PenNear { get; private set; } public bool PenHeard, PenTilts; public double PenLow = 9, PenHigh = -1; double penAt = -9, penMoved = -9, mouseAt = -9; float mouseSum; int penX, penY;
    public bool MouseMayDraw => App.S.MouseDraws && !Pointing;
    void Heard(Heard h) {
        double now = Item.Now;
        if (h.Mouse) { if (now - mouseAt > 0.3) mouseSum = 0; mouseAt = now; mouseSum += MathF.Abs(h.Dx) + MathF.Abs(h.Dy); if (PenNear && !All.Any(s => s.Busy) && now - penMoved > 0.2 && (mouseSum > 10 || h.Down)) Near(false); return; }
        PenHeard = true; if (!h.InRange) { if (!All.Any(s => s.Busy)) Near(false); return; }
        bool moved = Math.Abs(h.X - penX) + Math.Abs(h.Y - penY) > 20; penX = h.X; penY = h.Y; penAt = now; if (moved || h.Down) penMoved = now; if (!PenNear && (h.Down || moved)) { Found(); Near(true); }
    }
    public void PenHere(bool down, double pressure, bool tilts) { penAt = penMoved = Item.Now; if (down) { PenLow = Math.Min(PenLow, pressure); PenHigh = Math.Max(PenHigh, pressure); } PenTilts |= tilts; if (!PenNear) Near(true); }
    void Found() {
        // Only once the pen can be heard with other apps in front. Without that, the mouse keeps drawing.
        if (App.S.MouseChosen) return; App.S.MouseChosen = true; App.S.MouseDraws = false; Say("Pen found. The pen draws, the mouse clicks.", 4); Route(); Tell();
    }
    void Near(bool on) { if (PenNear == on) return; PenNear = on; if (on && paused) { paused = false; RefreshKeys(); } Route(); }
    void Beat() {
        double now = Item.Now; if (PenNear && !All.Any(s => s.Busy) && (now - penAt > 0.3 || now - penMoved > 1.6)) Near(false);
    }
    /// The sheet only catches the pointer when it is meant for drawing. Otherwise it goes to whatever is underneath.
    public void Route() { foreach (var s in Sheets) s.Catch(Drawing && (RingOpen || s.Board || !Pointing && (PenNear || App.S.MouseDraws))); }

    // On and off

    public void SetDrawing(bool on) {
        if (on == Drawing) return; Drawing = on; Pointing = false; paused = false; CloseFlyout(); CloseRing(null);
        if (on) { Sheet.Hidden = false; Home = Here; foreach (var s in All) s.Show(true); beat.Start(); ShowHub(true); }
        else { beat.Stop(); CommitWriting(); foreach (var s in All) { s.Cancel(); s.Deselect(); s.Show(false); } ShowHub(false); }
        PenNear = false; Route(); RefreshKeys(); PlaceAll(); RaiseAll(); Refresh?.Invoke(); Tour.Turned(on);
    }
    public void SetPointing(bool on) {
        if (!Drawing || on == Pointing) return; if (on && BoardFull) { Say("The board covers your apps. Close it or make it small first.", 4); return; }
        if (on) { CloseFlyout(); CommitWriting(); foreach (var s in All) { s.Cancel(); s.Deselect(); } } Pointing = on; Route(); RefreshKeys(); Refresh?.Invoke(); PlaceNote();
    }
    public void SetMore(bool on) { CloseFlyout(); MoreOpen = on; if (Compact && !Pointing && !Live(App.S.Tool.Id)) Select(Tool.Of(PenKind.Pen)); RefreshKeys(); Tell(); PlaceAll(); }
    public void Select(Tool t) {
        if (Pointing) { Pointing = false; Route(); RefreshKeys(); PlaceNote(); } var s = App.S; s.Tool = t; if (t.Kind == ToolKind.Pen) s.LastPen = t.Pen; if (t.Kind == ToolKind.Shape) s.LastShape = t.Shape; if (t.Kind == ToolKind.Eraser) s.LastEraser = t.Eraser;
        if (t != Tool.Lasso) foreach (var x in All) x.Deselect(); Tell();
    }
    public uint Colour { get { var s = App.S; if (Active is { Frame: not null } a && a.Chosen.Select(i => i.Color).FirstOrDefault(c => c != null) is uint u) return u; return s.Tool.Kind switch { ToolKind.Shape => s.Shape.Color, ToolKind.Text => s.Text.Color, ToolKind.Laser => s.Laser.Color, _ => s.Pens[s.LastPen].Color }; } }
    public void SetColour(uint c, bool sliding = false) {
        var s = App.S; if (Active is { Frame: not null } a) { a.Alter(i => i.Recoloured(c), a.Frame, sliding ? "colour" : null); Refresh?.Invoke(); return; } if (Pointing) SetPointing(false);
        switch (s.Tool.Kind) { case ToolKind.Shape: s.Shape.Color = c; break; case ToolKind.Text: s.Text.Color = c; break; case ToolKind.Laser: s.Laser.Color = c; break; default: s.Pens[s.LastPen].Color = c; s.Tool = Tool.Of(s.LastPen); break; } Tell();
    }
    public double Size { get { var s = App.S; return s.Tool.Kind switch { ToolKind.Shape => s.Shape.Size, ToolKind.Eraser => s.Eraser.Size, ToolKind.Text => s.Text.Size, ToolKind.Laser => s.Laser.Size, ToolKind.Lasso => 1, _ => s.Pens[s.Tool.Pen].Size }; }
        set { var s = App.S; double v = Math.Clamp(value, 1, 150); switch (s.Tool.Kind) { case ToolKind.Shape: s.Shape.Size = Math.Min(40, v); break; case ToolKind.Eraser: s.Eraser.Size = Math.Max(4, v); break; case ToolKind.Text: s.Text.Size = Math.Max(8, v); break; case ToolKind.Laser: s.Laser.Size = Math.Clamp(v, 3, 60); break; case ToolKind.Lasso: return; default: s.Pens[s.Tool.Pen].Size = v; break; } Tell(); } }

    // Everything a key or a button can do

    public void Do(string a) {
        bool busy = All.Any(s => s.Busy); if (ring != null && a == Act.LetGo) { CloseRing(null); return; }
        if (a is Act.Undo or Act.Redo or Act.Clear or Act.Paste or Act.Duplicate or Act.Discard or Act.Save or Act.Board or Act.Shot) ShowInk(true);
        if (Tool.Parse(a) is Tool t) { if (!busy) Select(t); return; }
        if (a.StartsWith("Colour.")) { int i = int.Parse(a[7..]); if (!busy && i < App.S.Palette.Count) SetColour(App.S.Palette[i]); return; }
        if (a.StartsWith("Ring.")) { int i = App.S.Rings.FindIndex(r => r.Id == a[5..]); if (!busy && i >= 0) OpenRing(i); return; }
        if (a.StartsWith("Saved.")) { var p = App.S.Saved.Find(x => x.Id == a[6..]); if (!busy && p != null) { App.S.Pens[p.Kind] = p.Look.Copy(); Select(Tool.Of(p.Kind)); Say(p.Name); } return; }
        var on = Active;
        switch (a) {
            case Act.Toggle: SetDrawing(!Drawing); break; case Act.Point: SetPointing(!Pointing); break; case Act.More: SetMore(!MoreOpen); break; case Act.Settings: OpenSettings(); break; case Act.Quit: Quit(); break;
            case Act.HideInk: if (!busy) { ShowInk(Sheet.Hidden); Say(Sheet.Hidden ? "Drawings hidden" : "Drawings shown"); } break;
            case Act.SizeUp: case Act.SizeDown: { bool up = a == Act.SizeUp; if (on?.Frame != null) { on.Alter(i => i.Thickened(up ? 1.18f : 1 / 1.18f), null, a); break; } double v = Size; Size = Math.Round(up ? Math.Max(v + 1, v * 1.18) : Math.Min(v - 1, v / 1.18)); Say("Size " + Size); break; }
            case Act.EraserUp: case Act.EraserDown: App.S.Eraser.Size = Math.Clamp(Math.Round(App.S.Eraser.Size * (a == Act.EraserUp ? 1.25 : 0.8)), 4, 150); Tell(); Say("Eraser size " + App.S.Eraser.Size); break;
            case Act.Discard: on?.Discard(); break; case Act.Duplicate: on?.Duplicate(); break; case Act.LetGo: foreach (var s in All) s.Deselect(); break;
            case Act.Undo: if (dropped is { } d && BoardOn) { dropped = null; session.Board.Insert(d.At, d.P); Turn(d.At); } else if (!busy) on?.Undo(false); break; case Act.Redo: if (!busy) on?.Undo(true); break; case Act.Clear: if (!busy) on?.Clear(); break;
            case Act.Dial: OpenDial(false); break; case Act.EraserDial: OpenDial(true); break; case Act.Ruler: SetRuler(ruler == null); break;
            case Act.Board: SetBoard(!BoardOn, session.BoardFull); break; case Act.BoardSize: if (BoardOn) SetBoard(true, !BoardFull); break; case Act.Overview: ToggleTray(); break;
            case Act.PageBack: if (session.At > 0) Turn(session.At - 1); break; case Act.PageNext: if (session.At + 1 < PageCount) Turn(session.At + 1); else if (session.Board[^1].Items.Count > 0) Do(Act.PageNew); break;
            case Act.PageNew: if (BoardOn && !busy) { session.Board.Insert(session.At + 1, Session.NewPage()); Turn(session.At + 1); } break; case Act.PageDrop: DropPage(session.At); break;
            case Act.Hand: if (BoardSheet is { } h) h.Hand = !h.Hand; else Say("Open the board first"); Refresh?.Invoke(); break; case Act.ZoomIn: BoardSheet?.Zoom(1.2f); Sighted(); break; case Act.ZoomOut: BoardSheet?.Zoom(1 / 1.2f); Sighted(); break; case Act.ZoomFit: BoardSheet?.Zoom(0); Sighted(); break;
            case Act.Pdf: SavePdf(); break; case Act.Save: ShowFlyout("save"); break; case Act.Shot: Shot(); break; case Act.Copy: CopyChosen(); break; case Act.Paste: Paste(); break;
        }
    }
    void ShowInk(bool on) { if (Sheet.Hidden != on) return; Sheet.Hidden = !on; foreach (var s in Sheets) { s.Redraw(s.View); s.Flush(); } Refresh?.Invoke(); }
    public void Quit() { CommitWriting(); foreach (var s in All) s.Cancel(); SaveNow(); App.S.Write(); foreach (int i in keys.Keys.ToList()) UnregisterHotKey(ear, i); if (tray != null) { tray.Visible = false; tray.Dispose(); } Application.Current.Shutdown(); }

    // What the sheets report

    public void Started(Sheet s) { if (Sheet.Hidden) ShowInk(true); if (LastUsed != s) foreach (var o in All) if (o != s) o.Deselect(); LastUsed = s; dropped = null; CommitWriting(); CloseFlyout(); if (held is { } h) h.Used = true; }
    public void Ended(Sheet s) { if (staleKeys) { staleKeys = false; RefreshKeys(); } Route(); }
    public void Changed(Sheet s) { SaveSoon(); Refresh?.Invoke(); thumbs.Remove(s.Page); }
    public void Selected(Sheet s) { RefreshKeys(); PlaceBar(); Refresh?.Invoke(); }
    public void Sighted() { PlaceBar(); SaveSoon(); Refresh?.Invoke(); }
    public void SaveSoon() { saver.Stop(); saver.Start(); }
    void SaveNow() { try { Files.Put(Session.File, session.Bytes()); } catch (Exception e) { Program.Log(e); } }
    /// True when the press was for a menu and not for the page.
    public bool Pressed(Sheet s, SKPoint v) { if (ring == null) return false; ring.Press(); return true; }
    public void Lifted() { ring?.Release(); }

    // The board

    (int At, Page P)? dropped; public readonly Dictionary<Page, System.Windows.Media.ImageSource> thumbs = new();
    public void SetBoard(bool on, bool full) {
        CommitWriting(); if (Pointing && full) SetPointing(false); var was = BoardSheet; if (Pane != null) { Pane.Cancel(); Pane.Close(); Pane = null; } else if (was != null) was.Wear(PageFor(was.Name), false); session.BoardOn = on; session.BoardFull = full; LastUsed = null; HideTray();
        if (on && Home != null) {
            if (full) { var s = Sheets.Find(x => x.Name == Home.Name); s.Wear(session.Board[session.At], true); LastUsed = s; }
            else {
                var f = Home.Free; float z = Home.Scale; var b = App.S.BoardSpot; RECT r; if (b is { Length: 4 }) r = new() { Left = f.Left + (int)(b[0] * z), Top = f.Top + (int)(b[1] * z), Right = f.Left + (int)((b[0] + b[2]) * z), Bottom = f.Top + (int)((b[1] + b[3]) * z) }; else { int w = (int)Math.Min(760 * z, f.Width * 0.7), h = (int)Math.Min(520 * z, f.Height * 0.66); r = new() { Left = f.Right - w - (int)(36 * z), Top = f.Top + (f.Height - h) / 2 - (int)(20 * z) }; r.Right = r.Left + w; r.Bottom = r.Top + h; }
                if (r.Width > f.Width) r.Right = r.Left + f.Width - 20; if (r.Height > f.Height) r.Bottom = r.Top + f.Height - 60; int dx = Math.Min(0, f.Right - r.Right) + Math.Max(0, f.Left - r.Left), dy = Math.Min(0, f.Bottom - (int)(56 * z) - r.Bottom) + Math.Max(0, f.Top - r.Top); r.Left += dx; r.Right += dx; r.Top += dy; r.Bottom += dy;
                Pane = new Sheet(r, z, true) { Name = "board", Board = true }; Pane.Wear(session.Board[session.At], true); if (Drawing) Pane.Show(true); LastUsed = Pane;
            }
        }
        if (ruler != null) { SetRuler(false); SetRuler(true); } Route(); RefreshKeys(); SaveSoon(); PlaceAll(); RaiseAll(); Refresh?.Invoke();
    }
    public void PaneMoved() { if (Pane == null || Home == null) return; var a = Pane.Area; var f = Home.Free; float z = Home.Scale; App.S.BoardSpot = new double[] { (a.Left - f.Left) / z, (a.Top - f.Top) / z, a.Width / z, a.Height / z }; PlacePager(); PlaceBar(); SaveSoon(); }
    public void Turn(int to) { to = Math.Clamp(to, 0, PageCount - 1); session.At = to; BoardSheet?.Wear(session.Board[to], true); RefreshKeys(); SaveSoon(); Refresh?.Invoke(); PlaceBar(); }
    public void DropPage(int i) { if (!BoardOn || i < 0 || i >= PageCount) return; dropped = (i, session.Board[i]); session.Board.RemoveAt(i); if (PageCount == 0) session.Board.Add(Session.NewPage()); int to = i < session.At ? session.At - 1 : session.At; Turn(to); Say("Page deleted. Undo brings it back.", 3); }
    public void MovePage(int i, int by) { int j = i + by; if (j < 0 || j >= PageCount) return; var cur = session.Board[session.At]; (session.Board[i], session.Board[j]) = (session.Board[j], session.Board[i]); session.At = session.Board.IndexOf(cur); SaveSoon(); Refresh?.Invoke(); }
    public void PaperChanged() { Tell(); var b = BoardSheet; if (b != null) { b.Redraw(b.View); b.Flush(); } thumbs.Clear(); }
    public void SetRuler(bool on) {
        foreach (var s in All) if (s.Ruler != null) { s.Ruler = null; s.Redraw(s.View); s.Flush(); } if (!on) { ruler = null; Refresh?.Invoke(); return; }
        ruler ??= new() { Mm = 96 / 25.4f }; var a = Active; if (a == null) return; if (!a.View.Grow(-40).Contains(ruler.At)) { ruler.At = new(a.View.MidX, a.View.MidY); ruler.Angle = 0; } a.Ruler = ruler; a.Redraw(ruler.Bounds); a.Flush(); Refresh?.Invoke();
    }

    // Keys. They are only taken while drawing is on, and given back when you type.

    readonly Dictionary<int, string> keys = new(); int nextKey = 1; bool paused, staleKeys; public readonly HashSet<string> TakenElsewhere = new(); public string Recording; public IReadOnlyCollection<string> KeysOn => keys.Values;
    class Held { public string A; public int Key; public double Since; public Tool Was; public bool Used; } Held held; DispatcherTimer holding;
    public bool Live(string a) {
        if (!Compact) return true; if (a is Act.Toggle or Act.Point or Act.More or Act.Undo or Act.Redo or Act.SizeUp or Act.SizeDown or Act.Settings or Act.LetGo or Act.HideInk or "Pen.Pen" or "Eraser.Precise" || a.StartsWith("Colour.")) return true;
        return a == App.S.Extra.Id || BoardOn && (Act.NeedsBoard(a) || a == Act.Board);
    }
    public void RefreshKeys() {
        if (held != null) { staleKeys = true; return; } foreach (int i in keys.Keys) UnregisterHotKey(ear, i); keys.Clear(); TakenElsewhere.Clear();
        IEnumerable<string> want = Recording != null ? Array.Empty<string>() : writing != null || guest || settings?.IsActive == true || !Drawing || paused ? new[] { Act.Toggle } : Pointing ? new[] { Act.Toggle, Act.Point }
            : App.S.Keys.Keys.Where(a => Live(a) && (!Act.NeedsSelection(a) || Active?.Frame != null) && (!Act.NeedsBoard(a) || BoardOn));
        foreach (var a in want) { if (!App.S.Keys.TryGetValue(a, out var k) || k.Key == 0) continue; int id = nextKey = nextKey % 0xB000 + 1; if (RegisterHotKey(ear, id, (uint)k.Mods | (Act.Repeats(a) ? 0u : 0x4000u), (uint)k.Key)) keys[id] = a; else TakenElsewhere.Add(a); }
        if (ring != null) { int id = nextKey = nextKey % 0xB000 + 1; if (RegisterHotKey(ear, id, 0x4000, 0x1B)) keys[id] = Act.LetGo; }
    }
    void KeyDown(string a) {
        if (held != null) return; var t = Tool.Parse(a); bool rings = a.StartsWith("Ring.") || a is Act.Dial or Act.EraserDial, lend = t != null && App.S.HoldKeys, hand = a == Act.Hand; Tool was = App.S.Tool; if (hand && BoardSheet == null) return;
        if (rings && ring != null) { CloseRing(null); return; } Do(a); if (!rings && !lend && !hand) return; if (rings && ring == null) return;
        held = new() { A = a, Key = App.S.Keys[a].Key, Since = Item.Now, Was = was }; holding ??= new DispatcherTimer(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(12) }; holding.Tick -= Holds; holding.Tick += Holds; holding.Start();
    }
    void Holds(object o, EventArgs e) {
        if (held == null) { holding.Stop(); return; } if ((GetAsyncKeyState(held.Key) & 0x8000) != 0) return; if (held.Used && All.Any(s => s.Busy)) return; var h = held; held = null; holding.Stop(); bool quick = Item.Now - h.Since < 0.28 && !h.Used;
        if (h.A == Act.Hand) { if (!quick && BoardSheet is { } b) { b.Hand = false; Refresh?.Invoke(); } } else if (Tool.Parse(h.A) != null) { if (!quick) Select(h.Was); } else RingLet(); if (staleKeys) { staleKeys = false; RefreshKeys(); }
    }
    IntPtr Hears(IntPtr h, uint m, IntPtr w, IntPtr l) {
        if (m == wake) { SetDrawing(true); return IntPtr.Zero; }
        switch (m) { case 0x312: if (keys.TryGetValue((int)w, out var a)) KeyDown(a); return IntPtr.Zero; case 0xFF: if (Win32.Hear(l) is { } x) Heard(x); break; case 0x7E: Application.Current.Dispatcher.BeginInvoke(new Action(ScreensChanged)); break; }
        return DefWindowProcW(h, m, w, l);
    }
    void ScreensChanged() { bool on = Drawing, board = BoardOn, full = BoardFull; LastUsed = null; if (Pane != null) { Pane.Close(); Pane = null; } BuildSheets(); session.BoardOn = false; if (on) foreach (var s in Sheets) s.Show(true); if (board) SetBoard(true, full); Route(); PlaceAll(); }

    // Saving pictures

    static string Spot(string name, string ext) { var d = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory); var t = $"Mashi {name} {DateTime.Now:yyyy-MM-dd HH.mm.ss}"; var f = Path.Combine(d, t + ext); for (int i = 2; File.Exists(f); i++) f = Path.Combine(d, $"{t} {i}{ext}"); return f; }
    public static SKImage Picture(Page p, float scale, bool paper, SKRect? area = null) {
        if (area == null && p.Items.Count == 0) return null; var r = area ?? p.Items.Aggregate(SKRect.Empty, (a, i) => a.Or(i.Bounds)).Grow(12); scale = MathF.Min(scale, MathF.Sqrt(60e6f / MathF.Max(1, r.Width * r.Height))); using var s = SKSurface.Create(new SKImageInfo(Math.Max(1, (int)(r.Width * scale)), Math.Max(1, (int)(r.Height * scale)), SKColorType.Bgra8888, SKAlphaType.Premul)); var c = s.Canvas; c.Scale(scale); c.Translate(-r.Left, -r.Top);
        if (paper) Texture.DrawPaper(c, r, App.S.BoardTone, App.S.BoardPattern, 1, default); if (paper) c.SaveLayer(r, null); foreach (var i in p.Items) i.Draw(c, r); if (paper) c.Restore(); return s.Snapshot();
    }
    public void SavePicture(bool withScreen) {
        CloseFlyout(); var a = Active; if (a == null) return; SKImage i;
        if (withScreen) { var d = displays.Find(x => x.Name == a.Name) ?? Home; HideForShot(true); DwmFlush(); DwmFlush(); DwmFlush(); i = Shoot(d.Area); HideForShot(false); } else i = Picture(a.Page, 2, a.Board, a.Board ? BoardArea(a.Page) : null);
        if (i == null) { Say("There is nothing to save yet"); return; } try { using var d = i.Encode(SKEncodedImageFormat.Png, 100); File.WriteAllBytes(Spot("drawing", ".png"), d.ToArray()); Say("Saved to your desktop"); } catch (Exception e) { Say("Couldn't save: " + e.Message, 5); } i.Dispose();
    }
    SKRect BoardArea(Page p) { var v = new SKRect(0, 0, 1123, 794); return p.Items.Count == 0 ? v : p.Items.Aggregate(v, (a, i) => a.Or(i.Bounds.Grow(20))); }
    public void SavePdf() {
        CloseFlyout(); try { var f = Spot("pages", ".pdf"); using (var d = SKDocument.CreatePdf(f)) { foreach (var p in session.Board) { var r = BoardArea(p); using var i = Picture(p, 2, true, r); var c = d.BeginPage(r.Width, r.Height); c.DrawImage(i, new SKRect(0, 0, r.Width, r.Height), new SKSamplingOptions(SKFilterMode.Linear)); d.EndPage(); } d.Close(); } Say("Saved to your desktop"); } catch (Exception e) { Say("Couldn't save: " + e.Message, 5); }
    }
    public static System.Windows.Media.Imaging.BitmapSource Wpf(SKImage i) { using var d = i.Encode(SKEncodedImageFormat.Png, 90); var b = new System.Windows.Media.Imaging.BitmapImage(); b.BeginInit(); b.CacheOption = System.Windows.Media.Imaging.BitmapCacheOption.OnLoad; b.StreamSource = new MemoryStream(d.ToArray()); b.EndInit(); b.Freeze(); return b; }
    public void CopyChosen() {
        var c = Active?.Chosen; if (c == null || c.Count == 0) return; var p = new Page { Items = c }; using var i = Picture(p, 2, false); try { using var png = i.Encode(SKEncodedImageFormat.Png, 100); var o = new DataObject(); o.SetData("PNG", new MemoryStream(png.ToArray())); o.SetImage(Wpf(i)); if (c.Count == 1 && c[0].Kind == ItemKind.Text) o.SetText(c[0].Words); Clipboard.SetDataObject(o, true); Say("Copied"); } catch { Say("Couldn't copy"); }
    }
    public void Paste() {
        var b = BoardSheet; if (b == null) return; try {
            SKImage i = null; if (Clipboard.ContainsData("PNG") && Clipboard.GetData("PNG") is MemoryStream m) i = SKImage.FromEncodedData(m.ToArray());
            if (i == null && Clipboard.ContainsImage()) { var e = new System.Windows.Media.Imaging.PngBitmapEncoder(); e.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(Clipboard.GetImage())); var t = new MemoryStream(); e.Save(t); i = SKImage.FromEncodedData(t.ToArray()); }
            if (i != null) { Put(b, i); return; } if (Clipboard.ContainsText()) { var t = Clipboard.GetText().Replace("\r", ""); if (t.Length > 4000) t = t[..4000]; var q = b.ToPage(new(b.View.MidX - 120, b.View.MidY - 60)); var n = Item.OfText(t, App.S.Text, q); b.Commit(n); Select(Tool.Lasso); b.Choose(new() { n.Id }); } else Say("There is nothing to paste");
        } catch { Say("Couldn't paste"); }
    }
    void Put(Sheet b, SKImage i) { float k = MathF.Min(1, MathF.Min(b.View.Width * 0.7f / i.Width, b.View.Height * 0.7f / i.Height)) / b.Page.Zoom; var c = b.ToPage(new(b.View.MidX, b.View.MidY)); var n = Item.OfPhoto(i, new(c.X - i.Width * k / 2, c.Y - i.Height * k / 2, c.X + i.Width * k / 2, c.Y + i.Height * k / 2)); b.Commit(n); Select(Tool.Lasso); b.Choose(new() { n.Id }); }
    void Shot() { CloseFlyout(); var pick = new RegionPicker(Here); pick.Done += r => { HideForShot(true); DwmFlush(); DwmFlush(); DwmFlush(); var i = Shoot(r); HideForShot(false); if (i == null) return; if (!BoardOn) SetBoard(true, session.BoardFull); Put(BoardSheet, i); }; pick.Show(); }
}
