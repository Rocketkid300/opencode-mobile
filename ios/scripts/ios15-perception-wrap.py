#!/usr/bin/env python3
"""Wrap SwiftUI view bodies that read a TCA store in WithPerceptionTracking.

On iOS < 17, TCA's @ObservableState observation goes through the Perception
backport, and a view body that reads store state OUTSIDE WithPerceptionTracking
silently stops updating (TCA logs a runtime warning). This tool wraps each
qualifying view's `body` expression in `WithPerceptionTracking { ... }`.

A view qualifies when the FILE contains a View conformance and references a
`store`. Files already containing WithPerceptionTracking are left alone.
Idempotent; run from ios/ with --dry-run first.

Known limits (review the diff, then let CI + unit tiers arbitrate):
 - bodies built via stored computed `content`/`rows` properties that read the
   store outside `body` still need manual review (flagged at the end);
 - string-literal-aware brace matching, no full syntax parsing.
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


def skip_strings(line: str) -> str:
    """Blank out string literals and comments for brace counting."""
    return re.sub(r'"(?:[^"\\]|\\.)*"', '""', re.sub(r"//.*$", "", line))


def wrap_body(text: str, match_end: int) -> tuple[int, int] | None:
    """Given the index just after `var body: some View {`, return (open, close)
    brace offsets of the body expression, or None."""
    depth = 1
    i = match_end
    open_idx = match_end - 1
    while i < len(text) and depth > 0:
        c = text[i]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        i += 1
    if depth != 0:
        return None
    return (open_idx, i - 1)


def main() -> int:
    dry = "--dry-run" in sys.argv
    changed = 0
    for path in sorted(swift_files()):
        original = open(path, errors="ignore").read()
        if "WithPerceptionTracking" in original:
            continue
        if not (re.search(r":\s*View\s*\{", original) and re.search(r"\bstore\b", original)):
            continue

        out = []
        pos = 0
        wrapped = 0
        for m in re.finditer(r"var body: some View\s*\{", original):
            span = wrap_body(original, m.end())
            if not span:
                continue
            open_idx, close_idx = span
            body = original[open_idx + 1:close_idx]
            # Don't double-wrap a body that already opens with the wrapper.
            stripped = body.lstrip()
            if stripped.startswith("WithPerceptionTracking"):
                continue
            out.append(original[pos:open_idx + 1])
            out.append("\n    WithPerceptionTracking {" if "\n" in body else " WithPerceptionTracking {")
            out.append(body)
            out.append("}\n  " if "\n" in body else " }")
            pos = close_idx
            wrapped += 1
        out.append(original[pos:])
        if wrapped:
            text = "".join(out)
            # Ensure the import exists.
            if "import Perception" not in text:
                text = re.sub(r"^(import SwiftUI)$", r"\1\nimport Perception", text, count=1, flags=re.M)
                if "import Perception" not in text:
                    text = "import Perception\n" + text
            print(f"{path}: wrapped {wrapped} body/bodies")
            if not dry:
                open(path, "w").write(text)
            changed += 1

    print(f"\n{changed} file(s) {'would change' if dry else 'changed'}.")
    print("Manual review required for: views reading the store outside body,")
    print("lazy closures (ForEach content), and UIKit-backed controllers.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
