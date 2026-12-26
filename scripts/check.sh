#!/usr/bin/env bash
# Drives the real panel with keys on made-up files and checks what it does. Opens nothing, copies nothing, and keeps
# its own index and settings. Nothing is seen on screen and the keyboard stays yours, so it can run in the background.
#   scripts/check.sh [path to Pathbar.app] [part of the names of the checks to run]
set -uo pipefail
cd "$(dirname "$0")/.."
BINARY="${1:-build/Build/Products/Release/Pathbar.app}/Contents/MacOS/Pathbar"
OUT="$(mktemp -d /private/tmp/pathbar-check-out.XXXXXX)"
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

# check NAME OPTIONS SCRIPT LINE... : each LINE must be in the output, or must not when it starts with "no:".
check() {
  local name="$1" options="$2" script="$3" home
  [[ "$name" == *"$ONLY"* ]] || return 0
  shift 3
  home="$(mktemp -d /private/tmp/pathbar-check-home.XXXXXX)"
  mkdir -p "$home"/{Desktop,Documents/Studies,Personal/Projects/Embers/docs}
  touch "$home"/Desktop/todo.txt "$home"/Documents/{Contract,Invoice}.pdf "$home"/Personal/Projects/Embers/{README.md,docs/design.md}
  samples "$home"/Downloads
  HOMES+=("$home")
  {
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

  # The preview beside the list.
  check preview-code "" "open;type:code;wait:400;preview" 'shown of "code.swift" text' '3 lines code' 'Kind Swift Source Code, Lines 3, Size'
  check preview-picture "" "open;type:dot;wait:400;preview" 'picture 1x1'
  check preview-pdf "" "open;type:pages;wait:400;preview" 'pdf 2 facts' 'Pages 2,'
  check preview-folder "" "open;type:documents;wait:400;preview" 'folder ["Studies", "Contract.pdf", "Invoice.pdf"] of 3' 'Holds 3 items'
  check preview-step-in "" "open;type:long;wait:400;key:right;wait:100;preview;key:space;wait:100;preview;key:left;preview;type:x;state" 'focused' 'focused scrolled' 'text "longx"'
  check preview-type-back "" "open;type:long;wait:400;key:right;wait:100;type:er;state;preview" 'text "longer"' 'no:focused'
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
  check rename "" "$contract;key:cmd-r;wait:100;state;type:Offer;key:return;wait:200;state;read:Documents/Offer.pdf" 'renaming Contract.pdf' 'selection {0, 8}' 'Renamed to Offer.pdf.' 'highlight "Offer.pdf"' 'READ kept'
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

  # The folder shown, and the small menus.
  check folder-itself "" "$docs;key:up;wait:400;state;preview;key:return;wait:200" 'on the folder itself' 'folder ["Studies"' 'FINDER ' 'no:OPEN'
  check folder-itself-around "" "$docs;key:down;key:down;key:down;state;key:down;state" 'on the folder itself' 'highlight "Studies"'
  check folder-empty "" "$docs;key:return;wait:100;state;key:cmd-k;state;key:esc;key:cmd-up;state" 'at ~/Documents/Studies text "" highlight "Studies"' 'on the folder itself' 'menu [' 'at ~/Documents text "" highlight "Studies"'
  check folder-actions "" "$docs;menu:panel;state;key:return;wait:100;state;key:cmd-c;wait:100" 'small menu ["Actions for Documents", "Keep open", "Hide preview", "Settings"] highlight 0' 'menu [' 'COPY text('
  check field-cleared "" "open;paste:~/Personal/Projects/Embers;key:return;wait:300;state" 'at ~/Personal/Projects/Embers text ""' 'field "" selection'
  check menu-clicks "" "$docs;wait:400;click:60,528;wait:200;state;click:100,123;wait:200;state;click:27,31;wait:200;state" 'small menu ["Actions for Documents"' 'at ~/Documents text "" highlight "Studies"' 'at ~ text "" highlight "Documents"' 'no:OPEN'
  check path-click "" "$docs;wait:400;click:120,31;wait:200;state" 'text "~/Documents'
  check kinds "" "open;menu:kinds;state;key:down;key:down;key:return;wait:200;state;key:esc;state" 'small menu ["*All types", "Folders", "Pictures"' 'only Pictures' '"dot.png"' 'STATE open at start'
  check kinds-with-text "" "open;menu:kinds;key:down;key:return;type:do;wait:100;state;key:esc;wait:100;state;key:esc;state" 'only Folders' 'highlight "Documents"' 'text "do"' 'STATE closed'
  check kinds-nothing "" "open;menu:kinds;key:down;key:down;key:down;key:down;key:down;key:return;wait:200;state" 'only Films' 'Only films are shown.'
  check kinds-typing-goes-on "" "open;menu:kinds;type:contr;state;key:return;wait:100" 'text "contr" highlight "Contract.pdf"' 'no:small menu' 'OPEN '
  check kinds-not-when-moving "" "open;menu:kinds;key:down;key:down;key:return;wait:200;key:cmd-m;wait:100;state" 'choosing Move dot.png to' 'no:only Pictures'
  check kinds-back-from-move "" "open;menu:kinds;key:down;key:down;key:return;wait:200;put:Documents/a.png;key:down;key:cmd-m;wait:100;state;key:esc;wait:200;state" 'choosing' 'only Pictures' 'highlight "dot.png"'
  check kinds-named "" "open;menu:kinds;key:down;key:down;key:return;type:new pages;wait:100;state" 'only Pictures' 'no:pages.pdf'
  check move-no-folders "" "$contract;key:cmd-m;type:studies;key:tab;wait:100;state" 'No folders in here.'
  check order "" "open;paste:~/Downloads;key:return;menu:order;state;key:down;key:return;wait:100;sections" 'small menu ["*Newest first", "By name"] highlight 0' 'DATES []'

  # Staying open, and the other form of the path.
  check keep-open "" "open;type:contr;key:cmd-p;key:return;wait:200;state" 'OPEN ' 'STATE open'
  check copy-other-path "" "open;type:contr;key:alt-cmd-c;wait:100" 'COPY text("~/Documents/Contract.pdf")'
  wait
  rm -r "${HOMES[@]}"
}
RESULT="$(run | tee /dev/stderr)"
echo "Output in $OUT"
! grep -q "^FAIL" <<<"$RESULT"
