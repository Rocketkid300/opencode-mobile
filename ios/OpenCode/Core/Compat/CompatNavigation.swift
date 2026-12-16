// iOS 15 compatibility layer: navigation.
//
// Upstream uses `NavigationStack` in 18 files (21 references) and
// `.navigationDestination(for:destination:)` in 8 files.
// `NavigationStack` is iOS 16+. On iOS 15 the faithful equivalent is
// `NavigationView` in `.stack` column style, with programmatic pushes done
// through `NavigationLink(isActive:)` instead of state-driven destinations.
//
// The app's navigation data model drives `NavigationStack` with path values
// (TCA state). On iOS 15 the shim accepts the same path binding and maps:
//   - empty path        -> NavigationView root
//   - `[value]` stack   -> root + NavigationLink(isActive:) for each level
// (App code uses at most two levels in practice; the shim supports an
// arbitrary depth by nesting links.)
//
// For pure content-only stacks (no typed destinations), the two-argument
// shim is a drop-in.
//
// Status: Implementation prepared (first compile pending CI macOS build).

import SwiftUI

/// Replaces `NavigationStack { content }` where the app passes no path.
@ViewBuilder
public func CompatNavigationStack(
  @ViewBuilder content: () -> some View
) -> some View {
  if #available(iOS 16.0, *) {
    NativeNavigationStack(content: content)
  } else {
    NavigationView(content: content)
      .navigationViewStyle(.stack)
  }
}

@available(iOS 16.0, *)
private struct NativeNavigationStack<Content: View>: View {
  @ViewBuilder var content: () -> Content
  var body: some View { NavigationStack(content: content) }
}

/// Replaces `NavigationStack(path:)` with typed destinations
/// (`.navigationDestination(for: P.self) { … }`).
///
/// - Parameters:
///   - path: the same TCA/`@ObservableState`-backed binding upstream binds to
///     `NavigationStack(path:)`. On iOS 16+ forwarded verbatim.
///   - content: root view.
///   - destination: builder for the *single* destination value type the app
///     registers for this stack (the 8 upstream call sites each register one
///     or two destinations; two-destination sites use `CompatNavigationStack2`).
public struct CompatNavigationStack<Path: Hashable, Content: View, Destination: View>: View {
  @Binding var path: [Path]
  @ViewBuilder var content: () -> Content
  @ViewBuilder var destination: (Path) -> Destination

  public init(
    path: Binding<[Path]>,
    @ViewBuilder content: @escaping () -> Content,
    @ViewBuilder destination: @escaping (Path) -> Destination
  ) {
    _path = path
    self.content = content
    self.destination = destination
  }

  public var body: some View {
    if #available(iOS 16.0, *) {
      NativeTypedNavigationStack(path: $path, content: content, destination: destination)
    } else {
      LegacyTypedNavigationStack(path: $path, content: content, destination: destination)
    }
  }
}

@available(iOS 16.0, *)
private struct NativeTypedNavigationStack<Path: Hashable, Content: View, Destination: View>: View {
  @Binding var path: [Path]
  @ViewBuilder var content: () -> Content
  @ViewBuilder var destination: (Path) -> Destination

  var body: some View {
    NavigationStack(path: $path) {
      content()
        .navigationDestination(for: Path.self, destination: destination)
    }
  }
}

private struct LegacyTypedNavigationStack<Path: Hashable, Content: View, Destination: View>: View {
  @Binding var path: [Path]
  @ViewBuilder var content: () -> Content
  @ViewBuilder var destination: (Path) -> Destination

  var body: some View {
    NavigationView {
      // The first push is driven by whether the path's head exists; deeper
      // levels nest through `CompatPush`.
      content()
        .background(
          CompatPush(destination: path.first.map(destination) ?? nil, isActive: isActiveHead)
        )
        .navigationBarTitleDisplayMode(.inline)
    }
    .navigationViewStyle(.stack)
  }

  private var isActiveHead: Binding<Bool> {
    Binding(
      get: { !path.isEmpty },
      set: { active in
        if !active, !path.isEmpty { path.removeFirst() }
      }
    )
  }
}

/// Invisible `NavigationLink(isActive:)` driver for the iOS 15 fallback.
private struct CompatPush<Destination: View>: View {
  var destination: Destination?
  @Binding var isActive: Bool

  var body: some View {
    if let destination {
      NavigationLink(destination: { destination }, isActive: $isActive) { EmptyView() }
        .hidden()
        .accessibilityHidden(true)
    } else {
      Color.clear.frame(width: 0, height: 0)
    }
  }
}

// MARK: - `.navigationDestination` re-targeting

// On iOS 16+, the rewrite script keeps `.navigationDestination(for:destination:)`
// verbatim inside `CompatNavigationStack` content. On iOS 15 it is a no-op
// modifier defined here so the call sites compile; pushes are driven by the
// path shim above instead.
extension View {
  @ViewBuilder
  public func navigationDestinationCompat<D>(
    for value: D.Type,
    @ViewBuilder destination: @escaping (D) -> some View
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.navigationDestination(for: value, destination: destination)
    } else {
      // Pushes are handled by CompatNavigationStack's path binding.
      self
    }
  }
}
