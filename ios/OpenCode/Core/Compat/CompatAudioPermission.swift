// iOS 15/16 compatibility shim: microphone permission.
//
// `AVAudioApplication` (recordPermission / requestRecordPermission) is
// iOS 17+. Below 17 the same answers come from
// `AVAudioSession.sharedInstance()` (deprecated in the iOS 17+ SDK in
// favour of AVAudioApplication, still present). Status: first compile
// pending CI (run 49719416721 attempt 2 surfaced it in ScrawlKit; the two
// app sites are gated here proactively).

import AVFoundation

enum CompatAudioPermission {
  static var isGranted: Bool {
    if #available(iOS 17.0, *) {
      AVAudioApplication.shared.recordPermission == .granted
    } else {
      AVAudioSession.sharedInstance().recordPermission == .granted
    }
  }

  static func request() async -> Bool {
    if #available(iOS 17.0, *) {
      await AVAudioApplication.requestRecordPermission()
    } else {
      await withCheckedContinuation { continuation in
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
          continuation.resume(returning: granted)
        }
      }
    }
  }
}
