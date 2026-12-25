#if os(iOS)
import Foundation
import SwiftUI
import Testing
@testable import TigerDuck

struct ClassTableExportTests {

    /// `ImageRenderer` draws no UIKit view, only a yellow placeholder with a no-entry sign over it.
    @MainActor
    @Test("the picture has no placeholder over a course, whose long-press menu is a UIKit view")
    func drawsNoPlaceholder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClassTableExportTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = ClassTableViewModel(courses: CourseStore(folders: CacheFolders(root: folder)))
        model.grid.show([SDCourse(courseNo: "CS1001301", courseName: "程式設計", schedule: [2: ["3", "4"]])])
        let view = ClassTableExportView(viewModel: model, owner: nil, differentiateWithoutColor: false)

        let image = ImageRenderer(content: view.environment(AppPreferences())).cgImage
        let picture = try #require(image)

        #expect(try Self.yellowPixels(in: picture) == 0)
    }

    private static func yellowPixels(in image: CGImage) throws -> Int {
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return stride(from: 0, to: image.width * image.height * 4, by: 4)
            .count { bytes[$0] > 240 && 180...225 ~= bytes[$0 + 1] && bytes[$0 + 2] < 40 }
    }

    @Test("the name carries the title, the term and the student id")
    func namesTitleTermAndStudent() {
        let name = ClassTableExporter.fileName(title: "課表", semesterLabel: "114-2", studentId: "B11315000")
        #expect(name == "課表_114-2_B11315000.png")
    }

    @Test("a missing student id is dropped, not left as a trailing underscore")
    func dropsMissingStudentId() {
        #expect(ClassTableExporter.fileName(title: "課表", semesterLabel: "114-2", studentId: nil) == "課表_114-2.png")
        #expect(ClassTableExporter.fileName(title: "課表", semesterLabel: "114-2", studentId: "") == "課表_114-2.png")
    }

    @Test("spaces become underscores, runs and ends included")
    func replacesSpaces() {
        #expect(ClassTableExporter.fileName(title: "Class table", semesterLabel: "114-2", studentId: nil) == "Class_table_114-2.png")
        #expect(ClassTableExporter.fileName(title: " Class   table ", semesterLabel: "114-2", studentId: nil) == "Class_table_114-2.png")
    }

    @Test("path characters are stripped")
    func stripsUnsafeCharacters() {
        let name = ClassTableExporter.fileName(title: "Class table/Timetable", semesterLabel: "114-2", studentId: "B11315000")
        #expect(name == "Class_tableTimetable_114-2_B11315000.png")
    }

    @Test("a calendar file takes its own extension, and a long nickname is cut to fit a file name")
    func calendarNameAndLongNickname() {
        #expect(ClassTableExporter.fileName(title: "課表", semesterLabel: "115-1", studentId: "Ming", pathExtension: "ics")
            == "課表_115-1_Ming.ics")
        let nickname = String(repeating: "名", count: 60)
        #expect(ClassTableExporter.fileName(title: "課表", semesterLabel: "115-1", studentId: nickname)
            == "課表_115-1_\(String(repeating: "名", count: 40)).png")
    }

    @Test("discard leaves a file outside the export directory alone")
    func discardStaysInItsDirectory() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClassTableExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("課表_114-2.png")
        try Data([0]).write(to: file)

        ClassTableExporter.discard(file)

        #expect(FileManager.default.fileExists(atPath: file.path))
    }
}
#endif
