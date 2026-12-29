#if os(iOS)
import PhotosUI
import SwiftUI
import VisionKit

enum MailAttachSource: Identifiable {
    case files, photos, camera, scanner
    var id: Self { self }
}

struct MailAttachMenu: View {
    @Binding var source: MailAttachSource?
    let scanText: () -> Void

    var body: some View {
        Menu {
            item("school_mail_add_attachment", "doc") { source = .files }
            if DataScannerViewController.isSupported { item("school_mail_scan_text", "text.viewfinder", perform: scanText) }
            if MailDocumentScanner.isAvailable { item("school_mail_scan_document", "doc.viewfinder") { source = .scanner } }
            item("school_mail_photo_library", "photo.on.rectangle") { source = .photos }
            if MailPhotoCamera.isAvailable { item("school_mail_take_photo", "camera") { source = .camera } }
        } label: {
            Image(systemName: "paperclip")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.textPrimary)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .menuOrder(.fixed)
        .tint(Color.textPrimary)
        .browserGlass(in: .circle)
        .accessibilityLabel(String(localized: "school_mail_attachments"))
    }

    private func item(_ title: LocalizedStringResource, _ systemImage: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Label(String(localized: title), systemImage: systemImage) }
    }
}

struct MailAttachPresenter: ViewModifier {
    @Binding var source: MailAttachSource?
    let viewModel: MailComposeViewModel
    @Binding var pendingPicks: Int

    @State private var photoItems: [PhotosPickerItem] = []
    @State private var covering: MailAttachSource?
    @State private var cameraDenied = false
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: shows(.files), allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                attach { add(await MailComposeFiles.read(urls, limit: room)) }
            }
            .photosPicker(isPresented: shows(.photos), selection: $photoItems, matching: .images)
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                attach {
                    let unreadable = await MailComposeFiles.loadPhotos(items, limit: room) { filename, mimeType, data in
                        viewModel.addAttachment(filename: filename, mimeType: mimeType, data: data)
                    }
                    if !unreadable.isEmpty { viewModel.attachmentReadFailed() }
                    photoItems = []
                }
            }
            .task(id: source) {
                guard let source, source == .camera || source == .scanner else { return }
                if await CameraAccess.request() { covering = source } else { cameraDenied = true }
                self.source = nil
            }
            .fullScreenCover(item: $covering) { source in
                Group {
                    if source == .scanner {
                        MailDocumentScanner(onScan: scanned, onFailure: viewModel.attachmentReadFailed)
                    } else {
                        MailPhotoCamera(onTake: took)
                    }
                }
                .ignoresSafeArea()
            }
            .alert(String(localized: "school_mail_camera_denied"), isPresented: $cameraDenied) {
                Button(String(localized: "action_go_to_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button(String(localized: "action_cancel"), role: .cancel) {}
            }
    }

    private var room: Int { MailConstants.maxEncodedMessageBytes - viewModel.attachments.reduce(0) { $0 + $1.data.count } }

    private func shows(_ wanted: MailAttachSource) -> Binding<Bool> {
        Binding(get: { source == wanted }, set: { if !$0, source == wanted { source = nil } })
    }

    private func took(_ photo: UIImage) {
        attach {
            let data = await MailComposeFiles.jpeg(of: photo)
            add([data.map { ($0, "image/jpeg", "IMG_\(viewModel.attachments.count + 1).jpg") }])
        }
    }

    private func scanned(_ scan: VNDocumentCameraScan) {
        let name = String(localized: "school_mail_scan_document") + ".pdf"
        attach {
            let data = await MailComposeFiles.pdf(pages: scan.pageCount, limit: room) { scan.imageOfPage(at: $0) }
            add([data.map { ($0, "application/pdf", name) }])
        }
    }

    private func attach(_ work: @escaping () async -> Void) {
        pendingPicks += 1
        Task {
            await work()
            pendingPicks -= 1
        }
    }

    private func add(_ files: [MailComposeFiles.File?]) {
        for file in files.compactMap(\.self) {
            viewModel.addAttachment(filename: file.filename, mimeType: file.mimeType, data: file.data)
        }
        if files.contains(where: { $0 == nil }) { viewModel.attachmentReadFailed() }
    }
}
#endif
