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
