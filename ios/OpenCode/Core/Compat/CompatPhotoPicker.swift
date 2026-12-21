import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// iOS 15-safe wrapper for a photo picked from PhotosPicker (iOS 16+) or PHPicker (iOS 14+).
struct CompatPhotoSelection: Equatable {
  enum Kind {
    case photosPickerItem(Any)
    case provider(NSItemProvider)
  }

  let kind: Kind

  @available(iOS 16.0, *)
  init(photosPickerItem item: PhotosPickerItem) {
    kind = .photosPickerItem(item)
  }

  init(provider: NSItemProvider) {
    kind = .provider(provider)
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    switch (lhs.kind, rhs.kind) {
    case let (.provider(a), .provider(b)):
      return a === b
    case let (.photosPickerItem(a), .photosPickerItem(b)):
      if #available(iOS 16.0, *) {
        guard let a = a as? PhotosPickerItem, let b = b as? PhotosPickerItem else { return false }
        return a == b
      }
      return false
    default:
      return false
    }
  }

  func loadImageData() async -> Data? {
    if #available(iOS 16.0, *), case let .photosPickerItem(anyItem) = kind, let item = anyItem as? PhotosPickerItem {
      return try? await item.loadTransferable(type: Data.self)
    }
    guard case let .provider(provider) = kind else { return nil }
    return await CompatPHPickerLoader.loadImageData(from: provider)
  }
}

enum CompatPHPickerLoader {
  static func loadImageData(from provider: NSItemProvider) async -> Data? {
    let imageType = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true }
    if let imageType {
      if let data = await loadDataRepresentation(provider: provider, typeIdentifier: imageType) {
        return data
      }
    }
    if provider.canLoadObject(ofClass: UIImage.self) {
      return await withCheckedContinuation { continuation in
        provider.loadObject(ofClass: UIImage.self) { object, _ in
          let image = object as? UIImage
          continuation.resume(returning: image?.jpegData(compressionQuality: 0.9))
        }
      }
    }
    if let imageType {
      return await loadFileRepresentation(provider: provider, typeIdentifier: imageType)
    }
    return nil
  }

  private static func loadDataRepresentation(provider: NSItemProvider, typeIdentifier: String) async -> Data? {
    await withCheckedContinuation { continuation in
      provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
        continuation.resume(returning: data)
      }
    }
  }

  private static func loadFileRepresentation(provider: NSItemProvider, typeIdentifier: String) async -> Data? {
    await withCheckedContinuation { continuation in
      provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
        let data = url.flatMap { try? Data(contentsOf: $0) }
        continuation.resume(returning: data)
      }
    }
  }
}

/// PHPicker fallback for iOS 15 (PhotosPicker is iOS 16+).
struct FeedbackPHPickerButton<Label: View>: View {
  let remaining: Int
  let isAdding: Bool
  let onPicked: ([CompatPhotoSelection]) -> Void
  @ViewBuilder let label: () -> Label
  @State private var isPresented = false

  var body: some View {
    Button {
      isPresented = true
    } label: {
      label()
    }
    .buttonStyle(.plain)
    .disabled(isAdding)
    .accessibilityLabel("Add Image")
    .accessibilityIdentifier("feedback-image-add")
    .sheet(isPresented: $isPresented) {
      PHPickerRepresentable(selectionLimit: remaining) { providers in
        onPicked(providers.map { CompatPhotoSelection(provider: $0) })
      }
      .ignoresSafeArea()
    }
  }
}

private struct PHPickerRepresentable: UIViewControllerRepresentable {
  let selectionLimit: Int
  let onPicked: ([NSItemProvider]) -> Void
  @Environment(\.dismiss) private var dismiss

  func makeUIViewController(context: Context) -> PHPickerViewController {
    var config = PHPickerConfiguration(photoLibrary: .shared())
    config.filter = .images
    config.selectionLimit = max(0, selectionLimit)
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_: PHPickerViewController, context: Context) {}

  func makeCoordinator() -> Coordinator {
    Coordinator(onPicked: onPicked, dismiss: dismiss)
  }

  final class Coordinator: NSObject, PHPickerViewControllerDelegate {
    let onPicked: ([NSItemProvider]) -> Void
    let dismiss: DismissAction

    init(onPicked: @escaping ([NSItemProvider]) -> Void, dismiss: DismissAction) {
      self.onPicked = onPicked
      self.dismiss = dismiss
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
      dismiss()
      guard !results.isEmpty else { return }
      onPicked(results.map(\.itemProvider))
    }
  }
}

/// Generic PHPicker wrapper for iOS 15 fallback flows.
struct CompatPHPickerView: UIViewControllerRepresentable {
  let selectionLimit: Int
  let filter: PHPickerFilter?
  let onPicked: ([NSItemProvider]) -> Void
  @Environment(\.dismiss) private var dismiss

  init(selectionLimit: Int, filter: PHPickerFilter? = .images, onPicked: @escaping ([NSItemProvider]) -> Void) {
    self.selectionLimit = selectionLimit
    self.filter = filter
    self.onPicked = onPicked
  }

  func makeUIViewController(context: Context) -> PHPickerViewController {
    var config = PHPickerConfiguration(photoLibrary: .shared())
    config.filter = filter
    config.selectionLimit = max(0, selectionLimit)
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_: PHPickerViewController, context: Context) {}

  func makeCoordinator() -> Coordinator {
    Coordinator(onPicked: onPicked, dismiss: dismiss)
  }

  final class Coordinator: NSObject, PHPickerViewControllerDelegate {
    let onPicked: ([NSItemProvider]) -> Void
    let dismiss: DismissAction

    init(onPicked: @escaping ([NSItemProvider]) -> Void, dismiss: DismissAction) {
      self.onPicked = onPicked
      self.dismiss = dismiss
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
      dismiss()
      guard !results.isEmpty else { return }
      onPicked(results.map(\.itemProvider))
    }
  }
}
