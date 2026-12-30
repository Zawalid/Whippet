#!/usr/bin/env bash
# Drives the real panel with keys on made-up files and checks what it does. Opens nothing, copies nothing, and keeps
# its own index and settings. Nothing is seen on screen and the keyboard stays yours, so it can run in the background.
#   scripts/check.sh [path to Whippet.app] [part of the names of the checks to run]
set -uo pipefail
cd "$(dirname "$0")/.."
BINARY="${1:-build/Build/Products/Release/Whippet.app}/Contents/MacOS/Whippet"
OUT="$(mktemp -d /private/tmp/whippet-check-out.XXXXXX)"
ONLY="${2:-}"
HOMES=()

# Something of each kind the preview shows, changed long ago except for one.
samples() {
  mkdir -p "$1"
  printf 'import Foundation\n// says hello\nprint("hello", 42)\n' >"$1/code.swift"
  for line in $(seq 400); do echo "line $line"; done >"$1/long.txt"
  base64 -d >"$1/dot.png" <<<'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='
  printf '%%PDF-1.1\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R 4 0 R]/Count 2>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\n4 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\ntrailer<</Root 1 0 R>>\n%%%%EOF\n' >"$1/pages.pdf"
  touch "$1/new.log"
}

# Projects with Git: Embers has changes and two commits to push, Lopper one commit, Mizzle nothing, Broken cannot be read.
projects() {
  local name
  export GIT_AUTHOR_NAME=Me GIT_COMMITTER_NAME=Me GIT_AUTHOR_EMAIL=me@example.com GIT_COMMITTER_EMAIL=me@example.com GIT_CONFIG_GLOBAL=/dev/null
  printf 'one\ntwo\nthree\n' >"$1/Embers/code.txt"
  mkdir -p "$1"/{Lopper,Mizzle,Broken/.git}
  touch "$1"/{Lopper,Mizzle}/a.txt
  for name in Embers Lopper Mizzle; do
    git init -q -b main "$1/$name" && git init -q --bare "$1/../far/$name"
    git -C "$1/$name" config user.email me@example.com
    git -C "$1/$name" add -A && git -C "$1/$name" commit -qm "feat: start"
    git -C "$1/$name" remote add origin "$1/../far/$name" && git -C "$1/$name" push -qu origin main
    git -C "$1/$name" config remote.origin.url "git@github.com:me/$name.git"
  done
  for name in Embers Embers Lopper; do
    echo x >>"$1/$name/more.txt"
    git -C "$1/$name" add -A && git -C "$1/$name" commit -qm "docs: more"
  done
  printf 'one\nTWO\nthree\n' >"$1/Embers/code.txt"
  echo x >>"$1/Embers/docs/design.md"
  echo x >"$1/Embers/new.txt"
}

# Files that say "late fee", the last one changed first, and one that only has it in its name.
sayings() {
  mkdir -p "$1/Personal/Projects/Embers/vendor"
  printf '# Flat\n\nIs the late fee due?\nThe late fee is 2 %%.\n' >"$1/Documents/flat.md"
  printf 'let a = 1\nlet b = 2\n// late fee\nlet lateFee = 2\n// a late fee again\n' >"$1/Personal/Projects/Embers/fee.swift"
  printf 'one\nno late fee for students\n' >"$1/Documents/Studies/essay.txt"
  printf 'things to pay\n' >"$1/Documents/late fee list.md"
  printf 'late fee\n' >"$1/Personal/Projects/Embers/vendor/theirs.go"
  printf 'the late fee\n' >"$1/Documents/my passwords.txt"
  printf '<p>Offer</p><p>The late fee is waived.</p>' | textutil -stdin -format html -convert docx -output "$1/Documents/offer.docx"
  touch -t 202601050101 "$1/Documents/flat.md"
  touch -t 202601040101 "$1/Personal/Projects/Embers/fee.swift"
  touch -t 202601030101 "$1/Documents/Studies/essay.txt"
  touch -t 202601020101 "$1/Documents/offer.docx"
}

# Pictures/Shots has a folder and twelve pictures, Mixed too few of them, Drive some that are only in the cloud, and
# Screenshots two that say "late fee".
pictures() {
  local n shots="$1/Pictures/Shots"
  mkdir -p "$1"/Pictures/{Shots/Old,Mixed,Drive,Screenshots}
  sips -z 80 120 "$1/Downloads/dot.png" --out "$shots/shot 01.png" >/dev/null
  for n in $(seq -w 2 12); do cp "$shots/shot 01.png" "$shots/shot $n.png"; done
  cp "$shots"/shot\ 0[1-4].png "$1/Pictures/Mixed" && touch "$1"/Pictures/Mixed/{a,b,c}.txt
  cp "$shots"/shot\ 0[1-3].png "$1/Pictures/Drive" && printf 'not here' >"$1/Pictures/Drive/far cloud.png"
  for n in bill letter; do
    printf '%%PDF-1.1\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 600 400]/Contents 4 0 R/Resources<</Font<</F 5 0 R>>>>>>endobj\n4 0 obj<</Length 46>>stream\nBT /F 40 Tf 60 200 Td (The late fee is 2) Tj ET\nendstream endobj\n5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\ntrailer<</Root 1 0 R>>\n%%%%EOF\n' >"$1/$n.pdf"
    # By way of a JPEG, since macOS reads no text on a see-through background. sips complains about such a small PDF.
    sips -s format jpeg "$1/$n.pdf" --out "$1/$n.jpg" >/dev/null 2>&1
    sips -s format png "$1/$n.jpg" --out "$1/Pictures/Screenshots/$n.png" >/dev/null && rm "$1/$n".{pdf,jpg}
  done
}

# Things to make others from: Trip is a folder, a and b are pictures, one and two are PDFs, pack.zip has a folder in it.
materials() {
  mkdir -p "$1"/{Trip,Pack}
  echo hello >"$1/Trip/note.txt" && echo hello >"$1/Pack/inside.txt" && echo hello >"$1/Pack/more.txt"
  (cd "$1" && zip -qr pack.zip Pack && rm -r Pack)
  sips -s format jpeg -s formatOptions best -z 2000 3000 "$1/../../Pictures/Screenshots/bill.png" --out "$1/a.jpg" >/dev/null
  cp "$1/a.jpg" "$1/b.jpg"
  cp "$1/../../Downloads/pages.pdf" "$1/one.pdf" && cp "$1/one.pdf" "$1/two.pdf"
}

# Room taken in Work: Veil 30 MB, of which 20 are for node_modules that share their room with Notes, Aright 12 and .cache 8.
weights() {
  mkdir -p "$1"/{Veil/{node_modules/x,film},Aright/{.build/debug,src},Notes,.cache,Locked}
  mb() { head -c "${2}000000" /dev/urandom >"$1"; }
  mb "$1/Veil/node_modules/x/lib.js" 20 && cp -c "$1/Veil/node_modules/x/lib.js" "$1/Notes/copy.js"
  mb "$1/Veil/film/tour.mov" 10 && mb "$1/Aright/.build/debug/app.o" 9 && mb "$1/Aright/src/a.bin" 3 && mb "$1/.cache/blob" 8
  touch "$1/Ideas.md" "$1/Aright/Package.swift" "$1/Veil/node_modules/.package-lock.json"
  echo '{}' | tee "$1/Veil/package.json" >"$1/Veil/package-lock.json"
  chmod 000 "$1/Locked"
}

# check NAME OPTIONS SCRIPT LINE... : each LINE must be in the output, or must not when it starts with "no:".
# Things to run. Each one says so out loud when it really is, which nothing here may do.
runnables() {
  local shop="$1/Shop" ran="$1/../RAN"
  program() { mkdir -p "$(dirname "$1")" && printf '#!/usr/bin/env bash\n%s\ntouch "%s"\n' "$2" "$ran" >"$1" && chmod +x "$1"; }
  mkdir -p "$1"/{Shop/.git,Plain,"It's odd/web app"}
  program "$shop/scripts/dev.sh" $'# Builds it again and opens it. For every day.\n#\n#   scripts/dev.sh           build and open\n#   scripts/dev.sh --quiet   the same, saying less'
  program "$shop/scripts/release.sh" $'# Cuts a release: bumps the version. It never pushes.\n#\n#   scripts/release.sh 0.2.0             cut v0.2.0\n#   scripts/release.sh 0.2.0 --dry-run   change nothing'
  program "$shop/restore.sh" $'# Restores the database.\n#\n#   ./restore.sh <backup>          all of it\n#   ./restore.sh <backup> --part   some of it\n#\n# DESTRUCTIVE, overwrites the database.'
  chmod -x "$shop/restore.sh"
  mkdir -p "$shop"/{site,node_modules/other} "$shop/deep/er/still/more"
  printf '{\n  "scripts": {\n    "build": "astro build",\n    "dev": "astro dev",\n    "deploy": "wrangler deploy"\n  }\n}\n' >"$shop/site/package.json"
  touch "$shop/site/package-lock.json"
  printf '{"scripts":{"check":"astro check","precheck":"eslint","postcheck":"npm publish"}}' >"$shop/deep/package.json"
  program "$shop/.tools/a/b/deep.sh" '# Goes deep.'
  printf '{"scripts":{"hidden":"x"}}' >"$shop/node_modules/other/package.json"
  printf '{"scripts":{"film":"render"}}' >"$shop/deep/er/still/more/package.json"
  printf '## Runs the tests\ntest:\n\ttouch %s\n' "$ran" >"$shop/Makefile"
  printf '{"packageManager":"pnpm@9","scripts":{"say hi":"echo hi"}}' >"$1/It's odd/web app/package.json"
  program "$1/It's odd/web app/run me.sh" '# Goes.'
  touch "$1/Plain/notes.txt"
}

# Past has files with several versions: code.swift with another name before and lines that are not committed, `une idée.md`
# by two people, tint.png twice, tool.sh and blob.bin, film.psd kept elsewhere, never.txt that was never
# committed, and vendor that Git leaves out.
histories() {
  local past="$1/Past" n
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$past"
  git init -q -b main "$past"
  keep() {
    export GIT_AUTHOR_NAME="${3:-Me}" GIT_COMMITTER_NAME="${3:-Me}" GIT_AUTHOR_EMAIL="${3:-me}@example.com" GIT_COMMITTER_EMAIL="${3:-me}@example.com" GIT_AUTHOR_DATE="$2T10:20:00" GIT_COMMITTER_DATE="$2T10:20:00"
    git -C "$past" add -A && git -C "$past" commit -qm "$1"
  }
  { echo 'final class Door {'; for n in $(seq 40); do echo "    let a$n = $n"; done; echo '}'; } >"$past/old door.swift"
  printf '#!/bin/sh\ntouch "%s/../RAN"\n' "$1" >"$past/tool.sh" && chmod +x "$past/tool.sh"
  printf 'a\0b' >"$past/blob.bin"
  printf 'first\n' >"$past/une idée.md"
  mkdir "$past/one" "$past/two" && echo one >"$past/one/same.txt" && echo second >"$past/two/same.txt"
  printf 'version https://git-lfs.github.com/spec/v1\\noid sha256:2\\nsize 2\\n' >"$past/rows.csv"
  : >"$past/empty.txt" && printf '<plist version="1.0"><dict><key>a</key><string>b</string></dict></plist>' >"$past/kept.plist" && plutil -convert binary1 "$past/kept.plist"
  cp "$1/../Downloads/dot.png" "$past/tint.png"
  printf 'version https://git-lfs.github.com/spec/v1\noid sha256:1\nsize 2\n' >"$past/film.psd"
  keep 'feat: start' 2025-10-05
  sed -i '' 's/a20 = 20/a20 = 21/' "$past/old door.swift" && printf 'first\nsecond\n' >"$past/une idée.md"
  keep 'fix(door): count one more' 2025-11-08 sara
  git -C "$past" mv 'old door.swift' code.swift
  sips -z 60 90 "$past/tint.png" >/dev/null
  keep 'chore: a better name' 2025-11-20
  printf 'a\0c' >"$past/blob.bin" && echo 'exit 0' >>"$past/tool.sh"
  sed -i '' '/let a30/d' "$past/code.swift"
  keep 'feat: less of it' 2025-12-06
  git init -q --bare "$1/far" && git -C "$past" remote add origin "$1/far" && git -C "$past" push -q origin main~1:refs/heads/main
  git -C "$past" config remote.origin.url git@github.com:me/past.git
  echo '// more' >>"$past/code.swift"
  echo x >"$past/never.txt"
  mkdir -p "$past/vendor/lib" && echo x >"$past/vendor/lib/x.js" && echo 'vendor/' >>"$past/.git/info/exclude"
  (cd "$past" && find . -type f -exec stat -f '%N %z %m %p' {} + | sort) >"$1/../before"
}

# Projects that an app in front has open: Shop and Embers. Plain is in none.
fronts() {
  mkdir -p "$1"/Work/{Shop/{.git,src},Plain} "$1/Personal/Projects/Embers"
  echo '{}' >"$1/Personal/Projects/Embers/package.json"
  touch "$1"/Work/Shop/{readme.md,src/main.swift}
}

# Homes of projects, in Work: Atlas has files changed one after the other, scripts (one of which asks), three commits, a
# change that is not committed, a project inside and files Git leaves out. Loose has no Git, Quiet no scripts, Fresh no
# commit yet, Older is on an older commit, and Twin is another worktree of Atlas. Plain is no project.
homes() {
  local work="$1/Work" atlas="$1/Work/Atlas" n
  export GIT_AUTHOR_NAME=Me GIT_COMMITTER_NAME=Me GIT_AUTHOR_EMAIL=me@example.com GIT_COMMITTER_EMAIL=me@example.com GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$atlas"/{src,scripts,node_modules/x,out} "$work"/{Loose/notes,Quiet,Fresh,Plain}
  printf 'one\n' >"$atlas/readme.md" && echo 'let a = 1' >"$atlas/src/main.swift" && echo x >"$atlas/src/old.swift" && echo x >"$atlas/src/names.swift"
  printf '#!/bin/sh\n# Builds it.\ntouch "%s/RAN"\n' "$1" >"$atlas/scripts/dev.sh"
  printf '#!/bin/sh\n# DESTRUCTIVE, overwrites the database.\ntouch "%s/RAN"\n' "$1" >"$atlas/scripts/wipe.sh"
  chmod +x "$atlas"/scripts/*.sh
  printf 'out/\nnode_modules/\nsecret.env\n' >"$atlas/.gitignore"
  git init -q -b main "$atlas" && git -C "$atlas" add -A && git -C "$atlas" commit -qm "feat: start"
  echo two >>"$atlas/src/old.swift" && git -C "$atlas" commit -qam "fix: the second"
  echo three >>"$atlas/src/names.swift" && git -C "$atlas" commit -qam "docs: the third"
  git init -q --bare "$1/far.git" && git -C "$atlas" remote add origin "$1/far.git" && git -C "$atlas" push -qu origin main
  git -C "$atlas" reset -q --hard HEAD && echo two >>"$atlas/readme.md"
  git init -q -b main "$atlas/inner" && echo x >"$atlas/inner/theirs.swift"
  echo x >"$atlas/out/built.o" && echo x >"$atlas/node_modules/x/lib.js" && echo x >"$atlas/secret.env"
  touch -t 202601010101 "$atlas/.gitignore" "$atlas"/scripts/*.sh
  n=2
  for file in src/old.swift src/names.swift src/main.swift readme.md; do touch -t "20260${n}010101" "$atlas/$file"; n=$((n + 1)); done
  git -C "$atlas" worktree add -q "$work/Twin" -b other
  git -C "$atlas" worktree add -q --detach "$work/Older" HEAD~1
  echo '{"scripts":{"serve":"python -m http.server"}}' >"$work/Loose/package.json" && echo x >"$work/Loose/notes/idea.md"
  git init -q -b main "$work/Quiet" && echo x >"$work/Quiet/only.txt" && git -C "$work/Quiet" add -A && git -C "$work/Quiet" commit -qm "chore: only"
  git init -q -b main "$work/Fresh" && echo x >"$work/Fresh/first.txt"
  echo x >"$work/Plain/notes.txt"
}

check() {
  local name="$1" options="$2" script="$3" home
  [[ "$name" == *"$ONLY"* ]] || return 0
  shift 3
  home="$(mktemp -d /private/tmp/whippet-check-home.XXXXXX)"
  mkdir -p "$home"/{Desktop,Documents/Studies,Personal/Projects/Embers/docs}
  touch "$home"/Desktop/todo.txt "$home"/Documents/{Contract,Invoice}.pdf "$home"/Personal/Projects/Embers/{README.md,docs/design.md}
  samples "$home"/Downloads
  [[ "$name" == git-* ]] && mkdir -p "$home/Personal/far" && projects "$home/Personal/Projects"
  [[ "$name" == inside-* ]] && sayings "$home"
  [[ "$name" == grid-* || "$name" == make-* ]] && pictures "$home"
  [[ "$name" == make-* ]] && materials "$home/Documents/Making"
  [[ "$name" == make-long* ]] && head -c 150000000 /dev/urandom >"$home/Documents/Making/Trip/film.bin"
  [[ "$name" == space-* ]] && weights "$home/Work"
  [[ "$name" == script-* ]] && runnables "$home/Work"
  [[ "$name" == front-* ]] && fronts "$home"
  [[ "$name" == home-* ]] && homes "$home"
  [[ "$name" == home-in-git* ]] && git init -q -b main "$home"
  [[ "$name" == history-* || "$name" == share-commit || "$name" == share-version ]] && histories "$home/Work"
  HOMES+=("$home")
  {
    # What comes after `restart` runs in the app started again, with what the first run kept.
    if [[ "$script" == *";restart;"* ]]; then
      options="$options --keeps"
      # shellcheck disable=SC2086
      nice -n 10 perl -e 'alarm 25; exec @ARGV' "$BINARY" --check "$home" $options --script "${script%%;restart;*};wait:200" >/dev/null 2>&1
      script="${script#*;restart;}"
    fi
    # shellcheck disable=SC2086
    nice -n 10 perl -e 'alarm 25; exec @ARGV' "$BINARY" --check "$home" $options --script "$script;wait:200" >"$OUT/$name" 2>&1
    local line failed=""
    for line in "$@"; do
      if [[ "$line" == no:* ]]; then
        grep -qF -- "${line#no:}" "$OUT/$name" && failed+="    should not say: ${line#no:}"$'\n'
      else
        grep -qF -- "$line" "$OUT/$name" || failed+="    should say: $line"$'\n'
      fi
    done
    # Nothing in the project is another than before.
    if [[ "$name" == home-* ]]; then [ -e "$home/RAN" ] && failed+="    ran something"$'\n'; fi
    if [[ "$name" == history-* && "$name" != *-touches* ]]; then
      (cd "$home/Work/Past" && find . -type f -exec stat -f '%N %z %m %p' {} + | sort) | cmp -s - "$home/before" || failed+="    the project is not as it was"$'\n'
      [ -e "$home/RAN" ] && failed+="    ran something"$'\n'
    fi
    if [ -z "$failed" ]; then echo "ok    $name"; else printf 'FAIL  %s\n%s' "$name" "$failed"; fi
  } &
  # Four at a time.
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do sleep 0.05; done
}

run() {
  check walk "" "open;type:projects;key:return;type:emb;key:return;key:down;key:return;state" 'at ~/Personal/Projects/Embers' 'OPEN '
  check back "" "open;type:emb;type:/;key:back;state" 'at ~/Personal/Projects text "" highlight "Embers"'
  check typed-path "" "open;paste:~/Documents/;key:return;state" 'at ~/Documents text ""'
  check gone "" "finder;answer:Documents;type:contr;vanish:Documents/Contract.pdf;key:return;wait:200;state" 'no longer there' 'no:OPEN'
  check trash "" "open;type:contract;key:cmd-k;type:trash;key:return;key:return;wait:200;state" 'TRASH ' 'Moved Contract.pdf'
  check held-return "" "open;type:contract;key:cmd-k;type:trash;key:return;held:return;held:return;held:return;state" 'menu [' 'no:TRASH' 'no:OPEN'
  check held-return-walking "" "open;type:documents;key:return;held:return;held:return;state" 'at ~/Documents text' 'no:OPEN'
  check held-backspace "" "open;type:emb;key:return;type:x;held:back;held:back;held:back;state" 'at ~/Personal/Projects/Embers text ""'
  check escape-cancels "" "finder;type:contr;key:return;key:esc;answer:Documents;wait:300;state" 'STATE closed' 'no:OPEN'
  check keys-before-finder "" "finder;key:down;key:return;answer:Documents;wait:300" 'Documents/Contract.pdf'
  check finder-fails "" "finder;type:contr;key:return;no-answer;wait:300;state" 'STATE open' 'did not answer' 'no:OPEN'
  check late-finder "" "finder;key:esc;finder;late-answer:Documents;answer:Desktop;state;key:cmd-return" 'at ~/Desktop' 'window 7'
  check menu-keeps-keys "" "open;type:contract;key:cmd-k;key:left;key:esc;state" 'selection {8, 0}'
  check menu-keeps-item "" "open;type:contr;key:cmd-k;vanish:Documents/Contract.pdf;wait:2500;key:cmd-c;wait:200;state" 'Contract.pdf is no longer there' 'no:COPY'
  check no-access "--no-access" "open;type:taxes;state" 'Full Disk Access' '"Open System Settings"'
  check erased "" "erase;open;type:contract;state" 'was deleted' '["Open Settings"]'
  check welcome-settings "" "welcome;wait:300;press:Change Keys;wait:300;press:Not now;close-settings;wait:200;open;wait:200;state" 'PRESS Change Keys found' 'PRESS Not now not found' 'STATE open'
  check welcome-closes "" "welcome;wait:300;press:Not now;wait:300;press:Not now;open;wait:200;state" 'PRESS Not now found' 'STATE open'
  check after-settings "" "settings;wait:300;close-settings;wait:300;open;wait:200;state" 'STATE open'
  check select-all "" "open;type:emb;key:return;key:cmd-a;state" 'text "~/Personal/Projects/Embers"' 'selection {0, 26}'
  check select-all-control "" "open;type:emb;key:return;key:ctrl-a;state" 'selection {0, 26}'
  check select-all-twice "" "open;type:emb;key:return;type:des;key:cmd-a;state;key:cmd-a;wait:100;state" 'text "des"' 'selection {0, 3}' 'text "~/Personal/Projects/Embers/des"' 'selection {0, 30}'
  check select-all-start "" "open;type:emb;key:cmd-a;state" 'selection {0, 3}' 'at start text "emb"'
  check select-all-delete "" "open;type:emb;key:return;key:cmd-a;key:back;state" 'at start text ""'
  check select-all-type "" "open;type:emb;key:return;key:cmd-a;type:contr;state" 'at start text "contr" highlight "Contract.pdf"'
  check reopen-folder "" "open;type:projects;key:return;key:down;key:esc;open;state" 'at ~/Personal/Projects text "" highlight'
  check reopen-highlight "" "open;type:documents;key:return;key:down;key:down;key:esc;open;state" 'at ~/Documents text "" highlight "Invoice.pdf"'
  check reopen-text "" "open;type:contr;key:esc;open;wait:100;state;type:emb;state" 'text "contr"' 'selection {0, 5}' 'text "emb"'
  check reopen-after-opening "" "open;type:documents;key:return;key:down;key:return;wait:200;open;state" 'OPEN ' 'at ~/Documents text "" highlight "Contract.pdf"'
  check reopen-gone "" "open;type:studies;key:return;key:esc;vanish:Documents/Studies;open;wait:200;state;key:return;wait:100;state" 'empty "Studies is no longer here"' 'choice "Go to Documents"' 'at ~/Documents text "" highlight "Contract.pdf"'
  check reopen-over-finder "" "open;type:projects;key:return;key:esc;finder;answer:Documents;state" 'at ~/Documents text ""'
  local embers="open;type:emb;key:return"
  check new-create "" "$embers;type:new notes.md;state;key:return;state;key:return;wait:200" 'highlight "Create notes.md"' 'MAKE ' 'Embers text "" highlight "notes.md"' 'Created notes.md.' 'OPEN '
  check new-taken "" "$embers;type:new readme.md;state;key:return;wait:200" 'highlight "README.md"' 'no:MAKE' 'OPEN '
  check new-twice "" "$embers;type:new a.txt;key:return;held:return;held:return;wait:200;state" 'highlight "a.txt"' 'no:OPEN'
  check new-taken-meanwhile "" "$embers;type:new docs2.md;put:Personal/Projects/Embers/docs2.md;key:return;wait:200;state;read:Personal/Projects/Embers/docs2.md" 'already there' 'READ kept'
  check new-kinds "" "template:Letter.docx;$embers;type:new;state;key:down;key:return;state;type:plan;state;key:return;state" '"Text file", "Markdown file", "Letter"' 'text "new untitled.md" highlight "Create untitled.md"' 'selection {4, 8}' 'text "new plan.md"' 'Created plan.md.'
  check new-template "" "template:Letter.md;$embers;type:new;key:down;key:down;key:return;type:hello;state;key:return;wait:100;read:Personal/Projects/Embers/hello.md" 'text "new hello.md" highlight "Create hello.md"' 'FROM Letter' 'READ from Letter.md'
  check new-search "" "$embers;type:new york;state;key:return;state" 'highlight "Text file"' 'text "new york.txt"' 'no:MAKE'
  check new-start "" "open;type:new a.md;state;key:return" 'Go into a folder first' 'no:MAKE'
  check new-no-actions "" "$embers;type:new a.md;key:cmd-k;key:cmd-c;key:cmd-return;key:cmd-y;state" 'no:menu [' 'no:COPY' 'no:FINDER' 'STATE open'
  check new-item "" "$embers;type:./new a.md;state" 'no:Create a.md'
  check claude "" "$embers;type:claude;state;key:return;wait:200;state" 'highlight "Run claude in Warp"' 'RUN claude /' 'STATE closed'
  check claude-file "" "open;type:contr;key:cmd-k;type:claude;key:return;wait:200" 'RUN claude /' 'Contract.pdf'
  check size "" "$embers;key:cmd-k;type:size;key:return;wait:300;state" 'notice docs: ' ', 1 file'
  check size-stops "" "$embers;key:cmd-k;type:size;key:return;wait:200;key:down;state;key:esc;open;state" 'no:notice'
  check reopen-copy "" "open;type:contr;key:esc;open;wait:100;key:cmd-c;wait:100;state" 'COPY text(' 'Copied ~/Documents/Contract.pdf'
  check reopen-copy-down "" "open;type:documents;key:return;type:n;key:esc;open;wait:100;key:down;key:cmd-c;wait:100" 'COPY text('
  check select-all-held "" "$embers;type:des;key:cmd-a;held:cmd-a;held:cmd-a;state" 'text "des"' 'selection {0, 3}'
  check select-all-finder "" "finder;key:ctrl-a;answer:Documents;wait:100;state" 'text "~/Documents"' 'selection {0, 11}'
  check new-no-ending "" "template:Makefile;$embers;type:new;key:down;key:down;key:return;state;key:return;wait:100;read:Personal/Projects/Embers/Makefile" 'text "new Makefile" highlight "Create Makefile"' 'FROM Makefile' 'READ from Makefile'
  check new-reopen "" "template:Letter.md;$embers;type:new;key:down;key:down;key:return;type:plan;key:esc;open;wait:100;key:return;wait:100" 'FROM Letter'
  check remove-command "" "settings;wait:300;press:Remove warp;wait:200;press:Remove warp;close-settings;wait:200;$embers;type:warp;state" 'PRESS Remove warp found' 'PRESS Remove warp not found' 'no:Open in Warp' 'STATE open'
  # A right-click in Finder. The first four open no window.
  check right-click-new "" "template:Letter.docx;finder-menu:Documents;finder-choose:New file/Text file;finder-choose:New file/Text file;finder-menu:Documents;finder-choose:New file/Text file;finder-menu:Documents;finder-choose:New file/Letter" 'FINDER MENU New file ["Text file", "Markdown file", "Letter"] Open in ["Warp"' 'Copy path ["Plain", "For the shell"]' 'SELECT ' 'Documents/untitled.txt' 'Documents/untitled 2.txt' 'no:untitled 3.txt' 'untitled.docx FROM Letter'
  check right-click-in-folder "" "finder-menu:Personal/Projects|Personal/Projects/Embers;finder-choose:New file/Markdown file;finder-menu:Personal/Projects|Personal/Projects/Embers;finder-choose:Open in/Warp" 'New file in Embers' 'Projects/Embers/untitled.md' 'RUN warp /'
  check right-click-several "" "finder-menu:Documents|Documents/Contract.pdf|Documents/Studies;finder-choose:Copy path/Plain" 'Contract.pdf' 'Documents/Studies")' 'no:"Warp"'
  check right-click-not-a-folder "" "finder-menu:Documents/Contract.pdf" 'FINDER MENU nothing'
  check right-click-trash "" "finder-menu:.Trash" 'FINDER MENU nothing'
  check gone-after-right-click "" "finder-menu:Personal/Projects|Personal/Projects/Embers;vanish:Personal/Projects/Embers;finder-choose:New file/Text file;state" 'no longer there' 'no:SELECT'
  local two="open;type:contract;key:return;open;key:cmd-a;type:emb;key:cmd-return;wait:200"
  check menubar "" "$two;menubar:Documents;wait:200;menubar-state;menubar-press:copy;menubar-press:warp;wait:100;menubar-state" 'MENUBAR open finder folder(' 'recent ["Embers", "Contract.pdf"]' 'COPY text(' 'RUN warp /' 'MENUBAR closed'
  check menubar-pinned "" "open;type:documents;key:cmd-return;wait:200;menubar;wait:100;menubar-state" 'MENUBAR open finder none recent ["Documents"]'
  check menubar-none "" "menubar;wait:100;menubar-state;menubar-press:open;state" 'finder none recent []' 'STATE open at start'
  check menubar-recent "" "$two;menubar;menubar-press:0;wait:100;state;menubar;menubar-press:1;wait:200" 'STATE open at ~/Personal/Projects/Embers' 'OPEN '
  check menubar-gone "" "$two;vanish:Documents/Contract.pdf;menubar;wait:200;menubar-state" 'recent ["Embers"]'

  # The preview beside the list.
  check preview-code "" "open;type:code;wait:400;preview" 'shown of "code.swift" text' '3 lines code' 'Kind Swift Source Code, Lines 3, Size'
  check preview-picture "" "open;type:dot;wait:400;preview" 'picture 1x1'
  check preview-pdf "" "open;type:pages;wait:400;preview" 'pdf 2 facts' 'Pages 2,'
  check preview-folder "" "open;type:documents;wait:400;preview" 'folder ["Studies", "Contract.pdf", "Invoice.pdf"] of 3' 'Holds 3 items'
  check preview-step-in "" "open;type:long;wait:400;key:right;wait:100;preview;key:space;wait:100;preview;key:left;preview;type:x;state" 'focused' 'focused scrolled' 'text "longx"'
  check preview-type-back "" "open;type:long;wait:400;key:right;wait:100;type:er;state;preview" 'text "longer"' 'no:focused'
  check preview-numbers "" "open;type:long;wait:600;preview;key:right;wait:300;preview;key:left;key:cmd-a;type:dot;wait:400;key:cmd-a;type:long;wait:600;preview" 'TEXT beside its numbers, all of its width' 'no:under its numbers' 'no:cut off'
  check preview-numbers-few "" "say:Documents/few.csv|one,two;open;paste:~/Documents/few;wait:700;preview" 'TEXT beside its numbers, all of its width'
  check preview-none-side "" "$embers;type:new plan.md;wait:500;preview;key:cmd-a;type:claude;wait:500;preview" 'LIST at the side' 'no:from the side'
  check preview-hide "" "open;type:long;wait:400;key:cmd-y;preview;key:cmd-y;wait:400;preview" 'PREVIEW hidden of "" nothing' 'PREVIEW shown of "long.txt" text'
  check preview-given-back "" "open;type:long;wait:400;key:esc;preview" 'of "" nothing'
  check preview-changes "" "open;type:long;wait:400;key:cmd-a;type:dot;wait:1200;preview" 'of "dot.png" picture' 'no:text'

  # Order and filters.
  check newest-downloads "" "open;paste:~/Downloads;key:return;sections;key:cmd-d;sections" 'SECTION Today 5 items' 'DATES []'
  check newest-remembered "" "open;paste:~/Documents;key:return;key:cmd-d;key:esc;open;wait:100;sections" 'SECTION Today 3 items'
  check arrived "" "open;wait:300;sections" 'SECTION Just arrived' 'SECTION Pinned 4 items'
  check filter-ending "" "open;type:.pdf;wait:100;sections;state" 'filters 1' '"Contract.pdf"' '"Invoice.pdf"' '"pages.pdf"' 'no:todo.txt'
  check filter-words "" "open;type:folder doc today;wait:100;sections;state" 'filters 2' '"Documents"' '"docs"'
  check filter-only-name "" "open;type:today;wait:100;sections" 'filters 0'

  # Several files. In Documents, Studies comes before the two files.
  local docs="open;paste:~/Documents;key:return"
  check mark "" "$docs;key:down;key:shift-down;key:shift-down;state;key:cmd-c;key:shift-cmd-c;key:esc;state" 'marked ["Contract.pdf", "Invoice.pdf"]' 'Documents/Contract.pdf\n' 'COPY items([' 'STATE open'
  check mark-stays "" "$docs;key:down;key:shift-down;key:cmd-up;type:todo;key:shift-down;state" 'marked ["Contract.pdf", "todo.txt"]'
  check mark-off "" "$docs;key:down;key:shift-down;key:up;key:shift-down;state" 'no:marked'
  check mark-open "" "$docs;key:down;key:shift-down;key:shift-down;key:return;wait:200;state" 'Documents/Contract.pdf' 'Documents/Invoice.pdf' 'STATE closed'
  check mark-menu "" "$docs;key:down;key:shift-down;key:shift-down;key:cmd-k;state" '"Open 2 items"' '"Copy paths"' '"Move to Trash"' 'no:"Rename"' 'no:"Quick Look"'
  check mark-trash "" "$docs;key:down;key:shift-down;key:shift-down;key:cmd-k;type:trash;key:return;state;key:return;wait:300;state" 'Documents/Contract.pdf' 'Documents/Invoice.pdf' 'Moved 2 items to the Trash.' 'rows ["Studies"]'
  check mark-preview "" "$docs;key:down;key:shift-down;key:shift-down;key:up;wait:200;preview" 'several ["Contract.pdf", "Invoice.pdf"]'
  check large "" "$docs;key:down;key:shift-cmd-y;wait:300;state;key:down;wait:300;state;key:esc;state" 'large Contract.pdf' 'large Invoice.pdf' 'STATE open'
  # Rows are 38 points high, the first from 66.
  check mark-clicks "" "$docs;wait:400;cmd-click:100,85;point:2;shift-click:100,161;state;cmd-click:100,123;state" 'marked ["Studies", "Contract.pdf", "Invoice.pdf"]' 'marked ["Studies", "Invoice.pdf"]' 'no:OPEN'
  check mark-held-at-end "" "$docs;key:down;key:shift-down;held:shift-down;held:shift-down;held:shift-down;held:shift-down;state" 'marked ["Contract.pdf", "Invoice.pdf"]'
  check preview-pointed-away "" "open;paste:~/Downloads;key:return;key:down;key:right;wait:100;wait:400;key:right;wait:100;preview;point:2;wait:400;type:lon;state" 'focused' 'at ~/Downloads text "lon"'
  check preview-menu "" "open;type:long;wait:400;key:right;wait:100;key:cmd-k;key:down;state;key:esc;state" 'menu [' 'text "long"'
  local many="" ; for number in 1 2 3 4 5 6 7 8; do many+="put:Desktop/f$number;"; done
  local down="" ; for number in 1 2 3 4 5 6 7 8 9 10 11; do down+="key:shift-down;"; done
  check mark-many "" "${many}put:Desktop/f9;put:Desktop/g1;open;paste:~/Desktop;key:return;${down}key:return;wait:100;state;key:return;wait:200;state" 'Open 11 items? Press Return again.' 'STATE closed' 'Desktop/g1'
  check mark-many-changed "" "${many}put:Desktop/f9;put:Desktop/g1;open;paste:~/Desktop;key:return;${down}key:return;key:up;key:return;wait:200;state" 'STATE open' 'no:OPEN'

  # Rename, move, copy and undo.
  local contract="put:Documents/Contract.pdf;open;type:contr"
  check rename "" "$contract;key:cmd-r;wait:100;state;type:Offer;key:return;wait:1500;state;read:Documents/Offer.pdf" 'renaming Contract.pdf' 'selection {0, 8}' 'Renamed to Offer.pdf.' 'highlight "Offer.pdf"' 'READ kept'
  check rename-taken "" "$contract;key:cmd-r;wait:100;type:Invoice;key:return;wait:200;state;key:esc;wait:100;state;read:Documents/Contract.pdf" 'Invoice.pdf is already there.' 'STATE open at start text "contr" highlight "Contract.pdf"' 'READ kept'
  check rename-letters-only "" "$docs;key:down;key:cmd-r;wait:100;type:contract;key:return;wait:200;state" '"contract.pdf"' 'no:already there'
  check rename-undo "" "$docs;key:down;key:cmd-r;wait:100;type:Offer;key:return;wait:200;key:cmd-z;wait:200;state" 'Named Contract.pdf again.' 'highlight "Contract.pdf"'
  check rename-closed "" "$contract;key:cmd-r;wait:100;type:Offer;key:esc;key:esc;open;wait:100;state" 'no:renaming' 'highlight "Contract.pdf"' 'no:RENAME'
  check move "" "$contract;key:cmd-m;wait:100;state;type:emb;state;key:return;wait:300;state;read:Personal/Projects/Embers/Contract.pdf" 'choosing Move Contract.pdf to' 'highlight "Embers"' 'at start text "contr"' 'Moved Contract.pdf to Embers.' 'READ kept'
  check move-inside "" "$contract;key:cmd-m;type:emb;key:tab;wait:100;state;key:down;state;key:return;wait:300;state" 'rows ["docs"]' 'on the folder itself' 'highlight "docs"' 'Moved Contract.pdf to docs.'
  check move-looked-into "" "$contract;key:cmd-m;type:emb;key:tab;wait:100;key:return;wait:300;state" 'Moved Contract.pdf to Embers.'
  check move-escape "" "$docs;key:down;key:cmd-m;type:emb;key:esc;wait:100;state" 'at ~/Documents text "" highlight "Contract.pdf"' 'no:MOVE TO'
  check move-taken "" "$contract;put:Personal/Projects/Embers/Contract.pdf;key:cmd-m;type:emb;key:return;wait:300;state" 'already there. Nothing was moved.'
  check move-only-folders "" "$contract;key:cmd-m;type:contr;wait:100;state" 'no:highlight "Contract.pdf"' 'choosing'
  check move-close "" "$docs;key:down;key:cmd-m;type:emb;key:cmd-z;key:cmd-r;key:cmd-k;state;key:esc;key:esc;open;wait:100;state" 'no:renaming' 'no:menu [' 'at ~/Documents'
  check move-several-undo "" "$docs;key:down;key:shift-down;key:shift-down;key:cmd-m;type:emb;key:return;wait:300;state;key:cmd-z;wait:300;state" 'Moved 2 items to Embers.' 'rows ["Studies"]' 'Put back 2 items.' 'rows ["Studies", "Contract.pdf", "Invoice.pdf"]'
  check move-stays "" "open;paste:~;key:return;key:cmd-m;state" 'macOS needs Desktop where it is.' 'no:choosing'
  check copy-to "" "$contract;key:cmd-k;type:copy to;key:return;wait:100;type:emb;key:return;wait:300;state;read:Personal/Projects/Embers/Contract.pdf;read:Documents/Contract.pdf" 'Copied Contract.pdf to Embers.' 'READ kept' 'no:READ nothing'
  check undo-text "" "open;type:contr;key:cmd-z;state" 'no:Named' 'no:Put back'

  # Renaming several at once. In Documents, Studies comes before the two files.
  local both="$docs;key:down;key:shift-down;key:shift-down" renaming
  renaming="$both;key:cmd-r;wait:200"
  check renames-key "" "$renaming;batch;key:esc;wait:200;state" 'BATCH Replace focus find' 'NEW Contract.pdf kept' 'marked ["Contract.pdf", "Invoice.pdf"]' 'no:renaming' 'no:RENAME'
  check renames-menu "" "$both;key:cmd-k;state;type:rename;key:return;wait:200;batch" '"Rename 2 items"' 'BATCH Replace'
  check renames-replace "" "$renaming;type:o;key:tab;type:0;wait:100;batch;key:return;wait:400;state;list:Documents;key:cmd-z;wait:400;state;list:Documents" 'NEW C[0]ntract.pdf was C[o]ntract.pdf' 'NEW Inv[0]ice.pdf was Inv[o]ice.pdf' '2 of 2 change' 'RENAME ALL Contract.pdf > C0ntract.pdf, Invoice.pdf > Inv0ice.pdf of 2' 'notice Renamed 2 items. | Undo' 'marked ["C0ntract.pdf", "Inv0ice.pdf"]' 'FILE C0ntract.pdf' 'UNDO RENAMES 2' 'notice Put back 2 names.' 'marked ["Contract.pdf", "Invoice.pdf"]' 'FILE Contract.pdf'
  check renames-escape "" "$renaming;type:o;key:esc;wait:200;state;key:cmd-r;wait:200;batch;key:esc;key:esc;state" 'marked ["Contract.pdf", "Invoice.pdf"]' 'at ~/Documents text ""' 'BATCH Replace focus find' 'NEW Contract.pdf kept' 'no:RENAME' 'no:marked ["C"]'
  check renames-number "" "$renaming;key:cmd-2;wait:100;batch;key:right;wait:100;batch;key:right;key:tab;type:Scan;wait:100;batch;key:return;wait:400;state" 'BATCH Number focus place' 'NEW Contract[ 1].pdf' 'NEW [1 ]Contract.pdf' 'BATCH Number focus name' 'NEW [Scan 1].pdf was [Contract].pdf' 'marked ["Scan 1.pdf", "Scan 2.pdf"]'
  check renames-date "" "$renaming;key:cmd-3;wait:600;batch;key:right;wait:100;batch;key:left;key:return;wait:400;state" 'BATCH Date focus place' 'NEW [20' 'NEW Contract[ 20' 'RENAME ALL' 'notice Renamed 2 items.'
  check renames-keyboard "" "$renaming;key:tab;batch;key:tab;batch;key:right;wait:100;batch;key:right;batch;key:left;key:left;batch" 'focus replacement' 'focus mode' 'BATCH Number focus mode' 'BATCH Date focus mode' 'BATCH Replace focus mode'
  check renames-arrows "" "$renaming;key:down;batch;key:down;key:down;key:up;batch" 'highlight 1' 'highlight 0'
  # Contract to Invoice, which has that name and keeps it.
  check renames-taken "" "$renaming;type:Contract;key:tab;type:Invoice;wait:100;batch;key:return;wait:400;state;list:Documents" 'NEW [Invoice].pdf was [Contract].pdf ! Another file here has this name' 'Another file here has this name. Nothing was renamed.' 'no:RENAME' 'FILE Contract.pdf' 'FILE Invoice.pdf'
  check renames-taken-meanwhile "" "$renaming;type:o;key:tab;type:0;put:Documents/C0NTRACT.PDF;key:return;wait:400;state;list:Documents" 'Another file here has this name. Nothing was renamed.' 'no:RENAME' 'FILE Contract.pdf' 'FILE Invoice.pdf' 'FILE C0NTRACT.PDF'
  check renames-empty "" "$renaming;type:Contract;key:return;wait:400;state" 'The name would be empty. Nothing was renamed.' 'no:RENAME'
  check renames-bad "" "$renaming;type:o;key:tab;type:/;key:return;wait:400;state" 'A name cannot have a slash or a colon (2 items).' 'no:RENAME'
  check renames-case "" "$renaming;type:Con;key:tab;type:CON;key:return;wait:400;state;list:Documents" 'FILE CONtract.pdf' 'notice Renamed 1 item. | 1 kept its name | Undo'
  # Marked the other way round, so each gets the other's name.
  local pair="put:Desktop/x 1.txt;say:Desktop/x 1.txt|one;say:Desktop/x 2.txt|two;open;paste:~/Desktop;key:return;wait:200;key:down;key:down;key:up;key:down"
  check renames-swap "" "say:Desktop/x 1.txt|one;say:Desktop/x 2.txt|two;open;paste:~/Desktop;key:return;wait:200;key:down;key:down;key:shift-down;key:up;key:shift-down;state;key:cmd-r;wait:200;key:cmd-2;wait:100;key:right;key:right;key:tab;type:x;key:return;wait:500;read:Desktop/x 1.txt;read:Desktop/x 2.txt;key:cmd-z;wait:500;read:Desktop/x 1.txt;list:Desktop" 'marked ["x 2.txt", "x 1.txt"]' 'RENAME ALL x 2.txt > x 1.txt, x 1.txt > x 2.txt of 2' 'READ two' 'READ one' 'no:.whippet'
  # A folder and what is in it, and the panel stands inside that folder.
  local nested="put:Documents/Studies/essay.txt;$docs;key:shift-down;key:up;key:tab;wait:100;key:shift-down;state"
  check renames-nested "" "$nested;key:cmd-r;wait:200;type:s;key:tab;type:5;key:return;wait:500;state;list:Documents;key:cmd-z;wait:500;state;list:Documents" 'marked ["Studies", "essay.txt"]' 'FILE 5tudie5/e55ay.txt' 'at ~/Documents/5tudie5 ' 'marked ["5tudie5", "e55ay.txt"]' 'FILE Studies/essay.txt' 'at ~/Documents/Studies '
  # One folder cannot be changed: what was renamed in the other is put back.
  local two_folders="put:Documents/Studies/essay.txt;$docs;key:down;key:shift-down;key:up;key:up;key:tab;wait:100;key:shift-down;state"
  check renames-halfway "" "$two_folders;key:cmd-r;wait:200;type:a;key:tab;type:7;freeze:Documents;key:return;wait:500;state;unlock:Documents;list:Documents" 'locked, or macOS does not allow it. Nothing was renamed.' 'FILE Contract.pdf' 'FILE Studies/essay.txt' 'no:FILE Studies/ess7y' 'no:.whippet'
  check renames-gone "" "$renaming;type:o;key:tab;type:0;vanish:Documents/Invoice.pdf;key:return;wait:400;state;list:Documents" 'It is no longer there. Nothing was renamed.' 'FILE Contract.pdf' 'no:RENAME'
  check renames-undo-taken "" "$renaming;type:o;key:tab;type:0;key:return;wait:400;say:Documents/Contract.pdf|kept;key:cmd-z;wait:400;state;read:Documents/Contract.pdf;list:Documents" 'Contract.pdf is already there. Nothing was undone.' 'READ kept' 'FILE C0ntract.pdf' 'FILE Inv0ice.pdf'
  check renames-undo-button "" "$renaming;type:o;key:tab;type:0;key:return;wait:400;state" 'notice Renamed 2 items. | Undo'
  # With the pointer: the button at the bottom, the way to do it, the button that renames, and Undo.
  check renames-clicked "" "$both;click:654,528;wait:300;batch;click:440,82;wait:200;batch;click:150,82;wait:200;type:o;key:tab;type:0;click:709,528;wait:500;state;click:283,528;wait:500;state;list:Documents" 'BATCH Replace focus find' 'BATCH Number focus place' 'RENAME ALL' 'notice Renamed 2 items. | Undo' 'UNDO RENAMES 2' 'notice Put back 2 names.' 'FILE Contract.pdf'
  check renames-pinned "" "open;type:documents;key:return;key:down;key:cmd-k;type:pin;key:return;wait:200;key:shift-down;key:shift-down;key:cmd-r;wait:200;type:o;key:tab;type:0;key:return;wait:400;key:esc;key:cmd-up;key:cmd-up;wait:300;sections;state" 'SECTION Pinned 5 items' '"C0ntract.pdf"' 'no:"Contract.pdf"'
  check renames-searched "" "open;type:contr;key:shift-down;key:back;key:back;key:back;key:back;key:back;type:invoi;wait:200;key:shift-down;state;key:cmd-r;wait:200;type:o;key:tab;type:0;key:return;wait:400;state" 'marked ["Contract.pdf", "Invoice.pdf"]' 'text "invoi"' 'marked ["C0ntract.pdf", "Inv0ice.pdf"]'
  check renames-closed "" "$renaming;key:esc;key:esc;key:esc;open;wait:200;state;batch" 'BATCH none' 'no:marked'
  check renames-must-stay "" "open;paste:~;key:return;key:shift-down;key:shift-down;key:cmd-r;wait:200;state;batch" 'to keep its name.' 'BATCH none'
  check renames-thousands "" "many:Desktop|3000;open;paste:~/Desktop;key:return;wait:1500;mark-all;wait:200;key:cmd-r;wait:800;type:item;key:tab;type:note;wait:600;batch;key:return;wait:3000;state;key:cmd-z;wait:3000;state" ' change | ' 'of 3000' 'notice Renamed 3' 'UNDO RENAMES 3000' 'notice Put back 3' 'rows ["item 1.txt"'

  # The folder shown, and the small menus.
  check folder-itself "" "$docs;key:up;wait:400;state;preview;key:return;wait:200" 'on the folder itself' 'folder ["Studies"' 'FINDER ' 'no:OPEN'
  check folder-itself-around "" "$docs;key:down;key:down;key:down;state;key:down;state" 'on the folder itself' 'highlight "Studies"'
  check folder-empty "" "$docs;key:return;wait:100;state;key:cmd-k;state;key:esc;key:cmd-up;state" 'at ~/Documents/Studies text "" highlight "Studies"' 'on the folder itself' 'menu [' 'at ~/Documents text "" highlight "Studies"'
  check folder-actions "" "$docs;menu:panel;state;key:return;wait:100;state;key:cmd-c;wait:100" 'small menu ["Actions for Documents", "Shelf", "Keep open", "Hide preview", "Settings"] highlight 0' 'menu [' 'COPY text('
  check field-cleared "" "open;paste:~/Personal/Projects/Embers;key:return;wait:300;state" 'at ~/Personal/Projects/Embers text ""' 'field "" selection'
  check menu-clicks "" "$docs;wait:400;click:60,528;wait:200;state;click:100,123;wait:200;state;click:27,31;wait:200;state" 'small menu ["Actions for Documents"' 'at ~/Documents text "" highlight "Studies"' 'at ~ text "" highlight "Documents"' 'no:OPEN'
  check path-click "" "$docs;wait:400;click:120,31;wait:200;state" 'text "~/Documents'
  check kinds "" "open;menu:kinds;state;key:down;key:down;key:return;wait:200;state;key:esc;state" 'small menu ["*All types", "Folders", "Pictures"' 'only Pictures' '"dot.png"' 'STATE open at start'
  check kinds-with-text "" "open;menu:kinds;key:down;key:return;type:do;wait:100;state;key:esc;wait:100;state;key:esc;state" 'only Folders' 'highlight "Documents"' 'text "do"' 'STATE closed'
  check kinds-nothing "" "open;menu:kinds;key:down;key:down;key:down;key:down;key:down;key:return;wait:200;state" 'only Films' 'empty "No films found" "Other types are hidden." ["Show all types"]'
  check kinds-typing-goes-on "" "open;menu:kinds;type:contr;state;key:return;wait:100" 'text "contr" highlight "Contract.pdf"' 'no:small menu' 'OPEN '
  check kinds-not-when-moving "" "open;menu:kinds;key:down;key:down;key:return;wait:200;key:cmd-m;wait:100;state" 'choosing Move dot.png to' 'no:only Pictures'
  check kinds-back-from-move "" "open;menu:kinds;key:down;key:down;key:return;wait:200;put:Documents/a.png;key:down;key:cmd-m;wait:100;state;key:esc;wait:200;state" 'choosing' 'only Pictures' 'highlight "dot.png"'
  check kinds-named "" "open;menu:kinds;key:down;key:down;key:return;type:new pages;wait:100;state" 'only Pictures' 'no:pages.pdf'
  check move-no-folders "" "$contract;key:cmd-m;type:studies;key:tab;wait:100;state;key:return;wait:300;state" 'empty "No folders in Studies" "It is empty." ["Move Contract.pdf here", "Back to Documents"]' 'Moved Contract.pdf to Studies.'
  check order "" "open;paste:~/Downloads;key:return;menu:order;state;key:up;key:return;wait:100;sections" 'small menu ["By name", "*Newest first", "Largest first"] highlight 1' 'DATES []'

  # Nothing to list.
  local studies="open;paste:~/Documents/Studies;key:return"
  check empty-search "" "open;type:invoice 2027;state;key:down;state;key:return;wait:100;state" 'empty "“invoice 2027”" "No file or folder has this in its name." ["Search in Finder", "Look for “invoice” only"] choice "Search in Finder"' 'choice "Look for “invoice” only"' 'text "invoice" highlight "Invoice.pdf"' 'no:FIND'
  check empty-to-finder "" "open;type:zzqq .pdf;key:return;wait:100;state" 'FIND zzqq' 'STATE closed'
  check empty-other-keyboard "" "open;paste:حقختثذفس;wait:100;state;sections;key:return;wait:100;state" 'highlight "Projects"' 'SECTION Same keys in English: projects' 'at ~/Personal/Projects text ""'
  check empty-kind "" "open;menu:kinds;key:down;key:down;key:down;key:down;key:down;key:return;type:contr;wait:100;state;key:return;wait:100;state" 'empty "No films named “contr”" "1 other thing has this name."' 'text "contr" highlight "Contract.pdf"'
  check empty-folder "" "$studies;wait:100;state;key:return;state;type:plan;key:return;key:return;wait:200;state" 'empty "Studies is empty" "Made on' '["New file", "Open in Finder"] choice "New file"' 'field "new " selection {4, 0}' 'highlight "plan.txt"'
  check empty-paste "" "put:Documents/Contract.pdf;copied:Documents/Contract.pdf|Documents/Invoice.pdf;$studies;wait:100;state;key:cmd-v;wait:400;state;read:Documents/Contract.pdf" '"Paste 2 files here"' 'COPY TO ' 'Copied 2 items to Studies.' 'at ~/Documents/Studies text "" highlight "Contract.pdf"' 'READ kept'
  check empty-paste-text "" "copied:Documents/Contract.pdf;$docs;key:cmd-v;wait:200;state" 'no:COPY TO'
  check empty-paste-row "" "copied:Documents/Contract.pdf;$studies;wait:100;key:down;key:return;wait:400;state" 'Copied Contract.pdf to Studies.'
  check empty-click "" "$studies;wait:400;click:440,356;wait:300;state" 'at ~/Documents/Studies text "new "'
  check empty-to-parent "" "$contract;key:cmd-m;type:studies;key:tab;wait:100;key:down;key:return;wait:100;state" 'choosing' 'at ~/Documents text' 'no:MOVE TO'
  check empty-marked "" "$docs;key:down;key:shift-down;key:up;key:up;key:tab;wait:100;state" 'marked ["Contract.pdf"]' 'choice ""'
  check empty-no-access "--no-access" "open;paste:~/Documents;key:return;wait:100;state;key:return;key:down;key:return;wait:100;state" 'empty "macOS keeps Documents closed"' 'ACCESS SETTINGS' 'at start text ""'
  check empty-first-start "" "open;reading:214380;state;type:contr;state;key:cmd-a;key:back;ready;state" 'files and folders read so far' 'highlight "Contract.pdf"' 'rows ["Home"'
  check empty-typed-path "" "open;paste:~/nope/x;wait:100;state;key:return;wait:100;state" 'empty "No folder “nope”" "Nothing is at ~/nope."' 'STATE open at ~ text'
  check empty-not-first "" "$docs;key:down;key:return;open;key:cmd-up;reading:500;state" 'OPEN ' 'Contract.pdf' 'no:read so far'
  check empty-paste-case "" "copied:Documents/Contract.pdf;open;paste:~/documents/studies/;key:cmd-up;wait:100;state;key:cmd-v;wait:400;state" 'empty "' 'Copied Contract.pdf to '
  check empty-paste-early "" "copied:Documents/Contract.pdf;finder;key:cmd-v;answer:Documents/Studies;wait:400;state" 'Copied Contract.pdf to Studies.' 'no:PASTE TEXT'
  check empty-paste-early-text "" "copied:Documents/Contract.pdf;finder;key:cmd-v;answer:Documents;wait:400;state" 'PASTE TEXT' 'no:COPY TO'
  check empty-paste-later "" "$studies;wait:100;copied:Documents/Contract.pdf;focus;state;copied:Documents/Contract.pdf|Documents/Invoice.pdf;key:down;key:return;wait:300;state;key:return;wait:400;state" '"Paste 1 file here"' '"Paste 2 files here", "Open in Finder"] choice "Paste 2 files here"' 'Copied 2 items to Studies.'

  # What was copied, as a new file. The clipboard is a made-up one; `READ CLIPBOARD` marks when its contents are read.
  local st="~/Documents/Studies"
  check paste-offer "" "copied-text:Milk and eggs;$studies;wait:700;state" '"New file", "Paste text as a file", "Open in Finder"' 'no:READ CLIPBOARD' 'no:PASTE INTO' 'no:button'
  check paste-button "" "copied-text:Milk and eggs;$docs;wait:100;state" 'button Paste text as a file' 'no:READ CLIPBOARD'
  check paste-later "" "$docs;wait:100;state;copied-picture:png;wait:900;state" 'button Paste picture as a file' 'no:READ CLIPBOARD'
  check paste-button-once "" "copied-text:Milk and eggs;$docs;key:shift-cmd-v;wait:600;key:esc;wait:200;state" 'highlight "Milk and eggs.txt"' 'no:button Paste'
  check paste-button-elsewhere "" "copied-text:Milk and eggs;$docs;key:shift-cmd-v;wait:600;key:esc;key:cmd-z;wait:400;paste:~/;key:return;wait:400;state" 'button Paste text as a file'
  check paste-button-next "" "copied-text:Milk;$docs;key:shift-cmd-v;wait:600;key:esc;copied-text:Eggs;wait:900;state" 'button Paste text as a file'
  check paste-ours "" "copied-ours:~/Documents;$docs;wait:100;state;key:shift-cmd-v;wait:600;state" 'no:button Paste' 'PASTE INTO '
  check paste-picture "" "copied-picture:png;$docs;key:cmd-v;wait:600;state;list:Documents" 'READ CLIPBOARD public.png' 'renaming Picture 2026-12-28 at 14.03.png' 'notice Made Picture 2026-12-28 at 14.03.png' '| Undo' 'FILE Picture 2026-12-28 at 14.03.png'
  check paste-twice "" "copied-picture:jpeg;$docs;key:cmd-v;wait:600;key:esc;key:cmd-v;wait:600;state" 'renaming Picture 2026-12-28 at 14.03 2.jpg'
  check paste-tiff "" "copied-picture:tiff;$docs;key:cmd-v;wait:600;state" 'READ CLIPBOARD public.tiff' 'renaming Picture 2026-12-28 at 14.03.png'
  check paste-undo "" "copied-picture:gif;$docs;key:cmd-v;wait:600;key:cmd-z;wait:400;state;list:Documents" 'TRASH ' 'Moved Picture 2026-12-28 at 14.03.gif to the Trash.' 'no:FILE Picture'
  check paste-rename "" "copied-text:Dear landlord;$docs;key:shift-cmd-v;wait:600;type:Letter;key:return;wait:400;state;read:Documents/Letter.txt;key:cmd-z;wait:400;list:Documents" 'READ Dear landlord' 'TRASH ' 'no:FILE Letter.txt'
  check paste-field "" "copied-text:Contract;$docs;key:cmd-v;wait:400;state" 'PASTE TEXT' 'text "Contract" highlight' 'no:PASTE INTO' 'no:READ CLIPBOARD'
  check paste-field-words "" "copied-picture:both;$docs;key:cmd-v;wait:400;state" 'PASTE TEXT' 'text "seen"' 'no:PASTE INTO'
  check paste-field-picture "" "copied-picture:png;$docs;type:contr;key:cmd-v;wait:600;state" 'PASTE INTO ' 'renaming Picture'
  check paste-text "" "copied-text:Shopping / list\nmilk;$studies;wait:100;key:shift-cmd-v;wait:600;state" 'READ CLIPBOARD text' 'renaming Shopping list.txt'
  check paste-link "" "copied-link:https://example.com/guide;$docs;wait:100;state;key:shift-cmd-v;wait:600;state" 'button Paste the link as a file' 'renaming example.com guide.webloc'
  check paste-link-plain "" "copied-text:https://example.com/guide;$docs;wait:900;state" 'button Paste the link as a file' 'no:READ CLIPBOARD'
  check paste-json "" "copied-text:{\"name\": \"Whippet\"};$docs;key:shift-cmd-v;wait:600;state" 'renaming name Whippet.json'
  check paste-spaces "" "copied-text:   ;$docs;key:shift-cmd-v;wait:600;state;list:Documents" 'only spaces. Nothing was made.' 'no:FILE Text'
  check paste-nothing "" "copied-nothing;$docs;key:shift-cmd-v;wait:200;state" 'Nothing copied can become a file.' 'no:button'
  check paste-secret "" "copied-secret:hunter2;$docs;wait:100;state;key:shift-cmd-v;wait:400;state" 'marked private' 'no:button' 'no:READ CLIPBOARD' 'no:PASTE INTO'
  check paste-secret-empty "" "copied-secret:hunter2;$studies;wait:100;state" '["New file", "Open in Finder"]'
  check paste-huge "" "copied-picture:huge;$docs;key:cmd-v;wait:900;state;list:Documents" 'over 200 MB' 'no:FILE Picture'
  check paste-start "" "copied-picture:png;open;wait:100;state;key:shift-cmd-v;wait:100;state;key:cmd-v;wait:100;state" 'Go into a folder to paste there.' 'no:button' 'no:PASTE INTO' 'no:READ CLIPBOARD'
  check paste-files "" "copied:Documents/Contract.pdf;$docs;key:shift-cmd-v;wait:200;state" 'only pasted into an empty folder' 'no:button' 'no:COPY TO'
  check paste-files-empty "" "copied:Documents/Contract.pdf;$studies;wait:100;key:shift-cmd-v;wait:400;state" 'COPY TO ' 'Copied Contract.pdf to Studies.'
  check paste-menu "" "copied-picture:png;$docs;key:up;key:cmd-k;type:paste;state;key:return;wait:600;state" 'PASTE INTO ' 'renaming Picture'
  check paste-menu-folder "" "copied-text:Notes;$docs;type:stud;wait:200;key:cmd-k;type:paste;key:return;wait:600;state" 'PASTE INTO ' "at $st " 'renaming Notes.txt'
  check paste-menu-file "" "copied-text:Notes;$docs;type:contr;wait:200;key:cmd-k;type:paste;key:return;wait:600;state" 'PASTE INTO ' 'renaming Notes.txt'
  check paste-menu-start "" "copied-text:Notes;open;type:contr;wait:200;key:cmd-k;type:paste;state" 'no:Paste text as a file'
  check paste-empty "" "copied-picture:png;$studies;wait:100;state;key:down;key:return;wait:600;state" '"New file", "Paste picture as a file", "Open in Finder"' 'renaming Picture'
  check paste-empty-keys "" "copied-picture:png;$studies;wait:100;key:cmd-v;wait:600;state" 'renaming Picture'
  check paste-frozen "" "copied-text:Notes;$docs;freeze:Documents;key:shift-cmd-v;wait:600;state;unlock:Documents;list:Documents" 'This folder cannot be written to. Nothing was made.' 'no:FILE Notes' 'no:FILE .whippet'
  check paste-gone "" "copied-text:Notes;$studies;wait:100;vanish:Documents/Studies;key:shift-cmd-v;wait:600;state" 'This folder is no longer there.'
  check empty-locked "" "lock:Documents/Studies;$studies;wait:100;state;key:cmd-return;wait:200;state;unlock:Documents/Studies" 'empty "Studies cannot be read" "Your account on this Mac may not look into it."' 'FINDER ' 'STATE closed'
  check empty-locked-moving "" "lock:Documents/Studies;$contract;key:cmd-m;type:studies;key:tab;wait:100;state;key:return;wait:100;state;unlock:Documents/Studies" '["Back to Documents"]' 'STATE open at ~/Documents text' 'no:FINDER' 'no:STATE closed'
  check empty-asks-again "" "$(printf 'put:Desktop/%s.txt;' a b c d e f g h i j k)open;paste:~/Desktop;key:return;$(printf 'key:shift-down;%.0s' 1 2 3 4 5 6 7 8 9 10 11)type:todo zzqq;wait:100;key:return;state;choice:1;wait:100;key:return;wait:100;state" 'Press Return again' 'no:OPEN'
  check empty-kind-before-keyboard "" "put:Desktop/حقخ.txt;put:Desktop/pro.mov;wait:1500;open;menu:kinds;key:down;key:down;key:down;key:down;key:down;key:return;paste:حقخ;wait:100;state" 'empty "No films named “حقخ”" "1 other thing has this name."'
  check empty-after-move "" "open;type:contract;key:cmd-m;type:emb;key:return;wait:150;state;wait:3000;state" 'Moved Contract.pdf to Embers.' 'rows ["Contract.pdf"]'
  check empty-after-trash "" "open;type:contract;key:cmd-k;type:trash;key:return;key:return;wait:60;state" 'empty "“contract”"'
  check empty-preview-returns "" "open;type:dot;wait:400;type:zzz;wait:200;preview;key:back;key:back;key:back;wait:400;preview" 'of "" nothing' 'of "dot.png" picture'

  # Git. Nothing is ever changed in a project.
  local all="open;paste:~/Personal/Projects;key:return" embers="open;paste:~/Personal/Projects/Embers;key:return" deep="open;paste:~/Personal/Projects/Embers/docs;key:return"
  check git-rows "" "$all;wait:700;git" 'GIT here none ["Embers: 3 changed, 2 to push", "Lopper: 1 to push", "Mizzle: main"]'
  check git-project "" "$all;key:down;wait:700;preview" 'of "Embers" project ["main", "2 to push", "3 changed"]' 'COMMITS ["docs: more", "docs: more", "feat: start"]'
  check git-broken "" "$all;point:0;wait:700;preview" 'of "Broken" project ["Git cannot read it"]'
  check git-inside "" "$embers;wait:700;git" 'GIT here main ["docs: 1 changed", "code.txt: changed", "new.txt: new"]'
  check git-deeper "" "$deep;wait:700;git" 'GIT here main ["design.md: changed"]'
  check git-lines "" "$embers;wait:300;point:1;wait:500;preview;key:cmd-g;wait:300;preview;key:cmd-g;wait:300;preview" \
    'changes 5 lines "Lines 1 to 3|one|two|TWO|three" facts "Changed lines +1 −1, Last commit feat: start, When Just now, by you, Where ~/Personal/Projects/Embers"' 'of "code.txt" text 14 letters'
  check git-lines-step-in "" "$embers;wait:300;point:1;wait:500;key:right;preview;key:esc;state" 'focused' 'STATE open'
  check git-new-file "" "$embers;wait:300;type:new.t;wait:500;preview;key:cmd-g;wait:200;preview" 'of "new.txt" text' 'no:changes'
  check git-list "" "open;type:git;wait:900;sections;state;git;key:return;wait:100;state" 'SECTION Not committed 1 item' 'SECTION Not pushed 1 item' 'rows ["Embers", "Lopper"]' 'highlight "Embers"' 'at ~/Personal/Projects/Embers text ""'
  check git-list-anywhere "" "$deep;type:git;wait:900;state;key:down;key:return;wait:100;state" 'rows ["Embers", "Lopper"]' 'at ~/Personal/Projects/Lopper text'
  check git-list-at-once "" "open;type:git;wait:900;key:cmd-a;key:back;type:git;state" 'rows ["Embers", "Lopper"]'
  check git-list-first "" "open;type:git;state;wait:900;state" 'empty "Looking at your projects"' 'rows ["Embers", "Lopper"]'
  check git-list-named "" "put:Desktop/git.txt;wait:1200;open;type:git;wait:900;state;key:cmd-a;paste:./git;wait:100;state" 'rows ["Embers", "Lopper", "git.txt"]' 'rows ["git.txt"]'
  check git-again "" "$all;wait:700;git;put:Personal/Projects/Mizzle/b.txt;key:esc;open;wait:700;git" 'Mizzle: main' 'Mizzle: 1 changed'
  check git-search "" "open;type:mizzle;wait:700;git;key:cmd-a;type:embers;wait:700;git" 'GIT here none ["Mizzle: "]' 'Embers: 3 changed, 2 to push'
  check git-open-page "" "$embers;wait:700;type:readme;wait:100;key:cmd-k;type:open on;key:return;wait:300;state" 'BROWSE https://github.com/me/Embers/blob/main/README.md' 'STATE closed'
  check git-copy-page "" "$all;point:2;wait:700;key:cmd-k;type:github link;key:return;wait:300;state" 'COPY text("https://github.com/me/Lopper")' 'Copied the GitHub link to Lopper.'
  check git-page-unknown "" "open;type:design;key:cmd-k;wait:400;type:github link;key:return;wait:400;state" 'COPY text("https://github.com/me/Embers/blob/main/docs/design.md")'
  check git-not-pushed "" "$embers;wait:700;type:more;wait:100;key:cmd-k;type:open on;key:return;wait:300;state" 'more.txt is not on GitHub yet.' 'no:BROWSE'
  check git-copy-branch "" "$embers;wait:700;key:cmd-k;type:branch;key:return;wait:100;state" 'COPY text("main")' 'Copied main'
  check git-menu "" "$embers;wait:700;type:new.txt;wait:100;key:cmd-k;state;key:esc;key:esc;open;paste:~/Desktop;key:return;wait:400;key:cmd-k;state" '"Copy branch name"' 'no:"Open on GitHub"'
  check git-after-making "" "$embers;wait:700;git;type:new z.txt;key:return;wait:700;git" 'z.txt: new'
  check git-after-renaming "" "$embers;wait:700;point:1;key:cmd-r;key:cmd-a;paste:other.txt;key:return;wait:700;git" 'other.txt: new'
  check git-no-longer "" "$all;wait:700;git;vanish:Personal/Projects/Lopper/.git;key:esc;open;wait:700;git" 'Lopper: 1 to push' '["Embers: 3 changed, 2 to push", "Mizzle: main"]'
  check git-quick-steps "" "$embers;point:1;point:2;wait:900;preview;point:1;wait:700;preview" 'of "more.txt" text' 'changes 5 lines'
  check git-no-access "--no-access" "open;paste:~/Documents;key:return;wait:400;git" 'GIT here none []'

  # Inside files: below the names, or alone after Command-F.
  local late="open;type:late fee;wait:500" only="open;type:late fee;key:cmd-f;wait:300" fee="open;type:~/Personal/Projects/Embers;key:return"
  check inside-below-names "--inside" "$late;state;sections" 'rows ["late fee list.md", "flat.md", "fee.swift", "essay.txt", "All 4 files"]' 'highlight "late fee list.md"' 'SECTION Inside files' 'SAYS flat.md line 3 2 times "Is the late fee due?" marks ["late fee"]' 'no:passwords' 'no:theirs'
  check inside-off-at-first "" "$late;state" 'rows ["late fee list.md"]'
  check inside-when-no-name "--inside" "open;type:lateFee;wait:600;state" 'highlight "fee.swift"' 'line 4 1 times' 'no:empty'
  check inside-stays-while-typing "--inside" "open;type:late;wait:900;type: fe;state" 'SAYS flat.md line 3' 'marks ["late fe"]'
  check inside-keeps-highlight "--inside" "open;type:late;wait:500;key:down;key:down;type: f;wait:500;key:down;wait:300;state" 'highlight "flat.md"'
  check inside-only "--inside" "$only;state;sections" 'only inside files' 'rows ["flat.md", "essay.txt", "offer.docx", "fee.swift"]' 'SECTION Documents' 'SECTION Code' 'no:late fee list'
  check inside-names-again "--inside" "$only;key:cmd-f;wait:500;state" 'rows ["late fee list.md", "flat.md"' 'no:only inside files'
  check inside-all-row "--inside" "$late;key:up;key:return;wait:300;state" 'only inside files' 'rows ["flat.md"' 'STATE open'
  check inside-open-at-line "--inside" "open;type:lateFee;key:cmd-f;wait:300;key:return;wait:200;state" 'fee.swift AT 4' 'STATE closed'
  check inside-next-place "--inside" "$only;key:up;wait:400;preview;key:cmd-g;preview;key:return;wait:200" 'Line 3' 'found 1 of 2' 'Line 5' 'found 2 of 2' 'fee.swift AT 5'
  check inside-place-before "--inside" "$only;key:up;wait:400;key:shift-cmd-g;preview;key:cmd-g;preview" 'found 2 of 2' 'found 1 of 2'
  check inside-open-plainly "--inside" "$only;key:return;wait:200;state" 'flat.md' 'no: AT ' 'STATE closed'
  check inside-office "--inside" "$only;key:down;key:down;wait:500;preview" 'of "offer.docx" text' 'found 1 of 1'
  check inside-filter "--inside" "open;type:late fee .swift;key:cmd-f;wait:300;state" 'rows ["fee.swift"]'
  check inside-kind "--inside" "$only;menu:kinds;key:down;key:down;key:down;key:down;key:return;wait:300;state" 'only Code' 'rows ["fee.swift"]'
  check inside-together "--inside" "open;paste:\"fee late\";key:cmd-f;wait:300;state;paste:fee late;wait:300;state" 'empty "No file says' 'rows ["flat.md"'
  check inside-nothing "--inside" "open;type:latte fee;key:cmd-f;wait:400;state;key:return;wait:300;state" 'empty "No file says “latte fee”"' 'Files that say “fee”' 'text "fee" highlight "flat.md"'
  check inside-too-short "--inside" "open;key:cmd-f;state;type:la;wait:200;state" 'empty "Look inside your files"' 'no:SAYS'
  check inside-first-reading "--inside" "$only;inside-reading:38;wait:300;state;key:return;wait:300;state" 'empty "38 %"' 'Show the 4 files found so far' 'rows ["flat.md"'
  check inside-turned-off "--inside" "$only;inside-off;wait:300;state;wait:300;inside-state;inside-on;wait:3000;state" 'empty "Looking inside files is off"' 'INSIDE off kept false' 'rows ["flat.md"'
  check inside-a-folder "--inside" "$fee;type:late fee;key:cmd-f;wait:400;state" 'at ~/Personal/Projects/Embers' 'rows ["fee.swift"]'
  check inside-a-folder-when-off "" "$fee;type:late fee;wait:400;state;key:cmd-f;wait:400;state" 'rows ["late fee list.md"]' 'rows ["fee.swift"]'
  check inside-a-folder-left-out "--inside" "$fee;type:vendor;key:tab;type:late fee;key:cmd-f;wait:400;state" 'rows ["theirs.go"]'
  check inside-a-folder-now "" "$fee;type:late fee;say:Personal/Projects/Embers/now.md|a late fee;key:cmd-f;wait:400;state" 'now.md'
  check inside-reopen "--inside" "$only;key:down;key:esc;state;wait:200;open;wait:300;state" 'STATE closed' 'STATE open at start text "late fee" highlight "essay.txt"' 'only inside files'
  check inside-reopen-type "--inside" "$only;key:esc;wait:200;open;wait:200;type:emb;wait:500;state" 'text "emb" highlight "Embers"' 'no:only inside files'
  check inside-reopen-names "--inside" "$late;key:down;key:down;key:esc;wait:200;open;wait:600;state" 'highlight "fee.swift"'
  check inside-follows "--inside" "$only;say:Documents/later.md|one more late fee;vanish:Documents/Studies/essay.txt;wait:5500;state" 'rows ["later.md", "flat.md", "offer.docx", "fee.swift"]'
  check inside-rename "--inside" "$only;key:cmd-r;wait:100;key:cmd-a;paste:house.md;key:return;wait:400;state;key:return;wait:200" 'rows ["house.md", "essay.txt"' 'house.md'
  check inside-rename-below-names "--inside" "$late;key:down;key:cmd-r;wait:100;key:cmd-a;paste:house.md;key:return;wait:400;state" 'rows ["late fee list.md", "house.md", "fee.swift"' 'highlight "house.md"'
  check inside-trash "--inside" "$only;key:cmd-k;type:trash;key:return;key:return;wait:500;state" 'TRASH ' 'rows ["essay.txt", "offer.docx", "fee.swift"]'
  check inside-no-words-here "--inside" "open;type:git;wait:300;state;key:cmd-a;type:new late.txt;wait:300;state;key:cmd-a;paste:~/Documents/;wait:300;state" 'no:SAYS'
  check inside-copy-text "" "open;type:dot.png;key:cmd-k;type:the text;key:return;wait:2500;state" 'No text was found in dot.png.'

  # Pictures as a grid. In Shots the folder comes first, then the twelve.
  local shots="open;paste:~/Pictures/Shots;key:return;wait:200" wide
  wide="$shots;key:cmd-y;wait:400"
  check grid-by-itself "" "$wide;grid;state" 'GRID 5 in a row' 'names ["Old", "01", "02"' 'about Old' 'highlight "Old"'
  check grid-not-here "" "open;paste:~/Pictures/Mixed;key:return;wait:200;grid;key:cmd-1;wait:200;grid" 'GRID none' 'GRID 3 in a row'
  check grid-not-at-start "" "open;grid;key:cmd-1;grid;type:shot;wait:200;grid" 'GRID none' 'no:in a row'
  check grid-remembers "" "$shots;key:cmd-2;grid;key:esc;open;grid;key:cmd-a;paste:~/Pictures/Drive;key:return;wait:200;grid" 'GRID none' 'GRID 3 in a row'
  check grid-button "" "$wide;menu:view;state;key:down;key:return;wait:100;grid;state" '["*As pictures", "As a list", "Larger", "Smaller"]' 'GRID none' 'highlight "Old"'
  check grid-sizes "" "$wide;key:cmd-minus;key:cmd-minus;grid;key:cmd-minus;key:cmd-minus;grid;key:cmd-plus;key:cmd-equals;key:cmd-plus;key:cmd-plus;key:cmd-plus;key:cmd-plus;grid" 'GRID 7 in a row without names' 'GRID 8 in a row without names' 'GRID 3 in a row'
  check grid-size-everywhere "" "$wide;key:cmd-plus;key:cmd-a;paste:~/Pictures/Drive;key:return;wait:200;grid" 'GRID 4 in a row' 'no:GRID 5'
  check grid-four-ways "" "$wide;key:right;key:down;grid;key:down;grid;key:up;key:left;grid;state" 'highlight 6 at' 'highlight 11 at' 'highlight 5 at' 'highlight "shot 05.png"'
  check grid-short-row "" "$wide;key:right;key:right;key:right;key:right;key:down;grid;key:down;grid;key:up;grid" 'highlight 9 at' 'highlight 12 at'
  check grid-folder-itself "" "$wide;key:left;state;key:right;state" 'on the folder itself' 'highlight "Old"'
  check grid-text-keeps-arrows "" "$wide;type:shot;key:alt-left;state;key:right;state" 'selection {0, 0}' 'highlight "shot 02.png"'
  check grid-rename-keeps-arrows "" "$wide;key:right;key:cmd-r;wait:100;key:left;state" 'renaming shot 01.png' 'highlight "shot 01.png"'
  check grid-rename "" "$wide;key:right;key:cmd-r;wait:100;key:cmd-a;paste:first.png;key:return;wait:400;state;grid" 'RENAME ' 'highlight "first.png"' 'GRID 5'
  check grid-rename-picture "" "$wide;key:right;key:cmd-r;wait:100;key:cmd-a;paste:first.png;key:return;wait:900;grid;key:cmd-z;wait:900;grid" 'SMALL first.png: picture 120 × 80' 'about first.png | 120 × 80' 'about shot 01.png | 120 × 80'
  check grid-new-keeps-arrows "" "$wide;type:new a.md;key:left;state" 'text "new a.md"' 'selection {7, 0}'
  check grid-typing "" "$wide;type:shot 1;wait:200;state;grid;key:return;wait:200" 'rows ["shot 10.png", "shot 11.png", "shot 12.png"' 'GRID 5' 'shot 10.png'
  check grid-marks "" "$wide;key:right;key:shift-right;key:shift-right;state;grid;key:shift-left;key:shift-left;state" 'marked ["shot 01.png", "shot 02.png", "shot 03.png"]' ' together' 'marked ["shot 01.png"]'
  check grid-marks-down "" "$wide;key:right;key:shift-down;state;key:shift-up;state" 'marked ["shot 01.png", "shot 02.png", "shot 03.png", "shot 04.png", "shot 05.png", "shot 06.png"]' 'marked ["shot 01.png"]'
  check grid-marks-forgotten "" "$wide;key:right;key:shift-right;state;key:esc;key:esc;wait:200;open;wait:200;key:shift-right;state" 'marked ["shot 01.png", "shot 02.png"]' 'marked ["shot 02.png", "shot 03.png"]'
  check grid-marks-clicked "" "$wide;cmd-click:600,120;cmd-click:430,260;state;drag:3;drag:1" 'marked ["shot 03.png", "shot 07.png"]' 'DRAG ["shot 03.png", "shot 07.png"]' 'DRAG ["shot 01.png"]'
  check grid-trash "" "$wide;key:right;key:shift-right;key:cmd-k;type:trash;key:return;key:return;wait:500;state;grid" 'TRASH ' 'rows ["Old", "shot 03.png"' 'GRID 5'
  check grid-move-undo "" "$wide;key:right;key:shift-right;key:cmd-m;wait:100;type:documents;wait:200;key:return;wait:500;state;grid;key:cmd-z;wait:500;state" 'MOVE TO ' 'rows ["Old", "shot 03.png"' 'rows ["Old", "shot 01.png", "shot 02.png"'
  check grid-open-folder "" "$wide;key:return;wait:200;state;key:back;wait:200;state;grid" 'at ~/Pictures/Shots/Old' 'at ~/Pictures/Shots text "" highlight "Old"' 'GRID 5'
  check grid-open "" "$wide;key:right;key:return;wait:200;state" 'shot 01.png' 'STATE closed'
  check grid-beside "" "$shots;key:right;wait:500;grid;preview;key:cmd-y;wait:200;grid;key:cmd-y;wait:200;grid" 'GRID 3 in a row' 'PREVIEW shown of "shot 01.png"' 'GRID 5 in a row'
  check grid-large "" "$wide;key:right;key:shift-cmd-y;wait:300;state;key:right;wait:200;state" 'large shot 01.png' 'large shot 02.png'
  check grid-made "" "$wide;wait:900;grid" 'pictures kept 13 of 13' 'SMALL shot 11.png: picture 120 × 80' 'SMALL Old: icon'
  check grid-cloud "" "open;paste:~/Pictures/Drive;key:return;wait:200;key:cmd-y;wait:700;grid" 'SMALL far cloud.png: cloud' 'about far cloud.png | Only in the cloud' 'SMALL shot 01.png: picture'
  check grid-kind "" "open;menu:kinds;key:down;key:down;key:return;type:shot;key:cmd-y;wait:400;state;grid;key:cmd-2;grid;key:esc;open;grid" 'only Pictures' 'in a row' 'GRID none'
  check grid-changed "" "$wide;wait:500;key:right;key:esc;vanish:Pictures/Shots/shot 02.png;open;wait:500;state;grid" 'rows ["Old", "shot 01.png", "shot 03.png"' 'highlight "shot 01.png"'
  check grid-reopen "" "$wide;key:right;key:down;key:esc;wait:200;open;wait:200;state;grid" 'highlight "shot 06.png"' 'GRID 5'
  check grid-words "--inside" "open;menu:kinds;key:down;key:down;key:return;type:late fee;key:cmd-f;key:cmd-y;wait:4000;state;grid" 'only inside files' '"bill.png"' '"letter.png"' 'GRID 4 in a row' 'SMALL bill.png: picture 600 × 400 framed 1' 'SMALL letter.png: picture 600 × 400 framed 1'

  # New files from what is highlighted or marked: Trip, a.jpg, b.jpg, one.pdf, pack.zip, two.pdf.
  local desk="open;paste:~/Documents/Making;key:return;wait:200" two pdfs
  two="$desk;key:down;key:shift-down;key:shift-down;key:cmd-k"
  pdfs="$desk;cmd-click:100,199;cmd-click:100,275;wait:100;key:cmd-k"
  check make-list "" "$two;state;key:esc;key:esc;key:up;key:cmd-k;state" '"Make smaller", "Convert to", "Zip", "Copy paths"'
  check make-smaller "" "$two;type:make sm;key:return;wait:1500;state;key:return;wait:900;state" 'page "Make 2 pictures smaller" ["For a message | 1600 × 1067, JPEG | ' 'now. The originals stay as they are.' 'notice 2 smaller pictures | ' ' | Undo' 'marked ["a small.jpg", "b small.jpg"]' 'highlight "b small.jpg"'
  check make-smaller-one "" "$desk;key:down;key:cmd-k;type:message;state;key:return;wait:700;state" '"Make smaller for a message | ' 'notice Made a small.jpg | ' 'highlight "a small.jpg"' 'no:marked'
  check make-convert-typed "" "$two;type:heic;state;key:return;wait:1200;state" 'page "heic" ["Convert to HEIC' 'marked ["a.heic", "b.heic"]'
  check make-one-pdf "" "$two;type:one pdf;key:return;wait:900;state" 'highlight "Pictures.pdf"' '2 pages' 'no:renaming'
  check make-page-and-back "" "$two;type:conv;key:right;wait:100;state;key:left;state;key:esc;state" 'page "Convert 2 pictures to"' 'highlight "Convert to"' 'marked ["a.jpg", "b.jpg"]'
  check make-page-typing "" "$two;type:conv;key:return;type:zip;state" 'page "zip" ["Zip"]'
  check make-undo "" "$two;type:heic;key:return;wait:1200;key:cmd-z;wait:500;state;key:cmd-z;wait:300;state" 'TRASH ' 'Moved 2 new files to the Trash.' 'rows ["Trip", "a.jpg", "b.jpg", "one.pdf"' 'no:marked ["a.jpg"'
  check make-undo-changed "" "$desk;key:down;key:cmd-k;type:heic;key:return;wait:900;put:Documents/Making/a.heic;key:cmd-z;wait:500;state" 'changed' 'Nothing was undone.' 'no:TRASH'
  check make-join "" "$pdfs;type:join;key:return;wait:500;state;key:alt-down;state;key:return;wait:900;state;key:cmd-a;paste:rent.pdf;key:return;wait:500;state;key:cmd-z;wait:500;state" 'page "Join 2 PDFs in this order" ["one.pdf | count(2)", "two.pdf | count(2)"]' 'join 4 pages' '["two.pdf | count(2)", "one.pdf | count(2)"]' 'PRODUCE join ["two.pdf", "one.pdf"]' 'renaming Joined.pdf' 'highlight "rent.pdf"' 'Moved rent.pdf to the Trash.'
  check make-zip "" "$desk;key:cmd-k;type:zip;key:return;wait:700;state;preview" 'notice Made Trip.zip | ' 'highlight "Trip.zip"'
  check make-zip-several "" "$two;type:zip;key:return;wait:700;state" 'highlight "Archive.zip"'
  check make-unzip "" "$desk;type:pack;wait:300;preview;key:cmd-k;type:unzip;key:return;wait:900;state" 'archive ["Pack", "inside.txt", "more.txt"] of 3' 'notice Unzipped into pack | 2 files' 'highlight "pack"'
  check make-unzip-damaged "" "put:Documents/Making/bad.zip;$desk;type:bad;wait:200;key:cmd-k;type:unzip;key:return;wait:700;state" 'bad.zip could not be done: it is damaged.' 'no:Undo'
  check make-from-search "" "open;type:one.pdf;wait:300;key:cmd-k;type:zip;key:return;wait:900;state" 'at ~/Documents/Making text "" highlight "one.pdf.zip"'
  check make-long-stays "" "$desk;key:cmd-k;type:zip;key:return;wait:900;state;key:down;key:cmd-k;type:zip;key:return;wait:100;state;wait:12000;state" 'work Zipping Trip' ' of 150 MB' 'The last one is not finished yet.' 'highlight "a.jpg"' 'notice Made Trip.zip'
  check make-long-closed "" "$desk;key:cmd-k;type:zip;key:return;wait:600;key:esc;wait:12000;open;wait:200;state" 'STATE open' 'notice Made Trip.zip' 'no: | Undo'
  check make-join-undo "" "$pdfs;type:join;key:return;wait:300;key:return;wait:900;key:cmd-z;wait:500;state" 'Moved Joined.pdf to the Trash.' 'no:renaming'
  check make-erase-weighs "" "$two;type:heic;wait:900;key:back;key:back;key:back;wait:900;state" 'page "h" ' 'no:Convert to HEIC | …' 'no:Convert to one PDF | …'
  check make-meanwhile-marks "" "$desk;key:down;key:cmd-k;type:heic;key:return;key:down;key:shift-down;key:shift-down;wait:900;state" 'marked ["b.jpg", "one.pdf"]' 'notice Made a.heic'
  # What takes up space.
  local work="open;paste:~/Work;key:return;wait:100;key:cmd-s;wait:400"
  check space-here "" "$work;state;preview" 'rows ["Veil", "Notes", "Aright", ".cache", "Locked", "Ideas.md"]' 'by size In here | 50 MB | in all, ' 'free on this Mac | note 1 folder could not be read' 'SIZE Veil 30 MB' 'SIZE Notes 20 MB little' 'SIZE .cache 8 MB hidden' 'SIZE Locked Not read' 'space 30 MB "but deleting it frees only 10 MB" caution ["node_modules 20 MB", "film 10 MB"]' 'Shared with Copies outside this folder'
  check space-files "" "$work;key:cmd-s;wait:300;state;preview" 'by size Largest files | 5 files over 1 MB | ' 'SIZE copy.js 20 MB little in Notes' 'SIZE tour.mov 10 MB in Veil/film' 'no:SIZE lib.js' '"but deleting it frees nothing" caution' 'Shared with 1 copy of it in Work'
  check space-builds "" "$work;key:cmd-s;key:cmd-s;wait:400;state;preview;key:cmd-s;wait:200;state" 'by size Build folders | 29 MB in 2 folders | ' 'SIZE node_modules 20 MB little in Veil by npm install' 'SIZE .build 9 MB in Aright by swift build' 'Made again by npm install' 'by size In here'
  check space-walk "" "$work;key:return;wait:300;state;key:cmd-up;wait:300;state" 'at ~/Work/Veil text "" highlight "node_modules"' 'by size In here | 30 MB' 'at ~/Work text "" highlight "Veil"'
  check space-from-build "" "$work;key:cmd-s;key:cmd-s;wait:300;key:return;wait:300;state" 'at ~/Work/Veil/node_modules' 'by size In here'
  check space-typing "" "$work;type:not;wait:200;state;key:back;key:back;key:back;wait:200;state" 'rows ["Notes"]' 'by size In here'
  check space-ends "" "$work;key:cmd-d;wait:200;state;key:cmd-d;wait:200;state;key:cmd-s;wait:200;key:esc;open;wait:200;state" 'rows ["Aright", "Locked", "Notes", "Veil", "Ideas.md"]' 'at ~/Work text ""'
  check space-menu "" "$work;menu:order;state;key:up;key:up;key:return;wait:200;state" 'small menu ["By name", "Newest first", "*Largest first"] highlight 2' 'rows ["Aright", "Locked", "Notes", "Veil", "Ideas.md"]'
  check space-from-menu "" "open;type:work;key:cmd-k;type:takes up;key:return;wait:400;state" 'at ~/Work text "" highlight "Veil"' 'by size In here'
  check space-home "" "open;key:cmd-s;wait:400;state" 'STATE open at ~ text "" highlight "Work"' 'by size In here'
  check space-start-text "" "open;type:contr;key:cmd-s;wait:200;state" 'text "contr" highlight "Contract.pdf"' 'no:by size'
  check space-no-access "--no-access" "open;key:cmd-s;wait:300;state;paste:~/Documents;key:return;key:cmd-s;wait:300;state" 'by size In here' 'Full Disk Access'
  check space-marks "" "$work;key:cmd-s;key:cmd-s;wait:300;key:shift-down;key:shift-down;key:up;wait:300;state;preview" 'marked ["node_modules", ".build"]' 'by size Build folders | 9 MB | would come free' '"would come free by deleting these 2 folders" ["Veil/node_modules 20 MB", "Aright/.build 9 MB"]' 'Veil npm install, Aright swift build'
  check space-trash "" "$work;key:down;key:down;key:cmd-k;type:trash;key:return;key:return;wait:700;state;key:cmd-z;wait:700;state" 'TRASH ' 'notice Aright in the Trash | 12 MB free once emptied | Undo' 'by size In here | 38 MB' 'notice Put back Aright.' 'by size In here | 50 MB'
  check space-trash-shared "" "$work;key:down;key:cmd-k;type:trash;key:return;key:return;wait:700;state" 'notice Notes in the Trash | Emptying it frees nothing | Undo' 'SIZE Veil 30 MB'
  check space-clicks "" "$work;click:150,86;wait:300;state;click:270,86;wait:300;state;click:100,115;wait:300;state" 'by size Largest files' 'by size Build folders' 'at ~/Work/Veil/node_modules text ""'
  check space-marked-copies "" "$work;key:shift-down;key:shift-down;key:up;wait:300;state;key:cmd-k;type:trash;key:return;key:return;wait:600;state" 'marked ["Veil", "Notes"]' '30 MB | would come free' 'notice 2 folders in the Trash | 30 MB free once emptied'
  check space-over-finder "" "finder;key:cmd-s;answer:Documents;wait:400;state" 'at ~/Documents' 'by size In here'
  check space-start-again "" "$work;key:cmd-s;wait:200;key:cmd-up;key:cmd-up;wait:200;key:cmd-s;wait:400;state" 'at ~ text' 'by size In here'
  check space-empty "" "open;paste:~/Documents/Studies;key:return;key:cmd-s;wait:300;state;key:cmd-s;wait:200;state;key:cmd-s;wait:300;state" 'by size In here' 'note No files over 1 MB in here' 'note No build folders in here'
  # Running what a project can run. Nothing is ever started: only what Warp would have been given is looked at.
  local shop="open;paste:~/Work/Shop;key:return;wait:200;key:cmd-e;wait:500"
  local past="open;paste:~/Work/Past/;key:return;wait:100" door
  door="$past;type:code.sw;wait:300;key:cmd-t;wait:600"
  all="$past;wait:300;key:cmd-t;wait:900"
  check history-part "" "$past;type:code.sw;wait:1500;preview" 'PART 4 versions ["feat: less of it, 6 December 2025", "chore: a better name, 20 November 2025"]'
  check history-part-click "" "$past;type:code.sw;wait:900;click:600,420;wait:600;state" 'history of code.swift | 4 versions' 'highlight "chore: a better name"' 'at ~/Work/Past text ""'
  check history-part-all "" "$past;type:code.sw;wait:900;click:600,452;wait:600;state" 'history of code.swift | 4 versions' 'highlight "Not committed yet"'
  check history-button "" "$past;type:code.sw;wait:900;state;click:515,32;wait:600;state;click:812,32;wait:400;state" 'offers versions' 'history of code.swift | 4 versions' 'text "code.sw" highlight "code.swift"' 'no:dimmed'
  check history-button-folder "" "$past;wait:900;state;click:515,32;wait:600;state;click:812,32;wait:400;state" 'offers versions' 'history of Past | 4 commits | since 5 October 2025' 'COMMIT Not committed yet | Today at ' 'STATE open at ~/Work/Past text "" highlight "one"' 'no:dimmed' 'no:also all of'
  check history-button-dimmed "" "$past;type:never;wait:900;state" 'offers versions, dimmed'
  check history-button-ignored "" "open;paste:~/Work/Past/vendor/;key:return;wait:900;state" 'at ~/Work/Past/vendor text' 'offers versions, dimmed'
  check history-button-ignored-file "" "open;paste:~/Work/Past/vendor/lib/;key:return;wait:900;state" 'highlight "x.js"' 'offers versions, dimmed'
  check history-button-part "" "open;paste:~/Work/Past/one/;key:return;wait:900;state" 'at ~/Work/Past/one text' 'offers versions' 'no:dimmed'
  check history-button-marks "" "$past;key:shift-down;key:shift-down;wait:300;state;key:cmd-t;wait:300;state" 'offers versions, dimmed' 'notice Only one at a time has a history to show.' 'no:history of'
  check history-button-search "" "open;type:blob.bin;wait:900;state;key:esc;open;type:contract;wait:900;state" 'highlight "blob.bin"' 'highlight "Contract.pdf"' 'offers versions' 'no:dimmed'
  check history-no-button "" "open;state;paste:~/Downloads;key:return;wait:600;state;paste:~/Work/Past/never.txt;wait:900;state" 'at ~/Downloads' 'highlight "never.txt"' 'no:offers versions'
  check history-no-part "" "$past;type:never;wait:900;preview;key:esc;state;open;paste:~/Downloads/code.swift;wait:900;preview" 'of "never.txt"' 'of "code.swift"' 'no:PART'
  check history-list "" "$door;state;preview" 'history of code.swift | 4 versions | since 5 October 2025' 'SECTION Now' 'SECTION December 2025' 'SECTION November 2025' 'SECTION October 2025' 'VERSION Not committed yet | Today at' 'VERSION feat: less of it | 6 December 2025, Me | +0 -1' 'VERSION chore: a better name | 20 November 2025, Me, renamed |' 'VERSION fix(door): count one more | 8 November 2025, sara | +1 -1' 'VERSION feat: start | 5 October 2025, Me | +42' 'version "Not committed yet" Changed today at' 'alone lines [Line 40, final class Door|    let a40 = 40|}|// more] +1 -0' 'Compared with 6 December 2025 at 10:20'
  check history-looks "" "$door;key:down;key:down;key:down;wait:300;preview;key:cmd-g;wait:300;preview;key:cmd-g;wait:300;preview;key:cmd-g;wait:300;preview" 'version "fix(door): count one more" 8 November 2025 at 10:20, sara changes lines [Line 19, final class Door|let a18 = 18|let a19 = 19|let a20 = 20|let a20 = 21|let a21 = 21|let a22 = 22] +1 -1' 'since lines [Line ' 'whole whole [final class Door {|' 'green [20] from 20' 'Lines 1 added, 1 removed, Changed with it 1 other file'
  check history-renamed "" "$door;key:down;key:down;wait:300;preview;key:down;key:cmd-c;wait:300;state" 'at 10:20, Me, renamed from old door.swift changes says [Only its name changed]' 'Name before old door.swift' 'COPY text("final class Door {\n' 'Copied the text of 8 November 2025 at 10:20.'
  check history-switch-click "" "$door;key:down;wait:300;click:800,145;wait:300;preview" 'version "feat: less of it"' 'whole whole ['
  check history-since-nothing "" "$past;type:tool;wait:200;key:cmd-t;wait:600;key:cmd-g;wait:300;preview" 'since says [Nothing has changed since then]'
  check history-find "" "$door;type:sara;wait:200;state;key:esc;wait:200;state" 'rows ["fix(door): count one more"]' '| 1 found |' 'STATE open at ~/Work/Past text "code.sw" highlight "code.swift"'
  check history-find-month "" "$door;type:november;wait:200;state" 'rows ["chore: a better name", "fix(door): count one more"]'
  check history-find-none "" "$door;type:zzz;wait:200;state;key:return;wait:100;state" 'empty "No version with “zzz”"' 'choice "Show all"' '| 4 versions |'
  check history-open "" "$door;key:down;key:down;key:down;key:return;wait:600;state;list:Versions" 'OPEN ' 'Versions/' '/old door (8 November 2025 10.20).swift' 'old door (8 November 2025 10.20).swift 444' 'STATE closed'
  check history-open-now "" "$door;key:return;wait:400" '/Work/Past/code.swift' 'OPEN ' 'no:Versions/'
  check history-open-script "" "$past;type:tool;key:cmd-t;wait:600;key:return;wait:500;list:Versions" 'EDIT ' 'tool (6 December 2025 10.20).sh WITH Zed.app' 'tool (6 December 2025 10.20).sh 444' 'no:OPEN'
  check history-save "" "$door;key:down;key:cmd-m;wait:600;state;type:docum;wait:300;key:return;wait:500;state;list:Documents" 'choosing Save code (6 December 2025 10.20).swift to' 'SAVE code (6 December 2025 10.20).swift TO ' 'Saved code (6 December 2025 10.20).swift to Documents.' 'FILE code (6 December 2025 10.20).swift 644' 'history of code.swift | 4 versions' 'highlight "feat: less of it"'
  check history-save-touches "" "$door;key:down;key:cmd-m;wait:600;key:return;wait:500;key:cmd-m;wait:600;key:return;wait:500;state;list:Work/Past" 'Saved code (6 December 2025 10.20) 2.swift to Past.' 'FILE code (6 December 2025 10.20).swift 644' 'FILE code (6 December 2025 10.20) 2.swift 644'
  check history-save-cancel "" "$door;key:down;key:cmd-m;wait:600;state;key:esc;wait:300;state;key:esc;wait:300;state" 'choosing' 'history of code.swift | 4 versions' 'STATE open at ~/Work/Past text "code.sw" highlight "code.swift"' 'no:SAVE'
  check history-menu "" "$door;key:cmd-k;state;key:esc;key:down;key:cmd-k;wait:300;state;key:esc;key:down;key:cmd-k;wait:300;state;type:github;key:return;wait:300" 'menu ["Open", "Show in Finder", "Copy path"]' 'menu ["Open this version", "Copy its text", "Save a copy to…", "History of all of Past", "Copy the commit' '"Open the commit on GitHub", "Copy the commit' 'BROWSE https://github.com/me/past/commit/'
  check history-number "" "$door;key:down;key:cmd-k;type:number;key:return;wait:200;state" 'COPY text("' 'Copied the number of the commit, '
  check history-from-menu "" "$past;type:code.sw;wait:300;key:cmd-k;wait:300;state;type:hist;key:return;wait:600;state;key:cmd-t;wait:300;state" 'menu ["Open", "Show in Finder", "History", ' 'history of code.swift' 'text "code.sw" highlight "code.swift"'
  check history-none "" "$past;type:never;wait:300;key:cmd-k;wait:300;state;key:esc;key:cmd-t;wait:600;state;key:return;wait:300;state" 'empty "No history yet" "never.txt was never committed' 'choice "Back to your files"' 'text "never" highlight "never.txt"' 'no:"History"'
  check history-no-project "" "open;type:contract;key:cmd-t;wait:500;state" 'is in no Git project' 'text "contract" highlight "Contract.pdf"' 'no:history of'
  check history-folder "" "open;paste:~/Work;key:return;wait:100;key:down;wait:900;state;preview;key:cmd-t;wait:600;state;key:esc;wait:300;state" 'offers versions' 'PART 4 commits ["feat: less of it, 6 December 2025", "chore: a better name, 20 November 2025"] with its key' 'history of Past | 4 commits' 'STATE open at ~/Work text "" highlight "Past"'
  check history-folder-early "" "$past;key:cmd-t;wait:700;state" 'history of Past | 4 commits'
  check history-folder-menu "" "$past;wait:300;key:down;key:up;wait:900;preview;key:cmd-k;wait:300;state;type:hist;key:return;wait:600;state" 'PART 1 commit [' '"Open in Finder", "History", ' 'history of one | 1 commit | since 5 October 2025' 'also all of Past' 'COMMIT feat: start | 5 October 2025 at 10:20, 1 file | +1'
  check history-folder-part "" "$past;wait:300;key:down;key:up;wait:900;click:600,365;wait:600;state" 'history of one | 1 commit'
  check history-commits "" "$all;state;key:down;wait:300;preview;key:down;key:down;wait:300;preview" 'SECTION Now' 'SECTION December 2025' 'COMMIT feat: less of it | 6 December 2025, 3 files, Me | +1 -1' 'COMMIT chore: a better name | 20 November 2025, 2 files, Me |' 'COMMIT fix(door): count one more | 8 November 2025, 2 files, sara | +2 -1' 'commit "feat: less of it" 6 December 2025 at 10:20, Me' 'code.swift in Past +0 -1' 'commit "fix(door): count one more"' 'facts "Version '
  check history-commit-files "" "$all;key:down;key:down;key:return;wait:500;state;preview;key:down;wait:300;preview;key:esc;wait:300;state;key:esc;wait:300;state" 'history of Past in "chore: a better name" | 2 files | 20 November 2025 at 10:20' 'VERSION code.swift | Past, renamed from old door.swift' 'version "code.swift" 20 November 2025 at 10:20, Me, renamed from old door.swift changes says [Only its name changed]' 'version "tint.png"' 'alone pictures ["20 November 2025, ' 'highlight "chore: a better name"' 'STATE open at ~/Work/Past text "" highlight "one"'
  check history-commit-gone "" "$all;key:end;key:down;key:down;key:down;key:down;key:return;wait:500;state;type:door;wait:200;key:cmd-g;wait:300;preview;key:cmd-k;wait:200;type:finder;state" 'history of Past in "feat: start" | 11 files' 'since says [There is no file with this name any more]'
  check history-commit-click "" "$all;click:150,210;wait:500;state;click:812,32;wait:300;state" 'history of Past in "' 'STATE open at ~/Work/Past text "" highlight "one"'
  check history-commit-file-click "" "$all;key:down;wait:300;click:600,217;wait:500;state" 'history of Past in "feat: less of it" | 3 files' 'highlight "code.swift"'
  check history-commit-open "" "$all;key:down;key:down;key:right;wait:300;key:return;wait:600;state;list:Versions" '/code (20 November 2025 10.20).swift' 'STATE closed'
  check history-commit-save "" "$all;key:down;key:right;wait:300;type:code;key:cmd-m;wait:600;type:docum;wait:300;key:return;wait:500;state;key:esc;wait:200;state" 'Saved code (6 December 2025 10.20).swift to Documents.' 'history of Past in "feat: less of it" | 1 found' 'history of Past | 4 commits'
  check history-commit-find "" "$all;type:tint;wait:200;state;key:return;wait:400;state;key:esc;wait:200;state;key:esc;wait:300;state" 'COMMIT chore: a better name | 20 November 2025, tint.png, Me' '| 2 found |' 'highlight "tint.png"' 'text "tint" highlight "chore: a better name"' 'STATE open at ~/Work/Past text "" highlight "one"'
  check history-commit-find-none "" "$all;type:zzz;wait:200;state;key:return;wait:100;state;key:down;key:return;wait:300;type:zzz;wait:200;state" 'empty "No commit with “zzz”"' '| 4 commits |' 'empty "No file with “zzz”"'
  check history-commit-menu "" "$all;key:down;key:down;key:cmd-k;wait:400;state;type:github;key:return;wait:300" 'menu ["Show its files", "Copy what it says", "Open the commit on GitHub", "Copy the commit' 'BROWSE https://github.com/me/past/commit/'
  check history-commit-copy "" "$all;key:down;key:cmd-c;wait:200;state;key:cmd-k;wait:300;type:number;key:return;wait:200;state" 'COPY text("feat: less of it")' 'Copied what the commit says.' 'Copied the number of the commit, '
  check history-pending "" "$all;preview;key:return;wait:400;state;preview;key:down;wait:300;preview;key:return;wait:300" 'commit "Not committed yet" Changed since the last commit' 'files ["code.swift in Past +1 -0", "never.txt in Past, new"] of 2 files' 'history of Past in "Not committed yet" | 2 files' 'version "code.swift" Past alone lines [' 'version "never.txt" Past, new alone lines [Line 1|x] +1 -0' 'OPEN ' '/Work/Past/never.txt'
  check history-pending-gone-touches "" "$past;type:never;key:cmd-k;type:trash;key:return;key:return;wait:700;key:cmd-a;key:delete;wait:300;key:cmd-t;wait:900;state" 'history of Past | 4 commits' 'COMMIT Not committed yet | Today at' '1 file | +1'
  check history-wider "" "$door;state;key:down;click:712,32;wait:700;state;key:cmd-t;wait:300;state" 'history of code.swift | 4 versions' 'also all of Past' 'history of Past | 4 commits' 'highlight "feat: less of it"' 'STATE open at ~/Work/Past text "code.sw" highlight "code.swift"'
  check history-wider-menu "" "$door;key:down;key:cmd-k;wait:300;type:all of;key:return;wait:700;state" 'history of Past | 4 commits' 'highlight "feat: less of it"'
  check history-all-keys "" "$past;wait:300;key:cmd-t;key:down;key:return;wait:900;state" 'history of Past in "feat: less of it"'
  check history-all-reopen "" "$all;key:down;key:return;wait:300;key:esc;key:esc;key:esc;open;wait:300;state" 'STATE open at ~/Work/Past'
  check history-all-no-access "--no-access" "$all;state" 'history of Past | 4 commits'
  check history-picture "" "$past;type:tint;key:cmd-t;wait:700;preview;key:down;wait:400;preview;key:cmd-g;wait:200;preview" 'version "chore: a better name"' 'alone pictures ["20 November 2025, ' 'alone pictures ["5 October 2025, ' '1x1", "Now, ' 'no:waiting'
  check history-accents "" "$past;type:idée;wait:800;preview;key:cmd-t;wait:600;state;preview" 'PART 2 versions' 'history of une idée.md | 2 versions' 'changes lines [Lines 1 to 2|first|second] +1 -0'
  check history-blob "" "$past;type:blob;key:cmd-t;wait:600;state;preview;key:cmd-c;wait:100;state" 'VERSION feat: less of it | 6 December 2025 at 10:20 |' 'alone no lines' 'There is no text in it to copy.'
  check history-elsewhere "" "$past;type:film;key:cmd-t;wait:600;preview;key:return;wait:300;state;list:Versions" 'alone says [Kept with Git LFS, not on this Mac]' 'kept with Git LFS and is not on this Mac' 'no:OPEN' 'no:FILE'
  check history-keys-early "" "$past;type:code.sw;wait:300;key:cmd-t;key:down;key:cmd-g;wait:900;preview" 'version "feat: less of it"' 'since lines ['
  check history-focus "" "$door;key:down;wait:300;key:right;wait:200;preview;key:left;key:down;wait:300;preview" 'version "feat: less of it"' ' focused' 'version "chore: a better name"'
  check history-leave "" "$door;key:cmd-l;wait:300;state;open;paste:~/Work/Past/;key:return;type:code.sw;wait:300;key:cmd-t;wait:500;key:cmd-e;wait:500;state" 'text "~/Work/Past' 'scripts of ' 'SCRIPT tool.sh'
  check history-reopen "" "$door;key:down;key:return;wait:500;open;wait:300;state" 'STATE open at ~/Work/Past text "code.sw" highlight "code.swift"' 'no:STATE closed'
  check history-same-names "" "$past;type:one/same;wait:200;key:cmd-t;wait:500;key:return;wait:500;open;paste:~/Work/Past/two/same.txt;wait:300;key:cmd-t;wait:500;key:return;wait:500;list:Versions" '/same (5 October 2025 10.20).txt 444 4' '/same (5 October 2025 10.20).txt 444 7'
  check history-elsewhere-text "" "$past;type:rows;wait:200;key:cmd-t;wait:500;preview;key:cmd-g;wait:300;preview;key:cmd-g;wait:300;preview" 'alone says [Kept with Git LFS, not on this Mac]' 'no:oid sha256'
  check history-empty-file "" "$past;type:empty;wait:200;key:cmd-t;wait:500;preview" 'changes says [The file was empty]'
  check history-not-lines "" "$past;type:kept;wait:200;key:cmd-t;wait:500;preview" 'says [No lines to show]' 'no:cannot read'
  check history-after-rename "" "open;type:contract;wait:300;key:cmd-r;wait:100;type:Offer;key:return;wait:900;key:cmd-t;wait:600;state;key:cmd-k;wait:200;state" 'Offer.pdf is in no Git project' 'text "contract" highlight "Offer.pdf"' '"Show in Finder"'
  check history-from-space "" "open;paste:~/Work/Past;key:return;key:cmd-s;wait:900;key:down;key:down;key:down;key:down;key:cmd-t;wait:600;state;key:esc;wait:400;key:cmd-t;wait:600;preview" 'history of ' ' version "'
  check history-no-access "--no-access" "$door;state" 'history of code.swift'
  check script-list "" "$shop;state;key:down;preview" 'at ~/Work/Shop text "" highlight "test"' '8 to run | 1 more further down | note 1 more further down, type to find them' 'SCRIPT test | Runs the tests' 'SCRIPT dev | astro dev' 'SCRIPT release.sh | Cuts a release' 'no:hidden' 'warns "It says: DESTRUCTIVE, overwrites the database."' 'Run with bash, it is not marked as a program'
  check script-run "" "$shop;type:dev.sh;key:return;wait:400;state;read:RAN" 'WARP dev.sh | cd ' '/Work/Shop | scripts/dev.sh' 'STATE closed' 'READ nothing' 'no:asks'
  check script-again "" "$shop;type:dev.sh;key:return;wait:400;open;wait:100;key:cmd-e;wait:500;state;preview;key:return;wait:300" 'SCRIPT dev.sh | scripts' 'highlight "dev.sh"' 'Last run Today at' '8 to run'
  check script-npm "" "$shop;type:site dev;wait:100;state;preview;key:return;wait:400" 'SCRIPT dev | site' '[npm run dev] [astro dev]' 'From site/package.json, line 4, Run with npm, from package-lock.json' '/Work/Shop/site | npm run dev'
  check script-make "" "$shop;type:test;key:return;wait:400;read:RAN" 'WARP test | cd ' '/Work/Shop | make test' 'READ nothing'
  check script-quotes "" "open;paste:~/Work/It's odd/web app;key:return;key:cmd-e;wait:400;state;key:cmd-c;wait:100;state;key:return;wait:400;open;wait:100;key:cmd-e;wait:300;type:run me;key:return;wait:400" "at ~/Work/It's odd/web app" 'COPY text("cd ' "It\\'\\\\\\'\\'s odd/web app" "Copied the command for say hi." "/Work/It's odd/web app | pnpm run 'say hi'" "/Work/It's odd/web app | './run me.sh'"
  check script-further "" "$shop;type:film;wait:300;state;key:return;wait:400" 'SCRIPT film | deep/er/still/more' '1 found' '/deep/er/still/more | npm run film'
  check script-none-named "" "$shop;type:zzz;wait:300;state;key:return;wait:100;state" 'empty "No script named' 'choice "Show all"' '8 to run'
  check script-words "" "$shop;type:release;key:tab;state;key:down;key:down;state;preview;key:return;wait:400" 'words for release.sh' 'WORDS 0.2.0 --dry-run | change nothing' 'text "" highlight ""' 'text "0.2.0 --dry-run"' '[scripts/release.sh 0.2.0 --dry-run] ways []' '/Work/Shop | scripts/release.sh 0.2.0 --dry-run' 'no:asks'
  check script-words-typed "" "$shop;type:dev.sh;key:tab;type:--port 1/2;state;key:esc;state;key:esc;wait:200;state" 'text "--port 1/2"' 'text "dev.sh" highlight "dev.sh"' 'STATE open at ~/Work/Shop text "" highlight "deep"' 'no:WARP'
  check script-words-before "" "$shop;type:dev.sh;key:tab;type:--quiet;key:return;wait:400;open;wait:100;key:cmd-e;wait:400;state;key:tab;state;key:esc;key:return;wait:400" 'SCRIPT dev.sh | --quiet  scripts' 'WORDS --quiet | Today' 'text "--quiet"' '| scripts/dev.sh --quiet'
  check script-secret "" "$shop;type:dev.sh;key:tab;type:--token abc123;key:return;wait:400;open;wait:100;key:cmd-e;wait:400;state;key:return;wait:100;state" '| scripts/dev.sh --token abc123' 'SCRIPT dev.sh | scripts | wants words' 'Its last words were not kept' 'words for dev.sh' 'no:WORDS --token'
  check script-needs-words "" "$shop;key:down;key:return;wait:100;state;key:return;state;key:down;key:return;wait:100;state" 'words for restore.sh' 'notice restore.sh needs to be told more' 'text "<backup>"' 'notice Fill in <backup> first.' 'field "<backup>" selection {0, 8}' 'no:WARP' 'no:asks'
  check script-asks "" "$shop;type:deploy;key:return;wait:100;state;key:esc;state;key:return;key:down;key:return;wait:200;state" 'asks "Run deploy?" Its name says it sends something out. | npm run deploy | yes' 'no:WARP' 'STATE open'
  check script-asks-yes "" "$shop;type:deploy;key:return;held:return;held:return;wait:200;state;key:return;wait:400;state" 'asks "Run deploy?"' '/Work/Shop/site | npm run deploy' 'STATE closed'
  check script-asks-words "" "$shop;key:down;key:tab;type:/b/1;key:return;wait:100;state;type:x;key:return;wait:400" 'asks "Run restore.sh?" It says it is destructive and overwrites the database. | bash restore.sh /b/1' '| bash restore.sh /b/1'
  check script-click "" "$shop;click:120,150;wait:200;state;preview" 'highlight "test"' '[make test]' 'no:WARP'
  check script-click-words "" "$shop;type:release;key:tab;wait:100;click:100,170;wait:200;state" 'text "0.2.0 --dry-run"' 'no:WARP'
  check script-menu "" "$shop;type:build;key:cmd-k;state;type:open it;key:return;wait:300" 'menu ["Run", "Add words", "Copy the command", "Open it in Zed", "Show in Finder", "Show its folder here"]' 'EDIT ' '/Work/Shop/site/package.json AT 3 WITH Zed.app'
  check script-menu-folder "" "$shop;type:build;key:cmd-k;type:folder;key:return;wait:300;state" 'at ~/Work/Shop/site text "" highlight "package.json"' 'no:scripts of'
  check script-forget "" "$shop;type:dev.sh;key:return;wait:400;open;wait:100;key:cmd-e;wait:400;key:cmd-k;type:forget;key:return;wait:200;state" 'notice Forgot that dev.sh was run.' 'highlight "test"' 'no:SCRIPT dev.sh | scripts'
  check script-from-menu "" "open;type:shop;key:cmd-k;type:run a;key:return;wait:500;state;key:cmd-e;wait:200;state" 'at ~/Work/Shop text "" highlight "test"' 'at start text "shop" highlight "Shop"'
  check script-from-list "" "open;paste:~/Work;key:return;key:down;key:down;key:cmd-e;wait:500;state;key:cmd-up;wait:200;state" 'scripts of ' 'at ~/Work/Shop' 'at ~/Work text "" highlight "Shop"'
  check script-everywhere "" "$shop;type:dev.sh;key:return;wait:400;open;paste:~/Documents;key:return;wait:100;key:cmd-e;wait:400;state;type:zz;wait:100;state;key:back;key:back;key:return;wait:400" 'at ~ text ""' 'scripts of all | 1 run before' 'SCRIPT dev.sh | Shop | Today at' 'was run' '/Work/Shop | scripts/dev.sh'
  check script-nothing "" "open;paste:~/Work/Plain;key:return;key:cmd-e;wait:400;state;key:return;wait:300" 'empty "Nothing to run in Plain"' 'choice "Open Plain in Warp"' 'RUN warp ' '/Work/Plain'
  check script-nothing-yet "" "open;key:cmd-e;wait:400;state;key:return;wait:200;state" 'empty "Nothing was run yet"' 'STATE open at start'
  check script-reopen "" "open;paste:~/Work;key:return;key:down;key:down;key:cmd-e;wait:500;type:dev.sh;key:return;wait:400;open;wait:200;state" 'STATE open at ~/Work text "" highlight "Shop"' 'no:scripts of'
  check script-kept "" "open;paste:~/Work/Shop;key:return;key:cmd-p;key:cmd-e;wait:500;key:return;wait:400;state" '| make test' 'STATE open' 'notice Started test in Warp.' 'SCRIPT test | Makefile'
  check script-kept-words "" "open;paste:~/Work/Shop;key:return;key:cmd-p;key:cmd-e;wait:500;type:dev;key:tab;key:return;wait:400;state;key:return;wait:300" 'STATE open at ~/Work/Shop text "dev" highlight "dev' 'SCRIPT dev' 'notice Started dev' 'no:WORDS'
  check script-deep "" "open;paste:~/Work/Shop/.tools/a/b;key:return;wait:200;key:cmd-e;wait:600;state" 'highlight "deep.sh"' 'SCRIPT deep.sh | Goes deep'
  check script-with-it "" "$shop;type:check;wait:100;preview;key:return;wait:100;state" '[npm run check] [eslint && astro check && npm publish]' 'asks "Run check?" Its command says it sends something out.' 'no:WARP'
  check script-button "" "open;paste:~/Work/Shop/site;key:return;wait:400;state;click:474,32;wait:500;state;key:esc;wait:200;state" 'offers scripts' 'at ~/Work/Shop text "" highlight "build"' 'SCRIPT dev | astro dev' 'at ~/Work/Shop/site text ""'
  check script-no-button "" "open;state;paste:~/Work/Plain;key:return;wait:400;state;key:cmd-k;state" 'at ~/Work/Plain' 'no:offers scripts' 'no:Run a script'
  check script-from-file "" "open;paste:~/Work/Shop/site;key:return;wait:400;key:cmd-k;state;type:run a;key:return;wait:500;state;key:esc;wait:200;state" 'menu ["Open", "Show in Finder", "Run a script"' 'at ~/Work/Shop text "" highlight "build"' 'at ~/Work/Shop/site text "" highlight "package-lock.json"'
  check script-from-found-file "" "open;type:package.json;wait:200;key:cmd-k;state;key:cmd-e;wait:500;state" '"Run a script"' 'scripts of '
  check script-gone "" "$shop;type:dev.sh;vanish:Work/Shop/scripts/dev.sh;key:return;wait:300;state" 'dev.sh is no longer there.' 'no:WARP' 'STATE open'
  check script-other-keys "" "$shop;key:cmd-r;key:cmd-m;key:shift-down;key:shift-cmd-y;key:shift-cmd-c;key:cmd-z;state;key:cmd-return;wait:300" 'scripts of ' 'no:renaming' 'no:choosing' 'no:marked' 'no:COPY' 'FINDER ' '/Work/Shop/Makefile'
  check script-to-files "" "$shop;key:cmd-l;wait:200;state" 'text "~/Work/Shop"' 'no:scripts of'
  check script-braces "" "$shop;type:dev.sh;key:tab;type:{{a}};key:return;wait:200;state" 'Warp cannot run a command that has {{ in it.' 'no:WARP'
  check script-paste-lines "" "$shop;type:dev.sh;key:tab;paste:one"$'\n'"two;wait:100;key:return;wait:300" '| scripts/dev.sh one two'
  check script-over-finder "" "finder;key:cmd-e;answer:Work/Shop;wait:600;state" 'at ~/Work/Shop' 'scripts of '
  check script-typed-meanwhile "" "open;paste:~/Work;key:return;key:cmd-e;type:sh;wait:400;state" 'STATE open'
  # The project open in the app in front. `front` stands in for the answer about it.
  local warp="front:Warp|Work/Shop|Personal/Projects/Embers"
  check front-offer "" "open;$warp;state;sections" 'front Warp ["Shop", "Embers"] button Shop' 'SECTION Open in Warp' 'rows ["Shop", "Embers", "Home"' 'STATE open at start'
  check front-first-list "" "open;state" 'STATE open at start' 'no:front' 'no:Open in'
  check front-late "" "open;open;late-$warp;state" 'no:front Warp' 'no:rows ["Shop"'
  check front-closed "" "open;key:esc;$warp;state;open;state" 'STATE closed' 'no:front Warp'
  check front-keys "" "open;$warp;key:cmd-j;state;key:cmd-j;state;key:cmd-j;state" 'at ~/Work/Shop text "" highlight "src"' 'at ~/Personal/Projects/Embers' '["Shop", "Embers"] button Embers'
  check front-back "" "open;$warp;key:cmd-j;key:cmd-up;state;key:esc;state" 'at ~/Work text "" highlight "Shop"' 'STATE closed'
  check front-deeper "" "open;paste:~/Work/Shop/src;key:return;$warp;state;key:cmd-j;state" 'at ~/Work/Shop/src' 'button Embers' 'at ~/Personal/Projects/Embers'
  check front-only "" "open;paste:~/Work/Shop/src;key:return;front:Warp|Work/Shop;state;key:cmd-j;state" 'front Warp ["Shop"]' 'notice You are in Shop, the only project open in Warp.' 'at ~/Work/Shop/src' 'no:button'
  check front-none "" "open;front:Warp;state;key:cmd-j;state" 'notice No project was found in Warp.' 'no:button' 'no:Open in'
  check front-asked-early "" "open;key:cmd-j;state;$warp;wait:200;state" 'notice Still looking at the app in front.' 'at ~/Work/Shop'
  check front-asked-early-moved "" "open;key:cmd-j;paste:~/Work;key:return;$warp;wait:200;state" 'STATE open at ~/Work text' 'no:at ~/Work/Shop'
  check front-over-finder "" "finder;answer:Documents;key:cmd-j;state" 'notice Over Finder, the panel starts in Finder'"'"'s folder.' 'at ~/Documents'
  check front-row "" "open;$warp;key:up;key:up;key:return;state" 'at ~/Work/Shop'
  check front-menu "" "open;$warp;key:cmd-k;state;type:go to emb;key:return;wait:200;state" '"Go to Shop", "Go to Embers"' 'at ~/Personal/Projects/Embers'
  check front-menu-in-folder "" "open;paste:~/Work;key:return;$warp;key:cmd-k;state;key:cmd-j;wait:200;state" '"Go to Shop"' 'at ~/Work/Shop'
  check front-button "" "open;$warp;wait:400;click:588,32;wait:300;state" 'at ~/Work/Shop'
  check front-menu-key "" "open;$warp;key:cmd-k;key:cmd-j;wait:200;state" 'at ~/Work/Shop' 'no:menu ['
  check front-opened-anew "" "open;$warp;open;state" 'no:front Warp' 'no:rows ["Shop"'
  check front-gone "" "open;$warp;vanish:Work/Shop;key:cmd-j;wait:300;state" 'Shop is no longer there.' 'STATE open at start'
  check front-from-scripts "" "open;paste:~/Personal/Projects/Embers;key:return;key:cmd-e;wait:500;$warp;key:cmd-j;wait:300;state" 'at ~/Work/Shop text ""' 'no:scripts of'
  # What was left is kept unless settings say otherwise, and what was highlighted stays highlighted.
  check front-left-off "" "open;paste:~/Documents;key:return;key:esc;open;$warp;state" 'at ~/Documents' 'button Shop'
  check front-highlight-stays "" "open;key:down;$warp;state;key:return;state" 'rows ["Shop", "Embers", "Home", "Desktop"' 'highlight "Desktop"' 'at ~/Desktop'
  check front-not-twice "" "open;type:shop;key:return;wait:200;key:esc;open;key:cmd-a;key:back;key:cmd-up;key:cmd-up;key:cmd-up;$warp;state" 'rows ["Shop", "Embers", "Home"' 'no:SECTION Recent'
  check front-straight "" "straight;open;$warp;state;key:cmd-up;state" 'at ~/Work/Shop text "" highlight "src"' 'at ~/Work text "" highlight "Shop"'
  check front-straight-keeps "" "open;paste:~/Work/Shop/src;key:return;key:esc;straight;open;$warp;state" 'at ~/Work/Shop/src' 'button Embers'
  check front-straight-typed "" "straight;open;type:read;$warp;wait:200;state" 'at ~/Work/Shop text "read" highlight "readme.md"'
  check front-straight-moved "" "straight;open;paste:~/Documents;key:return;key:esc;open;key:down;$warp;state" 'at ~/Documents' 'button Shop'
  check front-straight-none "" "straight;open;front:Warp;state" 'STATE open at start' 'no:notice'
  check front-kept-again "" "open;key:cmd-p;$warp;front-again;state;front:Code|Work/Plain;state" 'front Code ["Plain"] button Plain' 'rows ["Plain"'
  # Undoing Move to Trash.
  check trash-undo "" "open;type:contract;key:cmd-k;type:trash;key:return;key:return;wait:300;key:back;key:cmd-a;key:back;wait:100;key:cmd-z;wait:400;state;type:contract;wait:300;state" 'Put back Contract.pdf.' 'rows ["Contract.pdf"'
  check trash-undo-taken "" "$docs;key:down;key:cmd-k;type:trash;key:return;key:return;wait:300;put:Documents/Contract.pdf;key:cmd-z;wait:400;state;read:Documents/Contract.pdf" 'Put back Contract.pdf as Contract 2.pdf.' '"Contract 2.pdf"' 'READ kept'
  check trash-undo-several "" "$docs;key:down;key:shift-down;key:shift-down;key:cmd-k;type:trash;key:return;key:return;wait:300;state;key:cmd-z;wait:400;state" 'Moved 2 items to the Trash.' 'Put back 2 items.' 'rows ["Studies", "Contract.pdf", "Invoice.pdf"]'
  check make-meanwhile "" "$two;type:heic;key:return;type:trip;wait:1200;state" 'text "trip"' 'notice Made 2 new pictures'

  # Sharing. No check ever opens a sharing window: it only says what would be handed over, and to where.
  local one="$docs;key:down" contract='Documents/Contract.pdf"]'
  check share-file "" "$one;key:cmd-k;state;type:airdrop;key:return;wait:300;state" 'menu ["Open", "Show in Finder", "Open with", "AirDrop", "Share"' 'SHARE AirDrop ' "$contract" 'STATE closed'
  check share-page "" "$one;key:cmd-k;type:share;key:return;wait:200;state;type:mail;key:return;wait:300" 'page "Share Contract.pdf" ["AirDrop", "Mail", "Messages", "More…"]' 'SHARE Mail ' "$contract"
  check share-page-back "" "$one;key:cmd-k;type:share;key:return;wait:200;key:esc;state;key:esc;state" 'menu ["Open", "Show in Finder", "Open with", "AirDrop", "Share"' 'no:SHARE'
  check share-folder "" "$docs;key:shift-cmd-s;wait:200;state;type:airdrop;key:return;wait:300" 'page "Share Studies"' 'SHARE AirDrop ' 'Documents/Studies"]'
  check share-folder-itself "" "$docs;key:up;key:shift-cmd-s;wait:200;type:airdrop;key:return;wait:300" 'SHARE AirDrop ' '/Documents"]'
  # The shelf: files gathered from two folders, then dealt with together.
  local two="open;paste:~/Desktop;key:return;wait:100;key:cmd-b;wait:100;paste:~/Documents;key:return;wait:100;key:down;key:cmd-b;wait:100"
  local page="$two;key:shift-cmd-b;wait:300"
  local down2="$docs;key:down;key:shift-down;key:shift-down"
  check shelf-one "" "$docs;key:down;key:cmd-b;wait:100;state;list:Documents" 'SHELF 1 of 1 ["Contract.pdf"]' 'notice Put Contract.pdf on the shelf. | Undo' 'FILE Contract.pdf'
  check shelf-marked "" "$down2;key:cmd-b;wait:100;state" 'SHELF 2 of 2 ["Contract.pdf", "Invoice.pdf"]' 'notice Put 2 on the shelf.' 'no:marked'
  check shelf-twice "" "$docs;key:down;key:cmd-b;wait:100;key:down;key:shift-down;key:up;key:shift-down;key:cmd-b;wait:100;state;key:cmd-k;state" 'SHELF 2 of 2 ["Contract.pdf", "Invoice.pdf"]' 'Take off the shelf' 'no:"Put on the shelf"'
  check shelf-menu "" "$docs;key:down;key:cmd-k;state;type:on the shelf;key:return;wait:200;state" '"Put on the shelf"' 'SHELF 1 of 1'
  check shelf-search "" "open;type:invoice;wait:600;key:cmd-b;wait:200;state" 'SHELF 1 of 1 ["Invoice.pdf"]' 'at start text "invoice"'
  check shelf-command "" "open;type:settings;wait:300;key:cmd-b;wait:200;state" 'Only files and folders go on the shelf.' 'no:SHELF'
  check shelf-take-off "" "$docs;key:down;key:cmd-b;wait:100;key:cmd-b;wait:100;state;key:cmd-z;wait:100;state" 'Took Contract.pdf off the shelf.' 'notice Put Contract.pdf back on the shelf.' 'SHELF 1 of 1'
  check shelf-put-undo "" "$docs;key:down;key:cmd-b;wait:100;key:cmd-z;wait:200;state" 'Took Contract.pdf off the shelf again.' 'no:SHELF'
  check shelf-page "" "$page;state" 'shelf page ""' 'rows ["todo.txt", "Contract.pdf"]' 'marked ["todo.txt", "Contract.pdf"]' 'offers sharing'
  check shelf-filter "" "$page;type:contr;wait:200;state" 'shelf page "contr"' 'rows ["Contract.pdf"]' 'marked ["Contract.pdf"]'
  check shelf-filter-acts "" "$page;type:contr;wait:200;key:cmd-k;type:trash;key:return;key:return;wait:500;state;list:Desktop;list:Documents" 'Moved Contract.pdf to the Trash.' 'FILE todo.txt' 'no:FILE Contract.pdf'
  check shelf-filter-back "" "$page;type:contr;wait:200;key:back;key:back;key:back;key:back;key:back;wait:200;state" 'shelf page ""' 'marked ["todo.txt", "Contract.pdf"]'
  check shelf-back "" "$page;key:esc;wait:200;state" 'at ~/Documents text "" highlight "Contract.pdf"' 'no:shelf page' 'no:marked'
  check shelf-back-erase "" "$page;key:back;wait:200;state" 'at ~/Documents' 'no:shelf page'
  check shelf-unmark "" "$page;wait:300;cmd-click:100,115;state" 'marked ["Contract.pdf"]'
  check shelf-page-off "" "$page;key:cmd-b;wait:200;state;list:Desktop;key:cmd-z;wait:200;state" 'Took todo.txt off the shelf.' 'SHELF 1 of 1 ["Contract.pdf"]' 'FILE todo.txt' 'SHELF 2 of 2 ["todo.txt", "Contract.pdf"]'
  check shelf-page-menu "" "$page;key:cmd-k;state" '"Share"' '"Take todo.txt off the shelf"' '"Clear the shelf"' '"Move the 2 from the shelf to Documents"' '"Rename 2 items"' '"Move to"' '"Move to Trash"'
  check shelf-row-sign "" "$page;wait:300;click:308,115;wait:300;state;list:Desktop" 'Took todo.txt off the shelf.' 'SHELF 1 of 1 ["Contract.pdf"]' 'FILE todo.txt' 'no:OPEN'
  check shelf-clear "" "$page;key:cmd-k;type:clear;key:return;wait:200;state;key:cmd-z;wait:300;state" 'Cleared the shelf.' 'Nothing on the shelf' 'SHELF 2 of 2 ["todo.txt", "Contract.pdf"]' 'marked ["todo.txt", "Contract.pdf"]'
  check shelf-empty "" "open;key:shift-cmd-b;wait:200;state" 'shelf page ""' 'Nothing on the shelf' 'no:SHELF '
  check shelf-move "" "$page;key:cmd-m;type:studies;wait:400;key:return;wait:500;state;list:Documents/Studies" 'MOVE TO' 'FILE todo.txt' 'FILE Contract.pdf' 'Moved 2 items to Studies.' 'no:SHELF '
  check shelf-move-undo "" "$page;key:cmd-m;type:studies;wait:400;key:return;wait:500;key:cmd-z;wait:500;state;list:Documents" 'SHELF 2 of 2' 'FILE Contract.pdf'
  check shelf-move-escape "" "$page;key:cmd-m;wait:200;key:esc;wait:200;state" 'shelf page ""' 'marked ["todo.txt", "Contract.pdf"]'
  check shelf-copy "" "$page;key:cmd-k;type:copy to;key:return;wait:200;type:studies;wait:400;key:return;wait:500;state;list:Documents/Studies" 'COPY TO' 'SHELF 2 of 2' 'FILE todo.txt' 'FILE Contract.pdf'
  check shelf-rename "" "$page;key:cmd-r;wait:200;type:o;key:tab;type:0;wait:200;key:return;wait:500;state;key:esc;state" 'RENAME ALL' 'SHELF 2 of 2' 'no:LOST'
  check shelf-rename-one "" "$docs;key:down;key:cmd-b;wait:100;key:cmd-r;wait:100;type:Offer;key:return;wait:800;state" 'SHELF 1 of 1 ["Offer.pdf"]'
  check shelf-move-other "" "put:Documents/Contract.pdf;open;type:contr;wait:200;key:cmd-b;wait:100;key:cmd-m;type:emb;key:return;wait:300;state" 'Moved Contract.pdf to Embers.' 'SHELF 1 of 1 ["Contract.pdf"]' 'no:LOST'
  check shelf-share "" "$page;key:shift-cmd-s;wait:200;type:mess;key:return;wait:300;state" 'SHARE Messages ' 'Desktop/todo.txt", ' 'Documents/Contract.pdf"]' 'SHELF 2 of 2'
  check shelf-copy-items "" "$page;key:shift-cmd-c;wait:200" 'COPY items([' 'Desktop/todo.txt' 'Documents/Contract.pdf'
  check shelf-zip "" "$page;key:cmd-k;type:zip;key:return;wait:900;state;list:Desktop" 'FILE Archive.zip' 'SHELF 2 of 2'
  check shelf-trash "" "$page;key:cmd-k;type:trash;key:return;key:return;wait:400;state;key:cmd-z;wait:500;state" 'Moved 2 items to the Trash.' 'Nothing on the shelf' 'Put back 2 items.' 'SHELF 2 of 2 ["todo.txt", "Contract.pdf"]'
  check shelf-here-move "" "$two;paste:~/Downloads;key:return;wait:200;menu:shelf;state;key:down;key:return;wait:500;state;list:Downloads;key:cmd-z;wait:500;state" 'Move the 2 from the shelf here' 'Copy the 2 from the shelf here' 'Moved 2 items to Downloads.' 'FILE todo.txt' 'no:SHELF 2 of 2 []' 'SHELF 2 of 2'
  check shelf-here-copy "" "$two;paste:~/Downloads;key:return;wait:200;menu:shelf;key:down;key:down;key:return;wait:500;state;list:Downloads" 'COPY TO' 'FILE Contract.pdf' 'SHELF 2 of 2'
  check shelf-here-actions "" "$two;paste:~/Downloads;key:return;wait:200;menu:panel;key:return;wait:200;state;type:move the;key:return;wait:500;state" '"Move the 2 from the shelf here"' 'Moved 2 items to Downloads.'
  check shelf-here-taken "" "$two;put:Downloads/todo.txt;paste:~/Downloads;key:return;wait:200;menu:shelf;key:down;key:return;wait:500;state;read:Downloads/todo.txt;list:Desktop" 'already there' 'READ kept' 'FILE todo.txt' 'SHELF 1 of 1 ["todo.txt"]'
  local held="$docs;key:cmd-b;wait:100;key:tab;wait:200;key:cmd-b;wait:100"
  check shelf-folder-inside "" "put:Documents/Studies/note.txt;$docs;key:cmd-b;wait:100;key:tab;wait:200;key:cmd-b;wait:100;paste:~/Downloads;key:return;wait:200;menu:shelf;key:down;key:return;wait:600;state;list:Downloads/Studies;key:cmd-z;wait:500;state" 'FILE note.txt' 'SHELF 2 of 2 ["Studies", "note.txt"]' 'no:could not'
  check shelf-folder-trash "" "put:Documents/Studies/note.txt;$docs;key:cmd-b;wait:100;key:tab;wait:200;key:cmd-b;wait:100;key:shift-cmd-b;wait:300;key:cmd-k;type:trash;key:return;key:return;wait:400;state;key:cmd-z;wait:500;state" 'Moved 2 items to the Trash.' 'Put back Studies.' 'SHELF 2 of 2 ["Studies", "note.txt"]' 'no:could not'
  check shelf-into-itself "" "$docs;key:cmd-b;wait:100;key:tab;wait:200;menu:shelf;key:down;key:return;wait:400;state" 'Studies cannot go into itself.' 'SHELF 1 of 1'
  check shelf-gone "" "$two;key:esc;key:esc;vanish:Desktop/todo.txt;open;wait:200;key:shift-cmd-b;wait:300;state" 'SHELF 1 of 2' 'LOST todo.txt No longer there' 'marked ["Contract.pdf"]'
  check shelf-gone-while-open "" "open;paste:~/Desktop;key:return;wait:100;key:cmd-b;wait:200;menu:shelf;vanish:Desktop/todo.txt;wait:1200;state;key:down;key:return;wait:200;state" 'SHELF 0 of 1' '"Move todo.txt from the shelf here"' 'Nothing on the shelf can be reached now.' 'no:Cleared the shelf'
  check shelf-gone-acts "" "$two;vanish:Desktop/todo.txt;key:shift-cmd-b;wait:300;key:cmd-m;type:studies;wait:400;key:return;wait:500;state" 'Moved Contract.pdf to Studies.' 'SHELF 0 of 1 ["todo.txt"]'
  check shelf-gone-off "" "$two;vanish:Desktop/todo.txt;key:shift-cmd-b;wait:300;key:cmd-b;wait:200;state" 'Took todo.txt off the shelf.' 'SHELF 1 of 1 ["Contract.pdf"]'
  check shelf-gone-menu "" "$two;vanish:Desktop/todo.txt;key:shift-cmd-b;wait:300;key:cmd-a;key:cmd-a;key:cmd-k;state" 'Take todo.txt off the shelf'
  check shelf-reopen "" "$two;key:esc;key:esc;open;wait:200;state" 'SHELF 2 of 2 ["todo.txt", "Contract.pdf"]'
  check shelf-restart "" "$two;restart;open;wait:200;key:shift-cmd-b;wait:300;state" 'rows ["todo.txt", "Contract.pdf"]' 'SHELF 2 of 2'
  check shelf-drop "" "$docs;drop:Desktop/todo.txt|Documents;wait:400;state" 'SHELF 2 of 2 ["todo.txt", "Documents"]' 'Put 2 on the shelf.'
  check shelf-button "" "$two;wait:300;click:175,528;wait:300;state" 'shelf page ""'
  check shelf-panel-menu "" "open;menu:panel;state" '"Shelf"'
  check shelf-drag "" "$page;drag:0" 'DRAG ["todo.txt", "Contract.pdf"]'
  check shelf-scripts "" "$two;key:cmd-e;wait:300;key:cmd-b;state;key:shift-cmd-b;wait:300;key:esc;wait:200;state" 'Only files and folders go on the shelf.' 'rows ["Studies", "Contract.pdf", "Invoice.pdf"]'
  check share-marked "" "$docs;key:down;key:shift-down;key:shift-down;state;key:shift-cmd-s;wait:200;state;type:mess;key:return;wait:300" 'offers sharing' 'page "Share 2 items"' 'SHARE Messages ' 'Documents/Contract.pdf", ' 'Documents/Invoice.pdf"]'
  check share-search "" "open;type:contract;wait:200;key:shift-cmd-s;wait:200;type:airdrop;key:return;wait:300" 'SHARE AirDrop ' "$contract"
  check share-typed "" "$one;key:cmd-k;type:mail;wait:300;state;key:return;wait:300" 'menu ["Share with Mail"]' 'SHARE Mail ' "$contract"
  check share-key-in-menu "" "$one;key:cmd-k;key:shift-cmd-s;wait:200;state;key:esc;state" 'page "Share Contract.pdf"'
  check share-picture "" "open;paste:~/Downloads;key:return;type:dot;wait:200;key:shift-cmd-s;wait:200;state" 'page "Share dot.png" ["AirDrop", "Mail", "Messages", "Add to Photos", "More…"]'
  check share-more "" "$one;key:shift-cmd-s;wait:200;type:notes;state;key:return;wait:300;state;share-picker:choose;state" 'menu ["More…"]' 'SHARE picker ' "$contract" 'STATE open' 'STATE closed'
  check share-more-dismissed "" "$one;key:shift-cmd-s;wait:200;type:more;key:return;wait:300;share-picker:dismiss;state" 'SHARE picker ' 'STATE open' 'no:STATE closed'
  check share-gone "" "$one;vanish:Documents/Contract.pdf;key:shift-cmd-s;wait:300;state" 'Contract.pdf is no longer there.' 'no:SHARE' 'no:page "Share'
  check share-gone-later "" "$one;key:shift-cmd-s;wait:200;type:air;vanish:Documents/Contract.pdf;key:return;wait:300;state" 'Contract.pdf is no longer there.' 'no:SHARE' 'STATE open'
  check share-cloud "" "put:Documents/far cloud.txt;$docs;type:far;wait:200;key:shift-cmd-s;wait:300;state" 'far cloud.txt is only in the cloud. Download it from the preview first.' 'no:SHARE' 'no:page "Share'
  check share-many "" "many:Documents/Studies|201;open;paste:~/Documents/Studies;key:return;wait:300;mark-all;key:shift-cmd-s;wait:300;state" 'That is more than 200 items to share. Make a ZIP of them first.' 'no:SHARE'
  check share-home "" "open;paste:~/;key:return;key:up;key:shift-cmd-s;wait:300;state" 'Home is too much to share.' 'no:SHARE'
  check share-closed "--no-access" "open;paste:~/;key:return;wait:200;type:docu;wait:200;key:shift-cmd-s;wait:300;state" 'macOS keeps Documents closed.' 'no:SHARE'
  check share-nothing "" "share-places:;$one;key:shift-cmd-s;wait:200;state" 'page "Share Contract.pdf" ["More…"] AirDrop, Mail and Messages cannot take this.'
  check share-nothing-airdrop "" "share-places:mail;$one;key:cmd-k;type:airdrop;key:return;wait:300;state" 'AirDrop cannot take Contract.pdf.' 'no:SHARE' 'STATE open'
  check share-kept "" "$one;key:cmd-p;key:shift-cmd-s;wait:200;type:airdrop;key:return;wait:300;state" 'SHARE AirDrop ' 'STATE closed'
  check share-fails "" "$one;key:shift-cmd-s;wait:200;type:airdrop;key:return;wait:300;share-ends:No network;open;wait:200;state" 'notice AirDrop could not share Contract.pdf. No network.'
  check share-fails-open "" "$one;key:shift-cmd-s;wait:200;type:airdrop;key:return;wait:300;open;wait:200;share-ends:No network;state" 'notice AirDrop could not share Contract.pdf. No network.'
  check share-cancelled "" "$one;key:shift-cmd-s;wait:200;type:airdrop;key:return;wait:300;share-ends:cancel;open;wait:200;state" 'SHARE AirDrop ' 'no:could not share'
  check share-button "" "$one;click:644,528;wait:300;state" 'page "Share Contract.pdf"'
  check share-button-marked "" "$docs;key:down;key:shift-down;key:shift-down;click:514,528;wait:300;state" 'page "Share 2 items"'
  check share-more-fails "" "$one;key:shift-cmd-s;wait:200;type:more;key:return;wait:300;share-picker:choose;share-ends:No network;open;wait:200;state" 'notice Could not share Contract.pdf. No network.'
  check share-command-row "" "open;type:warp;wait:200;state;key:shift-cmd-s;wait:200;state" 'no:offers sharing' 'no:page "Share' 'no:SHARE'
  check share-commit "" "$past;key:cmd-t;wait:900;state;key:shift-cmd-s;wait:200;key:cmd-k;state" 'history of Past' 'COMMIT ' 'no:offers sharing' 'no:AirDrop' 'no:page "Share'
  check share-version "" "$door;state;key:shift-cmd-s;wait:200;key:cmd-k;state" 'VERSION ' 'no:offers sharing' 'no:AirDrop' 'no:page "Share'

  # Staying open, and the other form of the path.
  # The home of a project, beside the list.
  local work="open;paste:~/Work;key:return" atlas="open;paste:~/Work/Atlas;key:return"
  local files='FILES ["readme.md", "main.swift in src", "names.swift in src", "old.swift in src", ".'
  local files='FILES ["readme.md", "main.swift in src", "names.swift in src", "old.swift in src"]'
  check home-entering "" "$atlas;wait:900;preview;state" 'of "Atlas" project ["main", "2 changed"]' "$files" 'SCRIPTS ["dev.sh", "wipe.sh"]' 'COMMITS ["docs: the third", "fix: the second"]' 'highlight "inner"'
  check home-highlighted "" "$work;type:atl;wait:900;preview;state" 'of "Atlas" project' "$files" 'highlight "Atlas"'
  check home-moving-on "" "$atlas;wait:700;key:down;wait:700;preview" 'of "node_modules" folder' 'no:FILES'
  check home-pointer-rests "" "$atlas;wait:700;point:5;wait:900;preview" 'of "readme.md" changes' 'no:FILES'
  check home-typing "" "$atlas;wait:700;type:read;wait:700;preview" 'of "readme.md" changes' 'no:FILES'
  check home-going-up "" "$atlas;wait:700;key:down;wait:300;key:up;wait:300;key:up;wait:700;preview;state" 'of "Atlas" project' "$files"
  check home-no-git "" "open;paste:~/Work/Loose;key:return;wait:900;preview" 'of "Loose" project []' 'FILES ["idea.md in notes", "package.json"]' 'SCRIPTS ["serve"]' 'COMMITS []'
  check home-no-scripts "" "open;paste:~/Work/Quiet;key:return;wait:900;preview" 'of "Quiet" project ["main", "Only on this Mac"]' 'FILES ["only.txt"]' 'SCRIPTS []' 'COMMITS ["chore: only"]'
  check home-no-commits "" "open;paste:~/Work/Fresh;key:return;wait:900;preview" 'of "Fresh" project ["main", "No commit yet", "1 changed", "Only on this Mac"]' 'FILES ["first.txt"]' 'COMMITS []'
  check home-older-commit "" "open;paste:~/Work/Older;key:return;wait:900;preview" '["No branch, an older commit"]' 'COMMITS ["fix: the second", "feat: start"]'
  check home-worktree "" "open;paste:~/Work/Twin;key:return;wait:900;preview" 'of "Twin" project ["other"' 'COMMITS ["docs: the third"'
  check home-inner "" "open;paste:~/Work/Atlas/inner;key:return;wait:900;preview" 'of "inner" project ["main", "No commit yet"' 'FILES ["theirs.swift"]'
  check home-no-project "" "open;paste:~/Work/Plain;key:return;wait:900;preview;key:cmd-i;wait:700;state" 'of "notes.txt" text' 'notes.txt is in no project.' 'no:of "notes.txt" project' 'no:FILES'
  check home-in-git "" "open;paste:~/Documents;key:return;wait:900;preview" 'no:FILES' 'no:of "Documents" project'
  check home-locked "" "lock:Work/Quiet;open;paste:~/Work;key:return;type:quiet;wait:900;preview;unlock:Work/Quiet" 'PREVIEW' 'no:FILES' 'no:COMMITS'
  check home-file "" "$atlas;wait:900;click:600,200;wait:300;state" 'Work/Atlas/src/main.swift'
  check home-keys "" "$atlas;wait:900;key:shift-tab;preview;key:down;preview;key:return;wait:300;state" 'ON file readme.md, Return: Open' 'ON file main.swift' 'Work/Atlas/src/main.swift'
  check home-keys-leave "" "$atlas;wait:900;key:shift-tab;key:esc;wait:200;state;preview" 'STATE open' 'no: ON file'
  check home-keys-tab "" "$work;type:atlas;wait:900;key:shift-tab;preview;key:left;preview;state" 'ON file readme.md' 'STATE open'
  check home-script "" "$atlas;wait:900;$(printf 'key:shift-tab;'; printf 'key:down;%.0s' 1 2 3 4 5)preview;key:return;wait:300;state" 'ON script dev.sh, Return: Run in Warp' 'WARP '
  check home-script-asks "" "$atlas;wait:900;$(printf 'key:shift-tab;'; printf 'key:down;%.0s' 1 2 3 4 5 6)preview;key:return;wait:300;state" 'ON script wipe.sh' 'asks "Run wipe.sh?"' 'no:WARP '
  check home-commit "" "$atlas;wait:900;$(printf 'key:shift-tab;'; printf 'key:down;%.0s' 1 2 3 4 5 6 7 8)preview;key:return;wait:900;state" 'ON commit docs: the third' 'history of Atlas' 'highlight "docs: the third"'
  check home-heading-changes "" "$atlas;wait:900;key:shift-tab;key:up;preview;key:return;wait:1200;state" 'ON heading Changed last, Return: Show changes' 'history of Atlas' 'readme.md'
  check home-heading-scripts "" "$atlas;wait:900;$(printf 'key:shift-tab;'; printf 'key:down;%.0s' 1 2 3 4)preview;key:return;wait:900;state" 'ON heading Scripts, Return: All scripts' '| 2 to run |'
  check home-heading-history "" "$atlas;wait:900;$(printf 'key:shift-tab;'; printf 'key:down;%.0s' 1 2 3 4 5 6 7)preview;key:return;wait:900;state" 'ON heading Latest commits' 'history of Atlas'
  check home-command-k "" "$atlas;wait:300;key:cmd-y;key:down;key:cmd-k;type:overview;wait:100;state;key:return;wait:900;preview;state" '"Project overview"' 'of "Atlas" project' "$files"
  check home-key-inside "" "open;paste:~/Work/Atlas/src;key:return;wait:300;key:cmd-i;wait:900;preview;state" 'of "Atlas" project' 'at ~/Work/Atlas '
  check home-from-scripts "" "$atlas;wait:300;key:up;key:cmd-e;wait:900;key:cmd-i;wait:900;preview;state" 'of "Atlas" project' 'no:scripts of'
  check home-panel-menu "" "$atlas;wait:300;menu:panel;state" '"Project overview"'
  check home-passing "" "$work;key:down;key:down;key:down;key:down;home-times" 'HOME TIMES none'
  check home-reopened "" "open;paste:~/Work/Quiet;key:return;wait:900;key:esc;open;wait:900;preview;state" 'of "only.txt" text' 'no:FILES'
  check home-preview-off-arrow "" "$atlas;wait:300;key:cmd-y;key:shift-tab;wait:200;state" 'STATE open'

  check keep-open "" "open;type:contr;key:cmd-p;key:return;wait:200;state" 'OPEN ' 'STATE open'
  check copy-other-path "" "open;type:contr;key:alt-cmd-c;wait:100" 'COPY text("~/Documents/Contract.pdf")'
  wait
  # One of them was made so that it cannot be read.
  chmod 755 "${HOMES[@]/%//Work/Locked}" 2>/dev/null
  rm -r "${HOMES[@]}"
}
RESULT="$(run | tee /dev/stderr)"
echo "Output in $OUT"
! grep -q "^FAIL" <<<"$RESULT"
