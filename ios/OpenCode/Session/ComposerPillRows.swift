import SwiftUI

/// The pills above the composer (p551). One row whenever the pills
/// themselves fit: background work on the left; a call's status, queued
/// messages and Jump to latest on the right, each keeping its side as the others come and go.
/// They stack only when the two pills overflow the row at their full width
/// (large text). Jump to latest never decides that, and never decides where
/// it stands: each layout is measured with its slot open, so its coming and
/// going never switches the layout (or the insets). Beside the queued pill
/// when that row has room for it too, its slot open only while it shows;
/// otherwise it floats above the rows' trailing end, clear of every pill,
/// as it floats over the composer without pills.
struct ComposerPillRows<Activity: View, ActivityProbe: View, Call: View, Queued: View, QueuedProbe: View, RowJump: View, FloatingJump: View>: View {
  let hasActivity: Bool
  /// A call's status pill, on the right before any queued pill.
  var hasCall = false
  let hasQueued: Bool
  /// The background-work capsule's place, and its size alone.
  @ViewBuilder let activity: () -> Activity
  @ViewBuilder let activityProbe: () -> ActivityProbe
  /// The call's capsule; it lays out at its own size, so it is its own probe.
  @ViewBuilder let call: () -> Call
  /// The queued pill, and its size alone at full width.
  @ViewBuilder let queued: () -> Queued
  @ViewBuilder let queuedProbe: () -> QueuedProbe
  /// Jump to latest in a row: `collapses` beside the queued pill, so the
  /// pill slides over as its slot closes.
  let rowJump: (_ collapses: Bool) -> RowJump
  /// Jump to latest floating over its rows' top trailing corner.
  @ViewBuilder let floatingJump: () -> FloatingJump

  // The <16 lane's measurements (below): each row variant's narrowest width
  // and the width the rows are laid out in. Nil until the background
  // measurers answer; the stacked layout shows until then.
  @State private var rowWidthWithJump: CGFloat?
  @State private var rowWidthWithoutJump: CGFloat?
  @State private var stackedJumpWidth: CGFloat?
  @State private var containerWidth: CGFloat?

  var body: some View {
    Group {
      if #available(iOS 16.0, *) {
        ViewThatFits(in: .horizontal) {
          ZStack {
            rowProbe(jumpSlot: true)
            row(jumpInRow: true)
          }
          ZStack {
            rowProbe(jumpSlot: false)
            row(jumpInRow: false)
          }
          .overlay(alignment: .topTrailing) { floatingJump() }
          stacked(jumpInRow: true)
          stacked(jumpInRow: false)
        }
      } else {
        pillRowsFallback
      }
    }
  }

  /// Below iOS 16 there is no `ViewThatFits`: the first variant whose
  /// measured narrowest width fits the measured container width shows, in
  /// `ViewThatFits`' order — the row with Jump to latest in it, the row
  /// with it floating, then stacked with it in the queued pill's row, then
  /// stacked with it floating. The narrowest widths are the row probes'
  /// (see `rowMeasure`), measured on hidden fixed-size copies in the
  /// background whatever branch shows, so the decision cannot chase
  /// itself; until they and the container width arrive the last candidate
  /// shows. The container is framed to the proposal (trailing, where the
  /// stacked rows stand) so its measured width is the proposal whatever
  /// branch shows — mostly the row's spacer already makes it so.
  private var pillRowsFallback: some View {
    Group {
      if let rowWidthWithJump, let containerWidth, rowWidthWithJump <= containerWidth {
        ZStack {
          rowProbe(jumpSlot: true)
          row(jumpInRow: true)
        }
      } else if let rowWidthWithoutJump, let containerWidth, rowWidthWithoutJump <= containerWidth {
        ZStack {
          rowProbe(jumpSlot: false)
          row(jumpInRow: false)
        }
        .overlay(alignment: .topTrailing) { floatingJump() }
      } else if let stackedJumpWidth, let containerWidth, stackedJumpWidth <= containerWidth {
        stacked(jumpInRow: true)
      } else {
        stacked(jumpInRow: false)
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .compatMeasuredWidth { containerWidth = $0 }
    .background {
      ZStack {
        rowMeasure(jumpSlot: true)
          .compatIdealSize { rowWidthWithJump = $0.width }
        rowMeasure(jumpSlot: false)
          .compatIdealSize { rowWidthWithoutJump = $0.width }
        stackedJumpMeasure
          .compatIdealSize { stackedJumpWidth = $0.width }
      }
      .opacity(0)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  /// `rowProbe` with its spacer at zero width: the row at its narrowest,
  /// its pills at full width — the width the row variant needs, both
  /// spacings around the spacer included. (The probe's own ideal width
  /// is the same sum, but a real spacer's share of a fixed-size proposal
  /// is not something to rest a width on.)
  private func rowMeasure(jumpSlot: Bool) -> some View {
    HStack(spacing: 8) {
      if hasActivity { activityProbe() }
      Color.clear.frame(width: 0, height: 0)
      HStack(spacing: 0) {
        if hasCall { call() }
        if hasQueued { queuedProbe().padding(.leading, hasCall ? 8 : 0) }
        if jumpSlot { Self.jumpSlot(collapses: trailsPill) }
      }
    }
  }

  /// The stacked queued row with Jump to latest in it at full width: what
  /// `stacked(jumpInRow: true)`'s own hidden probe lays out, and exactly
  /// the visible row's width (the jump pill takes its slot's width).
  private var stackedJumpMeasure: some View {
    Group {
      if hasQueued {
        HStack(spacing: 0) {
          queuedProbe()
          Self.jumpSlot(collapses: true)
        }
      }
    }
  }

  private func row(jumpInRow: Bool) -> some View {
    HStack(spacing: 8) {
      if hasActivity { activity() }
      Spacer(minLength: 0)
      // One group, so a closed jump slot leaves no gap at the trailing edge.
      HStack(spacing: 0) {
        if hasCall { call() }
        if hasQueued { queued().padding(.leading, hasCall ? 8 : 0) }
        if jumpInRow { rowJump(trailsPill) }
      }
    }
  }

  /// A pill on the trailing side: Jump to latest's slot beside it opens
  /// only while it shows, so the pill keeps the trailing edge otherwise.
  private var trailsPill: Bool { hasQueued || hasCall }

  /// The row at its narrowest, its pills at full width: what has to fit.
  private func rowProbe(jumpSlot: Bool) -> some View {
    HStack(spacing: 8) {
      if hasActivity { activityProbe() }
      Spacer(minLength: 0)
      HStack(spacing: 0) {
        if hasCall { call() }
        if hasQueued { queuedProbe().padding(.leading, hasCall ? 8 : 0) }
        if jumpSlot { Self.jumpSlot(collapses: trailsPill) }
      }
    }
    .hidden()
    .accessibilityHidden(true)
  }

  /// Background work above, the queued pill below. With the jump slot only
  /// when the queued pill and the open slot fit the row at full width, so
  /// the label never shortens for it (a narrow phone at accessibility sizes).
  private func stacked(jumpInRow: Bool) -> some View {
    let jumpInRow = jumpInRow && hasQueued
    return VStack(alignment: .trailing, spacing: ComposerTunables.pillGap.value) {
      if hasActivity { activity().frame(maxWidth: .infinity, alignment: .leading) }
      if hasCall { call().frame(maxWidth: .infinity, alignment: .trailing) }
      if hasQueued {
        ZStack(alignment: .trailing) {
          if jumpInRow {
            HStack(spacing: 0) {
              queuedProbe()
              Self.jumpSlot(collapses: true)
            }
            .hidden()
            .accessibilityHidden(true)
          }
          HStack(spacing: 0) {
            queued()
            if jumpInRow { rowJump(true) }
          }
        }
      }
    }
    .overlay(alignment: .topTrailing) { if !jumpInRow { floatingJump() } }
  }

  /// Jump to latest's 44 pt target, with the gap before it beside the queued pill.
  private static func jumpSlot(collapses: Bool) -> some View {
    Color.clear.frame(width: collapses ? 44 + JumpToLatestPill.gap : 44, height: 44)
  }
}
