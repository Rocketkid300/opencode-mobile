import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button controls. Each opens the
/// app, which runs the intent (see ControlIntents.swift). Start Call and
/// Open Session are set up for a session, Last Viewed Session by default.
/// Names, symbols and descriptions come from `OpenCodeControlInfo`, which
/// Settings › Controls & Shortcuts lists too.
///
/// iOS 15/16 backport: ControlWidget (WidgetKit controls) is iOS 18+. The
/// control structs are availability-gated and the bundle only registers
/// them on iOS 18+ (OpenCodeWidgetsBundle); below 18 the Live Activities
/// alone register. First CI diagnostics: run 49698504929.
@available(iOS 18.0, *)
struct StartCallControl: ControlWidget {
  private let info = OpenCodeControlInfo.startCall

  var body: some ControlWidgetConfiguration {
    AppIntentControlConfiguration(kind: info.id, provider: SessionControlProvider()) { value in
      ControlWidgetButton(action: StartCallControlIntent(target: value.targetID)) {
        Label(String(localized: info.title), systemImage: info.symbol)
        Text(value.title)
      }
    }
    .displayName(LocalizedStringResource(stringLiteral: info.title))
    .description(LocalizedStringResource(stringLiteral: info.summary))
  }
}

@available(iOS 18.0, *)
struct OpenSessionControl: ControlWidget {
  private let info = OpenCodeControlInfo.openSession

  var body: some ControlWidgetConfiguration {
    AppIntentControlConfiguration(kind: info.id, provider: SessionControlProvider()) { value in
      ControlWidgetButton(action: OpenSessionControlIntent(target: value.targetID)) {
        Label(value.title, systemImage: value.isNewSession ? OpenCodeControlInfo.newSession.symbol : info.symbol)
        if let detail = value.detail { Text(detail) }
      }
    }
    .displayName(LocalizedStringResource(stringLiteral: info.title))
    .description(LocalizedStringResource(stringLiteral: info.summary))
    .promptsForUserConfiguration()
  }
}

@available(iOS 18.0, *)
struct NewSessionControl: ControlWidget {
  private let info = OpenCodeControlInfo.newSession

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: info.id) {
      ControlWidgetButton(action: NewSessionControlIntent()) {
        Label(String(localized: info.title), systemImage: info.symbol)
      }
    }
    .displayName(LocalizedStringResource(stringLiteral: info.title))
    .description(LocalizedStringResource(stringLiteral: info.summary))
  }
}

/// Names the chosen session from the controls' copy of the directory, so a
/// rename shows without setting the control up again.
@available(iOS 18.0, *)
nonisolated struct SessionControlProvider: AppIntentControlValueProvider {
  func previewValue(configuration: SessionControlConfiguration) -> SessionControlValue {
    SessionControlValue(configuration.session, in: SessionDirectory())
  }

  func currentValue(configuration: SessionControlConfiguration) async throws -> SessionControlValue {
    SessionControlValue(configuration.session, in: SessionDirectory.forQueries())
  }
}
