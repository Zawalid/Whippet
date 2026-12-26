#!/usr/bin/env bash
# Times the file index on this Mac: reading, opening and searching. About a minute.
cd "$(dirname "$0")/.." && swift build -c release --product pathbar-bench 2>&1 | grep -E "error:|warning:" ; "$(swift build -c release --show-bin-path)/pathbar-bench" "$@"
