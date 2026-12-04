#!/usr/bin/env python3
"""Replace one exact snippet in a file, loudly.

Usage: replace_once.py FILE OLD_FILE NEW_FILE

OLD_FILE and NEW_FILE hold the exact text to find and its replacement.

* If NEW text is already in FILE, the patch was applied before: print
  "already applied" and exit 0 (idempotent).
* If OLD text occurs exactly once, replace it.
* Otherwise the upstream file changed shape: exit 1 so the build stops
  instead of silently shipping an unpatched app.
"""
import sys


def main() -> int:
    path, old_path, new_path = sys.argv[1:4]
    with open(path, encoding="utf-8") as f:
        text = f.read()
    with open(old_path, encoding="utf-8") as f:
        old = f.read()
    with open(new_path, encoding="utf-8") as f:
        new = f.read()

    # Check NEW first: for insertions NEW contains OLD, so OLD alone would
    # match again on a second run.
    if new in text:
        print(f"  already applied: {path}")
        return 0
    count = text.count(old)
    if count != 1:
        sys.stderr.write(
            f"ERROR: expected the snippet exactly once in {path}, found {count}.\n"
            "Upstream changed this file; update scripts/patch-launcher.sh.\n"
            f"--- snippet ---\n{old}\n---------------\n"
        )
        return 1
    with open(path, "w", encoding="utf-8") as f:
        f.write(text.replace(old, new, 1))
    print(f"  patched: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
