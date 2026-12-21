// iOS 15 compatibility shim: `Duration`, `Clock`, and `ContinuousClock`.
//
// The app's timing layer is built on Swift 5.7 stdlib types
// (`SwiftStdlib 5.7` == iOS 16 runtime, no back-deployment):
//   - `Duration` in 80 files (284 references)
//   - `ContinuousClock` / `any Clock<Duration>` / `AnyClock` in 49 files
//   - `.sleep(for:)` / `.sleep(until:)` / `Task.sleep(until:clock:)` in 123
//     files (243 sites)
// Targeting iOS 15 these symbols fail to compile. `Duration` and `Clock`
// cannot be shadowed (stdlib names are implicitly visible), so the rewrite
// script renames them to these `Compat` types app-wide:
//
//   Duration          -> CompatDuration
//   ContinuousClock   -> CompatContinuousClock
//   Clock<Duration>   -> CompatClock<CompatDuration>
//   DurationProtocol  -> CompatDurationProtocol
//   Task.sleep(until: X, clock: C)  -> CompatTask.sleep(until: X, clock: C)
//
// `AnyClock<Duration>` (swift-clocks, already resolved via TCA) is generic
// over `DurationProtocol`, so `AnyClock<CompatDuration>` works once
// `CompatDuration` conforms to `CompatDurationProtocol` and swift-clocks is
// generalized (see docs/TCA_COMPATIBILITY_REPORT.md §6: pin a fork of
// swift-clocks whose `Duration` constraint is `CompatDurationProtocol` on
// iOS 15 builds).
//
// Status: typechecked + runtime-tested on Linux (Swift 6.4.3): arithmetic
// incl. negative normalization, monotonic clock reads, sleep(for:). Apple
// path pending the first CI build. the rewrite script enumerates every referenced member so the
// remaining surface (e.g. `logSummary` app-side extensions re-targeted by the
// script) is closed out at first compile.

#if canImport(Dispatch)
  import Dispatch
#endif

// MARK: - CompatDuration

/// Backport of `Swift.Duration` (iOS 16+) to iOS 15.
///
/// Same binary layout as the stdlib type: `(seconds: Int64, attoseconds:
/// Int64)` with 1 attosecond = 10^-18 s.
public nonisolated struct CompatDuration: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {

  // Underscore-prefixed backing: the app extension in VoiceCallSounds.swift
  // (`var seconds: Double` on the rewritten CompatDuration) would collide
  // with stored `seconds`/`attoseconds` members; readers use `components`.
  public var _seconds: Int64
  public var _attoseconds: Int64

  private enum CodingKeys: String, CodingKey {
    case seconds
    case attoseconds
  }

  public static let zero = CompatDuration(seconds: 0, attoseconds: 0)

  @inlinable
  public init(seconds: Int64, attoseconds: Int64) {
    // Normalize so |attoseconds| < 10^18 (mirrors stdlib's invariant).
    let extra = attoseconds / 1_000_000_000_000_000_000
    var s = seconds + extra
    var a = attoseconds % 1_000_000_000_000_000_000
    if s > 0 && a < 0 { s -= 1; a += 1_000_000_000_000_000_000 }
    if s < 0 && a > 0 { s += 1; a -= 1_000_000_000_000_000_000 }
    self._seconds = s
    self._attoseconds = a
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let seconds = try container.decode(Int64.self, forKey: .seconds)
    let attoseconds = try container.decode(Int64.self, forKey: .attoseconds)
    self.init(seconds: seconds, attoseconds: attoseconds)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(_seconds, forKey: .seconds)
    try container.encode(_attoseconds, forKey: .attoseconds)
  }

  /// Backing components, mirroring stdlib `Duration.components`.
  public var components: (seconds: Int64, attoseconds: Int64) { (_seconds, _attoseconds) }

  @inlinable
  public static func seconds<T: BinaryInteger>(_ value: T) -> CompatDuration {
    CompatDuration(seconds: Int64(clamping: value), attoseconds: 0)
  }

  @inlinable
  public static func seconds<T: BinaryFloatingPoint & Sendable>(_ value: T) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: Int64(value * 1_000_000_000_000_000_000))
  }

  @inlinable
  public static func milliseconds<T: BinaryInteger>(_ value: T) -> CompatDuration {
    let value = Int64(clamping: value)
    let (attoseconds, overflow) = value.multipliedReportingOverflow(by: 1_000_000_000_000_000)
    return CompatDuration(
      seconds: 0,
      attoseconds: overflow ? (value > 0 ? Int64.max : Int64.min) : attoseconds
    )
  }

  @inlinable
  public static func milliseconds<T: BinaryFloatingPoint & Sendable>(_ value: T) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: Int64(value * 1_000_000_000_000_000))
  }

  @inlinable
  public static func microseconds<T: BinaryInteger>(_ value: T) -> CompatDuration {
    let value = Int64(clamping: value)
    let (attoseconds, overflow) = value.multipliedReportingOverflow(by: 1_000_000_000_000)
    return CompatDuration(
      seconds: 0,
      attoseconds: overflow ? (value > 0 ? Int64.max : Int64.min) : attoseconds
    )
  }

  @inlinable
  public static func microseconds<T: BinaryFloatingPoint & Sendable>(_ value: T) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: Int64(value * 1_000_000_000_000))
  }

  @inlinable
  public static func nanoseconds<T: BinaryInteger>(_ value: T) -> CompatDuration {
    let value = Int64(clamping: value)
    let (attoseconds, overflow) = value.multipliedReportingOverflow(by: 1_000_000_000)
    return CompatDuration(
      seconds: 0,
      attoseconds: overflow ? (value > 0 ? Int64.max : Int64.min) : attoseconds
    )
  }

  @inlinable
  public static func nanoseconds<T: BinaryFloatingPoint & Sendable>(_ value: T) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: Int64(value * 1_000_000_000))
  }

  /// Total value in a unit (truncating), for the app's conversions such as
  /// `.diagnosticsMilliseconds` and `Int(((d) / .milliseconds(1)).rounded())`.
  @inlinable
  public func components(in unit: CompatDuration) -> Double {
    let selfAttos = Double(_seconds) * 1_000_000_000_000_000_000 + Double(_attoseconds)
    let unitAttos = Double(unit._seconds) * 1_000_000_000_000_000_000 + Double(unit._attoseconds)
    return selfAttos / unitAttos
  }

  public var description: String {
    if self == .zero { return "0 seconds" }
    // Largest unit first; value via components(in:), trailing zeros trimmed.
    let units: [(CompatDuration, String)] = [
      (.seconds(3600), "hours"),
      (.seconds(60), "minutes"),
      (.seconds(1), "seconds"),
      (.milliseconds(1), "milliseconds"),
      (.microseconds(1), "microseconds"),
      (.nanoseconds(1), "nanoseconds"),
      (CompatDuration(seconds: 0, attoseconds: 1), "attoseconds"),
    ]
    for (unit, name) in units where abs(components(in: unit)) >= 1 {
      var text = "\(components(in: unit))"
      if text.contains(".") {
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
      }
      return "\(text) \(name)"
    }
    return "0 seconds"
  }

  public static func < (lhs: CompatDuration, rhs: CompatDuration) -> Bool {
    (lhs._seconds, lhs._attoseconds) < (rhs._seconds, rhs._attoseconds)
  }

  public static func + (l: CompatDuration, r: CompatDuration) -> CompatDuration {
    CompatDuration(seconds: l._seconds + r._seconds, attoseconds: l._attoseconds + r._attoseconds)
  }
  public static func - (l: CompatDuration, r: CompatDuration) -> CompatDuration {
    CompatDuration(seconds: l._seconds - r._seconds, attoseconds: l._attoseconds - r._attoseconds)
  }
  public static prefix func - (value: CompatDuration) -> CompatDuration {
    CompatDuration(seconds: -value._seconds, attoseconds: -value._attoseconds)
  }
  public static func * (l: CompatDuration, r: Double) -> CompatDuration {
    let total = (Double(l._seconds) * 1e18 + Double(l._attoseconds)) * r
    return CompatDuration(seconds: 0, attoseconds: Int64(total))
  }
  public static func / (l: CompatDuration, r: Double) -> CompatDuration {
    let total = (Double(l._seconds) * 1e18 + Double(l._attoseconds)) / r
    return CompatDuration(seconds: 0, attoseconds: Int64(total))
  }
  public static func / (l: CompatDuration, r: CompatDuration) -> Double {
    l.components(in: r)
  }
  public static func += (l: inout CompatDuration, r: CompatDuration) { l = l + r }
  public static func -= (l: inout CompatDuration, r: CompatDuration) { l = l - r }
  public static func *= (l: inout CompatDuration, r: Double) { l = l * r }
  public static func /= (l: inout CompatDuration, r: Double) { l = l / r }

  public func rounded() -> Double { components(in: .nanoseconds(1)).rounded() }
}

// MARK: - CompatDurationProtocol / CompatClock

/// Backport of `Swift.DurationProtocol` (iOS 16+).
public nonisolated protocol CompatDurationProtocol: Hashable, Comparable {
  static var zero: Self { get }
  static func seconds(_ value: Int64) -> Self
  static func milliseconds(_ value: Int64) -> Self
  static func microseconds(_ value: Int64) -> Self
  static func nanoseconds(_ value: Int64) -> Self
  static prefix func - (value: Self) -> Self
  static func + (l: Self, r: Self) -> Self
  static func - (l: Self, r: Self) -> Self
}

nonisolated extension CompatDurationProtocol {
  public static func += (l: inout Self, r: Self) { l = l + r }
  public static func -= (l: inout Self, r: Self) { l = l - r }
}

nonisolated extension CompatDuration: CompatDurationProtocol {}

/// Backport of `Swift.Clock<Duration>` (iOS 16+).
public nonisolated protocol CompatClock<Duration>: Sendable {
  associatedtype Duration: CompatDurationProtocol
  associatedtype Instant: CompatInstant<Duration>
  var now: Instant { get }
  var minimumResolution: Duration { get }
  func sleep(until deadline: Instant, tolerance: Duration?) async throws
}

nonisolated extension CompatClock {
  public func sleep(until deadline: Instant) async throws {
    try await sleep(until: deadline, tolerance: nil)
  }

  public func sleep(for duration: Duration) async throws {
    try await sleep(until: now + duration, tolerance: nil)
  }
}

/// Backport of `Clock.Instant` requirements.
public nonisolated protocol CompatInstant<Duration>: Sendable, Comparable, Hashable {
  associatedtype Duration: CompatDurationProtocol
  func advanced(by duration: Duration) -> Self
  func duration(to other: Self) -> Duration
}

nonisolated extension CompatInstant {
  public static func + (l: Self, r: Duration) -> Self { l.advanced(by: r) }
  public static func - (l: Self, r: Duration) -> Self { l.advanced(by: -r) }
  public static func += (l: inout Self, r: Duration) { l = l + r }
  public static func -= (l: inout Self, r: Duration) { l = l - r }
  /// Instant − Instant (stdlib `InstantProtocol` shape; ShareSender's
  /// deadline arithmetic needs it, run 49858418797).
  public static func - (l: Self, r: Self) -> Duration { r.duration(to: l) }
}

/// Backport of `Swift.ContinuousClock` (iOS 16+). Backed by `mach_absolute_time`
/// (monotonic, suspend-agnostic for sub-second timing needs in this app) via
/// `DispatchTime.now().uptimeNanoseconds`, which is available and monotonic
/// since iOS 10.
public nonisolated struct CompatContinuousClock: Sendable, CompatClock {
  public nonisolated struct Instant: Sendable, Comparable, Hashable, CompatInstant {
    public var uptimeNanoseconds: Int64

    @inlinable
    public init(uptimeNanoseconds: Int64) { self.uptimeNanoseconds = uptimeNanoseconds }

    public static var now: Instant {
      Instant(uptimeNanoseconds: Int64(DispatchTime.now().uptimeNanoseconds))
    }

    public func advanced(by duration: CompatDuration) -> Instant {
      Instant(uptimeNanoseconds: uptimeNanoseconds + Int64(duration.components(in: .nanoseconds(1))))
    }

    public func duration(to other: Instant) -> CompatDuration {
      CompatDuration.nanoseconds(other.uptimeNanoseconds - uptimeNanoseconds)
    }

    public static func < (l: Instant, r: Instant) -> Bool {
      l.uptimeNanoseconds < r.uptimeNanoseconds
    }

    public static func + (l: Instant, r: CompatDuration) -> Instant { l.advanced(by: r) }
    public static func - (l: Instant, r: CompatDuration) -> Instant {
      l.advanced(by: CompatDuration.zero - r)
    }
  }

  public static var now: Instant { Instant.now }
  public var now: Instant { Instant.now }
  public var minimumResolution: CompatDuration { .nanoseconds(1) }

  public init() {}

  public func sleep(until deadline: Instant, tolerance: CompatDuration? = nil) async throws {
    try await Self.sleep(until: deadline)
  }

  public func sleep(until deadline: Instant) async throws {
    try await Self.sleep(until: deadline)
  }

  public func sleep(for duration: CompatDuration) async throws {
    try await Self.sleep(until: .now + duration)
  }

  public static func sleep(until deadline: Instant) async throws {
    // Task.sleep(nanoseconds:) is iOS 13+ and back-deployed.
    let ns = deadline.uptimeNanoseconds - Int64(DispatchTime.now().uptimeNanoseconds)
    guard ns > 0 else { return }
    try await Task.sleep(nanoseconds: UInt64(ns))
  }
}

/// `Task.sleep(until:clock:)` backport: `try await CompatTask.sleep(until: d,
/// clock: .continuous)` maps to the clock's own sleep.
public enum CompatTask {
  public static func sleep<C: CompatClock>(
    until deadline: C.Instant,
    clock: C,
    tolerance: C.Duration? = nil
  ) async throws {
    try await clock.sleep(until: deadline, tolerance: tolerance)
  }

  public static func sleep(for duration: CompatDuration) async throws {
    try await CompatContinuousClock().sleep(for: duration)
  }
}

/// `clock.deadline(after:)` helper mirroring `VoiceCallClock`'s API
/// (`OpenCode/Voice/VoiceCallClient.swift:151`).
nonisolated extension CompatClock {
  public func deadline(after duration: Duration) -> Instant {
    now.advanced(by: duration)
  }
}

// MARK: - Transitional stdlib bridge
//
// Production code now reads `\.compatContinuousClock` (app-owned CompatClock).
// The stdlib bridge remains for interop where a stdlib `Clock<Duration>`
// (e.g. swift-clocks TestClock/ImmediateClock, or TCA's `\.continuousClock`)
// must be adapted to `CompatClock<CompatDuration>`. Remove when the B9
// fork-generalization lands and the compat clock typealiases disappear.

@available(iOS 16.0, *)
nonisolated extension CompatDuration {
  public init(_ duration: Duration) {
    self.init(seconds: duration.components.seconds, attoseconds: duration.components.attoseconds)
  }

  public var stdlibDuration: Duration {
    Duration(secondsComponent: _seconds, attosecondsComponent: _attoseconds)
  }
}

@available(iOS 16.0, *)
public nonisolated struct CompatStdlibInstant<Base: Clock<Duration>>: CompatInstant<CompatDuration> {
  public var base: Base.Instant

  public func advanced(by duration: CompatDuration) -> Self {
    .init(base: base.advanced(by: duration.stdlibDuration))
  }

  public func duration(to other: CompatStdlibInstant<Base>) -> CompatDuration {
    .init(base.duration(to: other.base))
  }

  public static func < (l: Self, r: Self) -> Bool { l.base < r.base }
  public static func == (l: Self, r: Self) -> Bool { l.base == r.base }
  public func hash(into hasher: inout Hasher) { hasher.combine(base) }
}

@available(iOS 16.0, *)
public nonisolated struct CompatStdlibClock<Base: Clock<Duration>>: CompatClock<CompatDuration> {
  public var base: Base

  public init(_ base: Base) { self.base = base }

  public var now: CompatStdlibInstant<Base> { .init(base: base.now) }
  public var minimumResolution: CompatDuration { .init(base.minimumResolution) }

  public func sleep(until deadline: CompatStdlibInstant<Base>, tolerance: CompatDuration?) async throws {
    try await base.sleep(until: deadline.base, tolerance: tolerance?.stdlibDuration)
  }
}

/// Bridges a stdlib clock to `CompatClock`. Prefer this over
/// `CompatStdlibClock(base)` at call sites holding an existential
/// `any Clock<Duration>`: an existential cannot be the generic `Base`
/// (it does not conform to `Clock`), but here the generic parameter
/// appears only in input position, so the existential is implicitly
/// opened and the resulting clock hides the concrete base type.
@available(iOS 16.0, *)
public func compatStdlibClock<Base: Clock<Duration>>(_ base: Base) -> any CompatClock<CompatDuration> {
  CompatStdlibClock(base)
}

// MARK: - App-owned clock erasure (CompatAnyClock)
//
// `AnyClock` (swift-clocks) erases stdlib clocks only, so it cannot hold a
// `CompatClock`. This erasure fills that gap for stored clock properties
// (SessionFeature's watchdog). Existentials of `CompatClock`/`CompatInstant`
// cannot dispatch members involving `Self`/associated types (`sleep(until:)`,
// `duration(to:)`, `<`, `==`), so those open the existential through a
// generic helper and cast the other side back to the opened concrete type;
// an instant from a different clock type than the receiver's cannot convert
// and is a programming error (the static types forbade mixing them). `==`
// across types is simply false.

public nonisolated struct CompatAnyClock: CompatClock<CompatDuration> {
  public typealias Instant = CompatAnyInstant
  private let base: any CompatClock<CompatDuration>

  public init<Base: CompatClock<CompatDuration>>(_ base: Base) { self.base = base }

  public var now: CompatAnyInstant { .init(base.now) }
  public var minimumResolution: CompatDuration { base.minimumResolution }

  public func sleep(until deadline: CompatAnyInstant, tolerance: CompatDuration?) async throws {
    func open<C: CompatClock<CompatDuration>>(_ clock: C) async throws {
      guard let instant = deadline.base as? C.Instant else {
        preconditionFailure("CompatAnyClock.sleep(until:) deadline received from a different clock type")
      }
      try await clock.sleep(until: instant, tolerance: tolerance)
    }
    try await open(base)
  }
}

public nonisolated struct CompatAnyInstant: CompatInstant<CompatDuration> {
  public var base: any CompatInstant<CompatDuration>

  public init<I: CompatInstant<CompatDuration>>(_ base: I) { self.base = base }

  public func advanced(by duration: CompatDuration) -> Self { .init(base.advanced(by: duration)) }

  public func duration(to other: CompatAnyInstant) -> CompatDuration {
    func open<I: CompatInstant<CompatDuration>>(_ lhs: I) -> CompatDuration? {
      (other.base as? I).map { lhs.duration(to: $0) }
    }
    guard let result = open(base) else {
      preconditionFailure("CompatAnyInstant.duration(to:) received an instant from a different clock type")
    }
    return result
  }

  public static func < (l: Self, r: Self) -> Bool {
    func open<I: CompatInstant<CompatDuration>>(_ lhs: I) -> Bool? {
      (r.base as? I).map { lhs < $0 }
    }
    guard let result = open(l.base) else {
      preconditionFailure("CompatAnyInstant< received an instant from a different clock type")
    }
    return result
  }

  public static func == (l: Self, r: Self) -> Bool {
    func open<I: CompatInstant<CompatDuration>>(_ lhs: I) -> Bool? {
      (r.base as? I).map { lhs == $0 }
    }
    return open(l.base) ?? false
  }

  public func hash(into hasher: inout Hasher) { base.hash(into: &hasher) }
}

// MARK: - Immediate / test compat clocks (B9 interim)

/// A `CompatClock` whose sleeps complete immediately. Suitable as a default
/// test clock when no time control is needed.
public nonisolated struct ImmediateCompatClock: CompatClock<CompatDuration> {
  public typealias Instant = CompatContinuousClock.Instant
  public typealias Duration = CompatDuration

  public init() {}

  public var now: Instant { CompatContinuousClock.now }
  public var minimumResolution: CompatDuration { .zero }

  public func sleep(until deadline: Instant, tolerance: CompatDuration?) async throws {
    // Immediate return: no waiting.
  }
}

#if canImport(Clocks)
import Clocks

/// Wraps a swift-clocks `TestClock<Duration>` as a `CompatClock<CompatDuration>`.
/// Tests can advance time via `base` (the underlying `TestClock`) while
/// production code observes it through the compat clock interface.
@available(iOS 16.0, *)
public nonisolated struct CompatTestClock: CompatClock<CompatDuration> {
  public typealias Instant = CompatAnyInstant
  public typealias Duration = CompatDuration

  public let base: TestClock<Duration>
  private let erased: CompatAnyClock

  public init() {
    let base = TestClock<Duration>()
    self.base = base
    // Bridge stdlib TestClock -> CompatClock, then erase.
    self.erased = CompatAnyClock(compatStdlibClock(base))
  }

  public var now: CompatAnyInstant { erased.now }
  public var minimumResolution: CompatDuration { erased.minimumResolution }

  public func sleep(until deadline: CompatAnyInstant, tolerance: CompatDuration?) async throws {
    try await erased.sleep(until: deadline, tolerance: tolerance)
  }

  /// Advances the underlying `TestClock` by the given compat duration.
  public func advance(by duration: CompatDuration = .zero) async {
    await base.advance(by: duration.stdlibDuration)
  }
}
#endif

#if canImport(Dependencies)
import Dependencies

// MARK: - Dependency key (B9 interim: app-owned compat clock)

public nonisolated enum CompatContinuousClockKey: DependencyKey, TestDependencyKey {
  public static let liveValue: CompatAnyClock = CompatAnyClock(CompatContinuousClock())
  public static let testValue: CompatAnyClock = CompatAnyClock(ImmediateCompatClock())
}

nonisolated extension DependencyValues {
  /// iOS-15-safe clock dependency. Replaces `\.continuousClock` (stdlib
  /// `any Clock<Duration>`, unavailable on iOS 15) for production code.
  /// Override in tests with `CompatAnyClock(ImmediateCompatClock())`,
  /// `CompatAnyClock(CompatTestClock())`, or another `CompatClock`.
  public var compatContinuousClock: CompatAnyClock {
    get { self[CompatContinuousClockKey.self] }
    set { self[CompatContinuousClockKey.self] = newValue }
  }
}
#endif
