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
public struct CompatDuration: Sendable, Hashable, Comparable, Codable {

  public var seconds: Int64
  public var attoseconds: Int64

  public static let zero = CompatDuration(seconds: 0, attoseconds: 0)

  @inlinable
  public init(seconds: Int64, attoseconds: Int64) {
    // Normalize so |attoseconds| < 10^18 (mirrors stdlib's invariant).
    let extra = attoseconds / 1_000_000_000_000_000_000
    var s = seconds + extra
    var a = attoseconds % 1_000_000_000_000_000_000
    if s > 0 && a < 0 { s -= 1; a += 1_000_000_000_000_000_000 }
    if s < 0 && a > 0 { s += 1; a -= 1_000_000_000_000_000_000 }
    self.seconds = s
    self.attoseconds = a
  }

  @inlinable
  public static func seconds(_ value: some BinaryFloatingPoint & Sendable) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: Int64(value * 1_000_000_000_000_000_000))
  }

  @inlinable
  public static func seconds(_ value: Int64) -> CompatDuration {
    CompatDuration(seconds: value, attoseconds: 0)
  }

  @inlinable
  public static func milliseconds(_ value: Int64) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: value * 1_000_000_000_000_000)
  }

  @inlinable
  public static func milliseconds(_ value: some BinaryFloatingPoint & Sendable) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: Int64(value * 1_000_000_000_000_000))
  }

  @inlinable
  public static func microseconds(_ value: Int64) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: value * 1_000_000_000)
  }

  @inlinable
  public static func nanoseconds(_ value: Int64) -> CompatDuration {
    CompatDuration(seconds: 0, attoseconds: value * 1_000_000_000)
  }

  /// Total value in a unit (truncating), for the app's conversions such as
  /// `.diagnosticsMilliseconds` and `Int(((d) / .milliseconds(1)).rounded())`.
  @inlinable
  public func components(in unit: CompatDuration) -> Double {
    let selfAttos = Double(seconds) * 1_000_000_000_000_000_000 + Double(attoseconds)
    let unitAttos = Double(unit.seconds) * 1_000_000_000_000_000_000 + Double(unit.attoseconds)
    return selfAttos / unitAttos
  }

  public static func < (lhs: CompatDuration, rhs: CompatDuration) -> Bool {
    (lhs.seconds, lhs.attoseconds) < (rhs.seconds, rhs.attoseconds)
  }

  public static func + (l: CompatDuration, r: CompatDuration) -> CompatDuration {
    CompatDuration(seconds: l.seconds + r.seconds, attoseconds: l.attoseconds + r.attoseconds)
  }
  public static func - (l: CompatDuration, r: CompatDuration) -> CompatDuration {
    CompatDuration(seconds: l.seconds - r.seconds, attoseconds: l.attoseconds - r.attoseconds)
  }
  public static func * (l: CompatDuration, r: Double) -> CompatDuration {
    let total = (Double(l.seconds) * 1e18 + Double(l.attoseconds)) * r
    return CompatDuration(seconds: 0, attoseconds: Int64(total))
  }
  public static func / (l: CompatDuration, r: CompatDuration) -> Double {
    l.components(in: r)
  }
  public static func += (l: inout CompatDuration, r: CompatDuration) { l = l + r }
  public static func -= (l: inout CompatDuration, r: CompatDuration) { l = l - r }
  public static func *= (l: inout CompatDuration, r: Double) { l = l * r }

  public func rounded() -> Double { components(in: .nanoseconds(1)).rounded() }
}

// MARK: - CompatDurationProtocol / CompatClock

/// Backport of `Swift.DurationProtocol` (iOS 16+).
public protocol CompatDurationProtocol: Hashable, Comparable {
  static func seconds(_ value: Int64) -> Self
  static func milliseconds(_ value: Int64) -> Self
  static func microseconds(_ value: Int64) -> Self
  static func nanoseconds(_ value: Int64) -> Self
}

extension CompatDuration: CompatDurationProtocol {}

/// Backport of `Swift.Clock<Duration>` (iOS 16+).
public protocol CompatClock<Duration>: Sendable {
  associatedtype Duration: CompatDurationProtocol
  associatedtype Instant: CompatInstant<Duration>
  static var now: Instant { get }
  var now: Instant { get }
  func sleep(until deadline: Instant, tolerance: Duration?) async throws
  func sleep(for duration: Duration) async throws
  func sleep(until deadline: Instant) async throws
}

/// Backport of `Clock.Instant` requirements.
public protocol CompatInstant<Duration>: Sendable, Comparable, Hashable {
  associatedtype Duration: CompatDurationProtocol
  static var now: Self { get }
  func advanced(by duration: Duration) -> Self
  func duration(to other: Self) -> Duration
  static func < (lhs: Self, rhs: Self) -> Bool
  static func + (l: Self, r: Duration) -> Self
  static func - (l: Self, r: Duration) -> Self
}

/// Backport of `Swift.ContinuousClock` (iOS 16+). Backed by `mach_absolute_time`
/// (monotonic, suspend-agnostic for sub-second timing needs in this app) via
/// `DispatchTime.now().uptimeNanoseconds`, which is available and monotonic
/// since iOS 10.
public struct CompatContinuousClock: Sendable, CompatClock {
  public struct Instant: Sendable, Comparable, Hashable, CompatInstant {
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
extension CompatClock {
  public func deadline(after duration: Duration) -> Instant {
    now.advanced(by: duration)
  }
}
