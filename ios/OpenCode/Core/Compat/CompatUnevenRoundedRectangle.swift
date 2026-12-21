import SwiftUI

/// iOS 15 fallback for `UnevenRoundedRectangle` (iOS 16+).
///
/// Draws the same per-corner rounded rect so call sites can keep their
/// existing radii. Uses a custom path (no iOS 16 API) and supports
/// `inset(by:)` for stroked overlays.
struct CompatUnevenRoundedRectangle: InsettableShape {
  var topLeadingRadius: CGFloat = 0
  var bottomLeadingRadius: CGFloat = 0
  var bottomTrailingRadius: CGFloat = 0
  var topTrailingRadius: CGFloat = 0
  var style: RoundedCornerStyle = .continuous
  var insetAmount: CGFloat = 0

  init(
    topLeadingRadius: CGFloat = 0,
    bottomLeadingRadius: CGFloat = 0,
    bottomTrailingRadius: CGFloat = 0,
    topTrailingRadius: CGFloat = 0,
    style: RoundedCornerStyle = .continuous
  ) {
    self.topLeadingRadius = topLeadingRadius
    self.bottomLeadingRadius = bottomLeadingRadius
    self.bottomTrailingRadius = bottomTrailingRadius
    self.topTrailingRadius = topTrailingRadius
    self.style = style
  }

  func path(in rect: CGRect) -> Path {
    let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
    guard r.width > 0, r.height > 0 else { return Path() }

    func clamp(_ value: CGFloat) -> CGFloat {
      let limit = min(r.width, r.height) / 2
      return min(max(0, value - insetAmount), max(0, limit))
    }

    let tl = clamp(topLeadingRadius)
    let bl = clamp(bottomLeadingRadius)
    let br = clamp(bottomTrailingRadius)
    let tr = clamp(topTrailingRadius)

    var p = Path()
    p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
    p.addQuadCurve(
      to: CGPoint(x: r.maxX, y: r.minY + tr),
      control: CGPoint(x: r.maxX, y: r.minY)
    )
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
    p.addQuadCurve(
      to: CGPoint(x: r.maxX - br, y: r.maxY),
      control: CGPoint(x: r.maxX, y: r.maxY)
    )
    p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
    p.addQuadCurve(
      to: CGPoint(x: r.minX, y: r.maxY - bl),
      control: CGPoint(x: r.minX, y: r.maxY)
    )
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
    p.addQuadCurve(
      to: CGPoint(x: r.minX + tl, y: r.minY),
      control: CGPoint(x: r.minX, y: r.minY)
    )
    p.closeSubpath()
    return p
  }

  func inset(by amount: CGFloat) -> Self {
    var copy = self
    copy.insetAmount += amount
    return copy
  }
}
