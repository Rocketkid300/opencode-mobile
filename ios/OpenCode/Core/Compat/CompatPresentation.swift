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

// MARK: - iOS 16+ native overloads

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
          if #available(iOS 15.0, *) { return .custom { _ in f } }
          return f >= 0.5 ? .medium() : .large()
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
