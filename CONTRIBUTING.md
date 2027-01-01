# Helping with Mashi

Thank you. Every kind of help counts, and you do not need to be an expert.

## Without code
- [Report a problem](https://github.com/notxnarayan/mashi/issues/new/choose) or ask for a feature.
- Tell us which part of the README confused you. If it confused you, it needs fixing.

## With code
1. Look for an issue marked **good first issue** and say there that you are taking it.
2. Fork the repo, then build it: `./Source/build.sh`. This puts `Mashi.app` in the main folder.
3. Make your change. Keep it to one thing.
4. Run the checks: `./Source/build.sh test`. They draw off screen and never touch your own notes.
5. Open a pull request. Say what changed and add a picture if it can be seen.

## Where things are
| File | What is in it |
|---|---|
| `Source/App.swift` | Starting up, the menu bar item, turning drawing on and off |
| `Source/Canvas.swift`, `Engine.swift` | Taking in strokes and drawing the ink |
| `Source/Snap.swift` | Turning rough shapes into clean ones |
| `Source/Board.swift`, `Notes.swift` | Notebook pages, and notes kept for each app |
| `Source/Ring.swift` | The circle menus |
| `Source/Interface.swift`, `SettingsView.swift` | The tool strip and Settings |
| `Source/Model.swift` | Tools, keys and saved settings |
| `Source/Session.swift` | Saving and bringing back your notes |

New ideas that change how Mashi feels are best talked about in an issue first.
