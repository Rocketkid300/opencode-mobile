// iOS 15 compatibility layer: navigation.
//
// Upstream uses `NavigationStack` at 19 production init sites across
// 17 files and `.navigationDestination(for:destination:)` in 3 files.
// `NavigationStack` is iOS 16+. On iOS 15 the faithful equivalent is
// `NavigationView` in `.stack` style, with programmatic pushes done
// through `NavigationLink(isActive:)` instead of state-driven destinations.
//
// Typed stacks (`CompatNavigationStack(path:content:destination:)`): on iOS 16+ the path binding
// and destination builder forward verbatim to `NavigationStack(path:)`.
// On iOS 15 `LegacyTypedNavigationStack` drives a recursive chain of
// invisible `NavigationLink(isActive:)` drivers (`CompatPushChain`): the
// driver at level N presents `destination(path[N])` with the level N+1
// driver in its background, and deactivating level N truncates the path to
// its first N elements — so pushes and pops preserve stack order at any
// depth. (The earlier depth-1 shim presented only `path.first` and popped
// with `removeFirst()`, corrupting order beyond one push.)
//
// Documented limitations of the iOS 15 chain (none on the native path):
//   - External appends cascade one destination per level, so appending
//     several values at once may flash each intermediate page.
//   - Replacing a mid-path value may likewise flash intermediate pages.
//
// The `*Compat` modifiers at the end of this file cover the adjacent
// toolbar/navigation modifiers upstream uses. Each forwards to the native
// API at its availability (`toolbar(_:for:)` 16.0, `navigationSubtitle`
// 26.0, `toolbarTitleMenu` 16.0, `toolbarBackground` 16.0,
// `toolbarColorScheme` 16.0, `containerBackground(_:for: .navigation)`
// 18.0) and degrades below it (identity, or the noted equivalent).
//
// Status: Implementation prepared (first compile pending CI macOS build).

import SwiftUI

/// Replaces `NavigationStack { content }` where the app passes no path.
///
/// Overloaded with the typed `CompatNavigationStack(path:content:destination:)`
/// below; Swift forbids a type and a function sharing this name, so both
/// shapes are functions distinguished by their argument labels.
@ViewBuilder
public func CompatNavigationStack(
  @ViewBuilder content: @escaping () -> some View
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
  var body: some View { NavigationStack(root: content) }
}

/// Replaces `NavigationStack(path:)` with typed destinations
/// (`.navigationDestination(for: P.self) { … }`).
///
/// - Parameters:
///   - path: the same TCA/`@ObservableState`-backed binding upstream binds to
///     `NavigationStack(path:)`. On iOS 16+ forwarded verbatim.
///   - content: root view.
///   - destination: builder mapping each path value to its destination view
///     (the destinations upstream registers with
///     `.navigationDestination(for:)` inside its stack content, in 3 files).
@ViewBuilder
public func CompatNavigationStack<Path: Hashable, Content: View, Destination: View>(
  path: Binding<[Path]>,
  @ViewBuilder content: @escaping () -> Content,
  @ViewBuilder destination: @escaping (Path) -> Destination
) -> some View {
  if #available(iOS 16.0, *) {
    NativeTypedNavigationStack(path: path, content: content, destination: destination)
  } else {
    LegacyTypedNavigationStack(path: path, content: content, destination: destination)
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
      content()
        .background(CompatPushChain(path: $path, level: 0, destination: destination))
    }
    .navigationViewStyle(.stack)
  }
}

private struct CompatPushChain<Path: Hashable, Dest: View>: View {
  @Binding var path: [Path]
  let level: Int
  let destination: (Path) -> Dest

  var body: some View {
    if path.indices.contains(level) {
      // `destination:isActive:` takes the destination by value (the
      // closure overload is `isActive:destination:`, reversed labels).
      NavigationLink(
        destination: AnyView(
          destination(path[level])
            .background(CompatPushChain(path: $path, level: level + 1, destination: destination))
        ),
        isActive: binding(for: level)
      ) { EmptyView() }
      // Key identity on the path value: an external mid-path replacement
      // (same count, different value) must re-push the new destination
      // instead of leaving the legacy link's captured snapshot on screen.
      // Equal values keep identity, so ordinary appends/pops are unaffected.
      .id(path[level])
      .hidden()
      .accessibilityHidden(true)
    } else {
      Color.clear.frame(width: 0, height: 0)
    }
  }

  private func binding(for level: Int) -> Binding<Bool> {
    Binding(
      get: { path.count > level },
      set: { active in
        if !active, path.count > level { path = Array(path.prefix(level)) }
      }
    )
  }
}

// MARK: - Adjacent toolbar/navigation modifiers

/// Placement mirror for the bars upstream styles with the
/// `.toolbar(_:for:)`-family modifiers (`.navigationBar`, `.bottomBar`).
///
/// `ToolbarPlacement` itself is an iOS 16.0 type, so it cannot appear in a
/// signature that must also compile at the iOS 15 floor. The case names
/// mirror `ToolbarPlacement`'s, so a call site rewritten by suffixing the
/// modifier name with `Compat` keeps its argument text unchanged; the
/// native placement is recovered inside the `#available(iOS 16.0, *)`
/// branches below.
public enum CompatToolbarPlacement: Sendable {
  case navigationBar
  case bottomBar
}

@available(iOS 16.0, *)
private func compatNativeToolbarPlacement(_ placement: CompatToolbarPlacement) -> ToolbarPlacement {
  switch placement {
  case .navigationBar: .navigationBar
  case .bottomBar: .bottomBar
  }
}

extension View {
  /// Replaces `.toolbar(_:for:)` (toolbar visibility, iOS 16.0).
  ///
  /// Below 16, `.navigationBar` maps to `.navigationBarHidden(_:)`;
  /// every other placement (`.bottomBar` at upstream call sites) is identity.
  @ViewBuilder
  public func toolbarVisibilityCompat(
    _ visibility: Visibility,
    for placement: CompatToolbarPlacement
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.toolbar(visibility, for: compatNativeToolbarPlacement(placement))
    } else if placement == .navigationBar {
      self.navigationBarHidden(visibility == .hidden)
    } else {
      self
    }
  }

  /// Replaces `.toolbarBackground(_:for:)` (visibility form, iOS 16.0).
  /// Identity below 16 — there is no equivalent background-visibility API.
  @ViewBuilder
  public func toolbarBackgroundCompat(
    _ visibility: Visibility,
    for placement: CompatToolbarPlacement
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.toolbarBackground(visibility, for: compatNativeToolbarPlacement(placement))
    } else {
      self
    }
  }

  /// Replaces `.toolbarBackground(_:for:)` (style form, iOS 16.0).
  /// Identity below 16.
  @ViewBuilder
  public func toolbarBackgroundCompat(
    _ color: Color,
    for placement: CompatToolbarPlacement
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.toolbarBackground(color, for: compatNativeToolbarPlacement(placement))
    } else {
      self
    }
  }

  /// Replaces `.toolbarColorScheme(_:for:)` (iOS 16.0). Identity below 16.
  @ViewBuilder
  public func toolbarColorSchemeCompat(
    _ scheme: ColorScheme,
    for placement: CompatToolbarPlacement
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.toolbarColorScheme(scheme, for: compatNativeToolbarPlacement(placement))
    } else {
      self
    }
  }

  /// Replaces `.navigationSubtitle(_:)` (iOS 26.0). Identity below 26 —
  /// there is no equivalent, so the subtitle text is lost on 15–25.
  @ViewBuilder
  public func navigationSubtitleCompat(_ subtitle: String) -> some View {
    if #available(iOS 26.0, *) {
      self.navigationSubtitle(subtitle)
    } else {
      self
    }
  }

  /// Replaces `.toolbarTitleMenu(content:)` (iOS 16.0).
  ///
  /// On 16+ forwards verbatim (the menu label comes from `.navigationTitle`,
  /// as upstream sets it separately, so `title` is unused there). Below 16,
  /// renders `title` as a `.principal` toolbar item whose label is a `Menu`
  /// of the same content.
  @ViewBuilder
  public func toolbarTitleMenuCompat<Content: View>(
    _ title: String = "",
    @ViewBuilder content: @escaping () -> Content
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.toolbarTitleMenu { content() }
    } else {
      self.toolbar {
        ToolbarItem(placement: .principal) {
          Menu { content() } label: { Text(title) }
        }
      }
    }
  }

  /// Replaces `.containerBackground(_:for: .navigation)`.
  ///
  /// The modifier is iOS 17.0+, but its `.navigation` placement is iOS 18.0+,
  /// so the forward is gated at 18.0; identity below. Only `Color` appears
  /// in the signature — `ContainerBackgroundPlacement` (iOS 17.0+) must not,
  /// or the signature itself stops compiling at the iOS 15 floor.
  @ViewBuilder
  public func containerBackgroundCompat(_ color: Color) -> some View {
    if #available(iOS 18.0, *) {
      self.containerBackground(color, for: .navigation)
    } else {
      self
    }
  }

  /// `for:`-shaped overload mirroring the sole upstream call
  /// (`.containerBackground(background, for: .navigation)`), so the
  /// suffix rename keeps the argument text. Only `.navigation` exists.
  @ViewBuilder
  public func containerBackgroundCompat(
    _ color: Color,
    for placement: CompatContainerBackgroundPlacement
  ) -> some View {
    containerBackgroundCompat(color)
  }
}

/// Replaces `.navigationDestination(isPresented:destination:)` (iOS 16+).
/// iOS 15 uses a hidden `NavigationLink(destination:isActive:)` driver in
/// the background, the same mechanism as the typed-stack shim above.
extension View {
  @ViewBuilder
  public func navigationDestinationCompat<Destination: View>(
    isPresented: Binding<Bool>,
    @ViewBuilder destination: @escaping () -> Destination
  ) -> some View {
    if #available(iOS 16.0, *) {
      self.navigationDestination(isPresented: isPresented, destination: destination)
    } else {
      self.background(
        NavigationLink(
          destination: destination(),
          isActive: isPresented
        ) { EmptyView() }
        .hidden()
        .accessibilityHidden(true)
      )
    }
  }
}

/// Placement currency for `containerBackgroundCompat(_:for:)`; the native
/// `ContainerBackgroundPlacement` must not appear in a signature at the
/// iOS 15 floor (iOS 17.0+).
public enum CompatContainerBackgroundPlacement: Sendable {
  case navigation
}
