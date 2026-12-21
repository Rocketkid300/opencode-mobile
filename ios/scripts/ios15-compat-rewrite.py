#!/usr/bin/env python3
"""Mechanical iOS 15 source migration for opencode-mobile/ios.

Applies the source transformations the compatibility layer depends on, in
order, and reports anything left for manual work. Idempotent: re-running on
an already-migrated tree is a no-op.

Stages (select with --stage):
  concurrency  remove `import Synchronization`; the module-local
               Core/Compat/CompatConcurrency.swift `Mutex`/`Atomic` then take
               precedence (API parity verified against the app's 830 withLock
               sites and Atomic orderings).
  clock        rename stdlib Duration/Clock surfaces to the Core/Compat
               CompatDuration/CompatContinuousClock shims (iOS 15 only;
               NOT needed for an iOS 16 floor).
  observation  map `import Observation` to `import Perception` and rename the
               Observation API surface to Perception's (used by the 20 files
               importing Observation directly, and by TCA's Perception path).
  glass        route .glassEffect/.buttonStyle(.glass*) call sites through
               Core/Compat/CompatGlass.swift helpers.
  navigation   route NavigationStack through
               Core/Compat/CompatNavigation.swift shims.
  detents      route .presentationDetents/.presentationDragIndicator/
               .presentationBackground through CompatPresentation.swift.

Usage (from ios/):
  python3 scripts/ios15-compat-rewrite.py --stage concurrency glass --dry-run
  python3 scripts/ios15-compat-rewrite.py --stage concurrency observation

Status: Implementation prepared.
"""

from __future__ import annotations

import argparse
import os
import re
import sys

TARGETS = ["OpenCode", "OpenCodeShare", "OpenCodeNotifications", "OpenCodeWidgets", "OpenCodeTests", "OpenCodeUITests"]


def swift_files():
    for base in TARGETS:
        for root, _dirs, files in os.walk(base):
            for f in files:
                if f.endswith(".swift"):
                    yield os.path.join(root, f)


REWRITES = {
    "concurrency": [
        # stdlib Mutex/Atomic (iOS 18) -> module-local shim (CompatConcurrency.swift)
        (re.compile(r"^import Synchronization\s*$", re.M), ""),
        (re.compile(r"\bMutex<"), "Mutex<"),  # noop marker; call sites unchanged
    ],
    "observation": [
        (re.compile(r"^import Observation\b", re.M), "import Perception"),
        (re.compile(r"@\bObservation\.Observable\b"), "@Perceptible"),
        (re.compile(r"@\bObservable\b"), "@Perceptible"),
        (re.compile(r"@\bObservationIgnored\b"), "@PerceptionIgnored"),
        (re.compile(r"\bObservationRegistrar\("), "PerceptionRegistrar("),
        (re.compile(r"\bwithObservationTracking\b"), "withPerceptionTracking"),
        # Marker conformance on hand-rolled registrar classes (TuningStore,
        # PlaygroundCommandCenter, DiagnosticsRecorder): their manual
        # access/withMutation calls carry the instrumentation, so the
        # marker swap is safe without the @Perceptible macro.
        (re.compile(r":\s*Observable\b(?!\.)"), ": Perceptible"),
    ],
    "clock": [
        # Qualified stdlib spellings first, before any bare Duration/Clock rule.
        # `Swift.Clock<...>` must precede `Swift.Duration`: the latter would
        # rewrite the generic argument first and strand `Swift.` behind the
        # CompatClock rule (`Swift.Clock<Swift.Duration>` ->
        # `Swift.CompatClock<CompatDuration>`). The `(?<![\w.])` guards on
        # the bare rules below keep other modules' qualified types (e.g.
        # `Foo.DurationProtocol`) and already-rewritten names intact.
        (re.compile(r"\bSwift\.DurationProtocol\b"), "CompatDurationProtocol"),
        (re.compile(r"\bSwift\.Clock<\s*(?:Swift\.)?Duration\s*>"), "CompatClock<CompatDuration>"),
        (re.compile(r"\bSwift\.Duration\b"), "CompatDuration"),
        (re.compile(r"\bSwift\.ContinuousClock\b"), "CompatContinuousClock"),
        (re.compile(r"(?<![\w.])ContinuousClock\b"), "CompatContinuousClock"),
        (re.compile(r"(?<![\w.])any\s+Clock<\s*(?:Swift\.)?Duration\s*>"), "any CompatClock<CompatDuration>"),
        (re.compile(r"(?<![\w.])AnyClock<\s*(?:Swift\.)?Duration\s*>"), "AnyClock<CompatDuration>"),
        (re.compile(r"(?<![\w.])Clock<\s*(?:Swift\.)?Duration\s*>"), "CompatClock<CompatDuration>"),
        (re.compile(r"(?<![\w.])extension\s+Duration\b"), "extension CompatDuration"),
        (re.compile(r"(?<![\w.])Duration\.zero\b"), "CompatDuration.zero"),
        # Task.sleep forms (before bare Duration/Clock). The until: rules
        # are suffix-anchored on the literal `, clock: .continuous` (with
        # re.S so multi-line calls match), so commas inside the until
        # argument cannot truncate it; the tolerance capture allows one
        # level of nested parens (`.seconds(1)`) and is anchored to the
        # call's closing paren instead of greedily eating to end-of-line.
        # `Task.sleep(for:)` is a prefix-only rewrite (rest of the argument
        # untouched), ordered after the until: rules.
        (re.compile(r"\bTask\.sleep\(\s*until:\s*(.+?),\s*clock:\s*\.continuous\s*,\s*tolerance:\s*((?:[^()]|\([^()]*\))+?)\)", re.S),
         r"CompatTask.sleep(until: \1, clock: CompatContinuousClock(), tolerance: \2)"),
        (re.compile(r"\bTask\.sleep\(\s*until:\s*(.+?),\s*clock:\s*\.continuous\s*\)", re.S),
         r"CompatTask.sleep(until: \1, clock: CompatContinuousClock())"),
        (re.compile(r"\bTask\.sleep\(for:\s*"), "CompatTask.sleep(for: "),
        (re.compile(r"(?<![\w.])InstantProtocol\b"), "CompatInstant"),
        # Remaining bare `Duration` type references (order after the above).
        (re.compile(r"(?<![\w.])Duration\b(?!Protocol)"), "CompatDuration"),
        (re.compile(r"(?<![\w.])Clock<CompatDuration>"), "CompatClock<CompatDuration>"),
        (re.compile(r"(?<![\w.])DurationProtocol\b"), "CompatDurationProtocol"),
        (re.compile(r"(?<![\w.])Clock\b(?![<\w])"), "CompatClock"),
    ],
    "glass": [
        (re.compile(r"\.glassEffect\(\s*([^,()]+(?:\([^()]*\))?)\s*,\s*in:\s*"),
         r".glassCompat(\1, in: "),
        (re.compile(r"\.buttonStyle\(\.glassProminent\)"), ".buttonStyleGlassProminentCompat()"),
        (re.compile(r"\.buttonStyle\(\.glass\)"), ".buttonStyleGlassCompat()"),
        (re.compile(r"\bGlassEffectContainer\b"), "GlassEffectContainerShim"),
        (re.compile(r"\.glassEffectID\("), ".glassEffectIDCompat("),
        # The Glass value type is iOS-26-only; call sites hold `.regular`,
        # `.identity`, `.tint(...)`, `.interactive()` values (see
        # VoiceView.swift:417, FloatingCall.swift:286). CompatGlass mirrors
        # that surface. Lookbehind keeps the shim's own names intact.
        (re.compile(r"(?<!Compat)\bGlass\b(?!Effect)"), "CompatGlass"),
    ],
    "navigation": [
        (re.compile(r"\bNavigationStack\b"), "CompatNavigationStack"),
    ],
    "detents": [
        (re.compile(r"\.presentationDetents\("), ".presentationDetentsCompat("),
        (re.compile(r"\.presentationDragIndicator\("), ".presentationDragIndicatorCompat("),
        (re.compile(r"\.presentationBackground\("), ".presentationBackgroundCompat("),
    ],
}

# Files where the naive rewrite is wrong and must be reviewed (verified by scan).
REVIEW_EXCLUSIONS = {
    "glass": ["OpenCode/Core/Glass.swift", "OpenCode/Core/Compat/CompatGlass.swift"],
    "navigation": [
        "OpenCode/Core/Compat/CompatNavigation.swift",
        "OpenCode/Session/DraftProjects.swift",
        "OpenCode/Media/TranscriptImageViewer.swift",
        "OpenCode/Settings/ServerDetailsTrays.swift",
    ],
    "clock": [
        "OpenCode/Core/Compat/CompatClock.swift",
        # Local unrelated `Clock` types the bare-Clock rule must not rename:
        # TouchRecovery's closure typealias, two test-local fake clocks.
        "OpenCode/Core/TouchRecovery.swift",
        "OpenCodeTests/DiagnosticsRecorderTests.swift",
        "OpenCodeTests/ServerIDTests.swift",
    ],
}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--stage", nargs="+", required=True, choices=list(REWRITES))
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    changed = 0
    for path in sorted(swift_files()):
        original = open(path, errors="ignore").read()
        text = original
        for stage in args.stage:
            if path in REVIEW_EXCLUSIONS.get(stage, []):
                continue
            for pattern, repl in REWRITES[stage]:
                text = pattern.sub(repl, text)
        if text != original:
            rel = path
            n = sum(1 for a, b in zip(original.splitlines(), text.splitlines()) if a != b)
            print(f"{rel}: ~{n} lines changed")
            if not args.dry_run:
                open(path, "w").write(text)
            changed += 1

    print(f"\n{changed} file(s) "
          f"{'would change' if args.dry_run else 'changed'} for stages {args.stage}.")
    print("Manual follow-ups (never automated):")
    print("  - `: Observable` conformances need the @Perceptible macro added;")
    print("  - TCA view bodies on iOS<17 must run inside WithPerceptionTracking;")
    print("  - NavigationStack(path:) sites need the typed shim initializer review;")
    print("  - UIGlassEffect / UIScrollEdgeElementContainerInteraction sites (2+2).")
    if "clock" in args.stage:
        print("  - BackgroundWorkProbe formatted sites "
              "(OpenCode/Session/BackgroundWorkProbe.swift:94-95, "
              "`duration.formatted(.time(...))` / `.formatted(.units(...))`): "
              "FormatStyle APIs are not provided by CompatDuration; hand-convert.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
