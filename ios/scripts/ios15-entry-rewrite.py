#!/usr/bin/env python3
"""iOS 15/16 backport stage `entry`: rewrite SwiftUI `@Entry` (iOS 18) to the
pre-18 EnvironmentKey + computed-property form.

`@Entry var x: T = d` inside `extension EnvironmentValues` becomes a nested
EnvironmentKey whose `defaultValue` is a computed static var (evaluated per
access, matching the macro's semantics for singletons such as
`DependencyValues._current.*`), plus the classic get/set property. Sites
without an explicit type spell the inferred type out (Bool/Int/String
literals, `TypeName(...)`, `TypeName.member`) and the script refuses to
guess anything else, so a rebase that adds a new shape fails loudly here
instead of producing wrong types.

Idempotent: transformed files contain no `@Entry` lines.

Usage (from ios/):
  python3 scripts/ios15-entry-rewrite.py --dry-run
  python3 scripts/ios15-entry-rewrite.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SEARCH_DIRS = ["OpenCode", "OpenCodeShare", "OpenCodeWidgets", "OpenCodeNotifications"]
PATTERN = re.compile(r"^(\s*)@Entry var (\w+)(?::\s*([^=]+?))?(?:\s*=\s*(.+?))?\s*$")


def infer(prop: str, expr: str) -> str:
    e = expr.strip()
    if e in ("false", "true"):
        return "Bool"
    if re.fullmatch(r"-?\d+", e):
        return "Int"
    if e.startswith('"'):
        return "String"
    m = re.match(r"([A-Z]\w*)\s*\(", e)
    if m:
        return m.group(1)
    m = re.match(r"([A-Z]\w*)\.", e)
    if m:
        return m.group(1)
    raise SystemExit(f"@Entry {prop}: cannot infer type from {expr!r}; spell the type out")


def key_name(prop: str) -> str:
    return prop[0].upper() + prop[1:] + "EnvironmentKey"


def transform(path: pathlib.Path, dry_run: bool) -> int:
    lines = path.read_text().splitlines(keepends=True)
    out: list[str] = []
    changed = 0
    for line in lines:
        m = PATTERN.match(line.rstrip("\n"))
        if not m:
            out.append(line)
            continue
        indent, prop, typ, expr = m.group(1), m.group(2), m.group(3), m.group(4)
        if typ is None:
            if expr is None:
                raise SystemExit(f"{path}: @Entry var {prop} has neither type nor default")
            typ = infer(prop, expr)
        typ = typ.strip()
        if expr is None:
            if not typ.endswith("?"):
                raise SystemExit(f"{path}: @Entry var {prop}: no default and non-optional type {typ}")
            expr = "nil"
        key = key_name(prop)
        block = (
            f"{indent}private struct {key}: EnvironmentKey {{\n"
            f"{indent}  static var defaultValue: {typ} {{ {expr.strip()} }}\n"
            f"{indent}}}\n"
            f"\n"
            f"{indent}var {prop}: {typ} {{\n"
            f"{indent}  get {{ self[{key}.self] }}\n"
            f"{indent}  set {{ self[{key}.self] = newValue }}\n"
            f"{indent}}}\n"
        )
        out.append(block)
        changed += 1
        if dry_run and changed <= 3:
            print(f"--- {path} ({'dry-run' if dry_run else ''})\n{block}")
    if changed and not dry_run:
        path.write_text("".join(out))
    return changed


def main() -> int:
    dry_run = "--dry-run" in sys.argv
    total = 0
    files = 0
    for d in SEARCH_DIRS:
        for p in sorted((ROOT / d).rglob("*.swift")):
            if "/Compat/" in str(p):
                continue
            n = transform(p, dry_run)
            if n:
                files += 1
                total += n
                print(f"{'would change' if dry_run else 'changed'} {p.relative_to(ROOT)}: {n}")
    print(f"{'would change' if dry_run else 'changed'} {total} @Entry sites in {files} files.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
