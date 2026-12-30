import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct CourseEvaluationsTests {
    private static func demo(_ studentId: String = "D00000001") async -> (CourseEvaluations, AccountSession) {
        let session = AccountSession()
        let model = CourseEvaluations(claims: CourseEvaluationClaims())
        await model.load(studentId: studentId, password: "not-a-password", signIn: session.startDemoSignIn())
        return (model, session)
    }

    private static let listed = DemoFixture.bundled?.courseEvaluations?.courses ?? []
    private static let done = listed.filter { $0.done == true }.count
    private static let toFill = listed.filter { $0.done != true && $0.withdrawn != true }.count

    @Test("the demo account lists made-up courses, some done, some to fill and one withdrawn from, without the school")
    func demoList() async {
        let (model, _) = await Self.demo()
        let courses = model.courses(in: .general)
        #expect(courses.count == Self.listed.count)
        #expect(courses.filter(\.isDone).count == Self.done && Self.done > 0)
        #expect(model.fillable(in: .general).count == Self.toFill && Self.toFill > 1)
        #expect(courses.filter { model.state(of: $0) == .withdrawn }.count == 1)
        #expect(model.fillable(in: .lecture).isEmpty)
        #expect(model.isDemo && model.site == nil)
    }

    @Test("one tap on the demo marks every pending course done on this device, with no result to show")
    func demoFillAll() async {
        let (model, _) = await Self.demo()
        await model.fillAll(.general)
        #expect(model.courses(in: .general).allSatisfy { $0.isDone || $0.isWithdrawn })
        #expect(model.fillable(in: .general).isEmpty)
        #expect(model.batchResult == nil)
        #expect(!model.isBusy)
    }

    @Test("a demo form needs every choice before it sends, the wand fills them and 無 or None, and sending marks it done")
    func demoDraft() async throws {
        let (model, _) = await Self.demo()
        let course = try #require(model.fillable(in: .general).first)
        let draft = CourseEvaluationDraft(course: course, in: model)
        await draft.load()
        let form = try #require(draft.form)
        #expect(!draft.canSend && draft.canFillBest)
        draft.fillBest()
        #expect(draft.canSend)
        let comment = form.isEnglish ? "None" : "無"
        #expect(form.questions.filter { $0.kind == .text }.allSatisfy { draft.answers.texts[$0.index] == comment })
        #expect(await draft.send())
        let shown = try #require(model.courses(in: .general).first { $0.courseNo == course.courseNo })
        #expect(model.state(of: shown) == .done)
    }

    @Test("the wand asks first only when it would change a choice or text the student gave")
    func fillBestAsksBeforeReplacing() async throws {
        let (model, _) = await Self.demo()
        let course = try #require(model.fillable(in: .general).first)
        let draft = CourseEvaluationDraft(course: course, in: model)
        await draft.load()
        let form = try #require(draft.form)
        let single = try #require(form.questions.first { $0.kind == .single })
        let text = try #require(form.questions.first { $0.kind == .text })
        #expect(!draft.fillBestReplacesAnswers)
        draft.answers.texts[text.index] = "  "
        #expect(!draft.fillBestReplacesAnswers)
        draft.fillBest()
        let best = draft.answers
        #expect(!draft.fillBestReplacesAnswers)

        draft.answers = CourseEvaluationAnswers(choices: [single.index: try #require(best.choices[single.index])])
        #expect(!draft.fillBestReplacesAnswers)
        draft.answers.choices[single.index] = try #require(single.options.indices.first { $0 != best.choices[single.index] })
        #expect(draft.fillBestReplacesAnswers)
        draft.answers = CourseEvaluationAnswers(texts: [text.index: "Clear slides"])
        #expect(draft.fillBestReplacesAnswers)
        draft.fillBest()
        #expect(draft.answers == best && !draft.fillBestReplacesAnswers)
    }

    @Test("answers count as replaced when a choice, a checked set or a text given is changed or dropped")
    func answersReplaced() {
        let given = CourseEvaluationAnswers(choices: [0: 1], checked: [1: [0, 2], 2: []], texts: [3: "Clear", 4: "  "])
        #expect(!given.isReplaced(by: given))
        var filled = given
        filled.checked[2] = [1]
        filled.texts[4] = "無"
        filled.choices[5] = 0
        #expect(!given.isReplaced(by: filled))
        for change in [{ (a: inout CourseEvaluationAnswers) in a.choices[0] = nil },
                       { $0.choices[0] = 2 }, { $0.checked[1] = [0] }, { $0.checked[1] = nil }, { $0.texts[3] = "無" }] {
            var other = given
            change(&other)
            #expect(given.isReplaced(by: other))
        }
    }

    @Test("while a form reads a new captcha image nothing is sent, and the code typed before or meanwhile is cleared, also when no image comes")
    func draftRenewsCaptcha() async throws {
        let (model, _) = await Self.demo()
        let course = try #require(model.fillable(in: .general).first)
        let draft = CourseEvaluationDraft(course: course, in: model)
        await draft.load()
        draft.fillBest()
        draft.captchaCode = "1234"
        let gate = TestGate()
        let renewing = Task { await draft.renewedCaptcha { await gate.wait(); return nil } }
        while !gate.isWaiting { await Task.yield() }
        #expect(draft.isRenewingCaptcha && draft.captchaCode.isEmpty && !draft.canSend)
        draft.captchaCode = "5678"
        gate.open()
        #expect(await renewing.value == nil)
        #expect(!draft.isRenewingCaptcha && draft.captchaCode.isEmpty && draft.canSend)
    }

    @Test("another account starts from nothing: the demo's done courses are not carried over")
    func accountChange() async {
        let (model, session) = await Self.demo("D00000001")
        await model.fillAll(.general)
        await model.load(studentId: "D00000002", password: "not-a-password", signIn: session.startDemoSignIn())
        #expect(model.fillable(in: .general).count == Self.toFill)
    }

    @Test("one post at a time: a course held for its form page keeps one tap and other posts out until released")
    func hold() async throws {
        let (model, _) = await Self.demo()
        let courses = model.fillable(in: .general)
        let first = try #require(courses.first)
        #expect(model.hold(first.courseNo))
        #expect(!model.hold(first.courseNo))
        #expect(model.state(of: first) == .sending)
        #expect(model.isBusy)
        await model.fillAll(.general)
        #expect(model.courses(in: .general).filter { $0.isDone }.count == Self.done)
        model.release(first.courseNo)
        #expect(!model.isBusy)
        #expect(model.fillable(in: .general).count == Self.toFill)
    }

    @Test("a withdrawn course is listed, dimmed and never filled, and leaves no red dot")
    func withdrawnCourse() {
        let withdrawn = CourseEvaluationCourse(
            courseNo: "CC9901199", name: "", teacher: "", section: .general, isDone: false, opening: nil
        )
        let done = CourseEvaluationCourse(
            courseNo: "CC9901198", name: "", teacher: "", section: .general, isDone: true, opening: nil
        )
        let list = CourseEvaluationList(term: .final, courses: [withdrawn, done], token: "t")
        let model = CourseEvaluations(claims: CourseEvaluationClaims())
        model.apply(list)
        #expect(model.state(of: withdrawn) == .withdrawn)
        #expect(model.fillable(in: .general).isEmpty)
        #expect(CourseEvaluationCheck(list, readStartedAt: Date()).outcome == .allDone)
    }

    @Test("signed out, nothing is listed")
    func signedOut() async {
        let (model, session) = await Self.demo()
        await model.load(studentId: nil, password: nil, signIn: session.startDemoSignIn())
        #expect(model.phase == .idle)
        #expect(model.courses(in: .general).isEmpty)
    }

    @Test("a newer code request answers the earlier one with nothing, and the reply reaches the newer")
    func codeRequest() async {
        let request = CourseEvaluationCodeRequest()
        request.show()
        let first = Task { await request.ask(showing: Data([1])) }
        while request.prompt == nil { await Task.yield() }
        let second = Task { await request.ask(showing: Data([2])) }
        while request.prompt?.image != Data([2]) { await Task.yield() }
        #expect(await first.value == nil)
        request.reply("1234")
        #expect(await second.value == "1234")
        #expect(request.prompt == nil)
    }

    @Test("while a new image is read for the prompt, no code is taken, and the image that comes replaces the one shown")
    func codeRequestNewImage() async throws {
        let request = CourseEvaluationCodeRequest()
        request.show()
        let asked = Task { await request.ask(showing: Data([1])) }
        while request.prompt == nil { await Task.yield() }
        let renewing = try #require(request.beginNewImage())
        #expect(request.beginNewImage() == nil)
        request.reply("1234")
        #expect(request.prompt?.isRenewing == true)
        request.endNewImage(Data([2]), for: renewing)
        #expect(request.prompt?.image == Data([2]) && request.prompt?.isRenewing == false)
        request.reply("5678")
        #expect(await asked.value == "5678")
    }

    @Test("a prompt cancelled while its new image is read ends, and the image that comes later is dropped")
    func codeRequestCancelledWhileRenewing() async throws {
        let request = CourseEvaluationCodeRequest()
        request.show()
        let asked = Task { await request.ask(showing: Data([1])) }
        while request.prompt == nil { await Task.yield() }
        let renewing = try #require(request.beginNewImage())
        request.reply(nil)
        #expect(await asked.value == nil)
        let next = Task { await request.ask(showing: Data([3])) }
        while request.prompt == nil { await Task.yield() }
        request.endNewImage(Data([2]), for: renewing)
        #expect(request.prompt?.image == Data([3]))
        request.reply(nil)
        #expect(await next.value == nil)
    }

    @Test("the demo form is in the app's language, and the wand fills every question in either")
    func demoFormLanguages() throws {
        let course = try #require(CourseEvaluationDemo.list(done: []).courses.first)
        let zh = CourseEvaluationDemo.form(for: course, language: .zh)
        let en = CourseEvaluationDemo.form(for: course, language: .en)
        #expect(zh.questions.first?.section == "一、學生自我評估" && en.questions.first?.section == "Part I: Background")
        #expect(!zh.isEnglish && en.isEnglish)
        for form in [zh, en] {
            #expect(form.hasBestAnswers)
            #expect(form.isComplete(form.bestAnswers(comment: form.isEnglish ? "None" : "無")))
        }
    }

    @Test("with no page showing the prompt, a code request ends at once, and a page leaving ends the one it showed")
    func hiddenCodeRequest() async {
        let request = CourseEvaluationCodeRequest()
        #expect(await request.ask(showing: Data([1])) == nil)
        #expect(request.prompt == nil)
        request.show()
        let shown = Task { await request.ask(showing: Data([2])) }
        while request.prompt == nil { await Task.yield() }
        request.hide()
        #expect(await shown.value == nil)
        #expect(request.prompt == nil)
    }

    @Test("a course whose post has no known outcome is held until the list shows it done, even while a list leaves it out, and the school sign-out forgets it")
    func unsureCourses() async {
        await withExclusiveRealDefaults {
            let saved = Defaults[.courseEvaluationUnsureCourses]
            defer { Defaults[.courseEvaluationUnsureCourses, for: testSignIn] = saved }
            CourseEvaluationUnsure.forgetAccount()
            CourseEvaluationUnsure.mark("CC9901101", for: testSignIn)
            CourseEvaluationUnsure.mark("CS9902202", for: testSignIn)
            CourseEvaluationUnsure.mark("GE9908808", for: testSignIn)
            let list = CourseEvaluationList(term: .final, courses: [
                .init(courseNo: "CC9901101", name: "", teacher: "", section: .general, isDone: false,
                      opening: .init(subKind: "0", givelessonteach: "T001")),
                .init(courseNo: "CS9902202", name: "", teacher: "", section: .general, isDone: true, opening: nil),
            ], token: "t")
            CourseEvaluationUnsure.settle(with: list, for: testSignIn)
            #expect(CourseEvaluationUnsure.courses() == ["CC9901101", "GE9908808"])
            CourseEvaluationUnsure.forgetAccount()
            #expect(CourseEvaluationUnsure.courses().isEmpty)
        }
    }
}
