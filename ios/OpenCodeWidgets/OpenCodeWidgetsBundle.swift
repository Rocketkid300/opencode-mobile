import SwiftUI
import WidgetKit

@main
struct OpenCodeWidgetsBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.1, *) {
      VoiceCallLiveActivity()
      DictationLiveActivity()
      SessionRunLiveActivity()
    }
    if #available(iOS 18.0, *) {
      // ControlWidget controls are iOS 18+ (iOS 15/16 backport gating).
      StartCallControl()
      OpenSessionControl()
      NewSessionControl()
    }
  }
}
