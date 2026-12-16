import Foundation
import Testing
@testable import OpenCode

/// Direct tests for the iOS 15/16 `Mutex`/`Atomic` backport shims
/// (`OpenCode/Core/Compat/CompatConcurrency.swift`), which previously had
/// no dedicated coverage (an audit found zero). The contract under test is
/// the shim's own documented surface: it mirrors stdlib
/// `Synchronization.Mutex`/`Atomic` member-for-member, so app call sites
/// compile unchanged on every OS version.
///
/// Surprise pinned here (verified against the shim source before writing):
/// `withLock` copies the value out, then writes it back with `defer`.
/// A `defer` runs on throw as well as on return, so a mutation made
/// BEFORE the closure throws PERSISTS — there is no rollback. That matches
/// stdlib behaviour (its storage is mutated in place via the `inout`
/// pointee), so docs and behaviour agree; the test below pins it so no
/// future reader assumes transactional semantics.

@Suite nonisolated struct CompatShimConcurrencyTests {
  private struct CounterBox {
    var total = 0
    var label = ""
  }

  private enum DeliberateError: Error, Equatable {
    case boom
  }

  // MARK: - Mutex

  @Test func withLockReturnsTheClosureResultAndPersistsTheMutation() {
    let mutex = Mutex(1)
    let result = mutex.withLock { value -> Int in
      value += 41
      return value
    }
    #expect(result == 42)
    #expect(mutex.value == 42)
  }

  @Test func dynamicMemberProxyReadsAndWritesThroughTheMutex() {
    let box = Mutex(CounterBox())
    #expect(box.total == 0)
    #expect(box.label == "")

    box.total = 7
    box.label = "seeded"
    #expect(box.total == 7)
    #expect(box.label == "seeded")
    #expect(box.value.total == 7)
    #expect(box.value.label == "seeded")

    box.total = 8
    #expect(box.withLock { $0.total } == 8)
  }

  @Test func withLockUncheckedMatchesWithLock() {
    let mutex = Mutex(0)
    let result = mutex.withLockUnchecked { value -> Int in
      value = 3
      return value * 2
    }
    #expect(result == 6)
    #expect(mutex.value == 3)
  }

  @Test func throwingClosurePropagatesPersistsPreThrowMutationAndReleasesTheLock() {
    let mutex = Mutex(0)
    do {
      _ = try mutex.withLock { value -> Int in
        value = 99
        throw DeliberateError.boom
      }
      Issue.record("withLock swallowed the closure's error")
    } catch let error as DeliberateError {
      #expect(error == .boom)
    } catch {
      Issue.record("withLock threw an unexpected error: \(error)")
    }

    // Pin the real contract (see the suite header): the copy-out +
    // defer-write-back means the pre-throw mutation is stored, exactly as
    // stdlib's in-place mutation would leave it. No rollback.
    #expect(mutex.value == 99)

    // The lock was released on the throw path: a subsequent withLock runs.
    let after = mutex.withLock { value -> Int in
      value += 1
      return value
    }
    #expect(after == 100)
  }

  @Test func manualLockUnlockAndTryLock() {
    let mutex = Mutex(0)
    mutex.lock()
    // os_unfair_lock/NSLock are non-recursive: tryLock fails while held,
    // even by this thread, and does not disturb ownership.
    #expect(mutex.tryLock() == false)
    mutex.unlock()

    #expect(mutex.tryLock() == true)
    mutex.unlock()
  }

  @Test func concurrentWithLockIncrementsSumExactly() async {
    let counter = Mutex(0)
    let workers = 8
    let incrementsPerWorker = 250
    await withTaskGroup(of: Void.self) { group in
      for _ in 0..<workers {
        group.addTask {
          for _ in 0..<incrementsPerWorker {
            counter.withLock { $0 += 1 }
          }
        }
      }
    }
    #expect(counter.value == workers * incrementsPerWorker)
  }

  // MARK: - Atomic

  @Test func loadStoreRoundtripAcrossValueTypesAndOrderings() {
    let int = Atomic<Int>(41)
    #expect(int.load(ordering: .acquiring) == 41)
    int.store(42, ordering: .releasing)
    #expect(int.load(ordering: .relaxed) == 42)
    int.store(-1, ordering: .sequentiallyConsistent)
    #expect(int.load(ordering: .sequentiallyConsistent) == -1)

    let flag = Atomic<Bool>(false)
    flag.store(true, ordering: .releasing)
    #expect(flag.load(ordering: .acquiring) == true)

    // The app's Double-as-bits pattern (e.g. AnimationTimeScale.scaleBits).
    let bits = Atomic<UInt64>(1.5.bitPattern)
    #expect(bits.load(ordering: .relaxed) == 1.5.bitPattern)
    bits.store(2.5.bitPattern, ordering: .relaxed)
    #expect(Double(bitPattern: bits.load(ordering: .relaxed)) == 2.5)
  }

  @Test func exchangeReturnsTheOldValueAndStoresTheNew() {
    let atomic = Atomic<Int>(7)
    let old = atomic.exchange(9, ordering: .sequentiallyConsistent)
    #expect(old == 7)
    #expect(atomic.load(ordering: .relaxed) == 9)

    let secondOld = atomic.exchange(9, ordering: .acquiringAndReleasing)
    #expect(secondOld == 9)
    #expect(atomic.load(ordering: .relaxed) == 9)
  }

  @Test func compareExchangeSucceedsOnlyWhenExpectedMatches() {
    let atomic = Atomic<Int>(3)

    let won = atomic.compareExchange(expected: 3, desired: 4, ordering: .acquiringAndReleasing)
    #expect(won.exchanged == true)
    #expect(won.oldValue == 3)
    #expect(atomic.load(ordering: .relaxed) == 4)

    let lost = atomic.compareExchange(expected: 3, desired: 9, ordering: .relaxed)
    #expect(lost.exchanged == false)
    #expect(lost.oldValue == 4)
    #expect(atomic.load(ordering: .relaxed) == 4)
  }

  @Test func wrappingAddReturnsOldAndNewAndWraps() {
    let atomic = Atomic<Int>(10)
    let step = atomic.wrappingAdd(5, ordering: .relaxed)
    #expect(step.oldValue == 10)
    #expect(step.newValue == 15)
    #expect(atomic.load(ordering: .relaxed) == 15)

    let bumped = atomic.wrappingIncrement(ordering: .relaxed)
    #expect(bumped.oldValue == 15)
    #expect(bumped.newValue == 16)

    let overflow = Atomic<UInt64>(UInt64.max)
    let wrapped = overflow.wrappingAdd(1, ordering: .relaxed)
    #expect(wrapped.oldValue == UInt64.max)
    #expect(wrapped.newValue == 0)
    #expect(overflow.load(ordering: .relaxed) == 0)
  }

  @Test func concurrentWrappingAddHandsOutEachOldValueExactlyOnce() async {
    let counter = Atomic<Int>(0)
    let seenOldValues = Mutex<Set<Int>>([])
    let workers = 8
    let incrementsPerWorker = 250
    await withTaskGroup(of: Void.self) { group in
      for _ in 0..<workers {
        group.addTask {
          for _ in 0..<incrementsPerWorker {
            let step = counter.wrappingAdd(1, ordering: .relaxed)
            seenOldValues.withLock { _ = $0.insert(step.oldValue) }
          }
        }
      }
    }
    let total = workers * incrementsPerWorker
    #expect(counter.load(ordering: .relaxed) == total)
    #expect(seenOldValues.value == Set(0..<total))
  }

  // `Atomic.add`: the CAS-retry path the three production counters use.
  // Overflow traps in checked builds (like stdlib), so it is not tested
  // in-process — `wrappingAdd` above covers the wrap case.
  @Test func addReturnsOldAndNewAndAddsSignedOperands() {
    let atomic = Atomic<Int>(10)
    let step = atomic.add(5, ordering: .relaxed)
    #expect(step.oldValue == 10)
    #expect(step.newValue == 15)
    let back = atomic.add(-3, ordering: .acquiringAndReleasing)
    #expect(back.oldValue == 15)
    #expect(back.newValue == 12)
    #expect(atomic.load(ordering: .relaxed) == 12)

    let minted = Atomic<UInt64>(0)
    minted.add(1, ordering: .relaxed) // discarded, like the real mint counter
    #expect(minted.load(ordering: .relaxed) == 1)
  }

  @Test func concurrentAddHandsOutEachOldValueExactlyOnce() async {
    let counter = Atomic<Int>(0)
    let seenOldValues = Mutex<Set<Int>>([])
    let workers = 8
    let incrementsPerWorker = 250
    await withTaskGroup(of: Void.self) { group in
      for _ in 0..<workers {
        group.addTask {
          for _ in 0..<incrementsPerWorker {
            let step = counter.add(1, ordering: .relaxed)
            seenOldValues.withLock { _ = $0.insert(step.oldValue) }
          }
        }
      }
    }
    let total = workers * incrementsPerWorker
    #expect(counter.load(ordering: .relaxed) == total)
    #expect(seenOldValues.value == Set(0..<total))
  }
}
