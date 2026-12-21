import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// iOS 15/16 backport: context.isStale (16.2+) read as false; .fill.tertiary (17+)
// approximated with secondary opacity; Button(intent:) gated to iOS 17+.

@available(iOS 16.1, *)
struct VoiceCallLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: VoiceCallActivityAttributes.self) { context in
      CallRow(call: CallDisplay(context.state, isStale: false), markHeight: 30, timerSize: 24)
        .padding(.vertical, 14)
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(minHeight: 76)
    } dynamicIsland: { context in
      let call = CallDisplay(context.state, isStale: false)
      return DynamicIsland {
        // Below the camera, like the Lock Screen: beside it there's no room
        // for “Reconnecting…”.
        DynamicIslandExpandedRegion(.bottom) {
          CallRow(call: call, markHeight: 26, timerSize: 22)
            .padding(.horizontal, 4)
        }
      } compactLeading: {
        // Centred on the capsule end's centre: at 3 pt its ink sat ~4 pt toward the curve.
        OpenCodeMark(height: 15)
          .padding(.leading, 6.25)
      } compactTrailing: {
        CompactTrailing(call: call)
      } minimal: {
        OpenCodeMark(height: 15)
      }
      .keylineTint(call.state == .ended ? CallDisplay.red : .white)
    }
  }
}

/// One state of the call, after staleness: an activity the app stopped
/// refreshing reads as ended.
struct CallDisplay {
  static let red = Color(red: 1, green: 66 / 255, blue: 69 / 255)

  var state: VoiceCallContentState.Phase
  var isMuted: Bool
  var startedAt: Date?

  init(_ content: VoiceCallContentState, isStale: Bool) {
    isMuted = content.isMuted
    startedAt = content.startedAt
    state = isStale ? .ended : content.phase
  }

  /// The system counts the timer from the first connect.
  var timerStart: Date? { state == .live ? startedAt : nil }

  var status: String {
    switch state {
    case .connecting: "Connecting…"
    case .reconnecting: "Reconnecting…"
    case .live: ""
    case .ended: "Call ended"
    }
  }
}

/// The mark, the timer or where the call is, then Mute and End.
@available(iOS 16.1, *)
private struct CallRow: View {
  var call: CallDisplay
  var markHeight: CGFloat
  var timerSize: CGFloat

  var body: some View {
    HStack(spacing: 12) {
      OpenCodeMark(height: markHeight)
        .padding(.trailing, 2)
      CallStatus(call: call)
        .font(.system(size: timerSize, weight: .semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
      CallControls(call: call)
    }
  }
}

/// The timer while the call is live; otherwise a quiet word about where it is.
@available(iOS 16.1, *)
private struct CallStatus: View {
  var call: CallDisplay

  var body: some View {
    if let start = call.timerStart {
      Text(timerInterval: start...Date.distantFuture, countsDown: false)
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .lineLimit(1)
    } else {
      Text(call.status)
        .font(.system(size: 17, weight: .regular))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
  }
}

@available(iOS 16.1, *)
private struct CompactTrailing: View {
  var call: CallDisplay

  var body: some View {
    Group {
      if let start = call.timerStart {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
          .monospacedDigit()
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 52, alignment: .trailing)
      } else if call.state == .ended {
        Image(systemName: "phone.down.fill")
          .foregroundStyle(CallDisplay.red)
          .accessibilityLabel(call.status)
      } else {
        Image(systemName: "ellipsis")
          .foregroundStyle(.secondary)
          .accessibilityLabel(call.status)
      }
    }
    .font(.system(size: 15, weight: .semibold))
    // Matches the mark's outer margin, so the two ends read symmetric.
    .padding(.trailing, 6)
  }
}

@available(iOS 16.1, *)
private struct CallControls: View {
  var call: CallDisplay

  // Button(intent:) is iOS 17+; pre-17 Live Activities cannot run intents,
  // so the same glyphs render static (tap opens the app).
  @ViewBuilder
  private var muteControl: some View {
    if #available(iOS 17.0, *) {
      Button(intent: ToggleVoiceMuteIntent()) {
        muteGlyph
      }
      .buttonStyle(.plain)
      .accessibilityLabel(call.isMuted ? "Unmute" : "Mute")
    } else {
      muteGlyph
    }
  }

  private var muteGlyph: some View {
    Image(systemName: call.isMuted ? "mic.slash.fill" : "mic.fill")
      .font(.system(size: 19, weight: .medium))
      .frame(width: 44, height: 44)
      .background(Color.secondary.opacity(0.12), in: .circle)
      .contentShape(Rectangle())
  }

  @ViewBuilder
  private var endControl: some View {
    if #available(iOS 17.0, *) {
      Button(intent: EndVoiceCallIntent()) {
        endGlyph
      }
      .buttonStyle(.plain)
      .accessibilityLabel("End call")
    } else {
      endGlyph
    }
  }

  private var endGlyph: some View {
    Image(systemName: "phone.down.fill")
      .font(.system(size: 19, weight: .semibold))
      .foregroundStyle(.white)
      .frame(width: 44, height: 44)
      .background(CallDisplay.red, in: .circle)
      .contentShape(Rectangle())
  }

  var body: some View {
    if call.state != .ended {
      HStack(spacing: 10) {
        muteControl
        endControl
      }
    }
  }
}

/// OpenCode's mark, drawn in the foreground color.
@available(iOS 16.1, *)
private struct OpenCodeMark: View {
  var height: CGFloat

  var body: some View {
    Image("OpenCodeMark")
      .resizable()
      .aspectRatio(contentMode: .fit)
      .frame(width: height * 0.8, height: height)
      .accessibilityHidden(true)
  }
}





@available(iOS 16.1, *)
private extension VoiceCallActivityAttributes {
  static let preview = Self(serverID: "preview", sessionID: "preview")
}

@available(iOS 16.1, *)
private extension VoiceCallActivityAttributes.ContentState {
  static let live = Self(phase: .live, isMuted: false, startedAt: .now.addingTimeInterval(-754))
  static let muted = Self(phase: .live, isMuted: true, startedAt: .now.addingTimeInterval(-754))
  static let connecting = Self(phase: .connecting, isMuted: false, startedAt: nil)
  static let ended = Self(phase: .ended, isMuted: false, startedAt: .now.addingTimeInterval(-754))
}
