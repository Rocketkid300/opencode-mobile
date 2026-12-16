import ActivityKit
import AppIntents
import Foundation

nonisolated struct DictationContentState: Codable, Hashable, Sendable {
  /// The session the words will be sent in; “New session” on a draft.
  var title: String
  /// When the recording went hands-free; the system counts the timer from here.
  var startedAt: Date
}

nonisolated struct DictationActivityData: Codable, Hashable, Sendable {
  var serverID: String
  /// Settings › Controls & Shortcuts' Show a Sample: nothing records, and
  /// Stop only ends it. Optional so an activity started before it existed
  /// still decodes.
  var isSample: Bool? = nil
}

/// Compiled into the app and the widget extension, like the call's: a
/// hands-free recording reads on the Lock Screen and in the Dynamic Island
/// while the app is away, so it isn't forgotten. Tapping it opens the app,
/// where the recording's bar is on screen.
@available(iOS 16.1, *)
nonisolated struct DictationActivityAttributes: ActivityAttributes {
  typealias ContentState = DictationContentState

  var serverID: String
  /// Settings › Controls & Shortcuts' Show a Sample: nothing records, and
  /// Stop only ends it. Optional so an activity started before it existed
  /// still decodes.
  var isSample: Bool? = nil
}

extension DictationActivityData {
  /// The ActivityKit attributes this data starts an activity with.
  @available(iOS 16.1, *)
  var activityAttributes: DictationActivityAttributes {
    DictationActivityAttributes(serverID: serverID, isSample: isSample)
  }
}

nonisolated enum DictationCommand: Equatable, Sendable {
  case stop
}

@available(iOS 16.1, *)
private nonisolated enum LiveDictationCommands {
  static let instance = LiveActivityCommands<DictationCommand>(
    endActivities: Activity<DictationActivityAttributes>.endAll
  )
}

private nonisolated enum FallbackDictationCommands {
  static let instance = LiveActivityCommands<DictationCommand>()
}

typealias DictationCommands = LiveActivityCommands<DictationCommand>

nonisolated extension LiveActivityCommands where Command == DictationCommand {
  static var shared: LiveActivityCommands<DictationCommand> {
    if #available(iOS 16.1, *) {
      return LiveDictationCommands.instance
    }
    return FallbackDictationCommands.instance
  }
}

@available(iOS 17.0, *)
nonisolated struct StopDictationIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Stop Recording"
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    await DictationCommands.shared.perform(.stop)
    return .result()
  }
}
