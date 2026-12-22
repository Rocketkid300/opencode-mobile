// iOS 15 compatibility layer: sheets and detents.
//
// Upstream uses `.presentationDetents` in 10 files (11 references),
// `.presentationDragIndicator` (3), `.presentationBackground` (2),
// `.presentationCornerRadius` (1).
// Availability:
//   - `.presentationDetents`              iOS 16.0
//   - `.presentationDragIndicator(_:)`    iOS 16.0
//   - `.presentationBackground(_:)`       iOS 16.4
//   - `.presentationCornerRadius(_:)`     iOS 16.4
//   - `.presentationContentInteraction`   iOS 16.4
// The selection-binding detents variant and content interaction are
// shimmed below (`presentationDetentsCompat(_:selection:)`,
// `presentationContentInteractionCompat(_:)`); `.height` detents
// forward natively on iOS 16+ and degrade to `.medium` in the bridge.
// The UIKit `UISheetPresentationController.detents` API (`.medium()`,
// `.large()`, `.custom`) is iOS 15+, which is what this shim uses below 16.
//
// The shim is a ViewModifier that walks up to the hosting sheet's
// presentation controller. It preserves the app's actual detent usage,
// which is exclusively `.medium`/`.large`/fraction pairs (per the audit of
// the 11 call sites).
//
// Status: Implementation prepared (first compile pending CI macOS build).

import SwiftUI
import UIKit

public enum CompatPresentationDetent: Sendable, Equatable {
  case large
  case medium
  case fraction(CGFloat)
  case height(CGFloat) // no iOS 15 equivalent: degrades to `.medium` below 16
}

/// Replaces `.presentationDetents([...])`.
///
/// - On iOS 16+ forwards to the native modifier (via `AnyShapeStyle`-free
///   native overload re-exported in the rewrite script).
/// - On iOS 15 applies detents through `UISheetPresentationController` the
///   next runloop turn, after the sheet is presented.
extension View {
  public func presentationDetentsCompat(_ detents: [CompatPresentationDetent]) -> some View {
    modifier(CompatPresentationDetentsModifier(detents: detents))
  }
}

private struct CompatPresentationDetentsModifier: ViewModifier {
  let detents: [CompatPresentationDetent]

  func body(content: Content) -> some View {
    if #available(iOS 16.0, *) {
      content.nativePresentationDetents(detents)
    } else {
      content
        .background(CompatDetentsBridge(detents: detents))
    }
  }
}

/// Replaces `.presentationDetents(_:selection:)` with a
/// `CompatPresentationDetent` selection binding.
///
/// On iOS 16+ the caller's binding is mapped to a native
/// `Binding<PresentationDetent>` (get: compat → native; set: the native
/// value matched back against this detent list, falling back to
/// `.large`/`.medium`), so programmatic resets and system settle
/// write-backs both keep working through the one compat binding. Below
/// 16 the UIKit bridge applies the detents and the binding is not
/// written back by the system (no selected-detent reporting there), so
/// `onChange` readers of the selection only fire on programmatic sets.
///
/// The two selection call sites (`RequestReviewView`,
/// `SessionView+ModelPicker`) both bind a native `PresentationDetent`
/// state today; they switch their state type to
/// `CompatPresentationDetent` (cases `.medium`/`.large` unchanged) so
/// this overload needs no site-specific generic or closure mapping.
extension View {
  public func presentationDetentsCompat(
    _ detents: [CompatPresentationDetent],
    selection: Binding<CompatPresentationDetent>
  ) -> some View {
    modifier(CompatPresentationDetentsSelectionModifier(selection: selection, detents: detents))
  }
}

private struct CompatPresentationDetentsSelectionModifier: ViewModifier {
  @Binding var selection: CompatPresentationDetent
  let detents: [CompatPresentationDetent]

  func body(content: Content) -> some View {
    if #available(iOS 16.0, *) {
      let projected = $selection
      let nativeSelection = Binding<PresentationDetent>(
        get: { projected.wrappedValue.nativePresentationDetent },
        set: { native in
          projected.wrappedValue =
            detents.first { $0.nativePresentationDetent == native }
            ?? (native == .large ? .large : .medium)
        })
      content.presentationDetents(
        Set(detents.map(\.nativePresentationDetent)),
        selection: nativeSelection)
    } else {
      content.background(CompatDetentsBridge(detents: detents))
    }
  }
}

/// Replaces `.presentationDragIndicator(_:).`
extension View {
  @ViewBuilder
  public func presentationDragIndicatorCompat(_ visibility: Visibility) -> some View {
    if #available(iOS 16.0, *) {
      self.presentationDragIndicator(visibility)
    } else {
      // UISheetPresentationController.grabber — applied by the same bridge.
      self.background(CompatGrabberBridge(visibility: visibility))
    }
  }
}

/// Replaces `.presentationBackground(_:)` (iOS 16.4+).
extension View {
  @ViewBuilder
  public func presentationBackgroundCompat<S: ShapeStyle>(_ style: S) -> some View {
    if #available(iOS 16.4, *) {
      self.presentationBackground(style)
    } else {
      // iOS 15–16.3 sheets are always system-material; ignore custom styles.
      self
    }
  }
}

/// Contract mirror of SwiftUI's `PresentationContentInteraction`
/// (iOS 16.4+), so call sites need no availability gate of their own
/// and no reference to the 16.4 type below that floor.
public enum CompatPresentationContentInteraction: Sendable, Equatable {
  case scrolls
  case resize
}

/// Replaces `.presentationContentInteraction(_:)` (iOS 16.4+).
///
/// Below 16.4 this is the identity: the sheet's content interaction is
/// the system default, so `.scrolls` degrades to the pre-16.4 behavior
/// (the sheet resizes under scroll instead of passing the scroll
/// through to its content) and nothing else changes.
extension View {
  @ViewBuilder
  public func presentationContentInteractionCompat(
    _ interaction: CompatPresentationContentInteraction
  ) -> some View {
    if #available(iOS 16.4, *) {
      switch interaction {
      case .scrolls: self.presentationContentInteraction(.scrolls)
      // This SDK's native `PresentationContentInteraction` has no
      // `.resize` member; resizing is the system-default interaction
      // (the pre-16.4 behavior below), so `.resize` is a no-op here.
      case .resize: self
      }
    } else {
      self
    }
  }
}

// MARK: - iOS 16+ native overloads

@available(iOS 16.0, *)
extension CompatPresentationDetent {
  fileprivate var nativePresentationDetent: PresentationDetent {
    switch self {
    case .large: return .large
    case .medium: return .medium
    case .fraction(let f): return .fraction(f)
    case .height(let h): return .height(h)
    }
  }
}

extension View {
  @available(iOS 16.0, *)
  fileprivate func nativePresentationDetents(_ detents: [CompatPresentationDetent]) -> some View {
    self.presentationDetents(
      Set(detents.map { d -> PresentationDetent in
        switch d {
        case .large: return .large
        case .medium: return .medium
        case .fraction(let f): return .fraction(f)
        case .height(let h): return .height(h)
        }
      })
    )
  }
}

// MARK: - iOS 15 UIKit bridge

/// Sits inside the presented sheet's view hierarchy, finds its
/// `UISheetPresentationController`, and applies detents.
private struct CompatDetentsBridge: UIViewControllerRepresentable {
  let detents: [CompatPresentationDetent]

  func makeUIViewController(context: Context) -> BridgeViewController {
    BridgeViewController(detents: detents)
  }

  func updateUIViewController(_ controller: BridgeViewController, context: Context) {
    controller.detents = detents
  }

  final class BridgeViewController: UIViewController {
    var detents: [CompatPresentationDetent] { didSet { apply() } }
    private var didApply = false

    init(detents: [CompatPresentationDetent]) {
      self.detents = detents
      super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unsupported") }

    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      apply()
    }

    func apply() {
      guard !didApply || detents != appliedDetents else { return }
      // Walk up: this bridge is a background child of the sheet's content.
      var current: UIViewController? = self
      var sheet: UISheetPresentationController?
      while let node = current {
        if let spc = node.presentationController as? UISheetPresentationController {
          sheet = spc
          break
        }
        current = node.presentingViewController ?? node.parent
      }
      guard let sheet else { return }
      sheet.detents = detents.map { d -> UISheetPresentationController.Detent in
        switch d {
        case .large: return .large()
        case .medium: return .medium()
        case .fraction(let f):
          // UIKit's `.custom` factory receives no detent context, so a
          // fraction cannot be computed from the sheet height here. Map it
          // to the nearest fixed detent: never collapse to a fraction-point
          // height (a 0.5 sheet must not become a 0.5pt sheet).
          if f <= 0.5 { return .medium() }
          return .large()
        case .height: return .medium()
        }
      }
      appliedDetents = detents
      didApply = true
    }

    private var appliedDetents: [CompatPresentationDetent] = []
  }
}

/// Applies `grabberIndicator` on iOS 15 for `.presentationDragIndicatorCompat`.
private struct CompatGrabberBridge: UIViewControllerRepresentable {
  let visibility: Visibility

  func makeUIViewController(context: Context) -> BridgeViewController {
    BridgeViewController(visibility: visibility)
  }

  func updateUIViewController(_ controller: BridgeViewController, context: Context) {
    controller.visibility = visibility
  }

  final class BridgeViewController: UIViewController {
    var visibility: Visibility { didSet { apply() } }

    init(visibility: Visibility) {
      self.visibility = visibility
      super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unsupported") }

    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      apply()
    }

    func apply() {
      var current: UIViewController? = self
      var sheet: UISheetPresentationController?
      while let node = current {
        if let spc = node.presentationController as? UISheetPresentationController {
          sheet = spc
          break
        }
        current = node.presentingViewController ?? node.parent
      }
      sheet?.prefersGrabberVisible = (visibility == .visible)
    }
  }
}
