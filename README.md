# Pathbar

Find and walk your files from anywhere on the Mac. Working name. Design:
`docs/superpowers/specs/2026-12-26-pathbar-launcher-design.md`.

## Build and run

```bash
scripts/dev.sh
```

Needs Xcode 26 or later and `xcodegen`. The app is built to `build/Build/Products/Release/Pathbar.app` and signed with
`Walid Local Dev` (set `PATHBAR_SIGN_IDENTITY` to use another), so macOS keeps its permissions across rebuilds.

## Keys

Control-Option-L opens and closes the panel in any app. Over Finder it starts in the window's folder.

| Keys | Does |
| --- | --- |
| Return, on a folder | Go in |
| Return, on a file | Open it |
| Command-Return | Open the folder in Finder, or show the file there |
| Backspace with nothing typed, Command-Up | Up one folder |
| Tab, `/` | Go into the highlighted folder |
| Command-L | Edit the path; `~/`, `/`, `./` and pasted paths work |
| Command-K | All actions: open with, copy path, folder size, pin, move to Trash and more |
| Command-Y | Quick Look |
| Command-C, Shift-Command-C | Copy the path, or the file itself |
| Escape | Close |

Command-A selects the path too. The panel reopens where you left it.

Inside a folder, these words act on it:

- `new notes.md` makes that file. `new` alone lists the sorts of file, with your own templates from the Templates folder
  (open it from settings). A file is never overwritten.
- `warp`, `code` and `claude` open the folder in Warp or an editor, or run a command there. Change the list in settings:
  each word opens an app or runs a command line in Warp. For that Pathbar puts a small file in `~/.warp/tab_configs` and
  removes it after half a minute.

Control-Option-W opens Warp in the folder of the Finder window in front.

The menu bar icon opens a small panel: Finder's folder with Warp and copy path, Pathbar itself, and what you opened last.
Right-click it for a plain menu.

## Right-click menu in Finder

Turn on Pathbar once in System Settings, under Login Items & Extensions, Finder (settings has a button for it). Then
right-clicking a file, a folder or the background of a window offers:

- New file: text, Markdown or one of your templates. It is made at once, named `untitled`, and selected.
- Open in: your commands. With several items, only apps.
- Copy path: plain, for the shell, or in the project.

The entries are there while Pathbar is running. Finder may leave them out in folders that iCloud Drive looks after.

Turn on Open at login in settings to have the shortcut and these entries after a restart.

## Permissions

- Full Disk Access: optional. Without it, Desktop, Documents, Downloads, cloud folders and other disks are left out.
  Reopen Pathbar after turning it on.
- Automation, Finder: macOS asks the first time the panel opens over a Finder window.

## How it works

- `Sources/FileIndex`: the names of your files in one saved file, kept current from macOS's change events. Hidden folders
  and build folders are left out. Browsing always reads the disk itself.
- `Sources/PathbarCore`: moving around, ranking by use, the actions. No interface.
- `App/Pathbar`: the panel, settings, Finder.
- `App/PathbarFinder`: the entries in Finder's right-click menu. macOS keeps it in a sandbox, so it only asks the app what to
  offer and says what was chosen, over `Sources/FinderLink`.

Data stays in `~/Library/Application Support/Pathbar`. The app uses no network.

## Tests and measurements

- `scripts/test.sh` runs the package tests.
- `scripts/check.sh` drives the real, built panel with keys on made-up files and checks what it does.
- `swift run -c release pathbar-bench` times the index.
- `Pathbar.app/Contents/MacOS/Pathbar --check <folder> [--light] --script "open;type:proj;key:return;state"` drives the real
  panel with keys, on its own index and settings, and prints what it would open instead of opening it. `measure` as a
  step prints the timings. The steps are in `App/Pathbar/Check.swift`.
