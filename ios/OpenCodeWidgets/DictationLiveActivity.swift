import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// iOS 15/16 backport: context.isStale (16.2+) read as false; .fill.tertiary (17+)
// approximated with secondary opacity; Button(intent:) gated to iOS 17+.

/// A hands-free recording while the app is away: a still mic, the session
/// the words go to, how long it has been recording, and Stop, which puts
/// the words in that session's draft. Tapping it opens the app. No
/// transcript: the Lock Screen is for anyone to see. Settings' sample must
/// never look like recording: a blue `sparkles` instead of the red mic,
/// “Sample” for “Recording”, and a neutral End (“End sample”) for red Stop.
@available(iOS 16.1, *)
struct DictationLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DictationActivityAttributes.self) { context in
      DictationRow(recording: RecordingDisplay(context, isStale: false), glyphSize: 20)
        .padding(.vertical, 14)
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(minHeight: 76)
    } dynamicIsland: { context in
      let recording = RecordingDisplay(context, isStale: false)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          DictationRow(recording: recording, glyphSize: 18)
            .padding(.horizontal, 4)
        }
      } compactLeading: {
        ActivityGlyph(size: 13, recording: recording)
          .padding(.leading, 3)
      } compactTrailing: {
        Group {
          if recording.isRecording {
            Text(timerInterval: recording.startedAt...Date.distantFuture, countsDown: false)
              .monospacedDigit()
              .multilineTextAlignment(.trailing)
              .frame(maxWidth: 52, alignment: .trailing)
          } else {
            Image(systemName: "stop.fill")
              .foregroundStyle(.secondary)
              .accessibilityLabel("\(recording.status) stopped")
          }
        }
        .font(.system(size: 15, weight: .semibold))
        .padding(.trailing, 3)
      } minimal: {
        ActivityGlyph(size: 13, recording: recording)
      }
      .keylineTint(recording.keyline)
    }
  }
}

/// An activity the app stopped refreshing reads as stopped.
struct RecordingDisplay {
  static let red = Color(red: 1, green: 66 / 255, blue: 69 / 255)

  var title: String
  var startedAt: Date
  var isRecording: Bool
  var isSample = false

  init(_ content: DictationContentState, isStale: Bool) {
    title = content.title
    startedAt = content.startedAt
    isRecording = !isStale
  }

  @available(iOS 16.1, *)
  init(_ context: ActivityViewContext<DictationActivityAttributes>, isStale: Bool) {
    self.init(context.state, isStale: isStale)
    isSample = context.attributes.isSample == true
  }

  var status: String { isSample ? "Sample" : "Recording" }
  var keyline: Color { isSample ? .blue : isRecording ? Self.red : .white }
}

@available(iOS 16.1, *)
private struct DictationRow: View {
  var recording: RecordingDisplay
  var glyphSize: CGFloat

  private var stopButtonContent: some View {
    Group {
      if recording.isSample {
        Image(systemName: "xmark")
          .foregroundStyle(.primary)
          .frame(width: 44, height: 44)
          .background(Color.secondary.opacity(0.12), in: .circle)
      } else {
        Image(systemName: "stop.fill")
          .foregroundStyle(.white)
          .frame(width: 44, height: 44)
          .background(RecordingDisplay.red, in: .circle)
      }
    }
    .font(.system(size: 17, weight: .semibold))
    .contentShape(Rectangle())
  }

  var body: some View {
    HStack(spacing: 12) {
      ActivityGlyph(size: glyphSize, recording: recording)
        .frame(width: 44, height: 44)
        .background(Color.secondary.opacity(0.12), in: .circle)
      VStack(alignment: .leading, spacing: 2) {
        Text(recording.title)
          .font(.system(size: 17, weight: .semibold))
          .lineLimit(1)
        Group {
          if recording.isRecording {
            Text("\(recording.status) · \(Text(timerInterval: recording.startedAt...Date.distantFuture, countsDown: false))")
              .monospacedDigit()
          } else {
            Text("\(recording.status) stopped")
          }
        }
        .font(.system(size: 15))
        .foregroundStyle(.secondary)
        .lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if recording.isRecording {
        // Button(intent:) is iOS 17+; pre-17 Live Activities cannot run
        // intents, so the same glyph renders static (tap opens the app).
        if #available(iOS 17.0, *) {
          Button(intent: StopDictationIntent()) {
            stopButtonContent
          }
          .buttonStyle(.plain)
          .accessibilityLabel(recording.isSample ? "End sample" : "Stop recording")
          .accessibilityHint(recording.isSample ? "" : "Puts the words in your message")
        } else {
          stopButtonContent
        }
      }
    }
  }
}

/// The mic, red while recording; the sample's neutral sparkles in blue.
@available(iOS 16.1, *)
private struct ActivityGlyph: View {
  var size: CGFloat
  var recording: RecordingDisplay

  var body: some View {
    Image(systemName: recording.isSample ? "sparkles" : "mic.fill")
      .font(.system(size: size, weight: .semibold))
      .foregroundStyle(recording.isSample ? .blue : recording.isRecording ? RecordingDisplay.red : .secondary)
      .accessibilityHidden(true)
  }
}
