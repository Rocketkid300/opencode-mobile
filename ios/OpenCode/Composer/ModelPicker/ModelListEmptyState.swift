import ComposableArchitecture
import SwiftUI
import Perception

struct ModelListEmptyState: View {
  let store: StoreOf<SessionFeature>
  var includesLoadError = true

  var body: some View {
    WithPerceptionTracking {
    if store.isFilteringModels {
      if #available(iOS 17.0, *) {
        ContentUnavailableView.search(text: store.modelFilter)
      } else {
        // ContentUnavailableView is iOS 17+; same words, plain stack.
        VStack(spacing: 12) {
          Image(systemName: "magnifyingglass")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
          Text("No Results")
            .font(.headline)
          Text("No results for “\(store.modelFilter)”")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding()
      }
    } else if includesLoadError, let error = store.modelsLoadError {
      if #available(iOS 17.0, *) {
        ContentUnavailableView {
          Label("Couldn’t Load Models", systemImage: "exclamationmark.triangle")
        } description: {
          Text(error)
        } actions: {
          Button("Try Again") { store.send(.modelListOpened) }
        }
      } else {
        // ContentUnavailableView is iOS 17+; same words, plain stack.
        VStack(spacing: 12) {
          Image(systemName: "exclamationmark.triangle")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
          Text("Couldn’t Load Models")
            .font(.headline)
          Text(error)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
          Button("Try Again") { store.send(.modelListOpened) }
        }
        .padding()
      }
    } else {
      if #available(iOS 17.0, *) {
        ContentUnavailableView(
          "No Models",
          systemImage: "cpu",
          description: Text("Connect a provider in OpenCode on your computer, then try again.")
        )
      } else {
        // ContentUnavailableView is iOS 17+; same words, plain stack.
        VStack(spacing: 12) {
          Image(systemName: "cpu")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
          Text("No Models")
            .font(.headline)
          Text("Connect a provider in OpenCode on your computer, then try again.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding()
      }
    }
  }
  }
}

