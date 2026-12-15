// iOS 15/16 compatibility layer: iOS 17/18 SwiftUI animation and
// scroll-observation APIs.
//
// Inventory at the iOS 16 floor (full-source scan, opencode-mobile@dev):
//   - `Animation.spring(duration:bounce:)`   8 files / 17 sites (iOS 17)
//   - ``                  15 files / 16 sites (iOS 17)
//   - `.contentTransition(.opacity)`  ~14 sites (17-only
//     `.symbolEffect` content transition; `.opacity`/`.interpolate` are 16)
//   - `.keyframeAnimator(...)`               3 sites  (iOS 17) — MANUAL
//   - `.sensoryFeedback(...)`                2 sites  (iOS 17) — MANUAL
//   - `.onKeyPress(...)`                     1 site   (iOS 17) — MANUAL
//   - `.onScrollGeometryChange(...)`         7 sites  (iOS 18) — MANUAL
//   - `.scrollPosition(...)` + `ScrollPosition` type, 1 file (iOS 17) — MANUAL
//
// No `.snappy/.bouncy/.smooth` Animation call sites exist (the scan hits are
// the app's own interpolation functions, e.g. FloatingCallMath.smooth).
//
// The spring shadow below works because module-local declarations take
// precedence over imported ones: on an iOS 16 target the SDK's iOS 17
// `spring(duration:bounce:)` is unavailable, so ours is the only candidate.
//
// Status: Implementation prepared (Apple-side compile pending CI; Linux
// toolchain has no SwiftUI, so these are reviewed-by-eye until then).

import SwiftUI

extension Animation {
  /// iOS 17's perceptual-duration spring approximated on iOS 16's
  /// response/dampingFraction spring: response ≈ duration, dampingFraction =
  /// 1 − bounce (clamped to ≥ 0.15). A visual approximation, not a
  /// timing-faithful conversion; MotionRole's per-role springs
  /// (OpenCode/Core/Motion/MotionRole.swift:84) keep their character.
  static func spring(
    duration: TimeInterval,
    bounce: Double = 0,
    blendDuration: TimeInterval = 0
  ) -> Animation {
    .spring(
      response: duration,
      dampingFraction: max(0.15, min(1, 1 - bounce)),
      blendDuration: blendDuration
    )
  }
}

// The remaining 17/18 modifiers have no pre-17/18 behavior worth a shim:
// symbolEffect adds nothing to static symbols; contentTransition degrades to
// `.opacity` (rewrite script); keyframeAnimator sites keep their resting
// content via manual availability branches; onScrollGeometryChange features
// (overflow fades, divider shadows) render in their resting state.

// MARK: - Scroll offset watcher (replaces `.onScrollGeometryChange` for
// the vertical-offset case; the Overflow-shaped sites keep per-file helpers
// so their exact geometry math stays with them)

public struct ScrollOffsetWatcher: ViewModifier {
  @Binding var offset: CGFloat
  var onOffset: ((CGFloat) -> Void)?

  public init(offset: Binding<CGFloat>, onOffset: ((CGFloat) -> Void)? = nil) {
    _offset = offset
    self.onOffset = onOffset
  }

  public func body(content: Content) -> some View {
    if #available(iOS 18.0, *) {
      content.onScrollGeometryChange(for: CGFloat.self) { geometry in
        geometry.contentOffset.y + geometry.contentInsets.top
      } action: { _, new in
        offset = new
        onOffset?(new)
      }
    } else {
      // iOS 15–17: no scroll-geometry stream; the offset stays at its
      // initial value and dependent fades/collapse behavior rest.
      content
    }
  }
}

// MARK: - 16.1/17/18 smaller modifiers

extension View {
  /// Replaces `.fontDesign(_:)` (iOS 16.1). Pre-16.1 the design change is
  /// dropped (the only site styles a SHA reference; size/weight unchanged).
  @ViewBuilder
  public func fontDesignCompat(_ design: Font.Design?) -> some View {
    if #available(iOS 16.1, *) {
      self.fontDesign(design)
    } else {
      self
    }
  }

  /// Replaces `.defaultScrollAnchor(_, for: .alignment)` (iOS 17). Pre-17 the
  /// anchor is dropped (default leading alignment).
  @ViewBuilder
  public func defaultScrollAnchorCompat(_ point: UnitPoint) -> some View {
    if #available(iOS 17.0, *) {
      self.defaultScrollAnchor(point, for: .alignment)
    } else {
      self
    }
  }

  /// Replaces `.safeAreaBar(edge:spacing:)` (iOS 18) with `.safeAreaInset`
  /// (iOS 15), which has the same inset semantics without the 18-only
  /// bar/scroll-edge cooperation.
  @ViewBuilder
  public func safeAreaBarCompat(
    edge edge_: VerticalEdge,
    spacing: CGFloat? = nil,
    @ViewBuilder content: () -> some View
  ) -> some View {
    if #available(iOS 18.0, *) {
      self.safeAreaBar(edge: edge_, spacing: spacing, content: content)
    } else {
      self.safeAreaInset(edge: edge_, spacing: spacing, content: content)
    }
  }
}
