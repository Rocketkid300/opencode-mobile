import SwiftUI
import UIKit

/// A transcript drag starts taking the keys down where it meets the composer,
/// not the keyboard: the keyboard layout guide's dismiss padding is the
/// composer's height. A swipe down on the composer itself puts the keyboard
/// away on its own curve (`ComposerSwipeDown`), which the transcript rides in
/// lock-step; a finger-driven keyboard there would leave the transcript behind.
struct ComposerKeyboardDismissal: UIViewRepresentable {
  var input: () -> UIView?

  func makeUIView(context: Context) -> Padding { Padding() }
  func updateUIView(_ view: Padding, context: Context) {
    view.input = input
    view.setNeedsLayout()
  }
  static func dismantleUIView(_ view: Padding, coordinator: ()) { view.detach() }

  final class Padding: UIView {
    var input: () -> UIView? = { nil }
    private weak var owner: UIView?

    init() {
      super.init(frame: .zero)
      isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func didMoveToWindow() {
      super.didMoveToWindow()
      detach()
      owner = window?.rootViewController?.view
      setNeedsLayout()
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      // `keyboardDismissPadding` is iOS 17+. Below 17 the keyboard
      // layout guide has no dismiss padding to set: a transcript drag
      // meets the keyboard (not the composer) when the keys go down.
      if #available(iOS 17.0, *), (input() as? ImagePasteTextView)?.isReachable(ignoringFade: false) == true {
        owner?.keyboardLayoutGuide.keyboardDismissPadding = bounds.height
      }
    }
    func detach() {
      // iOS 17+ only, as in `layoutSubviews` above.
      if #available(iOS 17.0, *) {
        owner?.keyboardLayoutGuide.keyboardDismissPadding = 0
      }
      owner = nil
    }
  }
}
