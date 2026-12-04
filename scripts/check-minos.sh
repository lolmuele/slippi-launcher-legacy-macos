#!/usr/bin/env bash
# Check that every Mach-O file under the given paths can load on macOS MAX.
#
# Usage: scripts/check-minos.sh MAX PATH...
#   e.g. scripts/check-minos.sh 10.13 "Slippi Launcher.app"
#
# For each Mach-O file (executables, dylibs, .node addons, frameworks) it reads
# LC_BUILD_VERSION -> minos, or LC_VERSION_MIN_MACOSX -> version, with
# `otool -l`. macOS's dyld refuses to load a binary built for a newer OS, so
# any file above MAX means the app won't start (or a feature won't load) on
# that macOS.
#
# Prints one line per file above the limit and a final "SUMMARY:" line.
# Exits 1 if any file is above MAX or its version can't be read. macOS only (needs otool and file).
set -euo pipefail
trap 'echo "check-minos.sh: failed at line $LINENO" >&2' ERR

MAX=${1:?max macOS version, e.g. 10.13}
shift
[[ $# -gt 0 ]] || { echo "usage: $0 MAX PATH..." >&2; exit 2; }

# ver_gt A B: true if version A > version B (numeric, dot-separated).
ver_gt() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    na = split(a, x, "."); nb = split(b, y, ".");
    n = na > nb ? na : nb;
    for (i = 1; i <= n; i++) {
      xi = (i <= na) ? x[i] + 0 : 0; yi = (i <= nb) ? y[i] + 0 : 0;
      if (xi > yi) exit 0; if (xi < yi) exit 1;
    }
    exit 1
  }'
}

# Highest minimum-OS version recorded in one Mach-O file (all slices).
# Never fails: a file otool can't read yields no output (reported as UNKNOWN).
# otool reads "name(member)" as an archive member, so a file whose name ends in
# ")" (Electron's "Helper (GPU)" etc.) is read through a plain-named symlink.
LINK_DIR=$(mktemp -d)
trap 'rm -rf "$LINK_DIR"' EXIT
minos_of() {
  local path=$1
  if [[ "$path" == *")" ]]; then
    ln -sf "$(cd "$(dirname "$path")" && pwd)/$(basename "$path")" "$LINK_DIR/macho"
    path="$LINK_DIR/macho"
  fi
  { otool -l "$path" 2>/dev/null || true; } | awk '
    $1 == "cmd" { mode = ($2 == "LC_BUILD_VERSION") ? 1 : ($2 == "LC_VERSION_MIN_MACOSX") ? 2 : 0; next }
    mode == 1 && $1 == "minos"   { print $2; mode = 0 }
    mode == 2 && $1 == "version" { print $2; mode = 0 }
  ' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1 || true
}

checked=0
bad=0
unknown=0
highest=0
highest_file=""

while IFS= read -r -d '' f; do
  case "$(file -b "$f" 2>/dev/null || true)" in
    *Mach-O*) ;;
    *) continue ;;
  esac
  checked=$((checked + 1))
  v=$(minos_of "$f")
  if [[ -z "$v" ]]; then
    unknown=$((unknown + 1))
    echo "UNKNOWN (couldn't read its minimum macOS version): $f"
    continue
  fi
  if ver_gt "$v" "$highest"; then
    highest=$v
    highest_file=$f
  fi
  if ver_gt "$v" "$MAX"; then
    bad=$((bad + 1))
    echo "TOO NEW: minos $v > $MAX: $f"
  fi
done < <(find "$@" -type f -print0)

if [[ $checked -eq 0 ]]; then
  echo "SUMMARY: no Mach-O files found under: $*"
  exit 1
fi

echo "Highest: $highest in ${highest_file#"$PWD"/}"
if [[ $bad -gt 0 || $unknown -gt 0 ]]; then
  echo "SUMMARY: FAIL, of $checked Mach-O files $bad need macOS newer than $MAX and $unknown couldn't be read (highest minos $highest)"
  exit 1
fi
echo "SUMMARY: OK, all $checked Mach-O files load on macOS $MAX (highest minos $highest)"
