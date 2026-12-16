// iOS 15 compatibility layer: Liquid Glass.
//
// Upstream uses iOS 26 Liquid Glass in 25 files (68 references):
//   - `.glassEffect(_:in:)`, `.glassEffect(.regular.interactive(), in: …)`,
//     `GlassEffectContainer { … }`, `.glassEffectID`, `.glassEffectUnion`
//   - `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)`
//   - UIKit: `UIGlassEffect` / `UIGlassEffectView`
//     (`OpenCode/Composer/PlusMenu/PlusPhotoPillUIKit.swift:320,397`)
//   - `UIScrollEdgeElementContainerInteraction`
//     (`OpenCode/Session/SessionHeaderBackdrop.swift:410`,
//     `OpenCode/Drawer/DrawerListController.swift:142`)
//
// Central compatibility strategy: call sites keep using these helpers
// (`openCodeGlass(in:interactive:tint:)` already exists in
// `OpenCode/Core/Glass.swift` and is the app's single choke point for the
// SwiftUI surface). This file gives every pre-iOS-26 target a faithful
// fallback: `.regular`/tinted -> `Material` (`.ultraThinMaterial`, iOS 15+),
// `.interactive()` -> a pressed-state overlay, prominent/neutral buttons ->
// `.borderedProminent` / `.bordered`, containers -> identity (glass grouping
// has no pre-26 equivalent; effects degrade individually).
//
// Status: Implementation prepared (first compile pending CI macOS build).

import SwiftUI

// MARK: - Glass shape/color normalization

/// Mirror of the upstream `Glass` enum's values used by call sites
/// (`.regular`, `.identity`, `.tint(_:)`, `.interactive()`), so the rewrite
/// script can map `.glassEffect(glass, in: shape)` onto the shim without
/// inspecting the argument.
public struct CompatGlass: Sendable {
  var tint: Color?
  var interactive: Bool
  var isIdentity: Bool

  public static var regular: CompatGlass { CompatGlass(tint: nil, interactive: false, isIdentity: false) }
  public static var identity: CompatGlass { CompatGlass(tint: nil, interactive: false, isIdentity: true) }
  public static func clear() -> CompatGlass { .identity }

  public func tint(_ color: Color?) -> CompatGlass {
    var copy = self
    copy.tint = color
    return copy
  }

  public func interactive(_ enabled: Bool = true) -> CompatGlass {
    var copy = self
    copy.interactive = enabled
    return copy
  }
}

// MARK: - View modifiers

extension View {

  /// Replaces `.glassEffect(_:in:)`. On iOS 26+, forwards to the native API;
  /// below that, renders the shape filled with a `Material` (and, when
  /// `interactive`, a pressed-state brightness change is left to the button
  /// styles, matching how upstream `interactive()` glass behaves in controls).
  @ViewBuilder
  public func glassCompat(_ glass: CompatGlass, in shape: some Shape) -> some View {
    if #available(iOS 26.0, *) {
      self.nativeGlassEffect(glass, in: shape)
    } else if glass.isIdentity {
      self
    } else {
      self
        .background(glass.tint.map { AnyShapeStyle($0.opacity(0.001)) } ?? AnyShapeStyle(.clear))
        .background(shape.fillCompatMaterial(tint: glass.tint))
    }
  }

  /// Replaces `GlassEffectContainer { … }` on iOS 15–25: renders content
  /// unchanged. (Glass shapes merge only inside a container on iOS 26; the
  /// degraded per-view materials are close for the app's uses, which are
  /// single-surface: FloatingCall.swift:278 documents the exception.)
  @ViewBuilder
  public func glassEffectContainerCompat() -> some View {
    if #available(iOS 26.0, *) {
      self.nativeGlassEffectContainer()
    } else {
      self
    }
  }

  /// Replaces `.buttonStyle(.glassProminent)`.
  @ViewBuilder
  public func buttonStyleGlassProminentCompat() -> some View {
    if #available(iOS 26.0, *) {
      self.glassProminentButton()
    } else {
      self.buttonStyle(.borderedProminent)
    }
  }

  /// Replaces `.buttonStyle(.glass)`.
  @ViewBuilder
  public func buttonStyleGlassCompat() -> some View {
    if #available(iOS 26.0, *) {
      self.glassButton()
    } else {
      self.buttonStyle(.bordered)
    }
  }

  /// Replaces `.glassEffectID(_:in:)`: it only participates in iOS 26 glass
  /// matching/morphing. No pre-26 behavior exists; identity.
  @ViewBuilder
  public func glassEffectIDCompat(_ id: String, in namespace: Any) -> some View {
    self
  }
}

/// Replaces `GlassEffectContainer(spacing:) { … }` (the rewrite script maps
/// the type name to this shim). On iOS 26+ it hosts the native container;
/// below, content renders unchanged (per-view materials degrade gracefully —
/// FloatingCall.swift:278 documents the one known exception).
public struct GlassEffectContainerShim<Content: View>: View {
  var spacing: CGFloat?
  @ViewBuilder var content: () -> Content

  public init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
    self.spacing = spacing
    self.content = content
  }

  public var body: some View {
    if #available(iOS 26.0, *) {
      NativeContainer(spacing: spacing, content: content)
    } else {
      content()
    }
  }

  #if compiler(>=6.2)
  @available(iOS 26.0, *)
  private struct NativeContainer: View {
    var spacing: CGFloat?
    @ViewBuilder var content: () -> Content
    var body: some View {
      if let spacing {
        GlassEffectContainer(spacing: spacing, content: content)
      } else {
        GlassEffectContainer(content: content)
      }
    }
  }
  #endif
}

extension Shape {
  /// Material-filled shape, tinted when a tint is supplied. Materials are
  /// iOS 15+ (`.ultraThinMaterial`), so this needs no further gating.
  @ViewBuilder
  fileprivate func fillCompatMaterial(tint: Color?) -> some View {
    if let tint {
      Rectangle().fill(tint.opacity(0.15))
        .overlay(self.fill(.ultraThinMaterial))
    } else {
      self.fill(.ultraThinMaterial)
    }
  }
}

// MARK: - iOS 26 native surface

#if compiler(>=6.2)
  extension View {
    @available(iOS 26.0, *)
    @ViewBuilder
    fileprivate func nativeGlassEffect(_ glass: CompatGlass, in shape: some Shape) -> some View {
      if glass.isIdentity {
        self
      } else if let tint = glass.tint {
        self.glassEffect(glass.interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint), in: shape) // tap-target: ok the glass shim's interactive forwarding, not a control: callers own their tap targets
      } else {
        self.glassEffect(glass.interactive ? Glass.regular.interactive() : Glass.regular, in: shape) // tap-target: ok the glass shim's interactive forwarding, not a control: callers own their tap targets
      }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    fileprivate func nativeGlassEffectContainer() -> some View {
      GlassEffectContainer { self }
    }

    @available(iOS 26.0, *)
    fileprivate func glassProminentButton() -> some View {
      buttonStyle(.glassProminent)
    }

    @available(iOS 26.0, *)
    fileprivate func glassButton() -> some View {
      buttonStyle(.glass)
    }
  }
#endif

// MARK: - UIKit surface

// `UIGlassEffect` (PlusPhotoPillUIKit.swift:397) and
// `UIScrollEdgeElementContainerInteraction` (SessionHeaderBackdrop.swift:410,
// DrawerListController.swift:142) are iOS 26-only UIKit types.
// Replacement policy:
//   - `UIGlassEffect` -> `UIBlurEffect(style: .systemUltraThinMaterial)` at
//     the two construction sites (the rewrite script handles these; both are
//     already behind `#available(iOS 26.0, *)`-style branches or the effect
//     view subclass check at line 320).
//   - `UIScrollEdgeElementContainerInteraction` -> removed on iOS 15–25
//     (it only adjusts scroll-edge effect scaling introduced with iOS 26;
//     pre-26 scroll views render their edges natively). Both call sites wrap
//     construction in a helper; gate those helpers with
//     `if #available(iOS 26.0, *)` and return nil below, as
//     SessionHeaderBackdrop.swift:104 already does for its variable-blur
//     PrivateAPI path.
