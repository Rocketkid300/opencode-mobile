import ActivityKit
import AppIntents
import Foundation

nonisolated struct VoiceCallContentState: Codable, Hashable, Sendable {
  enum Phase: String, Codable, Hashable, Sendable {
    case connecting, live, reconnecting, ended
  }

  var phase: Phase
  var isMuted: Bool
  /// When the call first connected; the system counts the timer from here.
  var startedAt: Date?
}

nonisolated struct VoiceCallActivityData: Codable, Hashable, Sendable {
  var serverID: String
  var sessionID: String
}

/// Compiled into the app and the widget extension: ActivityKit matches the
/// activity by this type, and the widget's buttons name the intents.
@available(iOS 16.1, *)
nonisolated struct VoiceCallActivityAttributes: ActivityAttributes {
  typealias ContentState = VoiceCallContentState

  var serverID: String
  var sessionID: String
}

extension VoiceCallActivityData {
  /// The ActivityKit attributes this data starts an activity with.
  @available(iOS 16.1, *)
  var activityAttributes: VoiceCallActivityAttributes {
    VoiceCallActivityAttributes(serverID: serverID, sessionID: sessionID)
  }
}

nonisolated enum VoiceCallCommand: Equatable, Sendable {
  case end
  case toggleMute
}

// Constrained like the generic Activity extension in
// VoiceLiveActivityClient: the compat helpers send `self`/state across
// await boundaries, which strict concurrency only allows for Sendable
// content states (run 49709910168 diagnostics).
@available(iOS 16.1, *)
extension Activity where Attributes.ContentState: Sendable {
  nonisolated static func endAll() async {
    for activity in activities {
      // Inlined rather than a helper: sending an Activity parameter across
      // a function boundary into an async call is a strict-concurrency
      // error (runs 49711284791/49713216513); a local merges regions.
      if #available(iOS 16.2, *) {
        await activity.end(ActivityContent(state: activity.content.state, staleDate: nil), dismissalPolicy: .immediate)
      } else {
        await activity.end(using: activity.contentState, dismissalPolicy: .immediate)
      }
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

  // update(using:) / end(using:dismissalPolicy:) (iOS 16.1) are inlined at
  // their call sites behind #available(iOS 16.2) instead of helpers: see
  // endAll above for the region-analysis reason.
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

@available(iOS 16.1, *)
private nonisolated enum LiveVoiceCallCommands {
  static let instance = LiveActivityCommands<VoiceCallCommand>(
    endActivities: Activity<VoiceCallActivityAttributes>.endAll
  )
}

private nonisolated enum FallbackVoiceCallCommands {
  static let instance = LiveActivityCommands<VoiceCallCommand>()
}

typealias VoiceCallCommands = LiveActivityCommands<VoiceCallCommand>

nonisolated extension LiveActivityCommands where Command == VoiceCallCommand {
  static var shared: LiveActivityCommands<VoiceCallCommand> {
    if #available(iOS 16.1, *) {
      return LiveVoiceCallCommands.instance
    }
    return FallbackVoiceCallCommands.instance
  }
}

@available(iOS 17.0, *)
nonisolated struct EndVoiceCallIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "End Call"
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    await VoiceCallCommands.shared.perform(.end)
    return .result()
  }
}

@available(iOS 17.0, *)
nonisolated struct ToggleVoiceMuteIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Mute or Unmute Call"
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    await VoiceCallCommands.shared.perform(.toggleMute)
    return .result()
  }
}
