import Foundation
import Testing
import UIKit
@testable import OpenCode

/// Coverage for the SwiftUI-facing shims in
/// `OpenCode/Core/Compat/CompatModifiers.swift`.
///
/// The `onChange(of:initial:_:)` shadow (iOS 17+, ~200 call sites) is NOT
/// tested here, deliberately: it exposes no pure helper. Previous-value
/// tracking lives inline in the private `OnChangeCompatModifier`
/// `ViewModifier` (`@State private var previous`, an `onAppear` for the
/// initial fire, and the deprecated one-parameter `onChange` for
/// changes), so its old/new/initial semantics can only be exercised by
/// hosting the view in a window, driving appear + value changes, and
/// pumping the run loop — a UI test, with the timing/window hazards the
/// unit suite's `TestIsolationGuard` exists to catch. This suite does not
/// add UI tests. The shadow is instead compile-covered at the floor by
/// its ~200 app call sites, which is also how a signature drift would
/// surface. If a pure decision function is ever extracted from the
/// modifier, test that here instead.
///
/// `registerForTraitChangesCompat` (iOS 17+; 18 call sites) IS honestly
/// testable headlessly on a detached view: registration returns a
/// retained `CompatTraitRegistration` object, the handler must not fire
/// synchronously, and no window/trait mutation is needed. Below iOS 17
/// the shim cannot register (no mechanism an extension can hook), so the
/// registration's native handle is nil and the handler stays dormant —
/// asserted conditionally so the same test is correct on every OS.

// TestIsolationGuard serializes Swift Testing tests anyway; @MainActor
// because UIView construction/registration is main-actor isolated.
@MainActor @Suite struct CompatTraitRegistrationTests {
  @Test func traitRegistrationReturnsARetainedRegistrationAndDoesNotFireSynchronously() {
    let view = UIView()
    let fired = Mutex<Bool>(false)

    // Keep the registration alive for the whole test: dropping it would
    // unregister on iOS 17+ (CompatTraitRegistration retains the native
    // registration), so a leaked-escaping handler is not what we test.
    let registration = view.registerForTraitChangesCompat(
      [UITraitUserInterfaceStyle.self]
    ) { _, _ in
      fired.withLock { $0 = true }
    }

    // Registration never fires the handler just for registering, and we
    // mutate no traits, so it stays unfired on every OS version.
    #expect(fired.value == false)

    if #available(iOS 17.0, *) {
      #expect(registration.native != nil, "iOS 17+ registration must retain a native handle")
    } else {
      #expect(registration.native == nil, "below iOS 17 the shim registers nothing")
    }
  }
}
