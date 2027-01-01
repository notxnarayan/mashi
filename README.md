<p align="center"><img src="docs/logo.png" width="96" alt="Mashi logo"></p>
<h1 align="center">Mashi</h1>
<p align="center"><b>Write notes and work things out on top of any app on your Mac.</b><br>Free, open source, and private. Made for students.</p>
<p align="center">
  <a href="https://github.com/notxnarayan/mashi/releases/latest/download/Mashi.zip"><img src="docs/readme/button-mac.svg" height="46" alt="Download for Mac"></a>&nbsp;
  <a href="#windows-beta"><img src="docs/readme/button-windows.svg" height="46" alt="Windows beta"></a>&nbsp;
  <a href="https://notxnarayan.github.io/mashi/"><img src="docs/readme/button-website.svg" height="46" alt="Website"></a>
</p>

[![Write on any app. Handwritten maths appears on top of an online lesson. Click to watch the 60 second video.](docs/readme/hero.svg)](https://notxnarayan.github.io/mashi/mashi.mp4)
<p align="center"><a href="https://youtu.be/Y_xY_jCLNTg">Watch the 60-second video</a> · <a href="https://www.youtube.com/@notxnarayan">YouTube channel</a><br><a href="#install">Install</a> · <a href="#your-first-two-minutes">How to start</a> · <a href="#is-it-safe">Is it safe?</a> · <a href="https://github.com/notxnarayan/mashi/issues/new/choose">Report or request</a></p>

<br>

## What is Mashi?

![There's a sum to work out. Look for paper, open another app, lose your place? Write it right there.](docs/readme/instead.svg)

With Mashi you press three keys and write straight on the screen. Your website, PDF or spreadsheet stays where it is, and your notes sit on top of it. Press the keys again and the notes are hidden. They are still there when you come back.

<br>

## What it can do

### Every app keeps its own notes

Your maths stays on the maths site and your physics stays on the PDF. Switch apps and the right notes come with you. Turn this on in Settings, under **Extras**.

![A website, a PDF and a spreadsheet, each with its own notes](docs/readme/apps.svg)

<br>

### The pen writes. The mouse clicks.

With a drawing tablet, the pen draws and your mouse still works the app underneath. You can work out a problem with one hand and choose the answer with the other.

No tablet? Then the mouse or trackpad draws. Click the **arrow** on the strip when you want to use your apps, and any tool to draw again.

![A problem worked out by pen and answered with the mouse](docs/readme/tablet.svg)

<br>

### Draw it rough. Hold still. Done.

Nobody draws a perfect circle with a mouse. Draw a shaky box, circle or arrow and **pause at the end without letting go**. It snaps into a clean one. You can switch this on or off in Settings, under **Extras**.

![Rough shapes turning into clean ones](docs/readme/shapes.svg)

<br>

### A notebook, when you need more room

Sometimes you need an empty page. Open one over your screen, make it any size, and add as many pages as you like.

![A white and a black notebook page being written on](docs/readme/notebook.svg)

<br>

### Make it yours

Change any key, build your own circle menus, and pick a plain or Liquid Glass look.

![The same pen panel in three looks: plain, clear glass and thick glass](docs/readme/looks.png)

**Also inside:** pen pressure, a laser pointer, a ruler, typed text, a lasso to move things, ink that fades by itself, and saving as a picture.

<br>

## Will it work on my Mac?

| You need | How to check |
|---|---|
| macOS 26 or newer | Apple menu, **About This Mac**, look at **macOS** |
| An Apple chip (M1 or newer) | Same window, look at **Chip** |

Intel Macs and older versions of macOS are not supported yet. On Windows? There is an early version to try: [Windows beta](#windows-beta).

## Install

1. **[Download Mashi.zip](https://github.com/notxnarayan/mashi/releases/latest/download/Mashi.zip)** and double-click it to unpack it.
2. Drag **Mashi** into your **Applications** folder.
3. Double-click Mashi. The first time, your Mac will say it could not check the app. Click **Done**.
4. Open **System Settings**, then **Privacy & Security**. Scroll down to the line about Mashi and click **Open Anyway**.

![The three steps: click Done, open Privacy and Security, click Open Anyway](docs/readme/steps-mac.png)

You only do this once.

Not sure about that warning? Read the next part first.

<details><summary>Install with Homebrew</summary>

```bash
brew tap notxnarayan/tap
brew trust --cask notxnarayan/tap/mashi
brew install --cask notxnarayan/tap/mashi
```
The second line tells Homebrew that you trust this app. If your Homebrew says it does not know `trust`, skip that line.

Steps 3 and 4 above are still needed the first time.
</details>

## Windows beta

Mashi for Windows is new and needs testers. It has the same tools as the Mac version, but it has only been tested on Windows 11 test machines so far, **not yet with a real pen**. Expect a few rough edges, and please [tell me about them](https://github.com/notxnarayan/mashi/issues/new/choose).

1. **[Download Mashi-Windows.zip](https://github.com/notxnarayan/mashi/releases/download/windows-0.1.0/Mashi-Windows.zip)**, right-click it and choose **Extract All**.
2. Double-click **Mashi**. Windows will say it protected your PC, because the app is not signed.
3. Click **More info**, then **Run anyway**. You only do this once.

![The three steps: choose Extract All, click More info, click Run anyway](docs/readme/steps-windows.png)

This is how it looks:

![Mashi on Windows, with a sum worked out beside a lesson](docs/windows.jpg)

You need a 64-bit PC with Windows 11. It may run on Windows 10, but nobody has tried it yet. The keys are the same as on a Mac, except for the two that work everywhere:

| | |
|---|---|
| Drawing on or off | <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>D</kbd> |
| Pointer, to use your apps | <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>M</kbd> |

To remove it, click the cross on the strip and delete the file. Your notes are in `%AppData%\Mashi`.

## Is it safe?

It is fair to ask. You found an app from someone you don't know, and your Mac is warning you about it.

**Who makes it.** I'm one person making a tool I wanted for my own studying. I'm not a company. I had help from AI tools along the way, with the code and with this page. Apple charges developers $99 a year to remove that warning, and I haven't paid it for a free app. The warning means Apple hasn't checked Mashi. It does not mean something bad was found.

**You don't have to take my word for it:**

| | |
|---|---|
| **All the code is public** | Everything Mashi does is in the [`Source`](Source) folder (Mac) and the [`Windows`](Windows) folder, for anyone to read. |
| **It doesn't use the internet** | There is no networking code in it. No account, ads or tracking. |
| **It can't see what you type** | Outside its own window it follows only the pen and the mouse. It never asks for Accessibility or Input Monitoring. |
| **It never asks for your password** | The only password box you may see is your Mac's own, when you click Open Anyway. |
| **Your notes stay with you** | They are kept in one folder on your Mac, and you can delete it. |

**Three ways to check it yourself**
1. Upload `Mashi.zip` to [VirusTotal](https://www.virustotal.com), which scans a file with many antivirus programs at once.
2. Compare your download with the fingerprint (SHA-256) on the [release page](https://github.com/notxnarayan/mashi/releases/latest). In Terminal: `shasum -a 256 ~/Downloads/Mashi.zip`
3. Skip the download and [build it from the code](#build-it-yourself).

Only download Mashi from this page. If anything worries you, [ask me](https://github.com/notxnarayan/mashi/issues/new/choose). If you still aren't comfortable, don't install it. That's a good habit.

## Your first two minutes

1. Open Mashi. It asks what you will use it for. Pick **Study**, **Teaching** or **Drawing**.
2. Click **Show me how** for a half-minute tutorial on your own screen. You can skip it and find it again in Settings.
3. Write something on top of any website. Press <kbd>Z</kbd> to undo.
4. Click the **arrow** on the strip to use your website again. Your notes stay where they are.
5. Press <kbd>Control</kbd> + <kbd>Option</kbd> + <kbd>D</kbd> to hide everything, and again to bring it back.

Mashi starts in **Simple** mode with only a few tools. Click the **three dots** to see all of them, or choose **Full** in Settings, under **General**.

### Keys worth knowing

These work while Mashi is on. In Simple mode, tools you can't see keep their keys off until you click the three dots. All keys can be changed in Settings.

| Key | What it does | Key | What it does |
|---|---|---|---|
| <kbd>P</kbd> | Pen | <kbd>Z</kbd> | Undo |
| <kbd>N</kbd> | Pencil | <kbd>Shift</kbd> <kbd>Z</kbd> | Redo |
| <kbd>H</kbd> | Highlighter | <kbd>C</kbd> | Clear |
| <kbd>E</kbd> | Eraser | <kbd>1</kbd> to <kbd>6</kbd> | Colours |
| <kbd>V</kbd> | Lasso | <kbd>[</kbd> <kbd>]</kbd> | Thinner, thicker |
| <kbd>A</kbd> | Arrow | <kbd>K</kbd> | Notebook page |
| <kbd>R</kbd> | Rectangle | <kbd>Q</kbd> | Circle menu |
| <kbd>Shift</kbd> <kbd>L</kbd> | Laser pointer | <kbd>,</kbd> | Settings |

See [all the keys](docs/keys.md).

## Questions

<details><summary><b>I can't type in my app any more</b></summary>

Mashi is still on, so your keys choose tools. Click the **arrow** on the strip to keep your notes in sight, or press <kbd>Control</kbd> + <kbd>Option</kbd> + <kbd>D</kbd> to hide them.
</details>
<details><summary><b>Do I need a drawing tablet?</b></summary>

No. A mouse or trackpad works. A tablet adds pen pressure. Mashi notices one by itself.
</details>
<details><summary><b>Where are my notes kept? Does anything go online?</b></summary>

Only on your Mac, in <code>~/Library/Application Support/Mashi</code>. Mashi has no account, no ads and no tracking, and contains no code that uses the internet.
</details>
<details><summary><b>Why does it ask for Screen Recording?</b></summary>

Only when you save a picture that includes the app behind your notes. You can say no and everything else still works.
</details>
<details><summary><b>How do I remove it?</b></summary>

Quit Mashi and drag it to the Bin. To remove your notes too, delete the folder above.
</details>

## Found a problem or want something?

[Open an issue](https://github.com/notxnarayan/mashi/issues/new/choose). You don't need to know any code. Say what happened in your own words. I read every one and fix problems as soon as I can.

For questions, or to show what you made, use [Discussions](https://github.com/notxnarayan/mashi/discussions).

## Build it yourself

Mashi is written in Swift, with AppKit, SwiftUI and Apple's own Liquid Glass. It uses no other packages.

```bash
git clone https://github.com/notxnarayan/mashi.git
cd mashi
./Source/build.sh
open Mashi.app
```

You need Apple's command line tools (`xcode-select --install`) from Xcode 26 or newer. To change something, start with [CONTRIBUTING.md](CONTRIBUTING.md).

The Windows version is written in C# and draws with [SkiaSharp](https://github.com/mono/SkiaSharp). With the [.NET 10 SDK](https://dotnet.microsoft.com/download) installed, run `dotnet publish Windows -c Release` on a Windows PC.

## Help Mashi grow

If Mashi helps you, **give it a star** at the top of this page. It is free and it is how other students find it.

## Licence

[MIT](LICENSE): use it, change it and share it. The font, Baloo Chettan 2, is under the [SIL Open Font License](Source/Fonts/README.txt).

<br>

![Mashi, the Malayalam word for ink. Say it muh-shi.](docs/readme/end.svg)
