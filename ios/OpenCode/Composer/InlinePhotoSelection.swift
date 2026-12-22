import PhotosUI
import SwiftUI
import Perception
import UniformTypeIdentifiers

/// The inline photo picker's continuous selection, mirrored onto composer
/// attachments. Every picked item gets a stable ID that becomes its image
/// attachment's or video upload's ID, so either side can remove the other:
/// deselecting removes the chip, and removing the chip deselects the item.
@MainActor @Perceptible
final class InlinePhotoSelection {
  nonisolated deinit {}  // swiftlang/swift#88036; see ConnectionMonitor
  struct Pick: Equatable {
    var item: Any
    var id: UUID
    var isVideo: Bool

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.isVideo == rhs.isVideo }
  }

  struct Change: Equatable {
    var added: [Pick] = []
    var removed: [UUID] = []
  }

  /// Bumped when selection changes (observation-safe on iOS 15).
  var version: Int = 0

  /// Public selection mirror the composer binds. Storage stays
  /// perception-ignored/private; this accessor bumps `version` so observers
  /// (and `syncPickedPhotos`) fire exactly when the selection changes.
  var items: [Any] {
    get { itemsStorage }
    set {
      itemsStorage = newValue
      version &+= 1
    }
  }

  /// Raw storage (`PhotosPickerItem` values on iOS 16+).
  @PerceptionIgnored private var itemsStorage: [Any] = []
  @PerceptionIgnored private var ids: [AnyHashable: UUID] = [:]
  @PerceptionIgnored private var reconciled: [AnyHashable] = []
  /// IDs that have shown up as composer attachments at least once.
  @PerceptionIgnored private var landed: Set<UUID> = []
  /// IDs deselected before their import finished; removed once they arrive.
  @PerceptionIgnored private var unlandedRemovals: Set<UUID> = []

  var selectedImages: [Pick] {
    guard #available(iOS 16.0, *) else { return [] }
    return selectedImages16()
  }

  @available(iOS 16.0, *)
  private func selectedImages16() -> [Pick] {
    typedItems().compactMap(pick(for:)).filter { !$0.isVideo }
  }

  /// What changed since the last call, in tap order.
  func reconcile() -> Change {
    guard #available(iOS 16.0, *) else { return Change() }
    return reconcile16()
  }

  @available(iOS 16.0, *)
  private func reconcile16() -> Change {
    var change = Change()
    let currentItems = typedItems()
    let currentKeys = currentItems.map(AnyHashable.init)
    let current = Set(currentKeys)
    let previous = Set(reconciled)

    for (index, key) in reconciled.enumerated().reversed() where !current.contains(key) {
      if let id = ids.removeValue(forKey: key) {
        if landed.remove(id) == nil { unlandedRemovals.insert(id) }
        change.removed.append(id)
      }
      if index < reconciled.count { /* keep indices aligned by rebuild below */ }
    }

    let previousSet = previous
    for item in currentItems {
      let key = AnyHashable(item)
      if !previousSet.contains(key) {
        let id = UUID()
        ids[key] = id
        change.added.append(Pick(item: item, id: id, isVideo: Self.isVideo(item)))
      }
    }

    reconciled = currentKeys
    return change
  }

  /// Deselects items whose attachment was removed in the composer (or sent).
  /// Items still importing are kept: their attachment hasn't landed yet.
  /// Returns attachments whose item was deselected before they landed; the
  /// composer removes those.
  func attachmentsChanged(present: Set<UUID>) -> [UUID] {
    guard #available(iOS 16.0, *) else { return [] }
    return attachmentsChanged16(present: present)
  }

  @available(iOS 16.0, *)
  private func attachmentsChanged16(present: Set<UUID>) -> [UUID] {
    let selected = Set(ids.values)
    landed.formUnion(selected.intersection(present))
    let goneKeys = Set(ids.filter { landed.contains($0.value) && !present.contains($0.value) }.keys)
    if !goneKeys.isEmpty {
      let kept = typedItems().filter { !goneKeys.contains(AnyHashable($0)) }
      itemsStorage = kept
      reconciled = kept.map(AnyHashable.init)
      version &+= 1
    }
    let orphans = unlandedRemovals.intersection(present)
    unlandedRemovals.subtract(orphans)
    return Array(orphans)
  }

  /// Deselects items whose import failed, so the picker never shows a
  /// selection that has no chip.
  func drop(_ failed: Set<UUID>) {
    guard #available(iOS 16.0, *), !failed.isEmpty else { return }
    let kept = typedItems().filter { item in
      guard let id = ids[AnyHashable(item)] else { return true }
      return !failed.contains(id)
    }
    if kept.count != typedItems().count {
      itemsStorage = kept
      reconciled = kept.map(AnyHashable.init)
      version &+= 1
    }
  }

  func reset() {
    let hadSelection = !itemsStorage.isEmpty || !ids.isEmpty
    itemsStorage = []
    ids.removeAll()
    reconciled.removeAll()
    landed.removeAll()
    unlandedRemovals.removeAll()
    if hadSelection { version &+= 1 }
  }

  @available(iOS 16.0, *)
  private func typedItems() -> [PhotosPickerItem] {
    itemsStorage.compactMap { $0 as? PhotosPickerItem }
  }

  @available(iOS 16.0, *)
  private func pick(for item: PhotosPickerItem) -> Pick? {
    ids[AnyHashable(item)].map { Pick(item: item, id: $0, isVideo: Self.isVideo(item)) }
  }

  @available(iOS 16.0, *)
  static func isVideo(_ item: PhotosPickerItem) -> Bool {
    item.supportedContentTypes.contains { $0.conforms(to: .movie) }
  }
}
