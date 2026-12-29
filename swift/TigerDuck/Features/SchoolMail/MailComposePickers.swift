#if os(iOS)
import ContactsUI
import SwiftUI
import VisionKit

/// Picks one address from the phone's contacts. The system's picker runs outside the app, which
/// needs no permission and sees only what is picked. SwiftUI cannot host it in a sheet.
@MainActor
final class MailContactPicker: NSObject, CNContactPickerDelegate {
    private var onPick: (MailAddress) -> Void = { _ in }

    func present(over host: HostWindow, onPick: @escaping (MailAddress) -> Void) {
        self.onPick = onPick
        let picker = CNContactPickerViewController()
        picker.delegate = self
        picker.displayedPropertyKeys = [CNContactEmailAddressesKey]
        picker.predicateForEnablingContact = NSPredicate(format: "emailAddresses.@count > 0")
        picker.predicateForSelectionOfContact = NSPredicate(format: "emailAddresses.@count == 1")
        host.topmostPresented?.present(picker, animated: true)
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        pick(contact.emailAddresses.first?.value as String?, of: contact)
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
        pick(contactProperty.value as? String, of: contactProperty.contact)
    }

    private func pick(_ address: String?, of contact: CNContact) {
        guard let address = address?.mailNonEmpty else { return }
        onPick(MailAddress(name: CNContactFormatter.string(from: contact, style: .fullName)?.mailNonEmpty, address: address))
    }
}

struct MailPhotoCamera: UIViewControllerRepresentable {
    let onTake: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let camera: MailPhotoCamera

        init(_ camera: MailPhotoCamera) { self.camera = camera }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage { camera.onTake(image) }
            camera.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { camera.dismiss() }
    }
}

struct MailDocumentScanner: UIViewControllerRepresentable {
    let onScan: (VNDocumentCameraScan) -> Void
    let onFailure: () -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let scanner: MailDocumentScanner

        init(_ scanner: MailDocumentScanner) { self.scanner = scanner }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            scanner.onScan(scan)
            scanner.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { scanner.dismiss() }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) {
            scanner.onFailure()
            scanner.dismiss()
        }
    }
}
#endif
