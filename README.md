<div align="center">

<img src="website/public/og.png" alt="Whippet: fetch any file from any app. A dog folded from paper, with a file in its mouth." width="860">

<br><br>

**A file launcher for the Mac.**<br>
Press Option-Space in any app, type what you remember, and Whippet brings the file, folder or project.<br>
See it, rename it, share it or run it, without opening Finder.

[![License: MIT](https://img.shields.io/badge/license-MIT-e9a75f?style=flat-square&labelColor=15241f)](LICENSE)
![macOS 26 or later](https://img.shields.io/badge/macOS-26%2B-e9a75f?style=flat-square&labelColor=15241f)
![Swift 6](https://img.shields.io/badge/Swift-6-e9a75f?style=flat-square&labelColor=15241f)

[Website](https://whippet.zawalid.com) &nbsp;·&nbsp; [Every feature, with pictures](docs/features/README.md) &nbsp;·&nbsp; [Install](#install) &nbsp;·&nbsp; [Keys](#keys) &nbsp;·&nbsp; [Privacy](#privacy) &nbsp;·&nbsp; [How it works](#how-it-works)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/features/project-home.webp">
  <img alt="Whippet in a project folder: its files on the left, and its branch, latest changes, scripts and commits on the right" src="docs/features/project-home-light.webp" width="860">
</picture>

</div>

## Why

Finding a file is quick. What comes after is not: you open Finder to see where it is, another app to see what it says, one
more to rename or shrink it, and a terminal to do something with the project around it.

Whippet does all of that in the panel you found it in. It is free, it is native, and it never goes online.

It sits beside Spotlight, Raycast or Alfred and does not replace them: it opens no apps and does no sums. It only knows
files, folders and projects.

## What it does

### Find it by whatever you remember

A few letters of its name, something it says, its kind, when it changed, or its path. It reads text, code, PDF and Office
files, and the words in your screenshots. A name typed on the wrong keyboard is found too.

<table>
<tr>
<td width="50%"><img src="docs/features/inside-screenshots.webp" alt="Two screenshots that say late fee, with the words framed"></td>
<td width="50%"><img src="docs/features/inside.webp" alt="Files that say late fee, one of them a screenshot"></td>
</tr>
<tr>
<td align="center">Words in your screenshots, framed</td>
<td align="center">Words inside files, below the names</td>
</tr>
</table>

### See it before you open it

Whatever is highlighted is already open beside the list: PDF pages, code, Markdown, pictures, films, and what is in a ZIP
file. A folder of pictures becomes a grid by itself.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/features/grid.webp">
  <img alt="A folder of pictures as a grid, with one shown large" src="docs/features/grid-light.webp">
</picture>

### Do it right there

Rename many files at once and see every new name first. Gather files from different folders on the shelf. Move, copy, share
with AirDrop, make pictures smaller, convert them, join PDF files, zip and unzip. Command-K has it all, and Command-Z takes
renames and moves back.

<table>
<tr>
<td width="50%"><img src="docs/features/rename-number.webp" alt="Six pictures about to be renamed, each new name over the old one"></td>
<td width="50%"><img src="docs/features/shelf.webp" alt="Three files from different folders on the shelf"></td>
</tr>
<tr>
<td align="center">Rename many, see every name first</td>
<td align="center">Gather files from anywhere on the shelf</td>
</tr>
<tr>
<td width="50%"><img src="docs/features/share.webp" alt="AirDrop, Mail and Messages for an invoice"></td>
<td width="50%"><img src="docs/features/actions.webp" alt="The list of actions for a PDF file"></td>
</tr>
<tr>
<td align="center">Send it with AirDrop, Mail or Messages</td>
<td align="center">Every action in one list</td>
</tr>
</table>

### Know your projects

Type `git` for every project with work left to commit or push. Each one has a home with its branch, changes, scripts and
commits. See the lines that changed, open any old version of a file, and run scripts in Warp. Over a terminal or an editor,
the project you have open there comes first.

<table>
<tr>
<td width="50%"><img src="docs/features/changes.webp" alt="The changed lines of a file, removed ones in red and added ones in green"></td>
<td width="50%"><img src="docs/features/history-file.webp" alt="The versions of a file and what each one changed"></td>
</tr>
<tr>
<td align="center">What changed since the last commit</td>
<td align="center">Every version of a file</td>
</tr>
<tr>
<td width="50%"><img src="docs/features/scripts-asks.webp" alt="Asking once more before running deploy"></td>
<td width="50%"><img src="docs/features/projects.webp" alt="Projects with uncommitted and unpushed work"></td>
</tr>
<tr>
<td align="center">Scripts, asking before anything risky</td>
<td align="center">Projects with work left in them</td>
</tr>
</table>

### Find out where the space went

Folders and files with the largest first, what each is made of, and the build folders you can make again.

<img src="docs/features/space.webp" alt="Folders by size, and what the largest is made of">

There is more: pasting text as a file, templates, your own commands, shortcuts for any folder, a menu bar panel and entries
in Finder's right-click menu. **[See every feature with a picture](docs/features/README.md)**, or read
[the full guide](docs/guide.md).

## Install

**[Download Whippet](https://github.com/Zawalid/Whippet/releases/latest/download/Whippet.dmg)**, open it and drag Whippet to
Applications. It is signed and notarized by Apple. You need a Mac with Apple silicon and macOS 26 or later.

Or with Homebrew:

```bash
brew trust zawalid/whippet
brew install --cask zawalid/whippet/whippet
```

Whippet lives in the menu bar and has no icon in the Dock. Press Option-Space to open it. Raycast and Alfred use those keys
too, so if you have one of them, choose others in Whippet's settings.

macOS will ask about two things:

- **Finder.** Whippet asks Finder which folder its window shows, so it can open there.
- **Full Disk Access, if you like.** You turn it on in System Settings. Without it, Desktop, Documents, Downloads, cloud
  folders and other disks are not searched.

Whippet does not look for new versions, since it connects to nothing. To hear about them, choose Watch, Custom, Releases at the
top of this page. [What changed](CHANGELOG.md) in each version.

### Build it yourself

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/Zawalid/Whippet.git
cd Whippet
scripts/dev.sh
```

That builds Whippet and opens it. To keep its permissions when you build again, sign with a certificate of your own:
`WHIPPET_SIGN_IDENTITY="name" scripts/dev.sh`.

## Keys

| Keys | What they do |
| --- | --- |
| Option-Space | Open and close Whippet, in any app |
| Return, Backspace | Go in or open, go up a folder |
| Right arrow | Step into the preview |
| Command-K | Every action |
| Command-F | Look only at what files say |
| Shift-Down | Mark several |
| Command-B | Put it on the shelf |
| Command-R | Rename, one or many |
| Command-M | Move |
| Shift-Command-S | Share |
| Command-J | Go to the project open in the app in front |
| Command-E, Command-T | Run a script, see the history |
| Command-S | What takes up space |
| Command-Z | Undo |

[All of them](docs/guide.md#keys)

## Privacy

- **It connects to nothing.** No account, no analytics, no update check. You can read the code to be sure.
- **What it knows stays on your Mac**, in `~/Library/Application Support/Whippet`. Delete that folder and it is gone.
- **Files that commonly hold passwords or keys are not read.** You can also turn off reading what files say, or leave
  folders out.
- **It never writes over a file, never empties the Trash and never deletes anything by itself.**
- **In Git projects it only looks.** It never commits, fetches or pushes.

## How it works

Swift 6, SwiftUI and AppKit, with no dependencies.

| Folder | What is in it |
| --- | --- |
| `Sources/FileIndex` | The names of your files, kept current from macOS's change events |
| `Sources/Inside` | What files say, and the words in screenshots |
| `Sources/WhippetCore` | Ranking, actions, Git, scripts, renaming and moving. No interface |
| `App/Whippet` | The panel, settings and the menu bar |
| `App/WhippetFinder` | The entries in Finder's right-click menu |
| `website` | [whippet.zawalid.com](https://whippet.zawalid.com) |

`scripts/test.sh` runs the tests. `scripts/check.sh` drives the real panel with keys on made-up files, unseen, and checks what
it does. `scripts/shots/shots.py` takes the pictures on this page.

## Good to know

Whippet is early, at version 0.1.0. Scripts and commands run in Warp, and no other terminal is supported yet. Found something
wrong, or missing? [Open an issue](https://github.com/Zawalid/Whippet/issues).

## License

[MIT](LICENSE). Made by [Walid Zakan](https://www.zawalid.com). The website's typeface, Mona Sans, has
[its own license](website/public/fonts/OFL.txt).
