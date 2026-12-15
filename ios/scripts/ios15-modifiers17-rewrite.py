#!/usr/bin/env python3
"""Stage `modifiers17` companion: balanced-paren rewrites the regex table
cannot express.

  1. Delete `.symbolEffect(...)` modifier calls (iOS 17; no pre-17 behavior).
  2. `.contentTransition(args containing .symbolEffect)` -> `.contentTransition(.opacity)`
     (the `.symbolEffect` content transition is iOS 17-only; `.opacity` and
     `.interpolate` content transitions are iOS 16 and stay native).

Run from ios/ after the main script. Idempotent.
"""

from __future__ import annotations

import os
import re
import sys

TARGETS = ["OpenCode", "OpenCodeShare", "OpenCodeWidgets"]


def swift_files():
    for base in TARGETS:
        for root, _dirs, files in os.walk(base):
            for f in files:
                if f.endswith(".swift"):
                    yield os.path.join(root, f)


def balanced_span(text: str, open_idx: int) -> tuple[int, int] | None:
    """(index of '(', index past matching ')')"""
    assert text[open_idx] == "("
    depth = 0
    i = open_idx
    in_str = False
    while i < len(text):
        c = text[i]
        if in_str:
            if c == "\\":
                i += 1
            elif c == '"':
                in_str = False
        elif c == '"':
            in_str = True
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return (open_idx, i + 1)
        i += 1
    return None


def rewrite(text: str) -> tuple[str, int]:
    changes = 0
    out = text
    while True:
        idx = out.find(".symbolEffect(")
        if idx == -1:
            break
        span = balanced_span(out, idx + len(".symbolEffect"))
        if span is None:
            print("  !! unbalanced .symbolEffect( — manual fix needed")
            break
        # Remove ".symbolEffect(...)" plus a following chain dot
        end = span[1]
        if end < len(out) and out[end] == ".":
            end += 1
        out = out[:idx] + out[end:]
        changes += 1

    while True:
        m = re.search(r"\.contentTransition\(", out)
        if not m:
            break
        open_idx = m.end() - 1
        span = balanced_span(out, open_idx)
        if span is None:
            print("  !! unbalanced .contentTransition( — manual fix needed")
            break
        args = out[span[0] + 1:span[1] - 1]
        if ".symbolEffect" in args:
            out = out[:m.start()] + ".contentTransition(.opacity)" + out[span[1]:]
            changes += 1
        else:
            # Skip past this occurrence to avoid rescanning the same site.
            head = out[:span[1]]
            tail = out[span[1]:]
            nxt = tail.find(".contentTransition(")
            if nxt == -1:
                break
            out = head + tail
            # position bookkeeping via full rescan below is cheaper; loop guard:
            # transform tail separately if needed
            rest, rest_changes = rewrite(tail)
            out = head + rest
            changes += rest_changes
            break
    return out, changes


def main() -> int:
    dry = "--dry-run" in sys.argv
    total = 0
    for path in sorted(swift_files()):
        original = open(path, errors="ignore").read()
        if ".symbolEffect(" not in original and ".contentTransition(" not in original:
            continue
        text, n = rewrite(original)
        if n and not dry:
            open(path, "w").write(text)
        if n:
            print(f"{path}: {n} site(s)")
            total += n
    print(f"\n{total} site(s) {'would change' if dry else 'changed'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
