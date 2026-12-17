import QuartzCore
import SwiftUI
import UIKit

/// What a moment is, for its motion: pick the role, never a number
/// (`docs/motion.md`). Each role reads its values from `Motion`'s tunables, so
/// tuning one changes every moment that uses it, in every stack:
///
///     withAnimation(Motion.panelOpen.animation(reduceMotion: reduceMotion)) { isOpen = true }
///     Motion.layout.animate(reduceMotion: reduceMotion) { view.layoutIfNeeded() }
///     layer.add(Motion.microIn.caAnimation(keyPath: "transform.scale", from: 0.85, to: 1, reduceMotion: false), forKey: "pop")
///     var solver = SpringSolver(.release, value: offset, velocity: velocity, target: 0)
///
/// Every method takes `reduceMotion` and, when it's true, returns the one
/// Reduce Motion translation (`Motion.reduced`: a short ease-in-out with no
/// delay or velocity); the caller drops travel, scale, rotation and blur with
/// `MotionReduce`.
nonisolated enum MotionRole: String, CaseIterable, Sendable {
  /// Finger down on a card, row or custom control; let go on `microIn`.
  case press
  /// A glyph, badge, pill or chip appears.
  case microIn
  /// The same leaves.
  case microOut
  /// Text, a number, an icon or a state changes in place: out and in on the same frame.
  case swap
  /// A resize, reflow or row insert (inline transcript disclosures use `DisclosureMotion`).
  case layout
  /// The same, closing.
  case collapse
  /// A glass menu, panel, picker or sheet grows from its source.
  case panelOpen
  /// The same folds back.
  case panelClose
  /// A full-screen change: a push, the media viewer, a mode change.
  case surface
  /// A dragged surface let go: critically damped, carrying the finger's velocity.
  case release
  /// An object travels to a new home; width leads height.
  case flight
  /// Anything riding the keyboard, when UIKit's own curve isn't available.
  case keyboard
  /// Backdrops and full-bleed dims.
  case dim
  /// Every role under Reduce Motion.
  case reduced
}

/// Which way a role's moment is going. A role's exit is its quieter
/// counterpart: `microIn` leaves on `microOut`, `panelOpen` folds on
/// `panelClose`, `layout` closes on `collapse`, `swap` fades out faster than
/// it fades in, and `press` lets go on `microIn`.
nonisolated enum MotionPhase: Sendable {
  case enter, exit
}

/// One resolved timing curve: a spring in SwiftUI's terms, or an ease.
nonisolated enum MotionCurve: Equatable, Sendable {
  case spring(duration: Double, bounce: Double)
  case easeOut(duration: Double)
  case easeInOut(duration: Double)

  /// The spring's perceptual duration, or the ease's length.
  var duration: Double {
    switch self {
    case let .spring(duration, _), let .easeOut(duration), let .easeInOut(duration): duration
    }
  }

  var bounce: Double {
    if case let .spring(_, bounce) = self { return bounce }
    return 0
  }

  /// `(ω, ζ)` for `SpringSolver`. An ease steps as a critically damped
  /// spring of the same duration (a solver has no ease).
  var springParameters: (omega: CGFloat, zeta: CGFloat) {
    SpringSolver.parameters(duration: duration, bounce: bounce)
  }

  /// SwiftUI: a spring in the `(duration, bounce)` role vocabulary,
  /// `.easeOut` or `.easeInOut`.
  var animation: Animation {
    switch self {
    case let .spring(duration, bounce):
      // Pre-17 form of `spring(duration:bounce:)` — the CompatModifiers
      // shadow's formula (response ≈ duration, dampingFraction =
      // 1 − bounce clamped to ≥ 0.15), written directly because this
      // nonisolated enum cannot call the shadow under default MainActor
      // isolation (MotionRole:84 isolation error) and the classic
      // response/damping form is the only pre-17 formulation.
      // motion-allow: raw-spring -- this IS the pre-17 implementation of spring(duration:bounce:); response/dampingFraction is its only formulation
      .spring(response: duration, dampingFraction: max(0.15, min(1, 1 - bounce)))
    case let .easeOut(duration): .easeOut(duration: duration)
    case let .easeInOut(duration): .easeInOut(duration: duration)
    }
  }

  /// SwiftUI, continuing a gesture: `initialVelocity` is relative (points per
  /// second over the distance left; `MotionRelease.relativeVelocity`). Eases
  /// ignore it.
  func animation(initialVelocity: Double) -> Animation {
    guard case let .spring(duration, bounce) = self, initialVelocity != 0 else { return animation }
    // Pre-17 form of `interpolatingSpring(Spring(duration:bounce:),
    // initialVelocity:)`: mass 1 with stiffness ω² and damping 2ζω from
    // `SpringSolver`'s canonical (duration, bounce) → (ω, ζ) mapping
    // (ζ = 1 − bounce), the same conversion the solver and the Compat
    // shadow already use. `initialVelocity` keeps its relative meaning.
    let params = SpringSolver.parameters(duration: duration, bounce: bounce)
    let omega = Double(params.omega)
    return .interpolatingSpring(
      mass: 1,
      stiffness: omega * omega,
      damping: 2 * Double(params.zeta) * omega,
      initialVelocity: initialVelocity
    )
  }

  /// The Core Animation timing function for an ease (springs have none).
  var mediaTimingFunction: CAMediaTimingFunction? {
    switch self {
    case .spring: nil
    case .easeOut: CAMediaTimingFunction(name: .easeOut)
    case .easeInOut: CAMediaTimingFunction(name: .easeInEaseOut)
    }
  }
}

// MARK: - Values

nonisolated extension MotionRole {
  /// The role's curve with today's tuned values.
  func curve(_ phase: MotionPhase = .enter) -> MotionCurve {
    switch (self, phase) {
    case (.press, .enter): .easeOut(duration: Motion.pressDuration.value)
    case (.press, .exit), (.microIn, .enter): Self.tuned(Motion.microInSpring)
    case (.microIn, .exit), (.microOut, _): Self.tuned(Motion.microOutSpring)
    case (.swap, .enter): .easeOut(duration: Motion.swapInDuration.value)
    case (.swap, .exit): .easeOut(duration: Motion.swapOutDuration.value)
    case (.layout, .enter): Self.tuned(Motion.layoutSpring)
    case (.layout, .exit), (.collapse, _): Self.tuned(Motion.collapseSpring)
    case (.panelOpen, .enter): Self.tuned(Motion.panelOpenSpring)
    case (.panelOpen, .exit), (.panelClose, _): Self.tuned(Motion.panelCloseSpring)
    case (.surface, _): Self.tuned(Motion.surfaceSpring)
    case (.release, _): .spring(duration: Self.releasePeriod, bounce: 0)
    case (.flight, _): Self.tuned(Motion.flightSpring)
    case (.keyboard, _): .spring(duration: Motion.keyboardDuration.value, bounce: 0)
    case (.dim, _): .easeOut(duration: Motion.dimDuration.value)
    case (.reduced, _): .easeInOut(duration: Motion.reducedDuration.value)
    }
  }

  /// The role's curve, or `Motion.reduced`'s under Reduce Motion.
  func curve(_ phase: MotionPhase = .enter, reduceMotion: Bool) -> MotionCurve {
    reduceMotion ? MotionRole.reduced.curve() : curve(phase)
  }

  /// `Motion.releaseOmega` as SwiftUI's spring duration: `2π / ω`.
  private static var releasePeriod: Double {
    2 * .pi / Double(max(Motion.releaseOmega.value, 0.01))
  }

  private static func tuned(_ spring: TunableSpring) -> MotionCurve {
    .spring(duration: spring.duration.value, bounce: spring.bounce.value)
  }

  /// The delay for item `index` of a staggered group: `staggerStep` apart,
  /// the whole group within `staggerCap`.
  static func staggerDelay(index: Int) -> Double {
    min(Double(max(index, 0)) * Motion.staggerStep.value, Motion.staggerCap.value)
  }
}

// MARK: - SwiftUI

nonisolated extension MotionRole {
  /// The role's animation, or `Motion.reduced` (no delay) under Reduce Motion.
  func animation(_ phase: MotionPhase = .enter, reduceMotion: Bool, delay: Double = 0) -> Animation {
    let base = curve(phase, reduceMotion: reduceMotion).animation
    return delay > 0 && !reduceMotion ? base.delay(delay) : base
  }

  /// The role's spring continuing a gesture's `initialVelocity` (relative:
  /// `MotionRelease.relativeVelocity`). Reduce Motion drops the velocity.
  func animation(_ phase: MotionPhase = .enter, initialVelocity: Double, reduceMotion: Bool) -> Animation {
    let curve = curve(phase, reduceMotion: reduceMotion)
    return reduceMotion ? curve.animation : curve.animation(initialVelocity: initialVelocity)
  }

  /// Item `index` of a group arriving together, `Motion.staggerStep` apart
  /// and capped at `Motion.staggerCap`; all at once under Reduce Motion.
  func staggered(index: Int, _ phase: MotionPhase = .enter, reduceMotion: Bool) -> Animation {
    animation(phase, reduceMotion: reduceMotion, delay: Self.staggerDelay(index: index))
  }

  /// The role's animation (an ease's critically damped stand-in spring),
  /// for custom `Animatable` math. Was `Spring` (iOS 17+); no call site
  /// used the `Spring` value itself, so it now returns the `Animation`
  /// that `curve().animation` already reduces to at every floor.
  var springAnimation: Animation {
    curve().animation
  }
}

// MARK: - UIKit

extension MotionRole {
  /// `UIView.animate` on the role: `springDuration:bounce:` for springs,
  /// an eased curve otherwise, `Motion.reduced` under Reduce Motion. Starts
  /// from the drawn state and keeps taking touches. `velocity` is relative
  /// (`MotionRelease.relativeVelocity`).
  func animate(
    _ phase: MotionPhase = .enter,
    reduceMotion: Bool,
    velocity: CGFloat = 0,
    delay: Double = 0,
    options: UIView.AnimationOptions = [],
    animations: @escaping () -> Void,
    completion: ((Bool) -> Void)? = nil
  ) {
    curve(phase, reduceMotion: reduceMotion).animate(
      reduceMotion: reduceMotion,
      velocity: velocity,
      delay: delay,
      options: options,
      animations: animations,
      completion: completion
    )
  }

  /// UIKit timing for an interruptible transition: `UISpringTimingParameters`
  /// for springs (with relative `initialVelocity`), cubic for eases.
  func timingParameters(_ phase: MotionPhase = .enter, reduceMotion: Bool, initialVelocity: CGVector = .zero) -> any UITimingCurveProvider {
    switch curve(phase, reduceMotion: reduceMotion) {
    case let .spring(duration, bounce):
      // Pre-17 form of `UISpringTimingParameters(duration:bounce:…)` (the
      // `response:` initializer is iOS 17+): unit mass, stiffness ω² and
      // damping 2ζω encode response ≈ duration and dampingRatio ζ exactly,
      // with ω and ζ from `SpringSolver`'s canonical mapping (ω = 2π/duration,
      // ζ = 1 − bounce; bounce 0 is critically damped, dampingRatio 1).
      let spring = SpringSolver.parameters(duration: duration, bounce: bounce)
      return UISpringTimingParameters(
        mass: 1,
        stiffness: spring.omega * spring.omega,
        damping: 2 * spring.zeta * spring.omega,
        initialVelocity: reduceMotion ? .zero : initialVelocity
      )
    case .easeOut:
      return UICubicTimingParameters(animationCurve: .easeOut)
    case .easeInOut:
      return UICubicTimingParameters(animationCurve: .easeInOut)
    }
  }

  /// A `UIViewPropertyAnimator` on the role, for transitions a finger can
  /// catch and reverse.
  func propertyAnimator(_ phase: MotionPhase = .enter, reduceMotion: Bool, initialVelocity: CGVector = .zero) -> UIViewPropertyAnimator {
    UIViewPropertyAnimator(
      duration: curve(phase, reduceMotion: reduceMotion).duration,
      timingParameters: timingParameters(phase, reduceMotion: reduceMotion, initialVelocity: initialVelocity)
    )
  }
}

extension TunableSpring {
  /// `UIView.animate` on this spring (`Motion.reduced` when `reduceMotion` is
  /// true). Starts from the drawn state and keeps taking touches. `velocity`
  /// is relative (`MotionRelease.relativeVelocity`).
  func animate(
    reduceMotion: Bool,
    velocity: CGFloat = 0,
    delay: Double = 0,
    options: UIView.AnimationOptions = [],
    animations: @escaping () -> Void,
    completion: ((Bool) -> Void)? = nil
  ) {
    let curve: MotionCurve = reduceMotion
      ? MotionRole.reduced.curve()
      : .spring(duration: duration.value, bounce: bounce.value)
    curve.animate(
      reduceMotion: reduceMotion,
      velocity: velocity,
      delay: delay,
      options: options,
      animations: animations,
      completion: completion
    )
  }
}

private extension MotionCurve {
  func animate(
    reduceMotion: Bool,
    velocity: CGFloat,
    delay: Double,
    options: UIView.AnimationOptions,
    animations: @escaping () -> Void,
    completion: ((Bool) -> Void)?
  ) {
    let delay = reduceMotion ? 0 : delay
    let options = options.union([.beginFromCurrentState, .allowUserInteraction])
    switch self {
    case let .spring(duration, bounce):
      // Pre-17 form of `animate(springDuration:bounce:…)`: the classic
      // damping-ratio spring, dampingRatio ζ from `SpringSolver`'s
      // canonical mapping (ζ = 1 − bounce, so bounce 0 is critically
      // damped at 1.0 — the same ζ the Compat shadow and `SpringSolver`
      // already use; 1/(1+bounce) would be a different, uncalibrated
      // curve for this codebase's roles).
      UIView.animate(
        withDuration: duration,
        delay: delay,
        usingSpringWithDamping: CGFloat(SpringSolver.parameters(duration: duration, bounce: bounce).zeta),
        initialSpringVelocity: reduceMotion ? 0 : velocity,
        options: options,
        animations: animations,
        completion: completion
      )
    case let .easeOut(duration):
      UIView.animate(withDuration: duration, delay: delay, options: options.union(.curveEaseOut), animations: animations, completion: completion)
    case let .easeInOut(duration):
      UIView.animate(withDuration: duration, delay: delay, options: options.union(.curveEaseInOut), animations: animations, completion: completion)
    }
  }
}

// MARK: - Core Animation

extension MotionRole {
  /// A layer animation on the role: a spring `CASpringAnimation` running
  /// to its settling time, or a `CABasicAnimation` with an explicit timing
  /// function (never Core Animation's linear default).
  /// `initialVelocity` is relative. Under Reduce Motion, pass an opacity key
  /// path (`caFade`): the curve is `Motion.reduced`, but moving a layer is
  /// still the caller's to drop.
  func caAnimation(
    keyPath: String,
    from: Any?,
    to: Any?,
    _ phase: MotionPhase = .enter,
    reduceMotion: Bool,
    initialVelocity: CGFloat = 0
  ) -> CABasicAnimation {
    let curve = curve(phase, reduceMotion: reduceMotion)
    let animation: CABasicAnimation
    switch curve {
    case let .spring(duration, bounce):
      // Pre-17 form of `CASpringAnimation(perceptualDuration:bounce:)`:
      // mass 1, stiffness ω², damping 2ζω from `SpringSolver`'s canonical
      // mapping (ω = 2π/duration, ζ = 1 − bounce).
      let spring = CASpringAnimation()
      let params = SpringSolver.parameters(duration: duration, bounce: bounce)
      let omega = Double(params.omega)
      spring.mass = 1
      spring.stiffness = omega * omega
      spring.damping = 2 * Double(params.zeta) * omega
      spring.initialVelocity = reduceMotion ? 0 : initialVelocity
      spring.duration = spring.settlingDuration
      animation = spring
    case .easeOut, .easeInOut:
      animation = CABasicAnimation()
      animation.duration = curve.duration
      animation.timingFunction = curve.mediaTimingFunction
    }
    animation.keyPath = keyPath
    animation.fromValue = from
    animation.toValue = to
    return animation
  }

  /// An opacity fade on the role (`from` and `to` in `0...1`).
  func caFade(from: Float, to: Float, _ phase: MotionPhase = .enter, reduceMotion: Bool) -> CABasicAnimation {
    caAnimation(keyPath: "opacity", from: from, to: to, phase, reduceMotion: reduceMotion)
  }
}

// MARK: - SpringSolver

nonisolated extension SpringSolver {
  /// A solver on `role`'s spring (an ease steps critically damped over its
  /// duration; `Motion.reduced` under Reduce Motion, for progress and alpha).
  init(
    _ role: MotionRole,
    _ phase: MotionPhase = .enter,
    value: CGFloat = 0,
    velocity: CGFloat = 0,
    target: CGFloat? = nil,
    reduceMotion: Bool = false,
    positionEpsilon: CGFloat = 0.25,
    velocityEpsilon: CGFloat = 4.0
  ) {
    let params = role.curve(phase, reduceMotion: reduceMotion).springParameters
    self.init(
      omega: params.omega,
      zeta: params.zeta,
      value: value,
      velocity: reduceMotion ? 0 : velocity,
      target: target,
      positionEpsilon: positionEpsilon,
      velocityEpsilon: velocityEpsilon
    )
  }

  /// Retargets onto `role`'s spring, keeping the drawn position and the
  /// current (or a gesture's) velocity.
  mutating func retarget(
    to newTarget: CGFloat,
    role: MotionRole,
    _ phase: MotionPhase = .enter,
    preservingVelocity newVelocity: CGFloat? = nil,
    reduceMotion: Bool = false
  ) {
    let params = role.curve(phase, reduceMotion: reduceMotion).springParameters
    target = newTarget
    if let newVelocity { velocity = newVelocity }
    if reduceMotion { velocity = 0 }
    omega = params.omega
    zeta = params.zeta
  }
}
