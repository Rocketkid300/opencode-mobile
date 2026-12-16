// iOS 15 compatibility layer: layout measurement fallbacks.
//
// Infrastructure for the iOS 15 floor (Layout Batch A). No call sites use
// these helpers yet; Batch B converts them. Everything here is SwiftUI-only
// and available on iOS 15.
//
// Gating pattern for `Layout` fallbacks (Batch B call sites):
// `Layout` itself is iOS 16+. Declare the native layout `@available(iOS
// 16.0, *)`, and wrap each call site in a `Group` so the availability branch
// stays at the use site:
//
//   Group {
//     if #available(iOS 16.0, *) {
//       JustifiedImagesLayout(aspects: aspects) { ... } // the native Layout
//     } else {
//       // width-driven fallback: read the width once (compatMeasuredWidth),
//       // then lay out with frames computed from that width
//     }
//   }
//
// Hosted-cell invalidation contract: transcript cells cache SwiftUI
// measurements and reuse them (`TranscriptHostingCell.reusesMeasurement`
// semantics), so a width that arrives late (or changes) must invalidate the
// cached measurement explicitly — never let a cell answer a new width from
// the stale measurement taken at the old one. The pattern to follow is
// `TranscriptImageLayout`'s: when a tile's shape changes, it marks the row
// revised first (`AgentImageRowAnchor.revised()`, the `imageContentRevised`
// path, which also clears the cell's cached measurement) and only then
// records the new shape. Fallback layouts do the same: consume the new
// width/decision, invalidate the cached size, and mark the row revised
// before recording the new measurement.
//
// Why these helpers exist: a `GeometryReader` in `.background` does not
// affect its parent's measurement, so it is the safe width/size source below
// iOS 16, where `onGeometryChange` (back-deployed to iOS 16 only) and
// `Layout` do not exist. On iOS 16+ prefer the native APIs; these helpers
// are the <16 lanes only.

import SwiftUI

// MARK: - Background geometry lane (below iOS 16)

/// The <16 lane of `onGeometryChangeCompat` (see CompatModifiers.swift):
/// mirrors `onGeometryChange(for:action:)` with a background
/// `GeometryReader`. Unlike the iOS 16+ lane — which keeps its exact
/// pre-existing behavior of treating the first value as a silent baseline —
/// this lane fires on the first measurement with `(newValue, newValue)`,
/// matching the native one-parameter form, which reports the initial
/// value when equipped. After that it fires only when
/// the transformed value changes, so an action that mutates layout state
/// cannot loop through this modifier.
struct CompatBackgroundGeometryChangeModifier<Value: Equatable>: ViewModifier {
  var transform: (GeometryProxy) -> Value
  var action: (Value, Value) -> Void

  @State private var previous: Value?

  func body(content: Content) -> some View {
    content.background {
      GeometryReader { proxy in
        // 1-param onChange (iOS 14+ in its deprecated perform form): the
        // two-parameter form this module shadows is iOS 17+.
        Color.clear
          .onAppear { report(transform(proxy)) }
          .onChange(of: transform(proxy)) { newValue in
            report(newValue)
          }
      }
    }
  }

  private func report(_ newValue: Value) {
    guard previous != newValue else { return }
    let oldValue = previous ?? newValue
    previous = newValue
    action(oldValue, newValue)
  }
}

// MARK: - Measured width (below iOS 16)

/// A view modifier that reports its laid-out width without affecting layout:
/// the measurer is a background `GeometryReader`, whose size never feeds
/// back into the parent's measurement.
///
/// The callback fires on the first measurement and then only when the width
/// changes, so consumers can store the value directly and clear any cached
/// measurement taken at the old width (see the hosted-cell contract in the
/// file header) without guarding against duplicate reports.
///
/// Limitation: this measures the width the parent actually laid the view out
/// at. A caller that needs the width a future layout *will* propose must
/// re-measure after that proposal lands; there is no pre-layout width on
/// iOS 15.
private struct CompatMeasuredWidthModifier: ViewModifier {
  var onWidth: (CGFloat) -> Void

  @State private var lastWidth: CGFloat?

  func body(content: Content) -> some View {
    content.background {
      GeometryReader { proxy in
        Color.clear
          .onAppear { report(proxy.size.width) }
          .onChange(of: proxy.size.width) { newWidth in
            report(newWidth)
          }
      }
    }
  }

  private func report(_ width: CGFloat) {
    guard lastWidth != width else { return }
    lastWidth = width
    onWidth(width)
  }
}

extension View {
  /// Reports this view's laid-out width to `onWidth`: once on first
  /// measurement, then only on change. The measurer sits in `.background`,
  /// so it never affects layout. The <16 width source for `Layout`
  /// fallbacks; on iOS 16+ prefer `onGeometryChange`.
  public func compatMeasuredWidth(_ onWidth: @escaping (CGFloat) -> Void) -> some View {
    modifier(CompatMeasuredWidthModifier(onWidth: onWidth))
  }

  /// Measures this view's ideal size (the size it takes with no proposed
  /// size, via a hidden `fixedSize` copy in `.background`) and reports it to
  /// `onMeasure` whenever it changes. The copy lives in `.background`, so
  /// it cannot affect the real layout; it is also invisible, non-interactive,
  /// and hidden from accessibility.
  ///
  /// Limitation: the content is rendered twice (foreground and the hidden
  /// fixed-size copy), so each copy carries its own `@State` and any
  /// `onAppear`/`task` side effect in the subtree runs twice. Keep the
  /// measured subtree free of such effects — leaf content only — and never
  /// feed `onMeasure`'s result back into the measured subtree's ideal size,
  /// or the measurement chases itself. Duplicate reports of the same size
  /// are suppressed either way.
  public func compatIdealSize(_ onMeasure: @escaping (CGSize) -> Void) -> some View {
    modifier(CompatIdealSizeModifier(onMeasure: onMeasure))
  }
}

// MARK: - Ideal size (below iOS 16)

/// The measurement channel for `compatIdealSize`: the hidden fixed-size
/// copy reports its size up through this key, and the modifier turns
/// preference changes into `onMeasure` calls.
public struct CompatIdealSizePreferenceKey: PreferenceKey {
  /// `nil` until the hidden copy has been laid out and measured. A measured
  /// `.zero` size is a real measurement and is not collapsed into this.
  public static var defaultValue: CGSize?

  public static func reduce(value: inout CGSize?, nextValue: () -> CGSize?) {
    // Last non-nil wins. Nil means "no measurement yet" and must never erase
    // a size already reported by an earlier child; a later report in layout
    // order is the fresher measurement of the same subtree (e.g. after a
    // proposal change re-lays the copy out). Component-wise max is rejected:
    // it could synthesize a size no subview ever reported (the widest width
    // from one child, the tallest height from another).
    if let next = nextValue() {
      value = next
    }
  }
}

private struct CompatIdealSizeModifier: ViewModifier {
  var onMeasure: (CGSize) -> Void

  @State private var lastReported: CGSize?

  func body(content: Content) -> some View {
    content
      .background {
        content
          .fixedSize()
          .opacity(0)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .background {
            GeometryReader { proxy in
              Color.clear.preference(key: CompatIdealSizePreferenceKey.self, value: proxy.size)
            }
          }
      }
      .onPreferenceChange(CompatIdealSizePreferenceKey.self) { size in
        guard let size, size != lastReported else { return }
        lastReported = size
        onMeasure(size)
      }
  }
}
