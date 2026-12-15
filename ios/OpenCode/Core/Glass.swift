import SwiftUI

nonisolated enum GlassGeometry {
  /// Interactive glass's pressed outline does not clamp oversized radii like
  /// a resting RoundedRectangle path does. Pass it a radius that already fits.
  static func radius(_ radius: CGFloat, height: CGFloat) -> CGFloat {
    min(max(0, radius), max(0, height) / 2)
  }
}

extension View {
  /// Liquid Glass on iOS 26+, system materials below (CompatGlass policy),
  /// optionally tinted or interactive.
  func openCodeGlass<S: Shape>(in shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
    glassCompat(tint.map { CompatGlass.regular.tint($0) } ?? .regular, in: shape)
      .modifier(InteractiveGlassCompat(enabled: interactive))
  }

  /// Native prominent glass on iOS 26+, `.borderedProminent` below. Keeping
  /// this here prevents custom blue rectangles from drifting away from the
  /// platform's interaction and accessibility states.
  func openCodePrimaryButton() -> some View {
    buttonStyleGlassProminentCompat()
      .controlSize(.large)
  }

  /// Neutral companion to the primary action.
  func openCodeSecondaryButton() -> some View {
    buttonStyleGlassCompat()
      .controlSize(.large)
  }
}

/// `.interactive()` has no pre-26 equivalent on a bare surface; pressed-state
/// feedback comes from the control styles themselves. Kept as a no-op
/// modifier so call sites compile unchanged.
private struct InteractiveGlassCompat: ViewModifier {
  let enabled: Bool
  func body(content: Content) -> some View { content }
}
