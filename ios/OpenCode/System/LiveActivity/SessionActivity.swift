import ActivityKit
import Foundation

nonisolated struct SessionContentState: Codable, Hashable, Sendable {
  enum Phase: String, Codable, Hashable, Sendable {
    case working, needsInput, done, failed

    /// Done or Failed: the run is over and the activity soon goes.
    var isSettled: Bool { self == .done || self == .failed }
  }

  var title: String
  var phase: Phase
  /// While working: the tool the agent is on, or a short status.
  var step: String?
  /// When done: the reply's opening line.
  var preview: String?
  /// When the send started the run; the system counts the timer from here.
  var startedAt: Date
}

nonisolated struct SessionActivityData: Codable, Hashable, Sendable {
  /// `SessionDirectory.serverKey(for:)`, never an address.
  var serverKey: String
  var sessionID: String

  /// `opencode://session/<id>?server=<key>`, which the app routes like a
  /// tapped notification (`SystemAction(url:)`).
  var url: URL? {
    var components = URLComponents()
    components.scheme = "opencode"
    components.host = "session"
    components.path = "/" + sessionID
    components.queryItems = [URLQueryItem(name: "server", value: serverKey)]
    return components.url
  }
}

/// Compiled into the app and the widget extension, like the call's: a run
/// started by a send from this phone reads on the Lock Screen and in the
/// Dynamic Island while the app is away (Session Live Activity,
/// Experimental). Tapping it opens the session, where a pending request
/// docks. No message text while it works: the Lock Screen is for anyone to
/// see.
@available(iOS 16.1, *)
nonisolated struct SessionActivityAttributes: ActivityAttributes, Hashable {
  typealias ContentState = SessionContentState

  /// `SessionDirectory.serverKey(for:)`, never an address.
  var serverKey: String
  var sessionID: String

  /// `opencode://session/<id>?server=<key>`, which the app routes like a
  /// tapped notification (`SystemAction(url:)`).
  var url: URL? {
    SessionActivityData(serverKey: serverKey, sessionID: sessionID).url
  }
}

extension SessionActivityData {
  /// The ActivityKit attributes this data starts an activity with.
  @available(iOS 16.1, *)
  var activityAttributes: SessionActivityAttributes {
    SessionActivityAttributes(serverKey: serverKey, sessionID: sessionID)
  }
}
