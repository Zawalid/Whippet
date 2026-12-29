# Whippet

Find and walk your files from anywhere on the Mac. Design:
`docs/superpowers/specs/2026-12-26-pathbar-launcher-design.md`, then `2026-12-26-pathbar-files-design.md`.

`docs/features/README.md` shows every feature with a picture; `scripts/shots/shots.py` takes them again.

## Build and run

```bash
scripts/dev.sh
```

Needs Xcode 26 or later and `xcodegen`. The app is built to `build/Build/Products/Release/Whippet.app` and signed with
`Walid Local Dev` (set `WHIPPET_SIGN_IDENTITY` to use another), so macOS keeps its permissions across rebuilds.

## Keys

Option-Space opens and closes the panel in any app; change it in settings. Over Finder it starts in the window's folder.
Over another app it offers the project that is open there.

| Keys | Does |
| --- | --- |
| Return, on a folder | Go in |
| Return, on a file | Open it |
| Command-Return | Open the folder in Finder, or show the file there |
| Backspace with nothing typed, Command-Up | Up one folder |
| Up arrow from the first item | The folder you are in: Return opens it in Finder, Command-K has its actions |
| Tab, `/` | Go into the highlighted folder |
| Command-L | Edit the path; `~/`, `/`, `./` and pasted paths work |
| Command-K | All actions: open with, copy path, folder size, pin, move to Trash and more |
| Command-J | Go to the project open in the app in front, and pressed again to the next one |
| Command-S | What takes up space: the folder with the largest first, then the largest files below it, then what builds left behind |
| Command-I | Project overview: go to the project of what is highlighted, with what changed last, its scripts and its commits |
| Shift-Tab | Go through the project overview with the arrows: Return acts, Left or Escape goes back |
| Command-E | What the project can run: scripts, `package.json`, `composer.json` and Makefile targets. Return runs one in Warp, Tab adds words behind it |
| Command-1, Command-2 | Show this folder as pictures, or as a list. It is kept for each folder |
| Command-plus, Command-minus | Larger or smaller pictures, from 3 to 8 in a row |
| Arrows, among pictures | Go all four ways. Option and the arrows then move in the text, and Shift marks several |
| Command-Y | Show or hide the preview |
| Right arrow at the end of the text | Step into the preview: arrows and Space scroll, Left goes back |
| Shift-Command-Y | Quick Look, large |
| Command-C, Shift-Command-C | Copy the path, or the file itself |
| Command-V, Shift-Command-V, in a folder | Make a file of the picture that was copied, or of whatever was |
| Option-Command-C | Copy the other form of the path: whole, or from the project |
| Command-F | Look only at what files say, and back to names. In a folder it looks there and below |
| Command-G, Shift-Command-G, on a file found by what it says | The next place that says it, and the one before |
| Command-G, on a changed file | The lines that changed, or the whole file |
| Command-D | Newest first in this folder. Downloads starts that way |
| Shift-Down, Shift-Up, Command-click, Shift-click | Mark several. Return, Command-C, Command-K and dragging are then for all of them |
| Option-Up, Option-Down, while joining PDFs | Change their order |
| Shift-Command-S | Share: AirDrop, Mail, Messages and more |
| Command-B | Put on the shelf what is highlighted or marked, or take it off |
| Shift-Command-B | Open the shelf |
| Command-R | Rename. With several marked, rename all of them |
| Command-M | Move to another folder. Copy to is in the actions |
| Command-Z, with nothing typed | Undo the last rename, move or Move to Trash, or put what was just made in the Trash, until the panel closes |
| Command-P | Keep the panel open |
| Escape | Take the marks away, then the chosen type, then close |

Command-A selects the path too. The panel reopens where you left it. Drag its top to move it: lines show where it catches.
Drag its edges to resize it, and the line beside the preview to divide it. A double-click on the top puts it all back.

Over a terminal or an editor, the projects open in it come first: a button at the top names the most likely one, the start
screen lists up to three, and Command-K has them too. They are the folders of the shells in its terminals, the one you typed
in last first, after the ones Visual Studio Code, Cursor, Windsurf or Zed say they have open. Only the app in front is asked,
as the panel opens. It starts no program, asks for no permission and keeps nothing. Settings can make the panel open in the
project straight away, as over Finder.

All types, at the top, shows only folders, pictures, documents, code, films, or what changed today or this week. The button
at the bottom left says where you are, and has Keep open, the preview and settings.

A folder that is mostly pictures shows them as a grid by itself, and so does a search with Pictures chosen. With Command-F
the words are framed in each screenshot. The small pictures are only kept in memory, and given back a minute after the panel
closes. One that is only in the cloud shows a cloud and is not downloaded.

Command-K also makes new files out of what is highlighted or marked: smaller pictures, pictures as JPEG, PNG, HEIC or PDF,
several PDFs joined into one, ZIP files, and what is in them. It says what pictures will weigh before you choose. Typing
finds these too: `jpeg` goes straight to Convert to JPEG. The originals are never changed and nothing is written over. The new
files are marked, ready to be dragged or copied. Copies of a photo keep its date but not the place where it was taken. The
preview of a ZIP file lists what is in it without unpacking it.

What was copied can become a file too. In a folder, Command-V with a picture on the clipboard makes a picture file, and
Shift-Command-V makes a file of whatever is there: text as `.txt` named after its first words, one web link as a
`.webloc`, valid JSON as `.json`. A button at the bottom and Command-K say which of these it will be. The name is ready to
be changed, and Command-Z puts the file in the Trash. With text copied, Command-V still pastes into the search field.
What is copied is only read when you ask, and what a password manager marks as private is never written.

Share, at the bottom and in Command-K, sends the highlighted file or folder, or all marked ones, to AirDrop, Mail, Messages
or, for pictures and films, Photos. More opens the picker of macOS with everything else, such as Notes. AirDrop has an
action of its own. Whippet sends nothing itself: macOS opens its window and you press Send there. What is only in the
cloud, what cannot be read and more than 200 items are not shared, and the panel says why.

The shelf gathers files and folders from different places, to move, copy, share or drag them all at once. Put them on with
Command-B, from Command-K, or by dragging rows or files onto its button, which sits beside the folder's name while something
is on it. The button opens the shelf with everything marked, so the actions are for all of it, and its small arrow moves or
copies it to the folder shown. The shelf only remembers where things are and keeps them until you take them off: nothing on
the disk changes. What you move from it leaves it, and what is gone or on a disk that is not connected is listed dimmed and
left out.

Words that narrow a search, which turn mint: an ending such as `.pdf`, and `today`, `yesterday`, `week`, `image` or
`folder` beside another word. An ending alone lists the newest first.

From three letters on, files that say what you type come below the names: text, code, PDF and Office files, and the words
in your screenshots. All words must be in the file; `"quotation marks"` ask for them together. Return opens code at that line
in Visual Studio Code, Cursor, Windsurf, Zed, Sublime Text and Xcode. The first reading takes a while, quietly, and waits
for power or half a battery. What was read stays on this Mac, without files that commonly hold passwords or keys, and
Settings can turn it off, which deletes it.

Projects with Git say their branch, or how many files are not committed and how many commits are not pushed. Inside one,
changed files are marked and the preview shows the lines that changed since the last commit. Type `git` anywhere to list every
project with work left to commit or push. For projects on GitHub, Command-K opens the page, or copies its link or the branch
name. Whippet only reads: it never changes a project, and never runs a program that a project's own settings name. "Not
pushed" is what this Mac last heard, since nothing is fetched. It needs the Git of Xcode or Homebrew.

A project has a home beside the list: its branch and what is ahead, behind or changed, the files changed last, its
scripts with the last run first, and the latest commits, as many of each as fit. It shows for a project highlighted in a list or a search,
and on going into its top folder until you move on. Every line can be clicked, or reached with Shift-Tab, and each heading
leads to the full page. Command-K has it as Project overview for anything in a project, also with the preview hidden, and so
has the button at the bottom left. A project is a folder with Git, or with something to run.

The History button in the top bar of such a project, or Command-T, shows its past. On a file it lists every version, with what
each changed, what is different since then and the whole file as it was, also from before it had another name. Anywhere else it
lists the commits of the folder you are in, with the files each one changed: Return goes into a commit, Escape comes back, and
"All of" the project in the top bar widens it. In a list of projects it is about the highlighted one. The preview of files and
folders ends with the last two and the way to all of them, and History is among the actions. Typing finds words of
the messages, months, people and names of files.

Return opens a copy of an old version that cannot be written to, kept outside the project, and Command-M saves one where you
choose. The file you have is never replaced. Pictures are shown side by side, then and now.

When there is nothing to list, the panel says why and offers what to do about it: arrows choose, Return does it. In an empty
folder Command-V copies in the files you copied in Finder. A name typed with the wrong keyboard is found all the same: it is
tried as the same keys on the other keyboards turned on in System Settings.

The Scripts button in the top bar does the same as Command-E. It is there wherever there is something to run, and so is Run a
script in the actions of any file or folder of the project. Command-E explains each script with its own comment and shows the exact line before it runs. Nothing runs without Return, and
always in a new Warp tab. What may send something out, or lose something, asks once more. Outside a project it lists what you ran
before, everywhere. Words that look like a key or a password are not remembered.

Command-S lists a folder by the room things really take: copies that share their room count once, and what is only in the cloud
takes none. The preview shows what something is made of, how much deleting it would give back, and for build folders what makes
them again. Whippet never empties the Trash and never deletes anything by itself.

With several marked, Command-R, the button at the bottom or Command-K renames them all. The list shows every new name over the
old one as you type: replace words, number them, or add each one's date. Endings are never touched. Return renames all of them
or, when a name is taken or not allowed, none, and one Command-Z gives all of them their old names back.

Renaming, moving and copying never overwrite anything. A move to another disk is copied and checked first, and only then does
the original go to the Trash. Nothing kept only in the cloud is downloaded unless you press Download in the preview.

Inside a folder, these words act on it:

- `new notes.md` makes that file. `new` alone lists the sorts of file, with your own templates from the Templates folder
  (open it from settings). A file is never overwritten.
- `warp`, `code` and `claude` open the folder in Warp or an editor, or run a command there. Change the list in settings:
  each word opens an app or runs a command line in Warp. For that Whippet puts a small file in `~/.warp/tab_configs` and
  removes it after half a minute.

Settings, Shortcuts holds as many shortcuts as you like: Whippet itself, any folder, any command, New file and Copy path.
Control-Option-W starts as Open in Warp. All but folders act on what is selected in Finder.

The menu bar icon opens a small panel: Finder's folder with Warp and copy path, Whippet itself, and what you opened last.
Right-click it for a plain menu.

## Right-click menu in Finder

Turn on Whippet once in System Settings, under Login Items & Extensions, Finder (settings has a button for it). Then
right-clicking a file, a folder or the background of a window offers:

- New file: text, Markdown or one of your templates. It is made at once, named `untitled`, and selected.
- Open in: your commands. With several items, only apps.
- Copy path: plain, for the shell, or in the project.

The entries are there while Whippet is running. Finder may leave them out in folders that iCloud Drive looks after.

Turn on Open at login in settings to have the shortcut and these entries after a restart.

## Permissions

- Full Disk Access: optional. Without it, Desktop, Documents, Downloads, cloud folders and other disks are left out.
  Reopen Whippet after turning it on.
- Automation, Finder: macOS asks the first time the panel opens over a Finder window.

## How it works

- `Sources/FileIndex`: the names of your files in one saved file, kept current from macOS's change events. Hidden folders
  and build folders are left out. Browsing always reads the disk itself.
- `Sources/Inside`: what files say, in one more saved file. It follows the names, and every line shown is read again from its file.
- `Sources/WhippetCore`: moving around, ranking by use, the actions, reading for previews, and renaming, moving and copying. No interface.
- `App/Whippet`: the panel, settings, Finder.
- `App/WhippetFinder`: the entries in Finder's right-click menu. macOS keeps it in a sandbox, so it only asks the app what to
  offer and says what was chosen, over `Sources/FinderLink`.

Data stays in `~/Library/Application Support/Whippet`. The app was called Pathbar until 29 December 2026: what that one kept is
copied over the first time, and the design notes in `docs` still say Pathbar. The app uses no network.

## Tests and measurements

- `scripts/test.sh` runs the package tests.
- `scripts/check.sh` drives the real, built panel with keys on made-up files and checks what it does. It runs unseen
  and leaves the keyboard alone.
- `swift run -c release whippet-bench` times the index; with `projects`, looking at every project with Git; with
  `insides` and `keeper`, reading what files say.
- `Whippet.app/Contents/MacOS/Whippet --check <folder> [--light] --script "open;type:proj;key:return;state"` drives the real
  panel with keys, on its own index and settings, and prints what it would open instead of opening it. `measure` as a
  step prints the timings, and `--show` lets you see the panel. The steps are in `App/Whippet/Check.swift`.
