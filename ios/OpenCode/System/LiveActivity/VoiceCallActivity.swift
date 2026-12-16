import ActivityKit
import AppIntents
import Foundation

/// Compiled into the app and the widget extension: ActivityKit matches the
/// activity by this type, and the widget's buttons name the intents.
nonisolated struct VoiceCallActivityAttributes: ActivityAttributes {
  nonisolated struct ContentState: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Hashable, Sendable {
      case connecting, live, reconnecting, ended
    }

    var phase: Phase
    var isMuted: Bool
    /// When the call first connected; the system counts the timer from here.
    var startedAt: Date?
  }

  var serverID: String
  var sessionID: String
}

nonisolated enum VoiceCallCommand: Equatable, Sendable {
  case end
  case toggleMute
}

// Constrained like the generic Activity extension in
// VoiceLiveActivityClient: the compat helpers send `self`/state across
// await boundaries, which strict concurrency only allows for Sendable
// content states (run 49709910168 diagnostics).
extension Activity where Attributes.ContentState: Sendable {
  nonisolated static func endAll() async {
    for activity in activities {
      await endCompat(activity, activity.currentState, dismissalPolicy: .immediate)
    }
  }

  /// The current content state across API generations (`content.state` is
  /// iOS 16.2+; `contentState` is the iOS 16.1 spelling).
  nonisolated var currentState: Attributes.ContentState {
    if #available(iOS 16.2, *) {
      content.state
    } else {
      contentState
    }
  }

  /// `request(attributes:contentState:pushType:)` (iOS 16.1) behind the
  /// iOS 16.2 `ActivityContent` form. The stale date only exists on the
  /// 16.2+ form; below it the system default staleness applies.
  nonisolated static func requestCompat(
    attributes: Attributes,
    state: Attributes.ContentState,
    staleDate: Date?
  ) throws -> Activity<Attributes> {
    if #available(iOS 16.2, *) {
      return try request(attributes: attributes, content: ActivityContent(state: state, staleDate: staleDate), pushType: nil)
    }
    return try request(attributes: attributes, contentState: state, pushType: nil)
  }

  /// `update(using:)` (iOS 16.1) behind the iOS 16.2 `ActivityContent` form.
  /// Static, taking the activity as a parameter: an instance method's
  /// `self` is a disconnected region and sending it across the await is a
  /// strict-concurrency error (run 49711284791), while a parameter/local
  /// activity merges regions like the upstream call sites.
  nonisolated static func updateCompat(
    _ activity: Activity<Attributes>,
    _ state: Attributes.ContentState,
    staleDate: Date?
  ) async {
    if #available(iOS 16.2, *) {
      await activity.update(ActivityContent(state: state, staleDate: staleDate))
    } else {
      await activity.update(using: state)
    }
  }

  /// `end(using:dismissalPolicy:)` (iOS 16.1) behind the iOS 16.2
  /// `ActivityContent` form. A stale date is meaningless on the ending
  /// content at either generation and is dropped below 16.2.
  nonisolated static func endCompat(
    _ activity: Activity<Attributes>,
    _ state: Attributes.ContentState,
    dismissalPolicy: ActivityUIDismissalPolicy
  ) async {
    if #available(iOS 16.2, *) {
      await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: dismissalPolicy)
    } else {
      await activity.end(using: state, dismissalPolicy: dismissalPolicy)
    }
  }
}

/// Carries Live Activity button taps from the intents (which run in the app's
/// process) to whichever part of the app is listening.
nonisolated final class LiveActivityCommands<Command: Sendable>: Sendable {
  private let continuations = Mutex<[UUID: AsyncStream<Command>.Continuation]>([:])
  private let endActivities: @Sendable () async -> Void

  init(endActivities: @escaping @Sendable () async -> Void = {}) {
    self.endActivities = endActivities
  }

  /// False when nothing is listening.
  @discardableResult
  func send(_ command: Command) -> Bool {
    let listeners = continuations.withLock { Array($0.values) }
    for continuation in listeners {
      continuation.yield(command)
    }
    return !listeners.isEmpty
  }

  /// A button tap: it reaches the listener, or, with nothing to reach (the app
  /// was relaunched or left Home), the activity it came from is ended.
  func perform(_ command: Command) async {
    guard !send(command) else { return }
    await endActivities()
  }

  /// Each caller gets its own stream; every live stream receives every command.
  func stream() -> AsyncStream<Command> {
    let (stream, continuation) = AsyncStream<Command>.makeStream(bufferingPolicy: .bufferingNewest(8))
    let id = UUID()
    continuations.withLock { $0[id] = continuation }
    continuation.onTermination = { [weak self] _ in
      _ = self?.continuations.withLock { $0.removeValue(forKey: id) }
    }
    return stream
  }
}

private nonisolated let sharedVoiceCallCommands = LiveActivityCommands<VoiceCallCommand>(
  endActivities: Activity<VoiceCallActivityAttributes>.endAll
)

typealias VoiceCallCommands = LiveActivityCommands<VoiceCallCommand>

nonisolated extension LiveActivityCommands where Command == VoiceCallCommand {
  static var shared: LiveActivityCommands<VoiceCallCommand> { sharedVoiceCallCommands }
}

nonisolated struct EndVoiceCallIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "End Call"
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    await VoiceCallCommands.shared.perform(.end)
    return .result()
  }
}

nonisolated struct ToggleVoiceMuteIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Mute or Unmute Call"
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    await VoiceCallCommands.shared.perform(.toggleMute)
    return .result()
  }
}
