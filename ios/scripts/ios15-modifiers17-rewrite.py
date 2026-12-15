#!/usr/bin/env python3
"""Stage `modifiers17` companion for SwiftUI's iOS 17 symbol effects.

- Replace only nested `.symbolEffect(...)` values inside `.contentTransition`
  with `.opacity`, preserving surrounding conditional logic (especially
  Reduce Motion branches).
- Delete standalone `.symbolEffect(...)` view modifiers; they have no static
  pre-iOS-17 behavior.

Run from ios/ after the main rewrite script. Idempotent; supports --dry-run.
"""

from __future__ import annotations

import os
import sys

TARGETS = ["OpenCode", "OpenCodeShare", "OpenCodeWidgets"]


def swift_files():
    for base in TARGETS:
        for root, _dirs, files in os.walk(base):
            for f in files:
                if f.endswith(".swift"):
                    yield os.path.join(root, f)


def balanced_span(text: str, open_idx: int) -> tuple[int, int] | None:
    """Return (index of '(', index past matching ')'), skipping Swift strings."""
    assert text[open_idx] == "("
    depth = 0
    i = open_idx
    in_string = False
    while i < len(text):
        c = text[i]
        if in_string:
            if c == "\\":
                i += 1
            elif c == '"':
                in_string = False
        elif c == '"':
            in_string = True
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return open_idx, i + 1
        i += 1
    return None


def rewrite(text: str) -> tuple[str, int]:
    out = text
    changes = 0

    # First replace nested symbol effects, leaving expressions such as
    # `reduceMotion ? .identity : .symbolEffect(.replace)` as
    # `reduceMotion ? .identity : .opacity`.
    search_from = 0
    while True:
        start = out.find(".contentTransition(", search_from)
        if start < 0:
            break
        open_idx = start + len(".contentTransition")
        span = balanced_span(out, open_idx)
        if span is None:
            print("  !! unbalanced .contentTransition( — manual fix needed")
            break

        args = out[span[0] + 1 : span[1] - 1]
        rewritten_args = args
        nested_search = 0
        while True:
            nested = rewritten_args.find(".symbolEffect(", nested_search)
            if nested < 0:
                break
            nested_span = balanced_span(rewritten_args, nested + len(".symbolEffect"))
            if nested_span is None:
                print("  !! unbalanced nested .symbolEffect( — manual fix needed")
                break
            rewritten_args = (
                rewritten_args[:nested] + ".opacity" + rewritten_args[nested_span[1] :]
            )
            nested_search = nested + len(".opacity")

        if rewritten_args != args:
            replacement = ".contentTransition(" + rewritten_args + ")"
            out = out[:start] + replacement + out[span[1] :]
            changes += 1
            search_from = start + len(replacement)
        else:
            search_from = span[1]

    # Then remove standalone modifier chains. Nested effects in a transition
    # have already been handled above, so this cannot truncate a ternary.
    search_from = 0
    while True:
        start = out.find(".symbolEffect(", search_from)
        if start < 0:
            break
        span = balanced_span(out, start + len(".symbolEffect"))
        if span is None:
            print("  !! unbalanced .symbolEffect( — manual fix needed")
            break
        end = span[1]
        out = out[:start] + out[end:]
        changes += 1
        search_from = start

    return out, changes


def main() -> int:
    dry = "--dry-run" in sys.argv
    total = 0
    for path in sorted(swift_files()):
        with open(path, errors="ignore") as f:
            original = f.read()
        if ".symbolEffect(" not in original:
            continue
        text, n = rewrite(original)
        if n and not dry:
            with open(path, "w") as f:
                f.write(text)
        if n:
            print(f"{path}: {n} site(s)")
            total += n
    print(f"\n{total} site(s) {'would change' if dry else 'changed'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
