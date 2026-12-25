# Pathbar

An address bar for Finder. Working name. Stage 1 of `docs/superpowers/specs/2026-12-25-pathbar-design.md`.

## Build and run

```bash
scripts/dev.sh
```

Needs Xcode 26 or later and `xcodegen`. The app is built to `build/Build/Products/Debug/Pathbar.app` and signed with
`Walid Local Dev` (set `PATHBAR_SIGN_IDENTITY` to use another), so macOS keeps its permissions across rebuilds.

Tests: `scripts/test.sh`. Screenshots of the interface on sample data, without touching Finder:
`Pathbar.app/Contents/MacOS/Pathbar --demo bar|command|settings dark|light`.

## Permissions

- Automation, Finder: macOS asks the first time the bar opens.
- Full Disk Access: optional. Without it, Desktop, Documents, Downloads, iCloud Drive and other disks are not listed.
  Reopen Pathbar after turning it on.

## Use, with Finder in front

| Keys | Does |
| --- | --- |
| Control-Option-L | Open or close the bar |
| Control-Option-W | Warp in the window's folder |
| Return | Go to the typed path, or run the highlighted row |
| Tab | Complete |
| Command-Up | Up one folder |
| Command-C, Shift-Command-C, Option-Command-C | Copy the path: plain, shell quoted, from the project |
| Escape | Close |

Words: `warp`, `code`, and one for each other editor chosen in settings. A folder with the same name as a word is
reached with `./name`.
