import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The Files app picker.
///
/// It asks iOS for copies (`asCopy: true`), which SwiftUI's `fileImporter` has no option for. A
/// copy lands in Vela's own folder, so reading it doesn't rely on a file permission that
/// re-signing the app could affect.
struct AudioDocumentPicker: UIViewControllerRepresentable {
    /// Called once with the chosen files, or with an empty list if the person cancelled.
    let onFinish: @MainActor ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: LocalFileImporter.pickerTypes, asCopy: true
        )
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onFinish: @MainActor ([URL]) -> Void

        init(onFinish: @escaping @MainActor ([URL]) -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onFinish(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish([])
        }
    }
}
