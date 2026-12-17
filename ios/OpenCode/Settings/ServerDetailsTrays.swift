import ComposableArchitecture
import SwiftUI
import Perception

/// The tray a Server Details tile or banner opens: one job per tray, zooming
/// out of what was tapped.
struct ServerDetailsTray: View {
  let store: StoreOf<ServerDetailsFeature>
  let tray: ServerDetailsFeature.Tray

  var body: some View {
    WithPerceptionTracking {
    CompatNavigationStack {
      switch tray {
      case .mcp: MCPServersTray(store: store)
      case .accounts: AccountsTray(accounts: store.capabilities?.accounts ?? [])
      case .skills: SkillsTray(skills: store.capabilities?.skills ?? [])
      case let .server(name): MCPServerTray(store: store, name: name)
      }
    }
    .presentationDetentsCompat(detents)
    .presentationDragIndicatorCompat(.visible)
  }
  }

  private var detents: [CompatPresentationDetent] {
    switch tray {
    case .skills: [.large]
    default: [.medium, .large]
    }
  }
}

private struct CloseButton: ToolbarContent {
  @Environment(\.dismiss) private var dismiss

  var body: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Group {
        if #available(iOS 26.0, *) {
          Button(role: .close) { dismiss() }
        } else {
          Button("Close") { dismiss() }
        }
      }
      .accessibilityIdentifier("server-details-tray-close")
    }
  }
}

// MARK: MCP servers

struct MCPServersTray: View {
  let store: StoreOf<ServerDetailsFeature>
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    WithPerceptionTracking {
    let servers = store.mcpServers
    let connected = servers.filter { $0.status == .connected }.count
    List {
      ForEach(servers) { mcp in
        NavigationLink {
          MCPServerTray(store: store, name: mcp.name)
        } label: {
          MCPServerRow(mcp: mcp) {
            if let action = ServerDetailsFeature.Action.primaryAction(for: mcp) { store.send(action) }
          }
        }
        .accessibilityIdentifier("server-details-row-\(mcp.name)")
      }
    }
    .animation(Motion.layout.animation(reduceMotion: reduceMotion), value: servers)
    .navigationTitle("MCP Servers")
    .navigationSubtitleCompat("\(connected) of \(servers.count) connected")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { CloseButton() }
  }
  }
}

private struct MCPServerRow: View {
  let mcp: OpenCodeMCPServer
  let action: () -> Void
  var body: some View {
    WithPerceptionTracking {
    let brand = ServerBrand.mcp(mcp.name)
    ServerDetailsAdaptiveRow(trailingIndent: 54) {
      StatusRingTile(brand: brand, status: mcp.status)
    } summary: {
      VStack(alignment: .leading, spacing: 1) {
        Text(brand.name)
          .font(.body.weight(.semibold))
          .lineLimit(2)
          .truncationMode(.middle)
        Text(mcp.status.title)
          .font(.subheadline)
          .foregroundStyle(mcp.status.tint)
          .lineLimit(1)
          .contentTransitionCompat(.interpolate)
      }
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
    } trailing: {
      if case .pending = mcp.status {
        ProgressView()
          .controlSize(.small)
          .frame(minWidth: 44, minHeight: 44)
      } else {
        Button(MCPServerTray.actionTitle(mcp.status), action: action)
          .buttonStyle(CapsuleActionStyle(kind: MCPServerTray.actionKind(mcp.status)))
          .accessibilityIdentifier("server-details-row-action-\(mcp.name)")
      }
    }
    .padding(.vertical, 2)
  }
  }
}

/// One MCP server: its status, the full error when it failed, and one action.
struct MCPServerTray: View {
  let store: StoreOf<ServerDetailsFeature>
  let name: String
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static func actionTitle(_ status: OpenCodeMCPServer.Status) -> String {
    switch status {
    case .needsAuth: "Sign In"
    case .failed: "Retry"
    case .connected: "Disconnect"
    default: "Connect"
    }
  }

  static func actionKind(_ status: OpenCodeMCPServer.Status) -> CapsuleActionStyle.Kind {
    switch status {
    case .needsAuth: .prominent
    case .failed: .inverse
    case .connected: .neutral
    default: .tinted
    }
  }

  var body: some View {
    WithPerceptionTracking {
    Group {
      if let mcp = store.mcpServers.first(where: { $0.name == name }) {
        detail(mcp)
      } else {
        if #available(iOS 17.0, *) {
          ContentUnavailableView("Server Removed", systemImage: "server.rack")
        } else {
          // ContentUnavailableView is iOS 17+; same words, plain stack.
          VStack(spacing: 12) {
            Image(systemName: "server.rack")
              .font(.largeTitle)
              .foregroundStyle(.secondary)
            Text("Server Removed")
              .font(.headline)
          }
          .padding()
        }
      }
    }
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { CloseButton() }
  }
  }

  private func detail(_ mcp: OpenCodeMCPServer) -> some View {
    let brand = ServerBrand.mcp(mcp.name)
    return ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack(spacing: 14) {
          StatusRingTile(brand: brand, status: mcp.status, size: 48)
          VStack(alignment: .leading, spacing: 2) {
            Text(brand.name)
              .font(.title2.bold())
            Text(mcp.status.title)
              .font(.subheadline.weight(.medium))
              .foregroundStyle(mcp.status.tint)
              .contentTransitionCompat(.interpolate)
          }
          .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)

        switch mcp.status {
        case .failed:
          if let error = mcp.errorText {
            Text(error)
              .font(.footnote.monospaced())
              .foregroundStyle(.primary)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(14)
              .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                  .fill(.red.opacity(0.1))
                  .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.red.opacity(0.25), lineWidth: 0.5))
              }
              .accessibilityIdentifier("server-details-error")
          }
        case .needsAuth:
          Text("Its tools work once you sign in. Sign In opens \(brand.name) in Safari.")
            .font(.body)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        default:
          EmptyView()
        }

        CompatLabeledContent {
          Text(mcp.name)
            .font(.subheadline.monospaced())
            .multilineTextAlignment(.trailing)
        } label: {
          Text("Config Name")
            .fixedSize(horizontal: true, vertical: false)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)

        action(mcp)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20)
      .padding(.top, 4)
      .padding(.bottom, 24)
    }
    .animation(Motion.layout.animation(reduceMotion: reduceMotion), value: mcp)
  }

  @ViewBuilder
  private func action(_ mcp: OpenCodeMCPServer) -> some View {
    switch mcp.status {
    case .pending:
      Button {} label: {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("Connecting…")
        }
        .frame(maxWidth: .infinity)
      }
      .openCodeSecondaryButton()
      .disabled(true)
    case .connected:
      Button { store.send(.disconnectTapped(mcp.name)) } label: {
        Text("Disconnect").frame(maxWidth: .infinity)
      }
      .openCodeSecondaryButton()
      .accessibilityIdentifier("server-details-action")
    default:
      Button {
        if let action = ServerDetailsFeature.Action.primaryAction(for: mcp) { store.send(action) }
      } label: {
        Text(Self.actionTitle(mcp.status)).frame(maxWidth: .infinity)
      }
      .openCodePrimaryButton()
      .accessibilityIdentifier("server-details-action")
    }
  }
}

// MARK: Accounts

struct AccountsTray: View {
  let accounts: [OpenCodeAccount]

  var body: some View {
    WithPerceptionTracking {
    List(accounts) { account in
      let brand = ServerBrand.account(account)
      ServerDetailsAdaptiveRow(trailingIndent: 48) {
        BrandTile(brand: brand, size: 36, round: true)
      } summary: {
        VStack(alignment: .leading, spacing: 1) {
          Text(account.provider)
            .font(.body.weight(.semibold))
            .lineLimit(2)
          if let subtitle = account.subtitle {
            Text(subtitle)
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .truncationMode(.middle)
          }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
      } trailing: {
        Text(account.methodTitle)
          .font(.caption.weight(.semibold))
          .lineLimit(1)
          .minimumScaleFactor(0.75)
          .foregroundStyle(.secondary)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(Color(.tertiarySystemFill), in: .capsule)
      }
      .padding(.vertical, 2)
      .accessibilityElement(children: .combine)
    }
    .overlay {
      if accounts.isEmpty {
        if #available(iOS 17.0, *) {
          ContentUnavailableView("No Accounts", systemImage: "person.crop.circle")
        } else {
          // ContentUnavailableView is iOS 17+; same words, plain stack.
          VStack(spacing: 12) {
            Image(systemName: "person.crop.circle")
              .font(.largeTitle)
              .foregroundStyle(.secondary)
            Text("No Accounts")
              .font(.headline)
          }
          .padding()
        }
      }
    }
    .navigationTitle("Accounts")
    .navigationSubtitleCompat("Sign-ins this server holds")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { CloseButton() }
  }
  }
}

extension OpenCodeAccount {
  var methodTitle: String {
    switch method {
    case .oauth: "Sign-In"
    case .key: "API Key"
    case .external: "External"
    case .environment: "Environment"
    }
  }

  /// A Console workspace, a key's variable, or nothing for “default”.
  var subtitle: String? {
    if method == .environment { return label.isEmpty ? nil : "Key from \(label)" }
    return label.isEmpty || label == "default" ? nil : label
  }
}

// MARK: Skills

struct SkillsTray: View {
  let skills: [OpenCodeAutocompleteSkill]
  @State private var query = ""

  private var shown: [OpenCodeAutocompleteSkill] {
    guard !query.isEmpty else { return skills }
    return skills.filter {
      $0.name.localizedCaseInsensitiveContains(query) || ($0.description ?? "").localizedCaseInsensitiveContains(query)
    }
  }

  var body: some View {
    WithPerceptionTracking {
    List(shown) { skill in
      VStack(alignment: .leading, spacing: 3) {
        Text(skill.name)
          .font(.body.monospaced().weight(.medium))
        if let description = skill.description, !description.isEmpty {
          Text(description)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(3)
        }
      }
      .padding(.vertical, 2)
      .accessibilityElement(children: .combine)
    }
    .overlay {
      if shown.isEmpty {
        if #available(iOS 17.0, *) {
          ContentUnavailableView(query.isEmpty ? "No Skills" : "No Results", systemImage: "book.closed")
        } else {
          // ContentUnavailableView is iOS 17+; same words, plain stack.
          VStack(spacing: 12) {
            Image(systemName: "book.closed")
              .font(.largeTitle)
              .foregroundStyle(.secondary)
            Text(query.isEmpty ? "No Skills" : "No Results")
              .font(.headline)
          }
          .padding()
        }
      }
    }
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Skills")
    .navigationTitle("Skills")
    .navigationSubtitleCompat("\(skills.count) on this server")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { CloseButton() }
  }
  }
}
