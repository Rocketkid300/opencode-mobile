import Foundation
import Perception
import SwiftUI
import UIKit

// Split from BackgroundWorkPanel.swift (audit 2026-12-16): the
// perception-tracking wrap pushed that file past the 1,200-line
// ratchet. DrawnProbe (is the session drawn?) and ShellElapsedTime
// (the shell's ticking elapsed clock) move here; same subsystem.

/// Reports whether UIKit draws this spot with no screen over it, as the
/// transcript's `TranscriptTimelineGate` does for its cells: false once the
/// page stack hides a covered page at rest, Catch Up fades the live card
/// out, or Settings covers Home (`ScreenCoveredTrait`). True again the moment
/// it's uncovered, so a back swipe sees it moving.
struct DrawnProbe: UIViewRepresentable {
  let onChange: (Bool) -> Void

  func makeUIView(context: Context) -> ProbeView {
    let view = ProbeView()
    view.onChange = onChange
    return view
  }

  func updateUIView(_ view: ProbeView, context: Context) {
    view.onChange = onChange
  }

  final class ProbeView: UIView {
    nonisolated deinit {}  // swiftlang/swift#88036; see ConnectionMonitor
    var onChange: ((Bool) -> Void)?
    private(set) var isDrawn: Bool?
    private lazy var visibility = ViewVisibilityObserver { [weak self] in self?.report() }

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      isAccessibilityElement = false
      registerForTraitChangesCompat([ScreenCoveredTrait.self]) { (self: ProbeView, _) in self.report() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      moved()
    }

    override func didMoveToSuperview() {
      super.didMoveToSuperview()
      moved()
    }

    /// Watches its new ancestors, and reports where it landed: never inside
    /// SwiftUI's update, on the main actor's next turn.
    private func moved() {
      visibility.observe(self)
      Task { @MainActor [weak self] in self?.report() }
    }

    private func report() {
      let drawn = ViewVisibilityObserver.isShown(self) && !traitCollection.isScreenCovered
      guard drawn != isDrawn else { return }
      isDrawn = drawn
      onChange?(drawn)
    }
  }
}

/// Running time as a clock (`0:42`, `12:03`, `1:02:03`), ticking each second.
struct ShellElapsedTime: View {
  let since: Date
  var until: Date? = nil
  /// Hidden or moving: shows the time once instead of ticking.
  var isPaused = false

  var body: some View {
    WithPerceptionTracking {
    if let until {
      label(at: until)
    } else if isPaused {
      label(at: .now)
    } else {
      TimelineView(.periodic(from: since, by: 1)) { context in
        label(at: context.date)
      }
    }
  }
  }

  private func label(at date: Date) -> some View {
    // Manual clock/accessibility formatting from CompatDuration components:
    // stdlib CompatDuration.FormatStyle (.time/.units) is iOS 16+, and
    // CompatDuration has no `formatted`. Same `0:42` / `1:02:03` display
    // (sub-second attoseconds truncate, as the old Int conversion did) and
    // the same spelled-out accessibility units, at any floor.
    let duration = CompatDuration.seconds(max(0, Int(date.timeIntervalSince(since))))
    let totalSeconds = Int(duration.components.seconds)
    let hours = totalSeconds / 3_600
    let minutes = (totalSeconds % 3_600) / 60
    let seconds = totalSeconds % 60
    func pad2(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
    let clock = hours > 0
      ? "\(hours):\(pad2(minutes)):\(pad2(seconds))"
      : "\(minutes):\(pad2(seconds))"
    var spoken: [String] = []
    if hours > 0 { spoken.append("\(hours) hour\(hours == 1 ? "" : "s")") }
    if minutes > 0 { spoken.append("\(minutes) minute\(minutes == 1 ? "" : "s")") }
    if seconds > 0 || spoken.isEmpty { spoken.append("\(seconds) second\(seconds == 1 ? "" : "s")") }
    return Text(clock)
      .accessibilityLabel(spoken.joined(separator: ", "))
  }
}
