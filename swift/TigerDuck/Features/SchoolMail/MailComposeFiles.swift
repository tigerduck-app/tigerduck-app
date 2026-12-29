#if os(iOS)
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum MailComposeFiles {
    typealias File = (data: Data, mimeType: String, filename: String)

    /// Reads no further once the files together pass what a mail may hold: all of them stay in memory.
    static func read(_ urls: [URL], limit: Int) async -> [File?] {
        var (files, bytes): ([File?], Int) = ([], 0)
        for url in urls {
            let file = await read(url)
            bytes += file?.data.count ?? 0
            guard bytes <= limit else { return files + [nil] }
            files.append(file)
        }
        return files
    }

    static func read(_ url: URL) async -> File? {
        await Task.detached {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = readBounded(url) else { return nil as File? }
            let mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            return (data, mimeType, url.lastPathComponent)
        }.value
    }

    static func loadPhotos(
        _ items: [PhotosPickerItem], limit: Int, add: (String, String, Data) -> Void
    ) async -> [PhotosPickerItem] {
        var (unreadable, bytes): ([PhotosPickerItem], Int) = ([], 0)
        for (index, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                unreadable.append(item)
                continue
            }
            bytes += data.count
            guard bytes <= limit else { return unreadable + items[index...] }
            let type = item.supportedContentTypes.first
            let ext = type?.preferredFilenameExtension ?? "jpg"
            add("IMG_\(index + 1).\(ext)", type?.preferredMIMEType ?? "image/jpeg", data)
        }
        return unreadable
    }

    @concurrent
    nonisolated static func jpeg(of photo: UIImage) async -> Data? { photo.jpegData(compressionQuality: 0.8) }

    /// A long scan does not fit in memory in full, so each page is taken alone and kept as JPEG.
    static func pdf(pages: Int, limit: Int, image: (Int) -> UIImage) async -> Data? {
        var (pictures, bytes): ([Data], Int) = ([], 0)
        for page in 0 ..< pages {
            guard let picture = await jpeg(of: image(page)) else { return nil }
            bytes += picture.count
            guard bytes <= limit else { return nil }
            pictures.append(picture)
        }
        return pictures.isEmpty ? nil : await pdf(of: pictures)
    }

    @concurrent
    private nonisolated static func pdf(of pictures: [Data]) async -> Data {
        let a4Width = 595.0
        return UIGraphicsPDFRenderer(bounds: .zero).pdfData { context in
            for picture in pictures {
                autoreleasepool {
                    guard let image = UIImage(data: picture) else { return }
                    let page = CGRect(x: 0, y: 0, width: a4Width, height: a4Width * image.size.height / image.size.width)
                    context.beginPage(withBounds: page, pageInfo: [:])
                    image.draw(in: page)
                }
            }
        }
    }

    @concurrent
    nonisolated static func thumbnail(of data: Data, side: CGFloat) async -> UIImage? {
        await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: side, height: side))
    }

    private nonisolated static func readBounded(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return readBounded(read: handle.read(upToCount:))
    }

    nonisolated static func readBounded(read: (Int) throws -> Data?) -> Data? {
        var data = Data()
        do {
            while let chunk = try read(1024 * 1024), !chunk.isEmpty {
                data.append(chunk)
                guard data.count <= MailConstants.maxEncodedMessageBytes else { return nil }
            }
        } catch {
            return nil
        }
        return data
    }
}
#endif
