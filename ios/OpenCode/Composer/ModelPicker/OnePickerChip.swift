import ComposableArchitecture
import SwiftUI
import Perception

// MARK: - One Picker Composer Chip (t785)

/// Single unified tap target in the composer's leading accessory row:
/// `[ProviderMark] Cirrus 4 High`.
///
/// - Model and level live in one 44 pt tap area (VoiceOver still gets an
///   adjustable action to step levels directly).
/// - When only the level changes, the provider mark and model short name stay
///   completely still (`blur = 0`) while only the dimmed level word rolls.
/// - When the model changes, the new model rolls in on the exact frame the old
///   one leaves, with container width leading the roll.
struct OnePickerChip: View {
  @Perception.Bindable var store: StoreOf<SessionFeature>
  let controller: OnePickerController
  var isEnabled = true
  var onOpen: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  // The <16 lane's measurements (below): the with-word row's ideal width
  // and the width the chip is laid out in. Nil until the background
  // measurers answer.
  @State private var idealWidthWithWord: CGFloat?
  @State private var containerWidth: CGFloat?

  struct ModelKey: Hashable {
    var id: String
    var shortName: String
    var icon: String?

    init(state: SessionFeature.State) {
      let providerID = state.currentModel?.providerID ?? "opencode"
      id = state.currentModel.map { "\($0.providerID)/\($0.id)" } ?? "none"
      shortName = state.currentModelShortName
      if ProviderIcon.showsInlineMark(for: providerID) {
        icon = OnePickerProviderMark.resolvedAssetName(
          providerID: providerID, canonical: state.currentModelInfo?.canonicalProviderID
        ) ?? "fallback:\(OnePickerProviderMark.fallbackInitial(providerID: providerID))"
      } else {
        icon = nil
      }
    }
  }

  private var modelKey: ModelKey {
    ModelKey(state: store.state)
  }

  var body: some View {
    WithPerceptionTracking {
    let key = modelKey
    let scale = store.currentLevelScale
    let levelLabel = store.currentChipLevelLabel
    let showWord = OnePickerTunables.chipShowsLevelWord.value

    // Under the open picker the chip changes at once; otherwise its labels
    // roll and its width follows on `layout`.
    let chipAnim = controller.isShown ? nil : Motion.layout.animation(reduceMotion: reduceMotion)

    Button {
      guard isEnabled else { return }
      onOpen()
    } label: {
      // The level word gives way before the model name truncates; the picker
      // still shows and changes the level.
      Group {
        if #available(iOS 16.0, *) {
          ViewThatFits(in: .horizontal) {
            chipRow(key: key, scale: scale, levelLabel: levelLabel, withWord: showWord)
            chipRow(key: key, scale: scale, levelLabel: levelLabel, withWord: false)
          }
        } else {
          chipFallback(key: key, scale: scale, levelLabel: levelLabel, showWord: showWord)
        }
      }
      .modifier(GeometryGroupCompat())
      .animation(chipAnim, value: key)
      .animation(chipAnim, value: levelLabel)
      .animation(chipAnim, value: "\(key.id)|\(levelLabel ?? "")")
      .openCodeTapTarget(accessibility: false, lowered: ComposerLayout.pickerTargetDrop)
    }
    .openCodePressStyle()
    #if DEBUG
    .background {
      OnePickerChipProbe(controller: controller)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    #endif
    .onGeometryChangeCompat(for: CGRect.self) {
      $0.frame(in: .named(AttachmentMenuAnchors.space))
    } action: { _, frame in
      if frame.width > 0 { controller.chipFrame = frame }
    }
    .accessibilityElement(children: .ignore)
    .openCodeAccessibilityTarget(lowered: ComposerLayout.pickerTargetDrop)
    .accessibilityLabel("Choose model")
    .accessibilityValue(
      [key.shortName, scale.map { _ in ModelLevelScale.label(store.currentLevel) }]
        .compactMap(\.self).joined(separator: ", ")
    )
    .accessibilityAddTraits(.isButton)
    .accessibilityAction {
      if isEnabled { onOpen() }
    }
    .accessibilityAdjustableAction { direction in
      guard isEnabled, let scale, let model = store.currentModelInfo else { return }
      let delta = direction == .increment ? 1 : direction == .decrement ? -1 : 0
      guard delta != 0 else { return }
      store.send(.modelRowLevelChanged(model, scale.stepped(from: store.currentLevel, by: delta)))
    }
    .accessibilityIdentifier("composer-model")
    .excludedFromDrawerPan(isEnabled: isEnabled)
  }
  }

  /// Below iOS 16 there is no `ViewThatFits`: the with-word row shows
  /// while its ideal width (measured on a hidden fixed-size copy always
  /// laid out with the word, whatever branch shows) fits the width the
  /// chip is laid out in, else the wordless row, `ViewThatFits`' second
  /// candidate — and until both measurements arrive the with-word row
  /// shows, so the laid-out width is first the clamped proposal (or the
  /// with-word ideal, where the proposal is the ideal itself).
  ///
  /// <16 risk (known): this chip is measured by `ComposerLayout`, which
  /// proposes its width, so the measured container width can feed back
  /// through the branch chosen — laid out without the word, the chip is
  /// narrower than the proposal it was measured in, and the word stays
  /// dropped even after the proposal grows, until the model or level
  /// re-measures the ideal. The failure is safe (the picker still shows
  /// and changes the level); where the proposal is the ideal width
  /// itself the word instead never drops and the model name truncates
  /// first. The ≥16 lane above is untouched either way.
  private func chipFallback(key: ModelKey, scale: ModelLevelScale?, levelLabel: String?, showWord: Bool) -> some View {
    let showsWord: Bool
    if !showWord {
      showsWord = false
    } else if let idealWidthWithWord, let containerWidth {
      showsWord = idealWidthWithWord <= containerWidth
    } else {
      showsWord = true
    }
    return Group {
      if showsWord {
        chipRow(key: key, scale: scale, levelLabel: levelLabel, withWord: true)
      } else {
        chipRow(key: key, scale: scale, levelLabel: levelLabel, withWord: false)
      }
    }
    .compatMeasuredWidth { containerWidth = $0 }
    .background {
      chipRow(key: key, scale: scale, levelLabel: levelLabel, withWord: true)
        .compatIdealSize { idealWidthWithWord = $0.width }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  private func chipRow(key: ModelKey, scale: ModelLevelScale?, levelLabel: String?, withWord: Bool) -> some View {
    let showLogo = OnePickerTunables.chipShowsLogo.value
    let showArc = OnePickerTunables.chipShowsArc.value
    let showChevron = OnePickerTunables.chipShowsChevron.value
    let levelAlpha = Double(OnePickerTunables.levelAlpha.value)
    let providerID = store.currentModel?.providerID ?? "opencode"
    return HStack(spacing: 6) {
      ZStack(alignment: .leading) {
        HStack(spacing: 5) {
          if showLogo,
             store.currentModel != nil || store.currentModelInfo != nil,
             ProviderIcon.showsInlineMark(for: providerID) {
            OnePickerProviderMark(
              providerID: providerID,
              canonical: store.currentModelInfo?.canonicalProviderID,
              size: 15
            )
            .foregroundStyle(.secondary)
          }
          Text(key.shortName)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.tail)
        }
        .id(key)
        .transition(chipRollTransition)
      }

      if let scale {
        if showArc {
          AnimatedLevelArc(scale: scale, level: store.currentLevel, size: 14.5)
            .foregroundStyle(.primary.opacity(0.78))
        }
        if withWord, let levelLabel {
          // Fits only when the model's longest level word would, so stepping
          // levels never shows the word for some and drops it for others.
          Group {
            if #available(iOS 16.0, *) {
              LevelWordFit {
                ZStack(alignment: .leading) {
                  Text(levelLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary.opacity(levelAlpha))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .id(levelLabel)
                    .transition(chipRollTransition)
                }
                ForEach(scale.variants, id: \.self) { level in
                  Text(ModelLevelScale.label(level))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .hidden()
                    .accessibilityHidden(true)
                }
              }
            } else {
              // Below iOS 16 there is no `Layout`: a leading `ZStack` of
              // the shown word over the hidden fixed-size variants
              // reports the widest child's width, where `LevelWordFit`
              // asks for it under an ideal (unspecified) proposal. Under
              // a definite proposal it reports the widest too, where the
              // layout reports the shown word alone — the <16 chip then
              // keeps the widest word's room and truncates the shown
              // word down to it, never the reverse.
              ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                  Text(levelLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary.opacity(levelAlpha))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .id(levelLabel)
                    .transition(chipRollTransition)
                }
                ForEach(scale.variants, id: \.self) { level in
                  Text(ModelLevelScale.label(level))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .hidden()
                    .accessibilityHidden(true)
                }
              }
            }
          }
        }
      }

      if showChevron {
        Image(systemName: "chevron.down")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
    }
  }

  /// The incoming label rolls up from below on the frame the outgoing one
  /// rolls away (`motionRoll`); under Reduce Motion, a cross-fade.
  private var chipRollTransition: AnyTransition {
    controller.isShown ? .identity : .motionRoll(.up, reduceMotion: reduceMotion)
  }
}

/// `geometryGroup()` (iOS 17+) without naming it below: it groups the
/// chip's subviews so the roll's geometry reads as one unit. Below 17
/// the grouping is identity — the chip's layout and rolls are
/// unchanged, only the grouped-geometry read is lost.
private struct GeometryGroupCompat: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(iOS 17.0, *) {
      content.geometryGroup()
    } else {
      content
    }
  }
}

/// Lays out its first subview, the level word shown, at its own size, but
/// asks for the widest of all its subviews (every level word) when measured
/// for its ideal width, as `ViewThatFits` does. The chip then keeps or drops
/// the word for the model as a whole, not level by level.
/// iOS 16+ (`Layout`); below 16 the leading `ZStack` at the call site
/// reports the widest variant's width instead.
@available(iOS 16.0, *)
private struct LevelWordFit: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let shown = subviews.first else { return .zero }
    let size = shown.sizeThatFits(.unspecified)
    guard proposal.width == nil else { return size }
    let widest = subviews.dropFirst().map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
    return CGSize(width: max(size.width, widest), height: size.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (index, subview) in subviews.enumerated() {
      subview.place(at: bounds.origin, proposal: index == 0 ? ProposedViewSize(bounds.size) : .zero)
    }
  }
}
