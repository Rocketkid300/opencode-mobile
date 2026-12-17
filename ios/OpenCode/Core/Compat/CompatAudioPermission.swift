// iOS 15/16 compatibility shim: microphone permission.
//
// `AVAudioApplication` (recordPermission / requestRecordPermission) is
// iOS 17+. Below 17 the same answers come from
// `AVAudioSession.sharedInstance()` (deprecated in the iOS 17+ SDK in
// favour of AVAudioApplication, still present). Status: first compile
// pending CI (run 49719416721 attempt 2 surfaced it in ScrawlKit; the two
// app sites are gated here proactively).

import AVFoundation

// `nonisolated` (the CompatClock pattern): under the target's default
// MainActor isolation these statics would otherwise be MainActor-isolated
// and unreadable from Sendable closures (`DictationClient:375`). The
// underlying `AVAudioSession`/`AVAudioApplication` queries are thread-safe.
// API unchanged.
nonisolated enum CompatAudioPermission {
  nonisolated enum Status {
    case granted
    case denied
    case undetermined
  }

  static var status: Status {
    if #available(iOS 17.0, *) {
      switch AVAudioApplication.shared.recordPermission {
      case .granted: .granted
      case .denied: .denied
      case .undetermined: .undetermined
      @unknown default: .denied
      }
    } else {
      switch AVAudioSession.sharedInstance().recordPermission {
      case .granted: .granted
      case .denied: .denied
      case .undetermined: .undetermined
      @unknown default: .denied
      }
    }
  }

  static var isGranted: Bool {
    status == .granted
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
