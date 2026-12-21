import ComposableArchitecture
import SwiftUI

extension EnvironmentValues {
#if !APP_STORE
  private struct TuningOverlayEnvironmentKey: EnvironmentKey {
    static var defaultValue: TuningOverlay { MainActor.assumeIsolated { TuningOverlay.shared } }
  }

  var tuningOverlay: TuningOverlay {
    get { self[TuningOverlayEnvironmentKey.self] }
    set { self[TuningOverlayEnvironmentKey.self] = newValue }
  }
#endif
  private struct FloatingCallCenterEnvironmentKey: EnvironmentKey {
    static var defaultValue: FloatingCallCenter { MainActor.assumeIsolated { FloatingCallCenter.shared } }
  }

  var floatingCallCenter: FloatingCallCenter {
    get { self[FloatingCallCenterEnvironmentKey.self] }
    set { self[FloatingCallCenterEnvironmentKey.self] = newValue }
  }
  private struct TuningStoreEnvironmentKey: EnvironmentKey {
    static var defaultValue: TuningStore { MainActor.assumeIsolated { TuningStore.shared } }
  }

  var tuningStore: TuningStore {
    get { self[TuningStoreEnvironmentKey.self] }
    set { self[TuningStoreEnvironmentKey.self] = newValue }
  }
  private struct RaiseToEarEnvironmentKey: EnvironmentKey {
    static var defaultValue: RaiseToEarClient { DependencyValues._current.raiseToEar }
  }

  var raiseToEar: RaiseToEarClient {
    get { self[RaiseToEarEnvironmentKey.self] }
    set { self[RaiseToEarEnvironmentKey.self] = newValue }
  }
}

extension View {
  /// iOS 15-compatible onChange with optional initial fire. Uses old 1-param perform API.
  func onChangeCompat<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (_ newValue: V) -> Void) -> some View {
    modifier(_OnChangeCompat1(value: value, initial: initial, action: action))
  }

  /// iOS 15-compatible onChange providing (old, new). Tracks old value locally.
  func onChangeCompat<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
    modifier(_OnChangeCompat2(value: value, initial: initial, action: action))
  }
}

private struct _OnChangeCompat1<V: Equatable>: ViewModifier {
  let value: V
  let initial: Bool
  let action: (V) -> Void
  @State private var didFireInitial = false

  func body(content: Content) -> some View {
    content
      .onAppear {
        guard initial, !didFireInitial else { return }
        didFireInitial = true
        action(value)
      }
      .onChange(of: value) { newValue in
        action(newValue)
      }
  }
}

private struct _OnChangeCompat2<V: Equatable>: ViewModifier {
  let value: V
  let initial: Bool
  let action: (V, V) -> Void
  @State private var oldValue: V?
  @State private var didFireInitial = false

  func body(content: Content) -> some View {
    content
      .onAppear {
        if oldValue == nil { oldValue = value }
        guard initial, !didFireInitial else { return }
        didFireInitial = true
        action(value, value)
      }
      .onChange(of: value) { newValue in
        let previous = oldValue ?? newValue
        oldValue = newValue
        action(previous, newValue)
      }
  }
}

extension EnvironmentValues {
#if DEBUG
  private struct MotionXRayEnvironmentKey: EnvironmentKey {
    static var defaultValue: MotionXRay { MainActor.assumeIsolated { MotionXRay.shared } }
  }

  var motionXRay: MotionXRay {
    get { self[MotionXRayEnvironmentKey.self] }
    set { self[MotionXRayEnvironmentKey.self] = newValue }
  }
#endif
}
