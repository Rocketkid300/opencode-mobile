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
    // motion-allow: raw-spring -- this shadow IS the pre-17 implementation of spring(duration:bounce:); response/dampingFraction is its only formulation
    .spring(
      response: duration,
      dampingFraction: max(0.15, min(1, 1 - bounce)),
      blendDuration: blendDuration
    )
  }

  /// iOS 17's perceptual `.smooth(duration:)` shadowed the same way as
  /// `spring(duration:bounce:)` above (module-local declaration wins on a
  /// sub-17 target). Smooth is the default perceptual curve, so an ease-in-out
  /// of the same duration is the faithful pre-17 approximation; there are no
  /// `.bouncy`/`.snappy` call sites to shadow. Audit 2026-12-16: 1 app site
  /// (SessionView+ComposerControls) + 1 test site.
  static func smooth(duration: TimeInterval = 0.35, extraBounce: Double = 0) -> Animation {
    // motion-allow: bare-system-curve -- this shadow IS the pre-17 implementation of smooth(duration:); easeInOut is its resting curve
    .easeInOut(duration: duration)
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

  /// Replaces `.defaultScrollAnchor(_, for: .alignment)` (iOS 18 per the
  /// Xcode 26 SDK; DeepAI's iOS 17 gate was wrong, run 49779892633). Below
  /// 18 the anchor is dropped (default leading alignment).
  @ViewBuilder
  public func defaultScrollAnchorCompat(_ point: UnitPoint) -> some View {
    if #available(iOS 18.0, *) {
      self.defaultScrollAnchor(point, for: .alignment)
    } else {
      self
    }
  }

  /// Replaces `.safeAreaBar(edge:spacing:)` with `.safeAreaInset`
  /// (iOS 15), which has the same inset semantics without the
  /// bar/scroll-edge cooperation. The Xcode 26 SDK annotates safeAreaBar
  /// iOS 26+ (DeepAI's iOS 18 gate was wrong, run 49779892633).
  @ViewBuilder
  public func safeAreaBarCompat(
    edge edge_: VerticalEdge,
    spacing: CGFloat? = nil,
    @ViewBuilder content: () -> some View
  ) -> some View {
    if #available(iOS 26.0, *) {
      self.safeAreaBar(edge: edge_, spacing: spacing, content: content)
    } else {
      self.safeAreaInset(edge: edge_, spacing: spacing, content: content)
    }
  }
}

// MARK: - registerForTraitChanges compat (iOS 17+; 18 call sites)

/// Retains the native registration on iOS 17+ (dropping it unregisters).
final class CompatTraitRegistration {
  var native: Any?

  init(native: Any?) {
    self.native = native
  }
}

/// `registerForTraitChanges` is iOS 17+, and so is the `UITrait` metatype
/// currency its signature uses. A protocol (not concrete-class extensions)
/// so `Self` in the handler stays polymorphic per call site, and the
/// parameter is `[Any.Type]` at this floor (`UITraitDefinition` is itself
/// iOS 17+, run 49800314905; `[Any.Type]` accepts class and struct trait
/// metatypes alike). Inside the iOS 17 branch they cast to `UITrait.Type` for the
/// native call. Below iOS 17 there is no registration mechanism an extension
/// can hook (`traitCollectionDidChange` is a per-class override), so the
/// handler stays dormant and trait-driven refreshes wait for the next
/// layout/reuse pass. Converting the self-registering sites to
/// `traitCollectionDidChange` overrides is Stage-2 cleanup (runs
/// 49782480489/49785514314/49795164644; 18 sites).
protocol CompatTraitObservable: AnyObject {}

extension CompatTraitObservable {
  @discardableResult
  func registerForTraitChangesCompat(
    _ traits: [Any.Type],
    handler: @escaping (Self, UITraitCollection) -> Void
  ) -> CompatTraitRegistration {
    if #available(iOS 17.0, *) {
      // `UITrait` is itself `any UITraitDefinition.Type`, so casting to
      // `UITrait.Type` yields a metatype-of-metatype the native call
      // rejects (run 49804719734); cast to `UITrait` and annotate
      // `[UITrait]`. The `is` checks + force casts give concrete
      // UIView/UIViewController receivers — `self as? UIView` stays
      // `Self`-typed in a protocol extension, which then demands
      // `Self: UITraitEnvironment` at the call; the wrapped handler
      // pins the registration's object type to the concrete receiver
      // and casts back to the call-site `Self`.
      let nativeTraits: [UITrait] = traits.compactMap { $0 as? UITrait }
      if self is UIView {
        let view = self as! UIView
        return CompatTraitRegistration(native: view.registerForTraitChanges(nativeTraits) { (object: UIView, collection: UITraitCollection) in
          handler(object as! Self, collection)
        })
      }
      if self is UIViewController {
        let controller = self as! UIViewController
        return CompatTraitRegistration(native: controller.registerForTraitChanges(nativeTraits) { (object: UIViewController, collection: UITraitCollection) in
          handler(object as! Self, collection)
        })
      }
    }
    return CompatTraitRegistration(native: nil)
  }
}

extension UIView: CompatTraitObservable {}

extension UIViewController: CompatTraitObservable {}

// MARK: - onChange(of:initial:_:) shadow (iOS 17+; ~200 call sites)

/// The two-parameter `onChange` (old/new values, optional initial fire) is
/// iOS 17+. This module-local shadow has the SDK's exact signature, so it
/// wins over the imported one at the iOS 15/16 floor; the one-parameter
/// (new-value) form still resolves to the SDK's deprecated perform API at
/// its few call sites. Previous-value tracking lives in the modifier's
/// `@State`; `initial: true` fires once on appear with (value, value),
/// matching the native contract. First CI diagnostics: run 49735693787.
private struct OnChangeCompatModifier<Value: Equatable>: ViewModifier {
  var value: Value
  var initial: Bool
  var action: (Value, Value) -> Void

  @State private var previous: Value?

  func body(content: Content) -> some View {
    content
      .onAppear {
        if previous == nil {
          previous = value
          if initial { action(value, value) }
        }
      }
      // Deprecated single-parameter perform API (iOS 14+): the new value.
      .onChange(of: value) { newValue in
        if let previous, previous != newValue {
          action(previous, newValue)
        }
        previous = newValue
      }
  }
}

extension View {
  public func onChange<Value: Equatable>(
    of value: Value,
    initial: Bool = false,
    _ action: @escaping (_ oldValue: Value, _ newValue: Value) -> Void
  ) -> some View {
    modifier(OnChangeCompatModifier(value: value, initial: initial, action: action))
  }
}

// MARK: - Audit 2026-12-16 additions (surfaces the first census missed)

/// Two-parameter `onGeometryChange` (old/new values) is iOS 18+; the
/// one-parameter form is back-deployed to iOS 16 only — NOT iOS 15 — so
/// below 16 this shim cannot forward to it. Only 2 call sites use the
/// two-parameter form (AttachmentPicker's anchor sampler,
/// SessionView+PhotoSheet's detent tracker); both were renamed to
/// `onGeometryChangeCompat`. Above 16 the shim layers old-value tracking
/// on the native one-parameter form via `@State`; the first observed
/// value fires `(new, new)`, matching the native one-parameter form's
/// initial fire (61 converted call sites assign state on first layout
/// and would otherwise sit at defaults). Below 16,
/// `CompatBackgroundGeometryChangeModifier` (CompatLayout.swift) measures
/// through a background `GeometryReader` instead, with the same first
/// fire. The original two call sites guard `oldSize != newSize` /
/// viewport-change, so the initial `(new, new)` fire is a no-op for them.
@available(iOS 16.0, *)
private struct OnGeometryChangeCompatModifier<Value: Equatable>: ViewModifier {
  var transform: (GeometryProxy) -> Value
  var action: (Value, Value) -> Void

  @State private var previous: Value?

  func body(content: Content) -> some View {
    content.onGeometryChange(for: Value.self) { transform($0) } action: { newValue in
      if let previous {
        if previous != newValue {
          action(previous, newValue)
        }
      } else {
        // Match native 1-param initial fire (see header note).
        action(newValue, newValue)
      }
      previous = newValue
    }
  }
}

extension View {
  @ViewBuilder
  public func onGeometryChangeCompat<Value: Equatable>(
    for type: Value.Type = Value.self,
    _ transform: @escaping (GeometryProxy) -> Value,
    action: @escaping (_ oldValue: Value, _ newValue: Value) -> Void
  ) -> some View {
    if #available(iOS 16.0, *) {
      modifier(OnGeometryChangeCompatModifier(transform: transform, action: action))
    } else {
      modifier(CompatBackgroundGeometryChangeModifier(transform: transform, action: action))
    }
  }

  /// Replaces `.scrollBounceBehavior(_:axes:)` (iOS 16.4+). Below 16.4 the
  /// system default bounce applies (no pre-16.4 equivalent exists).
  @ViewBuilder
  public func scrollBounceBehaviorCompat(
    _ behavior: CompatScrollBounceBehavior,
    axes: Axis.Set = .vertical
  ) -> some View {
    if #available(iOS 16.4, *) {
      let native: ScrollBounceBehavior = behavior == .basedOnSize ? .basedOnSize : .always
      self.scrollBounceBehavior(native, axes: axes)
    } else {
      self
    }
  }

  /// Replaces `.contentMargins(_:_:for:)` (iOS 17+, `.scrollContent`
  /// placement). Pre-17 approximation: plain padding on the container.
  /// For `.top` on a List/Form this reads the same; for `.bottom` on a
  /// ScrollView (PlusPhotoSheet) it does not add scrollable inset and the
  /// footer-clearance needs a device visual check at Stage 2.
  @ViewBuilder
  public func contentMarginsCompat(_ edges: Edge.Set, _ length: CGFloat?) -> some View {
    if #available(iOS 17.0, *) {
      self.contentMargins(edges, length, for: .scrollContent)
    } else if let length {
      self.padding(edges, length)
    } else {
      self
    }
  }

  /// Replaces `.matchedTransitionSource(id:in:)` (iOS 18+ zoom transitions).
  /// No pre-18 equivalent; identity. The matching `.navigationTransition`
  /// call sites were deleted (2 sites) rather than shimmed, since a zoom
  /// transition type cannot be expressed pre-18.
  public func matchedTransitionSourceCompat<ID: Hashable>(
    id: ID,
    in namespace: Namespace.ID
  ) -> some View {
    self
  }
}

// MARK: - listSectionSpacingCompat + visualEffectCompat (iOS 17+)

extension View {
  /// Replaces `.listSectionSpacing(_:)` (iOS 17+). Below 17 there is no
  /// section-spacing control, so this is identity and lists keep the
  /// system-default spacing. The CGFloat form forwards as the native
  /// `.custom(_:)` (`ListSectionSpacing` is never named outside the
  /// gated branch).
  @ViewBuilder
  public func listSectionSpacingCompat(_ spacing: CGFloat) -> some View {
    if #available(iOS 17.0, *) {
      self.listSectionSpacing(.custom(spacing))
    } else {
      self
    }
  }

  /// The `.compact` form of `listSectionSpacingCompat(_:)` (the native
  /// values are iOS 17 `ListSectionSpacing`s, mirrored by
  /// `CompatListSectionSpacing` so the type is nameable pre-17).
  @ViewBuilder
  public func listSectionSpacingCompat(_ spacing: CompatListSectionSpacing) -> some View {
    if #available(iOS 17.0, *) {
      if case .compact = spacing {
        self.listSectionSpacing(.compact)
      } else if case let .custom(value) = spacing {
        self.listSectionSpacing(.custom(value))
      }
    } else {
      self
    }
  }

  /// Replaces `.visualEffect { content, geometry in … }` (iOS 17+). The
  /// native content placeholder (`EmptyVisualEffect`, iOS 17+) cannot be
  /// named in a signature at this floor, so the effect receives
  /// `CompatVisualEffectContent` — an offset-only mirror covering the two
  /// call sites (glass handoff, morph placement) — and the gated branch
  /// replays that offset on the native placeholder. Below 17 this is
  /// identity: the offset assist is dropped and layout is unchanged (the
  /// handoff still fades; the morph loses only its drag-down render offset).
  @ViewBuilder
  public func visualEffectCompat(
    _ effect: @escaping @Sendable (CompatVisualEffectContent, GeometryProxy) -> CompatVisualEffect
  ) -> some View {
    if #available(iOS 17.0, *) {
      self.visualEffect { content, proxy in
        let result = effect(CompatVisualEffectContent(), proxy)
        return content.offset(CGSize(width: result.x, height: result.y))
      }
    } else {
      self
    }
  }
}

/// Mirror of the native iOS 17 `ListSectionSpacing` values this app uses
/// (`.default` has no call site, and pre-17 every value is identity anyway).
public enum CompatListSectionSpacing {
  case compact
  case custom(CGFloat)
}

/// Offset-only mirror of the native `visualEffect` placeholder/result
/// (see `visualEffectCompat`): carries an offset out of the effect closure.
public struct CompatVisualEffectContent: Sendable {
  public init() {}

  public func offset(x: CGFloat = 0, y: CGFloat = 0) -> CompatVisualEffect {
    CompatVisualEffect(x: x, y: y)
  }

  public func offset(_ offset: CGSize) -> CompatVisualEffect {
    CompatVisualEffect(x: offset.width, y: offset.height)
  }
}

/// The offset a `visualEffectCompat` effect produced.
public struct CompatVisualEffect: Sendable {
  var x: CGFloat
  var y: CGFloat
}

/// Mirror of the iOS 16.4 `ScrollBounceBehavior` values the app uses, so
/// call sites keep their `.basedOnSize` / `.always` spelling.
public enum CompatScrollBounceBehavior {
  case basedOnSize
  case always
}

// MARK: - LabeledContent + PasteButton compat (iOS 16.0+)

/// Replaces `LabeledContent` (iOS 16.0+; 29 sites in 13 files). The
/// initializer set mirrors the native one the sites use — a no-title
/// `value`/`label` builder pair, title + value builder, and title + `String`
/// value, in both `LocalizedStringKey` and `StringProtocol` title forms — so
/// a call site converts by renaming the type alone. On iOS 16+ the builders
/// forward verbatim to the native view. Below 16 the fallback is a
/// first-text-baseline `HStack`: primary label, spacer, secondary value,
/// combined into one accessibility element like the native view. Explicit
/// styling inside a builder still wins (the local `foregroundStyle` sits
/// closer to the leaf than the fallback's), and fonts applied outside the
/// view propagate through the stack as they do through the native one.
public struct CompatLabeledContent<Label: View, Value: View>: View {
  private var value: () -> Value
  private var label: () -> Label

  public init(
    @ViewBuilder value: @escaping () -> Value,
    @ViewBuilder label: @escaping () -> Label
  ) {
    self.value = value
    self.label = label
  }

  @ViewBuilder
  public var body: some View {
    if #available(iOS 16.0, *) {
      LabeledContent {
        value()
      } label: {
        label()
      }
    } else {
      HStack(alignment: .firstTextBaseline) {
        label()
          .foregroundStyle(.primary)
        Spacer()
        value()
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)
    }
  }
}

public extension CompatLabeledContent where Label == Text {
  /// Title-key form with a builder value; the label is the localized title.
  init(_ titleKey: LocalizedStringKey, @ViewBuilder value: @escaping () -> Value) {
    self.init(value: value, label: { Text(titleKey) })
  }

  /// `String` title form with a builder value.
  init<S: StringProtocol>(_ title: S, @ViewBuilder value: @escaping () -> Value) {
    self.init(value: value, label: { Text(title) })
  }
}

public extension CompatLabeledContent where Label == Text, Value == Text {
  /// Title-key form with a `String` value.
  init(_ titleKey: LocalizedStringKey, value: String) {
    self.init(value: { Text(value) }, label: { Text(titleKey) })
  }

  /// `String` title form with a `String` value.
  init<S: StringProtocol>(_ title: S, value: String) {
    self.init(value: { Text(value) }, label: { Text(title) })
  }
}

import UIKit

/// Replaces `PasteButton(payloadType:action:)` (iOS 16.0+; 1 site:
/// DiagnosticsView's tune-page pairing). On iOS 16+ forwards verbatim.
/// Below 16 a `Button` with the native PasteButton label (clipboard icon +
/// "Paste", so a site's `.labelStyle(.titleOnly)` drops the icon the same
/// way) reads the pasteboard's string through the injected-client-free
/// direct read and reports it as the single-element payload — the site
/// takes the first string either way. Fidelity notes: the fallback button
/// is always enabled (the native control dims when nothing pasteable is
/// present), and a direct read can raise the system paste banner that the
/// iOS 16 control avoids.
public struct CompatPasteButton: View {
  private var action: ([String]) -> Void

  public init(payloadType: String.Type, action: @escaping ([String]) -> Void) {
    self.action = action
  }

  @ViewBuilder
  public var body: some View {
    if #available(iOS 16.0, *) {
      PasteButton(payloadType: String.self) { action($0) }
    } else {
      Button {
        if let text = UIPasteboard.general.string { action([text]) } // correct-allow: view-side-effects -- iOS 15 PasteButton fallback inside the compat shim; PasteboardClient is not compiled into the Share target that also builds this file (expires 2027-06-17, approved by Kit)
      } label: {
        Label {
          Text("Paste")
        } icon: {
          Image(systemName: "doc.on.clipboard")
        }
      }
    }
  }
}

// MARK: - iOS 16 modifier batch (scrollIndicators / contentTransition /
// symbolRenderingMode / scrollDismissesKeyboard / scrollClipDisabled)
//
// Verified minimums at the iOS 15 floor flip (all break at 15.0):
//   - `.scrollIndicators(_:)`        iOS 16.0 (the `Visibility` type itself
//     is iOS 15, so its signature can name it directly, as
//     `presentationDragIndicatorCompat` already does)
//   - `.contentTransition(_:)`       iOS 16.0; `ContentTransition` type is
//     also 16.0 and its `.numericText` case is 17.0, so the signature must
//     use the `CompatContentTransition` mirror below
//   - `.symbolRenderingMode(_:)`     iOS 16.0; `SymbolRenderingMode` is
//     likewise 16.0-only, hence the `CompatSymbolRenderingMode` mirror
//   - `.scrollDismissesKeyboard(_:)` iOS 16.0; `ScrollDismissBehavior` is
//     16.0-only, hence the `CompatScrollDismissBehavior` mirror
//   - `.scrollClipDisabled()`        iOS 17.0 (not 16.0): forwarded only
//     where the native modifier exists, identity below 17
//
// Degradation below each native floor is identity (the view renders as if
// the modifier were absent): scroll indicators fall back to the system
// default, content swaps without a transition, symbols render in their
// default rendering mode, keyboard dismissal follows the system default,
// and scroll views clip at their bounds.

/// Mirror of the iOS 16 `ContentTransition` values this app uses, so call
/// sites keep their `.opacity` / `.interpolate` / `.identity` spelling
/// without naming the 16-only type (and the 17-only `.numericText` case
/// the mixed Reduce-Motion sites need) at the iOS 15 floor.
public enum CompatContentTransition {
  case opacity
  case interpolate
  case identity
  case numericText(Double)
}

/// Mirror of the iOS 16 `SymbolRenderingMode` values this app uses.
public enum CompatSymbolRenderingMode {
  case monochrome
  case hierarchical
  case palette
}

/// Mirror of the iOS 16 `ScrollDismissBehavior` values this app uses.
public enum CompatScrollDismissBehavior {
  case interactively
  case immediately
  case never
}

/// Mirror of the iOS 16 `ScrollIndicatorVisibility` values this app uses.
public enum CompatScrollIndicatorVisibility {
  case automatic
  case visible
  case hidden
}

extension View {
  /// Replaces `.scrollIndicators(_:)` (iOS 16.0). Below 16 the system
  /// default indicators apply. The parameter is a mirror enum because
  /// the native `ScrollIndicatorVisibility` type is itself iOS 16+
  /// and must not appear in a signature at the iOS 15 floor (run
  /// 50076893632: `Visibility` is a different type than the native
  /// parameter expects).
  @ViewBuilder
  public func scrollIndicatorsCompat(_ visibility: CompatScrollIndicatorVisibility) -> some View {
    if #available(iOS 16.0, *) {
      switch visibility {
      case .automatic: self.scrollIndicators(.automatic)
      case .visible: self.scrollIndicators(.visible)
      case .hidden: self.scrollIndicators(.hidden)
      }
    } else {
      self
    }
  }

  /// Replaces `.scrollContentBackground(_:)` (iOS 16.0). Below 16 the
  /// system default list/form background applies.
  @ViewBuilder
  public func scrollContentBackgroundCompat(_ visibility: Visibility) -> some View {
    if #available(iOS 16.0, *) {
      self.scrollContentBackground(visibility)
    } else {
      self
    }
  }

  /// Replaces `.contentTransition(_:)` (iOS 16.0). Below 16 there is no
  /// transition (content swaps instantly). `.numericText` is 17-only
  /// natively: on 16 it cross-fades with `.opacity` (the behavior the
  /// pre-shim numeric helpers already had there), below 16 it is identity
  /// like every other case.
  @ViewBuilder
  public func contentTransitionCompat(_ transition: CompatContentTransition) -> some View {
    if #available(iOS 16.0, *) {
      if case .opacity = transition {
        self.contentTransition(.opacity)
      } else if case .interpolate = transition {
        self.contentTransition(.interpolate)
      } else if case .identity = transition {
        self.contentTransition(.identity)
      } else if case let .numericText(value) = transition {
        if #available(iOS 17.0, *) {
          self.contentTransition(.numericText(value: value))
        } else {
          self.contentTransition(.opacity)
        }
      } else {
        self
      }
    } else {
      self
    }
  }

  /// Replaces `.symbolRenderingMode(_:)` (iOS 16.0). Below 16 symbols
  /// render in their default mode (palette/hierarchical tinting dropped).
  @ViewBuilder
  public func symbolRenderingModeCompat(_ mode: CompatSymbolRenderingMode) -> some View {
    if #available(iOS 16.0, *) {
      if case .monochrome = mode {
        self.symbolRenderingMode(.monochrome)
      } else if case .hierarchical = mode {
        self.symbolRenderingMode(.hierarchical)
      } else if case .palette = mode {
        self.symbolRenderingMode(.palette)
      } else {
        self
      }
    } else {
      self
    }
  }

  /// Replaces `.scrollDismissesKeyboard(_:)` (iOS 16.0). Below 16 the
  /// system-default keyboard dismissal applies.
  @ViewBuilder
  public func scrollDismissesKeyboardCompat(_ behavior: CompatScrollDismissBehavior) -> some View {
    if #available(iOS 16.0, *) {
      if case .interactively = behavior {
        self.scrollDismissesKeyboard(.interactively)
      } else if case .immediately = behavior {
        self.scrollDismissesKeyboard(.immediately)
      } else if case .never = behavior {
        self.scrollDismissesKeyboard(.never)
      } else {
        self
      }
    } else {
      self
    }
  }

  /// Replaces `.scrollClipDisabled()` (iOS 17.0). Below 17 scroll views
  /// clip at their bounds (the system default).
  @ViewBuilder
  public func scrollClipDisabledCompat() -> some View {
    if #available(iOS 17.0, *) {
      self.scrollClipDisabled()
    } else {
      self
    }
  }
}

// MARK: - ShareLink compat (iOS 16.0+; 7 sites)

/// Replaces `ShareLink` (iOS 16.0). The sites use three item types, so
/// the overload set is concrete per type — `Transferable` is itself
/// 16+, so no generic-over-`Transferable` signature can be named at
/// the iOS 15 floor: `URL` with a label builder (Browser, Voice),
/// `String` with a builder and optional `subject` (Shell output), the
/// no-builder forms whose native default label is preserved on 16+
/// by forwarding without a builder (Link preview, Pasted Text), and
/// the title + preview form for `DiagnosticsExport`
/// (Troubleshooting). On 16+ every form forwards to the native
/// `ShareLink` with the same item, subject, preview, and label.
/// Below 16 the label becomes a `Button` presenting a
/// `UIActivityViewController` with the item itself (`URL`/`String`
/// are valid activity items as-is). Three of the seven sites live in
/// a Menu/context menu, so presentation is direct (below), not a
/// sheet hosted on the menu item, which the dismissal would tear
/// down. The Shell `subject` is dropped pre-16: `Text` has no public
/// string accessor and `UIActivityViewController` has no subject
/// property.
///
/// `DiagnosticsExport` extraction pre-16 mirrors its `Transferable`
/// conformance (DiagnosticsView.swift): the same
/// `textData()`/`jsonData()` serializers write a temporary file under
/// the conformance's suggested name, computed at tap time like the
/// native lazy export; text-shaped targets receive a file URL
/// instead of the native plain-text representation. This file also
/// compiles into the Share target, which has no `DiagnosticsExport`,
/// so the diagnostics form is `#if !OPENCODE_SHARE`.

/// Title-only mirror of the iOS 16 `SharePreview` (the two sites pass
/// only a title); forwarded as `SharePreview(title)` on 16+.
public struct CompatSharePreview: Sendable {
  public var title: String

  public init(_ title: String) {
    self.title = title
  }
}

/// Presents a pre-16 share sheet over the key window's topmost
/// controller, retrying while a menu/context menu is still
/// dismissing — the `LinkShareSheet` pattern
/// (Browser/LinkMenu.swift), generalized to arbitrary activity
/// items. The popover is anchored at the presenter's center for
/// iPad.
@MainActor
private enum CompatActivityViewPresenter {
  static func present(_ items: [Any], attempt: Int = 0) {
    guard !items.isEmpty else { return }
    #if !OPENCODE_SHARE
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var window = scenes
      .filter { $0.activationState == .foregroundActive }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)
    if window == nil {
      window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
    }
    guard var presenter = window?.rootViewController else { return }
    while let presented = presenter.presentedViewController {
      presenter = presented
    }
    if presenter.isBeingDismissed || presenter.isBeingPresented || presenter.transitionCoordinator != nil {
      guard attempt < 10 else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { present(items, attempt: attempt + 1) }
      return
    }
    guard !(presenter is UIActivityViewController) else { return }
    let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
    activity.popoverPresentationController?.sourceView = presenter.view
    activity.popoverPresentationController?.sourceRect = CGRect(
      x: presenter.view.bounds.midX,
      y: presenter.view.bounds.midY,
      width: 1,
      height: 1
    )
    presenter.present(activity, animated: true)
    #endif
  }
}

#if !OPENCODE_SHARE
/// The pre-16 `DiagnosticsExport` item: its serialized data in a
/// temporary file named as the `Transferable` conformance suggests,
/// or the raw data if the write fails.
private enum CompatDiagnosticsExportFile {
  static func activityItems(for export: DiagnosticsExport) -> [Any] {
    let data: Data
    let filename: String
    switch export.format {
    case .text:
      data = export.textData()
      filename = "opencode-diagnostics.txt"
    case .json:
      data = export.jsonData()
      filename = "opencode-diagnostics.json"
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
    do {
      try data.write(to: url, options: .atomic)
      return [url]
    } catch {
      return [data]
    }
  }
}
#endif

public struct CompatShareLink<Label: View>: View {
  private enum Kind {
    case url(URL)
    case string(String, subject: Text?)
#if !OPENCODE_SHARE
    case diagnostics(title: String, export: DiagnosticsExport, preview: CompatSharePreview?)
#endif
  }

  private var kind: Kind
  private var usesNativeDefaultLabel: Bool
  private var label: () -> Label

  private init(kind: Kind, usesNativeDefaultLabel: Bool, @ViewBuilder label: @escaping () -> Label) {
    self.kind = kind
    self.usesNativeDefaultLabel = usesNativeDefaultLabel
    self.label = label
  }

  public init(item: URL, @ViewBuilder label: @escaping () -> Label) {
    self.init(kind: .url(item), usesNativeDefaultLabel: false, label: label)
  }

  public init(item: String, subject: Text? = nil, @ViewBuilder label: @escaping () -> Label) {
    self.init(kind: .string(item, subject: subject), usesNativeDefaultLabel: false, label: label)
  }

  @ViewBuilder
  public var body: some View {
    if #available(iOS 16.0, *) {
      switch kind {
      case .url(let url):
        if usesNativeDefaultLabel {
          ShareLink(item: url)
        } else {
          ShareLink(item: url) { label() }
        }
      case .string(let value, let subject):
        if usesNativeDefaultLabel {
          ShareLink(item: value)
        } else if let subject {
          ShareLink(item: value, subject: subject) { label() }
        } else {
          ShareLink(item: value) { label() }
        }
#if !OPENCODE_SHARE
      case .diagnostics(let title, let export, let preview):
        if let preview {
          ShareLink(title, item: export, preview: SharePreview(preview.title))
        } else {
          ShareLink(title, item: export)
        }
#endif
      }
    } else {
      Button {
        CompatActivityViewPresenter.present(activityItems)
      } label: {
        label()
      }
    }
  }

  private var activityItems: [Any] {
    switch kind {
    case .url(let url):
      return [url]
    case .string(let value, _):
      return [value]
#if !OPENCODE_SHARE
    case .diagnostics(_, let export, _):
      return CompatDiagnosticsExportFile.activityItems(for: export)
#endif
    }
  }
}

public extension CompatShareLink where Label == SwiftUI.Label<Text, Image> {
  /// The no-builder form; pre-16 the fallback label is native
  /// ShareLink's default (Share, square.and.arrow.up).
  init(item: URL) {
    self.init(kind: .url(item), usesNativeDefaultLabel: true) {
      SwiftUI.Label {
        Text("Share")
      } icon: {
        Image(systemName: "square.and.arrow.up")
      }
    }
  }

  init(item: String) {
    self.init(kind: .string(item, subject: nil), usesNativeDefaultLabel: true) {
      SwiftUI.Label {
        Text("Share")
      } icon: {
        Image(systemName: "square.and.arrow.up")
      }
    }
  }
}

#if !OPENCODE_SHARE
public extension CompatShareLink where Label == Text {
  /// The title + preview form; the title is the label.
  init(_ title: String, item: DiagnosticsExport, preview: CompatSharePreview? = nil) {
    self.init(kind: .diagnostics(title: title, export: item, preview: preview), usesNativeDefaultLabel: false) {
      Text(title)
    }
  }
}
#endif
