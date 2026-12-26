#!/usr/bin/env bash
# Drives the real panel with keys on made-up files and checks what it does. Opens nothing, copies nothing, and keeps
# its own index and settings. The panel shows on screen for a few seconds.
#   scripts/check.sh [path to Pathbar.app] [part of the names of the checks to run]
set -uo pipefail
cd "$(dirname "$0")/.."
BINARY="${1:-build/Build/Products/Release/Pathbar.app}/Contents/MacOS/Pathbar"
OUT="$(mktemp -d /private/tmp/pathbar-check-out.XXXXXX)"
ONLY="${2:-}"
HOMES=()

# check NAME OPTIONS SCRIPT LINE... : each LINE must be in the output, or must not when it starts with "no:".
check() {
  local name="$1" options="$2" script="$3" home
  [[ "$name" == *"$ONLY"* ]] || return 0
  shift 3
  home="$(mktemp -d /private/tmp/pathbar-check-home.XXXXXX)"
  mkdir -p "$home"/{Desktop,Documents/Studies,Personal/Projects/Embers/docs}
  touch "$home"/Desktop/todo.txt "$home"/Documents/{Contract,Invoice}.pdf "$home"/Personal/Projects/Embers/{README.md,docs/design.md}
  HOMES+=("$home")
  {
    # shellcheck disable=SC2086
    perl -e 'alarm 25; exec @ARGV' "$BINARY" --check "$home" $options --script "$script;wait:200" >"$OUT/$name" 2>&1
    local line failed=""
    for line in "$@"; do
      if [[ "$line" == no:* ]]; then
        grep -qF -- "${line#no:}" "$OUT/$name" && failed+="    should not say: ${line#no:}"$'\n'
      else
        grep -qF -- "$line" "$OUT/$name" || failed+="    should say: $line"$'\n'
      fi
    done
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
  check no-access "--no-access" "open;type:taxes;state" 'Full Disk Access'
  check erased "" "erase;open;type:contract;state" 'deleted' 'no:Build folders'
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
  check reopen-gone "" "open;type:studies;key:return;key:esc;vanish:Documents/Studies;open;wait:200;state" 'STATE open at start text ""'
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
  wait
  rm -r "${HOMES[@]}"
}
RESULT="$(run | tee /dev/stderr)"
echo "Output in $OUT"
! grep -q "^FAIL" <<<"$RESULT"
