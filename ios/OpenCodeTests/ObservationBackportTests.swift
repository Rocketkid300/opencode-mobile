import ComposableArchitecture
import Perception
import Testing

/// Guards the below-iOS-17 observation path: TCA's `@ObservableState`
/// machinery falls back to `PerceptionRegistrar` (see
/// docs/TCA_COMPATIBILITY_REPORT.md §2), and a regression there shows up as a
/// UI that silently stops updating — compile success would not catch it.
/// This test drives a store mutation and asserts the perception tracking
/// callback fires, on every OS version the suite runs on.
@MainActor
struct ObservationBackportTests {

  @Reducer
  private struct Counter {
    @ObservableState
    struct State: Equatable {
      var count = 0
    }

    enum Action {
      case increment
    }

    var body: some Reducer<State, Action> {
      Reduce { state, action in
        switch action {
        case .increment:
          state.count += 1
          return .none
        }
      }
    }
  }

  @Test
  func storeMutationFiresPerceptionTracking() {
    let store = Store(initialState: Counter.State()) {
      Counter()
    }

    final class Tracker: @unchecked Sendable {
      var changed = false
    }
    let tracker = Tracker()

    // Read the observable state inside a perception-tracking scope, exactly
    // as `WithPerceptionTracking` does for a view body.
    _ = withPerceptionTracking {
      _ = store.count
    } onChange: {
      tracker.changed = true
    }

    store.send(.increment)

    #expect(tracker.changed, "perception tracking did not fire on store mutation")
    #expect(store.count == 1)
  }
}
