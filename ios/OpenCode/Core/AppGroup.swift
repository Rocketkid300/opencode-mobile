import Foundation

/// The container the app shares with its extensions. Compiled into the app
/// and the share extension (`OpenCodeWidgets` has no App Group).
nonisolated enum AppGroup {
  static let identifier = "group.ai.opencode.mobilecode"
  /// Keychain access group for the shared App Group (team-prefixed; bare
  /// group IDs are invalid for keychain items).
  static let keychainAccessGroup = "5NZ4Q7NXJ4.\(identifier)"

  static var containerURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
  }
}
