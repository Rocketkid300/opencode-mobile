import Foundation

extension URL {
  /// Decoded host as a single optional, iOS 15-safe.
  ///
  /// Foundation stores `host` as a double optional and adds the
  /// percent-encoded `host(percentEncoded:)` method only in iOS 16. Callers
  /// should use this instead of `host()` (no such API) or the iOS 16
  /// percent-encoded variant. Values are decoded, matching the historical
  /// behavior the app relied on for DNS/display.
  var ios15Host: String? { host.flatMap { $0 } }
}
