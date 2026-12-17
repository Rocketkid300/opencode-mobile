import SwiftUI

/// The one owner of a control's hit shape (OC-471, docs/architecture.md
/// "Tap targets"). A glass circle that lit up across its square while only
/// touches inside the circle counted let a corner tap fall through to the
/// transcript (OC-466); a frame that spread over its neighbour moved
/// VoiceOver's focus onto the mic (OC-465). Every icon or glass control
/// takes its shape from here, so what lights, what takes the tap and what
/// VoiceOver outlines are one rectangle. `scripts/correct-check.py`
/// (`tap-target`) flags controls that don't, and `TapTargetAuditTests`
/// taps each one's centre and corners before every release.
extension View {
  /// At least 44 pt (or `minSize` when larger), taking touches and VoiceOver's frame across
  /// the whole rectangle. Apply it to a control's label, outermost. A label
  /// shared by controls that pin their own VoiceOver frame on the button
  /// (the composer's trailing control) passes `accessibility: false`: a
  /// second accessibility shape inside the button spreads its frame back
  /// over the mic beside it (62e028e9).
  ///
  /// `lowered` moves the whole rectangle that far down without moving the
  /// label, keeping its full size: a control just under text reaches away
  /// from it (the composer's model chip). Only for bare-text labels with no
  /// visible edge; a glass or circle face keeps its target on the face. A
  /// button that pins its own
  /// VoiceOver frame lowers it by the same amount
  /// (`openCodeAccessibilityTarget(lowered:)`).
  @ViewBuilder
  func openCodeTapTarget(minSize: CGFloat = 44, accessibility: Bool = true, lowered: CGFloat = 0) -> some View {
    let minimum = max(44, minSize)
    let shape = Rectangle().offset(y: lowered)
    let target = frame(minWidth: minimum, minHeight: minimum).contentShape(.interaction, shape)
    if accessibility {
      target.openCodeAccessibilityContentShape(shape)
    } else {
      target
    }
  }

  /// `.contentShape(.accessibility, shape)` (iOS 17+) without naming the
  /// kind below: pre-17 there is no separate VoiceOver shape kind, so the
  /// interaction shape is the VoiceOver shape (the same rectangle in every
  /// current use, so nothing moves).
  @ViewBuilder
  func openCodeAccessibilityContentShape<S: Shape>(_ shape: S) -> some View {
    if #available(iOS 17.0, *) {
      contentShape(.accessibility, shape)
    } else {
      contentShape(shape)
    }
  }

  /// `.animation(_:) { $0.opacity(...) }` (iOS 17+) for the case this app
  /// uses it: opacity pinned to a condition. The native transform runs on
  /// iOS 17+; below, the opacity is set directly and keyed on the same
  /// condition, which animates the same change.
  @ViewBuilder
  func openCodeConditionalOpacity(
    _ animation: Animation?, value: Bool, trueValue: Double, falseValue: Double
  ) -> some View {
    if #available(iOS 17.0, *) {
      self.animation(animation) { $0.opacity(value ? trueValue : falseValue) }
    } else {
      opacity(value ? trueValue : falseValue)
        .animation(animation, value: value)
    }
  }

  /// VoiceOver's frame for a button whose label takes
  /// `openCodeTapTarget(accessibility: false, lowered:)`: the button's own
  /// rectangle, lowered with its target.
  func openCodeAccessibilityTarget(lowered: CGFloat = 0) -> some View {
    openCodeAccessibilityContentShape(Rectangle().offset(y: lowered))
  }

  /// A glass circle control's face: the label centred in a `size` square on
  /// interactive glass, its whole square the target.
  func openCodeGlassCircle(_ size: CGFloat = 44, tint: Color? = nil) -> some View {
    frame(width: size, height: size)
      .openCodeGlass(in: .circle, interactive: true, tint: tint)
      .openCodeTapTarget(minSize: size)
  }
}
