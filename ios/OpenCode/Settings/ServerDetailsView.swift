import ComposableArchitecture
import SwiftUI
import Perception

/// Settings › Developer's Server Details row.
struct ServerDetailsSettingsSection: View {
  let server: OpenCodeServer

  var body: some View {
    WithPerceptionTracking {
    Section {
      NavigationLink {
        // A new server is a new page: no reads or actions reach the old one.
        ServerDetailsView(server: server)
          .id(server.persistenceID)
      } label: {
        SettingsRow("Server Details", symbol: "server.rack", color: .teal)
      }
      .accessibilityIdentifier("settings-server-details")
    }
  }
  }
}

/// Server Details (D-125 Overview Tiles): problems as banners with their
/// action, then three tiles (MCP servers, Accounts, Skills) that each open a
/// tray with the full list. Values on a 4 pt grid; radii 26 tiles, 22 banners.
struct ServerDetailsView: View {
  @State private var store: StoreOf<ServerDetailsFeature>
  @State private var code = ""
  @Namespace private var zoom
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(server: OpenCodeServer) {
    _store = State(initialValue: Store(initialState: ServerDetailsFeature.State(server: server)) {
      ServerDetailsFeature()
    })
  }

  var body: some View {
    WithPerceptionTracking {
    ScrollView {
      content
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 32)
    }
    .background(Color(.systemGroupedBackground))
    .navigationTitle("Server Details")
    .screenName("Settings › Server Details")
    .navigationBarTitleDisplayMode(.inline)
    .task { store.send(.task) }
    .onDisappear { store.send(.disappeared) }
    .refreshable { await store.send(.refreshPulled).finish() }
    .sheet(item: Binding(get: { store.tray }, set: { store.send(.trayChanged($0)) })) { tray in
      ServerDetailsTray(store: store, tray: tray)
        // iOS 18 zoom navigationTransition deleted by the iOS 15/16 backport
        // (audit 2026-12-16); the sheet presents without the zoom morph.
    }
    .alert(
      "Paste the Code",
      isPresented: Binding(get: { store.awaitingCode }, set: { if !$0, store.awaitingCode { store.send(.codeCancelled) } })
    ) {
      TextField("Code", text: $code)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Cancel", role: .cancel) { store.send(.codeCancelled) }
      Button("Sign In") {
        store.send(.codeSubmitted(code))
        code = ""
      }
    } message: {
      Text(store.signIn?.attempt.instructions ?? "")
    }
    // The pasted authorization code shows in a plain field.
    .hidesFromScreenshots(while: store.awaitingCode)
  }
  }

  @ViewBuilder
  private var content: some View {
    if let capabilities = store.capabilities {
      VStack(spacing: 12) {
        if let error = store.mcpError {
          Label(error, systemImage: "exclamationmark.circle.fill")
            .font(.footnote.weight(.medium))
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .motionMicroTransition()
        }
        ForEach(store.problems) { mcp in
          ProblemBanner(mcp: mcp) {
            if let action = ServerDetailsFeature.Action.primaryAction(for: mcp) { store.send(action) }
          }
            .matchedTransitionSourceCompat(id: ServerDetailsFeature.Tray.server(mcp.name).id, in: zoom)
            .onTapGesture { store.send(.trayChanged(.server(mcp.name))) }
            .motionSwapTransition()
        }
        mcpTile
        Group {
          if #available(iOS 16.0, *) {
            AdaptiveTilePair(stacksVertically: dynamicTypeSize >= .xxxLarge) {
              accountsTile(capabilities.accounts)
              skillsTile(capabilities.skills)
            }
          } else {
            AdaptiveTilePairFallback(stacksVertically: dynamicTypeSize >= .xxxLarge) {
              accountsTile(capabilities.accounts)
            } second: {
              skillsTile(capabilities.skills)
            }
          }
        }
      }
      .animation(Motion.layout.animation(reduceMotion: reduceMotion), value: store.mcpServers)
      .animation(Motion.layout.animation(store.mcpError == nil ? .exit : .enter, reduceMotion: reduceMotion), value: store.mcpError)
    } else if let error = store.error {
      if #available(iOS 17.0, *) {
        ContentUnavailableView {
          Label("Couldn’t Load Server Details", systemImage: "exclamationmark.triangle")
        } description: {
          Text(error)
        } actions: {
          Button("Try Again") { store.send(.refreshPulled) }
        }
        .padding(.top, 80)
      } else {
        // ContentUnavailableView is iOS 17+; same words, plain stack.
        VStack(spacing: 12) {
          Image(systemName: "exclamationmark.triangle")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
          Text("Couldn’t Load Server Details")
            .font(.headline)
          Text(error)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
          Button("Try Again") { store.send(.refreshPulled) }
        }
        .padding(.top, 80)
      }
    } else {
      ProgressView()
        .frame(maxWidth: .infinity, minHeight: 240)
    }
  }

  // MARK: Tiles

  private var mcpTile: some View {
    let servers = store.mcpServers
    let connected = servers.filter { $0.status == .connected }.count
    let shown = servers.count > 6 ? Array(servers.prefix(5)) : servers
    let badgeCount = min(servers.count, 6)
    return overviewTile(
      tray: .mcp,
      title: "MCP Servers",
      value: "\(connected) of \(servers.count) connected",
      id: "server-details-mcp",
      bottomPadding: 20
    ) {
      if servers.isEmpty {
        mcpSummary(connected: connected, total: servers.count)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        Group {
          if #available(iOS 16.0, *) {
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .top, spacing: 12) {
                mcpSummary(connected: connected, total: servers.count)
                  .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                mcpBadgeGrid(shown: shown, totalCount: servers.count, columns: min(badgeCount, 3))
                  .padding(.top, 6)
              }
              VStack(alignment: .leading, spacing: 14) {
                mcpSummary(connected: connected, total: servers.count)
                mcpBadgeGrid(shown: shown, totalCount: servers.count, columns: min(badgeCount, 3))
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }
          } else {
            McpTileFallback(columns: min(badgeCount, 3), summary: {
              mcpSummary(connected: connected, total: servers.count)
            }, grid: {
              mcpBadgeGrid(shown: shown, totalCount: servers.count, columns: min(badgeCount, 3))
            })
          }
        }
      }
    }
  }

  private func mcpSummary(connected: Int, total: Int) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      TileLabel(title: "MCP Servers")
      BigCount(value: connected, total: total)
        .padding(.top, 8)
      Text(total == 0 ? "No MCP servers" : "connected")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
  }

  private func mcpBadgeGrid(shown: [OpenCodeMCPServer], totalCount: Int, columns: Int) -> some View {
    LazyVGrid(columns: Array(repeating: GridItem(.fixed(42), spacing: 12), count: max(columns, 1)), spacing: 12) {
      ForEach(shown) { mcp in
        StatusRingTile(brand: .mcp(mcp.name), status: mcp.status)
      }
      if totalCount > 6 {
        Text("+\(totalCount - 5)")
          .font(.subheadline.weight(.semibold).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
          .frame(width: 42, height: 42)
          .background(.quaternary, in: .rect(cornerRadius: 13.5, style: .continuous))
      }
    }
    .fixedSize()
  }

  private func accountsTile(_ accounts: [OpenCodeAccount]) -> some View {
    overviewTile(tray: .accounts, title: "Accounts", value: "\(accounts.count)", id: "server-details-accounts") {
      VStack(alignment: .leading, spacing: 0) {
        TileLabel(title: "Accounts")
        BigCount(value: accounts.count)
          .padding(.top, 8)
        Spacer(minLength: accounts.isEmpty ? 0 : 8)
        AccountAvatarStrip(accounts: accounts)
      }
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private func skillsTile(_ skills: [OpenCodeAutocompleteSkill]) -> some View {
    overviewTile(tray: .skills, title: "Skills", value: "\(skills.count)", id: "server-details-skills") {
      VStack(alignment: .leading, spacing: 0) {
        TileLabel(title: "Skills")
        BigCount(value: skills.count)
          .padding(.top, 8)
        Spacer(minLength: skills.isEmpty ? 0 : 8)
        if !skills.isEmpty {
          TrailingFadeClip {
            VStack(alignment: .leading, spacing: 1) {
              ForEach(skills.prefix(2)) { skill in
                Text(skill.name)
                  .lineLimit(1)
              }
            }
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
          }
          .frame(minHeight: 35, alignment: .bottomLeading)
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

  private func overviewTile<Content: View>(
    tray: ServerDetailsFeature.Tray,
    title: String,
    value: String,
    id: String,
    bottomPadding: CGFloat = 18,
    @ViewBuilder content: () -> Content
  ) -> some View {
    Button {
      store.send(.trayChanged(tray))
    } label: {
      content()
        .padding(EdgeInsets(top: 16, leading: 18, bottom: bottomPadding, trailing: 18))
        .serverDetailsCard()
    }
    .openCodePressStyle()
    .matchedTransitionSourceCompat(id: tray.id, in: zoom)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue(value)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(id)
  }
}

// MARK: Pieces

/// Places Accounts and Skills in two equal-width, equal-height columns when
/// both fit comfortably, and stacks them into a single column in narrow
/// windows or at accessibility Dynamic Type sizes.
@available(iOS 16.0, *)
struct AdaptiveTilePair: Layout {
  var spacing: CGFloat = 12
  var minColumnWidth: CGFloat = 156
  var stacksVertically = false

  func usesTwoColumns(for width: CGFloat) -> Bool {
    !stacksVertically && (width - spacing) / 2 >= minColumnWidth
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard subviews.count == 2 else {
      return subviews.first?.sizeThatFits(proposal) ?? .zero
    }
    let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? (minColumnWidth * 2 + spacing)
    if usesTwoColumns(for: width) {
      let columnWidth = max(0, (width - spacing) / 2)
      let first = subviews[0].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
      let second = subviews[1].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
      return CGSize(width: width, height: max(first.height, second.height))
    }
    let first = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
    let second = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
    return CGSize(width: width, height: first.height + spacing + second.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 2 else {
      if let only = subviews.first {
        only.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
      }
      return
    }
    if usesTwoColumns(for: bounds.width) {
      let columnWidth = max(0, (bounds.width - spacing) / 2)
      let columnProposal = ProposedViewSize(width: columnWidth, height: bounds.height)
      subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: columnProposal)
      subviews[1].place(
        at: CGPoint(x: bounds.minX + columnWidth + spacing, y: bounds.minY),
        anchor: .topLeading,
        proposal: columnProposal
      )
    } else {
      let first = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
      let second = subviews[1].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
      subviews[0].place(
        at: CGPoint(x: bounds.minX, y: bounds.minY),
        anchor: .topLeading,
        proposal: ProposedViewSize(width: bounds.width, height: first.height)
      )
      subviews[1].place(
        at: CGPoint(x: bounds.minX, y: bounds.minY + first.height + spacing),
        anchor: .topLeading,
        proposal: ProposedViewSize(width: bounds.width, height: second.height)
      )
    }
  }
}

/// Below iOS 16 there is no `Layout`: `AdaptiveTilePair`'s width switch read
/// off a `GeometryReader` instead, the chosen stack sized by its children
/// (the reader only reports the width). In the two-column case each tile is
/// framed flexible, so the row divides exactly in half as the layout does;
/// the tiles' own flexible frames then fill their columns and rows.
private struct AdaptiveTilePairFallback<First: View, Second: View>: View {
  var spacing: CGFloat = 12
  var minColumnWidth: CGFloat = 156
  var stacksVertically = false
  @ViewBuilder var first: First
  @ViewBuilder var second: Second

  init(
    spacing: CGFloat = 12,
    minColumnWidth: CGFloat = 156,
    stacksVertically: Bool = false,
    @ViewBuilder first: () -> First,
    @ViewBuilder second: () -> Second
  ) {
    self.spacing = spacing
    self.minColumnWidth = minColumnWidth
    self.stacksVertically = stacksVertically
    self.first = first()
    self.second = second()
  }

  var body: some View {
    GeometryReader { proxy in
      if !stacksVertically && (proxy.size.width - spacing) / 2 >= minColumnWidth {
        HStack(spacing: spacing) {
          first
            .frame(maxWidth: .infinity)
          second
            .frame(maxWidth: .infinity)
        }
      } else {
        VStack(spacing: spacing) {
          first
          second
        }
      }
    }
  }
}

/// Below iOS 16 there is no `ViewThatFits`: the MCP tile's row-or-stack choice
/// is the summary's ideal width (measured in a hidden fixed-size copy) plus
/// the badge grid's width by arithmetic — fixed 42 pt columns at 12 pt
/// spacing — against the tile's measured inner width, the two 12 pt row
/// spacings around the zero-minimum spacer included. Until both arrive the
/// stack shows, as `ViewThatFits`' second candidate; neither measurement
/// depends on the branch chosen, so the decision cannot chase itself.
private struct McpTileFallback<Summary: View, Grid: View>: View {
  var columns: Int
  @ViewBuilder var summary: Summary
  @ViewBuilder var grid: Grid
  @State private var summaryIdealWidth: CGFloat?
  @State private var containerWidth: CGFloat?

  init(
    columns: Int,
    @ViewBuilder summary: () -> Summary,
    @ViewBuilder grid: () -> Grid
  ) {
    self.columns = columns
    self.summary = summary()
    self.grid = grid()
  }

  private var gridWidth: CGFloat {
    let count = max(columns, 1)
    return CGFloat(count) * 42 + CGFloat(count - 1) * 12
  }

  private var fitsHorizontally: Bool {
    guard let summaryIdealWidth, let containerWidth else { return false }
    return containerWidth >= summaryIdealWidth + gridWidth + 24
  }

  var body: some View {
    Group {
      if fitsHorizontally {
        HStack(alignment: .top, spacing: 12) {
          summary
            .fixedSize(horizontal: true, vertical: false)
            .compatIdealSize { summaryIdealWidth = $0.width }
          Spacer(minLength: 0)
          grid
            .padding(.top, 6)
        }
      } else {
        VStack(alignment: .leading, spacing: 14) {
          summary
            .compatIdealSize { summaryIdealWidth = $0.width }
          grid
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .compatMeasuredWidth { containerWidth = $0 }
  }
}

private struct AccountAvatarStrip: View {
  let accounts: [OpenCodeAccount]

  var body: some View {
    WithPerceptionTracking {
    let shown = Array(accounts.prefix(5))
    if !shown.isEmpty {
      Group {
        if #available(iOS 16.0, *) {
          ViewThatFits(in: .horizontal) {
            avatarRow(shown)
            if shown.count > 4 { avatarRow(Array(shown.prefix(4))) }
            if shown.count > 3 { avatarRow(Array(shown.prefix(3))) }
            if shown.count > 2 { avatarRow(Array(shown.prefix(2))) }
            if shown.count > 1 { avatarRow(Array(shown.prefix(1))) }
          }
        } else {
          AvatarStripFallback(total: shown.count) { count in
            avatarRow(Array(shown.prefix(count)))
          }
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, minHeight: 35, alignment: .leading)
      .clipped()
    }
  }
  }

  private func avatarRow(_ items: [OpenCodeAccount]) -> some View {
    HStack(spacing: -8) {
      ForEach(items) { account in
        BrandTile(brand: .account(account), size: 30, round: true)
          .padding(2.5)
          .background(Color(.secondarySystemGroupedBackground), in: .circle)
      }
    }
    .padding(.leading, -2.5)
  }
}

/// Below iOS 16 there is no `ViewThatFits`: the avatar strip's largest
/// fitting prefix by arithmetic against the measured width — each tile is
/// 35 pt (30 pt tile, 2.5 pt padding a side) at −8 pt overlap, the row's
/// leading −2.5 pt included — so no content needs measuring. Until the width
/// arrives the single-avatar row shows, `ViewThatFits`' last candidate.
private struct AvatarStripFallback<Row: View>: View {
  let total: Int
  var row: (Int) -> Row
  @State private var containerWidth: CGFloat?

  init(total: Int, row: @escaping (Int) -> Row) {
    self.total = total
    self.row = row
  }

  private func rowWidth(_ count: Int) -> CGFloat {
    -2.5 + CGFloat(count) * 35 - 8 * CGFloat(max(count - 1, 0))
  }

  private var fittingCount: Int {
    guard let containerWidth else { return 1 }
    var count = 1
    while count < total, rowWidth(count + 1) <= containerWidth {
      count += 1
    }
    return count
  }

  var body: some View {
    row(fittingCount)
      .frame(maxWidth: .infinity, alignment: .leading)
      .compatMeasuredWidth { containerWidth = $0 }
  }
}

/// A problem on top of the page: the server, what's wrong, and its action.
struct ProblemBanner: View {
  let mcp: OpenCodeMCPServer
  let action: () -> Void

  private var needsAuth: Bool { if case .needsAuth = mcp.status { true } else { false } }

  var body: some View {
    WithPerceptionTracking {
    let brand = ServerBrand.mcp(mcp.name)
    let tone = mcp.status.tint
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    ServerDetailsAdaptiveRow(trailingIndent: 48, verticalSpacing: 10) {
      BrandTile(brand: brand, size: 36)
    } summary: {
      VStack(alignment: .leading, spacing: 1) {
        Text(needsAuth ? "\(brand.name) needs you to sign in" : "\(brand.name) couldn’t connect")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.primary)
          .lineLimit(2)
        if !needsAuth, let error = mcp.shortError {
          TrailingFadeClip {
            Text(error)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
      }
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    } trailing: {
      Button(needsAuth ? "Sign In" : "Retry", action: action)
        .buttonStyle(CapsuleActionStyle(kind: needsAuth ? .prominent : .inverse))
        .accessibilityIdentifier("server-details-banner-action-\(mcp.name)")
    }
    .padding(.vertical, 10)
    .padding(.leading, 12)
    .padding(.trailing, 10)
    .background {
      shape
        .fill(Color(.secondarySystemGroupedBackground))
        .overlay(shape.fill(tone.opacity(0.13)))
        .overlay(shape.strokeBorder(tone.opacity(0.3), lineWidth: 0.5))
    }
    .contentShape(shape)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("server-details-banner-\(mcp.name)")
  }
  }
}

/// Shared row layout across Server Details banners and trays: inline `HStack`
/// at standard sizes (with unclipped trailing badge/button), and indented
/// `VStack` at `>= .xxxLarge` Dynamic Type so narrow windows never clip.
struct ServerDetailsAdaptiveRow<Icon: View, Summary: View, Trailing: View>: View {
  let trailingIndent: CGFloat
  var verticalSpacing: CGFloat = 8
  @ViewBuilder var icon: Icon
  @ViewBuilder var summary: Summary
  @ViewBuilder var trailing: Trailing
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    WithPerceptionTracking {
    if dynamicTypeSize >= .xxxLarge {
      VStack(alignment: .leading, spacing: verticalSpacing) {
        HStack(spacing: 12) {
          icon
          summary
        }
        trailing
          .padding(.leading, trailingIndent)
      }
    } else {
      HStack(spacing: 12) {
        icon
        summary
        trailing
          .fixedSize(horizontal: true, vertical: false)
      }
    }
  }
  }
}

/// A capsule action in a row or banner: Sign In, Retry, Connect, Disconnect.
struct CapsuleActionStyle: ButtonStyle {
  enum Kind { case prominent, inverse, tinted, neutral }
  let kind: Kind

  func makeBody(configuration: Configuration) -> some View {
    let (fill, text): (Color, Color) = switch kind {
    case .prominent: (.blue, .white)
    case .inverse: (Color(.label), Color(.systemBackground))
    case .tinted: (.blue.opacity(0.15), .blue)
    case .neutral: (Color(.tertiarySystemFill), .primary)
    }
    configuration.label
      .font(.subheadline.weight(.semibold))
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .foregroundStyle(text)
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      .frame(minHeight: 32)
      .background(fill, in: .capsule)
      .motionPressEffect(configuration.isPressed)
      .frame(minHeight: 44)
      .contentShape(.rect)
  }
}

private struct TileLabel: View {
  let title: String

  var body: some View {
    WithPerceptionTracking {
    HStack(spacing: 4) {
      Text(title)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      Image(systemName: "chevron.right")
        .font(.caption2.weight(.bold))
        .foregroundStyle(.tertiary)
        .layoutPriority(1)
    }
  }
  }
}

private struct BigCount: View {
  let value: Int
  var total: Int?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// `.numericText` is iOS 17+; below it the digits cross-fade (the
  /// Reduce Motion path) instead of rolling.
  private var numericTransition: ContentTransition {
    if #available(iOS 17.0, *) { .numericText(value: Double(value)) } else { .opacity }
  }

  var body: some View {
    WithPerceptionTracking {
    HStack(alignment: .firstTextBaseline, spacing: 1) {
      Text("\(value)")
        .font(.system(size: 44, weight: .bold, design: .rounded))
        // Under Reduce Motion the digits cross-fade instead of rolling.
        .contentTransition(reduceMotion ? .opacity : numericTransition)
      if let total {
        Text("/\(total)")
          .font(.system(size: 24, weight: .semibold, design: .rounded))
          .foregroundStyle(.tertiary)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .monospacedDigit()
    .foregroundStyle(.primary)
    .animation(Motion.layout.animation(reduceMotion: reduceMotion), value: value)
  }
  }
}

/// Single-line content that stays crisp when it fits and fades softly at its
/// trailing edge when it runs past the available width, without inflating its
/// parent's minimum width.
/// Below iOS 16 there is no `ViewThatFits`, so one path serves both cases:
/// fixed-size content, leading-aligned in a full-width clipped frame under
/// the same gradient. That matches the two candidates here except when
/// content fits yet ends inside the fade zone (past 0.82 of the width),
/// where the `ViewThatFits` candidate above stays crisp and unmasked.
struct TrailingFadeClip<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    WithPerceptionTracking {
    Group {
      if #available(iOS 16.0, *) {
        ViewThatFits(in: .horizontal) {
          content
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, alignment: .leading)
          TrailingFadeLayout {
            content
          }
          .clipped()
          .mask(
            LinearGradient(
              stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
              startPoint: .leading,
              endPoint: .trailing
            )
          )
        }
      } else {
        ZStack(alignment: .leading) {
          content.fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .mask(
          LinearGradient(
            stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
            startPoint: .leading,
            endPoint: .trailing
          )
        )
      }
    }
  }
  }
}

@available(iOS 16.0, *)
private struct TrailingFadeLayout: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let subview = subviews.first else { return .zero }
    let natural = subview.sizeThatFits(ProposedViewSize(width: .infinity, height: proposal.height))
    let width: CGFloat = if let proposed = proposal.width, proposed.isFinite {
      proposed
    } else {
      natural.width
    }
    return CGSize(width: max(0, width), height: natural.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let subview = subviews.first else { return }
    let natural = subview.sizeThatFits(ProposedViewSize(width: .infinity, height: bounds.height))
    subview.place(
      at: CGPoint(x: bounds.minX, y: bounds.minY),
      anchor: .topLeading,
      proposal: ProposedViewSize(width: natural.width, height: natural.height)
    )
  }
}

extension View {
  fileprivate func serverDetailsCard() -> some View {
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    return background {
      shape
        .fill(Color(.secondarySystemGroupedBackground))
        .overlay(shape.strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
    }
    .contentShape(shape)
  }
}
