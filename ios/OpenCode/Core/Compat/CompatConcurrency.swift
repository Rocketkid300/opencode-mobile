// iOS 15 compatibility shim: `Mutex` and `Atomic` replacements.
//
// Upstream (opencode-mobile@dev) uses the Swift stdlib `Synchronization`
// module (`import Synchronization` in 104 files):
//   - `Mutex` in 50 files / 63 constructions, ~830 `withLock` call sites;
//   - `Atomic` with `.load(ordering: .relaxed)`, `.store`, `.exchange`,
//     `.wrappingAdd(...).oldValue` (Bool, Int, UInt64; Doubles go in as
//     `.bitPattern` UInt64, e.g. `AnimationTimeScale.scaleBits`).
// The Synchronization runtime module is gated to iOS 18+ and cannot be
// back-deployed.
//
// Migration is mechanical (ios/scripts/ios15-compat-rewrite.py, stage
// `concurrency`): remove the `import Synchronization` line from every file;
// these same-named module-local declarations then take precedence and every
// call site compiles unchanged, on every OS version.
//
// Backing:
//   - `Atomic` wraps Apple's swift-atomics `ManagedAtomic` (iOS 12+),
//     exposing the stdlib member surface the app uses. Copying an `Atomic`
//     value shares the storage (the stdlib type is inline-copyable); the app
//     stores atomics in `let`/`static let`, so this is not observable today.
//   - `Mutex` uses `os_unfair_lock` on Apple platforms (iOS 10+; the
//     `OSAllocatedUnfairLock` wrapper itself is iOS 16+, hence the raw
//     primitive) and `NSLock` elsewhere.
//
// Add to Project.swift (see docs/IOS15_PROJECT_PATCH.md):
//   PackageRef("Atomics", url: "…/swift-atomics", .exact("1.2.0"))
//
// Status: typechecked + runtime-tested (Swift 6.4.3, Linux, swift-atomics
// 1.2.0): 8-thread withLock stress, wrappingAdd/exchange/compareExchange,
// orderings. Apple os_unfair_lock path pending the first CI build.

import Atomics
import Foundation

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
  import os

  /// One non-recursive unfair lock per Mutex, on the heap so the Mutex class
  /// can own it safely. `nonisolated` throughout this file: targets compile
  /// with default-MainActor isolation, and Mutex/Atomic are used from
  /// nonisolated contexts (first CI diagnostics, run 49698504929).
  private nonisolated final class UnfairLock {
    private let pointer: UnsafeMutablePointer<os_unfair_lock_s>

    init() {
      pointer = UnsafeMutablePointer<os_unfair_lock_s>.allocate(capacity: 1)
      pointer.initialize(to: os_unfair_lock())
    }

    deinit {
      pointer.deinitialize(count: 1)
      pointer.deallocate()
    }

    func lock() { os_unfair_lock_lock(pointer) }
    func unlock() { os_unfair_lock_unlock(pointer) }

    func withLock<R>(_ body: () throws -> R) rethrows -> R {
      os_unfair_lock_lock(pointer)
      defer { os_unfair_lock_unlock(pointer) }
      return try body()
    }

    func tryLock() -> Bool { os_unfair_lock_trylock(pointer) }
  }
#else
  private nonisolated final class UnfairLock {
    private let nslock = NSLock()

    func lock() { nslock.lock() }
    func unlock() { nslock.unlock() }

    func withLock<R>(_ body: () throws -> R) rethrows -> R {
      nslock.lock()
      defer { nslock.unlock() }
      return try body()
    }

    func tryLock() -> Bool { nslock.try() }
  }
#endif

// MARK: - Atomic

/// `Atomic` backport: same member surface the app uses from the stdlib
/// `Synchronization.Atomic`.
public nonisolated struct Atomic<Value: AtomicValue>: @unchecked Sendable
where Value.AtomicRepresentation.Value == Value {

  @usableFromInline
  internal let atomic: ManagedAtomic<Value>

  public init(_ value: Value) {
    atomic = ManagedAtomic(value)
  }

  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  public func load(ordering: AtomicLoadOrdering) -> Value {
    atomic.load(ordering: ordering)
  }

  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  public func store(_ desired: Value, ordering: AtomicStoreOrdering) {
    atomic.store(desired, ordering: ordering)
  }

  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  public func exchange(_ desired: Value, ordering: AtomicUpdateOrdering) -> Value {
    atomic.exchange(desired, ordering: ordering)
  }

  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  public func compareExchange(
    expected: Value,
    desired: Value,
    ordering: AtomicUpdateOrdering
  ) -> (exchanged: Bool, oldValue: Value) {
    let result = atomic.compareExchange(expected: expected, desired: desired, ordering: ordering)
    return (exchanged: result.exchanged, oldValue: result.original)
  }
}

nonisolated extension Atomic where Value: AtomicInteger {
  /// stdlib-shaped fetch-add: `(oldValue:, newValue:)` like
  /// `Synchronization.Atomic.wrappingAdd`. Backed by
  /// `ManagedAtomic.loadThenWrappingIncrement`, which returns the original.
  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  public func wrappingAdd(
    _ operand: Value,
    ordering: AtomicUpdateOrdering
  ) -> (oldValue: Value, newValue: Value) {
    let old = atomic.loadThenWrappingIncrement(by: operand, ordering: ordering)
    return (oldValue: old, newValue: old &+ operand)
  }

  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  public func wrappingIncrement(
    ordering: AtomicUpdateOrdering
  ) -> (oldValue: Value, newValue: Value) {
    wrappingAdd(1, ordering: ordering)
  }

  /// stdlib `Atomic.add` (fetch-add). Swift-atomics offers only wrapping
  /// variants, so loop with replace on the plain sum — exactly stdlib's
  /// own shape: `old + operand` traps on overflow in checked builds and
  /// wraps in `-Ounchecked`, matching `Synchronization.Atomic.add`.
  /// All three call sites (mint counter, two test counters) are far from
  /// overflow, but do not alias `wrappingAdd` silently.
  @_semantics("atomics.requires_constant_orderings")
  @_alwaysEmitIntoClient
  @discardableResult
  public func add(
    _ operand: Value,
    ordering: AtomicUpdateOrdering
  ) -> (oldValue: Value, newValue: Value) {
    while true {
      let old = atomic.load(ordering: .relaxed)
      let desired = old + operand
      if compareExchange(expected: old, desired: desired, ordering: ordering).exchanged {
        return (oldValue: old, newValue: desired)
      }
    }
  }
}

// MARK: - Mutex

/// `Mutex` backport of the stdlib `Synchronization.Mutex` (iOS 18+) for
/// iOS 15+. A class, because the lock must never be copied with the value.
@dynamicMemberLookup
public nonisolated final class Mutex<Value>: @unchecked Sendable {

  private let lockBox = UnfairLock()
  private var storage: Value

  public init(_ initialValue: Value) {
    storage = initialValue
  }

  /// Matches stdlib's `withLock` (throws only because `body` throws).
  public func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R {
    // The value is copied under the lock and written back before it is
    // released: the defer runs inside `lockBox.withLock`, never outside.
    try lockBox.withLock {
      var value = storage
      defer { storage = value }
      return try body(&value)
    }
  }

  /// Matches stdlib's `withLockUnchecked` (no poison-check wrapper).
  public func withLockUnchecked<R>(_ body: (inout Value) throws -> R) rethrows -> R {
    try withLock(body)
  }

  public func lock() { lockBox.lock() }

  public func unlock() { lockBox.unlock() }

  public func tryLock() -> Bool { lockBox.tryLock() }

  /// Direct read under the lock (the app's withLock closures are dominant;
  /// this covers the few bare reads).
  public var value: Value {
    get { withLock { $0 } }
  }

  /// Dynamic-member read/write through the mutex, mirroring stdlib's
  /// `Mutex` subscript for code that touches `mutex.field` directly.
  public subscript<Subject>(dynamicMember keyPath: WritableKeyPath<Value, Subject>) -> Subject {
    get { withLock { $0[keyPath: keyPath] } }
    set { withLock { $0[keyPath: keyPath] = newValue } }
  }
}

// MARK: - OSAllocatedUnfairLock

/// `os.OSAllocatedUnfairLock` (iOS 16+) backport, with the member surface
/// the app/vendor code uses: `init(initialState:)`, `withLock`,
/// `withLockUnchecked`, `lock()`, `unlock()`. Module-local declaration
/// shadows `os.OSAllocatedUnfairLock` unqualified in this module, so
/// existing call sites compile unchanged at the iOS 15 floor. Backed by
/// the `Mutex` shim above (same `os_unfair_lock` primitive). Note: this
/// does NOT cover separate modules (e.g. ScrawlKit package), which need
/// their own copy or exclusion at the 15.0 floor.
public nonisolated final class OSAllocatedUnfairLock<State>: @unchecked Sendable {
  private let mutex: Mutex<State>

  public init(initialState: State) {
    mutex = Mutex(initialState)
  }

  public func lock() { mutex.lock() }
  public func unlock() { mutex.unlock() }

  public func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
    try mutex.withLock(body)
  }

  public func withLockUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R {
    try mutex.withLockUnchecked(body)
  }
}
