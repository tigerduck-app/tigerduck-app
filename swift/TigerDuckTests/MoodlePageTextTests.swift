import Foundation
import Testing
@testable import TigerDuck

struct MoodlePageTextTests {
    private static let site = AppConstants.moodleBaseURL

    @Test("a label's page opens the course at its module, a summary's at its section number")
    func anchors() {
        let text = MoodlePageText(html: "<p>a</p>", text: "a", hasRichContent: false, media: [])
        let label = MoodlePageTextEntry(courseId: 20119, sectionName: "Week 1", text: text, anchor: .module(cmid: 9602))
        let summary = MoodlePageTextEntry(courseId: 20119, sectionName: "Week 1", text: text, anchor: .section(number: 3))

        #expect(label.page.path == "/course/view.php?id=20119#module-9602")
        #expect(summary.page.path == "/course/view.php?id=20119#section-3")
        #expect(label.page.webURL?.fragment == "module-9602")
    }

    @Test("on the page an image of the site's files is inline without its key, and another site's image stays a link as it is")
    func images() {
        let html = """
        <p><img src="\(Self.site.absoluteString)/tokenpluginfile.php/KEY123/37/mod_label/intro/map.png" alt="Map">
        <img src="https://images.example/track.png?ref=1" alt="Tracker"></p>
        """

        let markdown = MoodleHTMLText.markdown(fromHTML: html, baseURL: Self.site, style: .pageText)

        #expect(markdown.contains("![Map](<\(Self.site.absoluteString)/pluginfile.php/37/mod_label/intro/map.png>)"))
        #expect(markdown.contains("[Tracker](<https://images.example/track.png?ref=1>)"))
        #expect(!markdown.contains("![Tracker]"))
        #expect(!markdown.contains("KEY123"))
    }

    @Test("an announcement keeps every image as a link")
    func announcementImages() {
        let html = "<p><img src=\"\(Self.site.absoluteString)/pluginfile.php/37/mod_forum/post/1/map.png\" alt=\"Map\"></p>"

        let markdown = MoodleHTMLText.markdown(fromHTML: html, baseURL: Self.site)

        #expect(markdown == "[Map](<\(Self.site.absoluteString)/pluginfile.php/37/mod_forum/post/1/map.png>)")
    }

    @Test("on the page an embed becomes a link and a table becomes lines of its cells")
    func embedsAndTables() {
        let html = """
        <iframe src="https://www.youtube.com/embed/abc" title="Lecture 1"></iframe>
        <table><tr><th>Week</th><th>Topic</th></tr><tr><td>1</td><td>Intro</td></tr></table>
        """

        let markdown = MoodleHTMLText.markdown(fromHTML: html, baseURL: Self.site, style: .pageText)

        #expect(markdown == "[Lecture 1](<https://www.youtube.com/embed/abc>)\n\nWeek · Topic  \n1 · Intro")
    }

    @Test("an embed inside a table cell or a span is a link too")
    func nestedEmbeds() {
        let html = """
        <table><tr><td>Week 1</td><td><iframe src="https://www.youtube.com/embed/abc" title="Lecture 1"></iframe></td></tr></table>
        <p>Form: <span><iframe src="https://forms.example/f"></iframe></span></p>
        """

        let markdown = MoodleHTMLText.markdown(fromHTML: html, baseURL: Self.site, style: .pageText)

        #expect(markdown == "Week 1 · [Lecture 1](<https://www.youtube.com/embed/abc>)\n\nForm: [https://forms.example/f](<https://forms.example/f>)")
    }

    @Test("an object without a source keeps its fallback content")
    func objectFallback() {
        let html = """
        <object type="application/pdf"><a href="https://example.com/notes.pdf">Download notes</a></object>
        <table><tr><td><object><a href="https://example.com/a.pdf">Slides</a></object></td></tr></table>
        """

        let markdown = MoodleHTMLText.markdown(fromHTML: html, baseURL: Self.site, style: .pageText)

        #expect(markdown == "[Download notes](<https://example.com/notes.pdf>)\n\n[Slides](<https://example.com/a.pdf>)")
    }
}
