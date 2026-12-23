import Foundation

/// The rules this app's readers were checked against on the school's live pages, for when the
/// backend's copy is out of reach; tigerduck-backend's `server/course_evaluations/rules.json` holds
/// the same.
nonisolated enum CourseEvaluationBuiltInRules {
    private typealias List = CourseEvaluationRules.List
    private typealias Form = CourseEvaluationRules.Form
    private typealias BestOption = CourseEvaluationRules.BestOption

    static let rules = CourseEvaluationRules(
        schema: CourseEvaluationRules.schema,
        list: List(
            headings: [
                ["一般課程", "演講性質課程", "實務專題課程", "校外實習課程"],
                ["General Course", "Speech Course", "Research Projects Course", "Extramural Internship Courses"],
            ],
            headers: [
                ["課程代碼", "課程名稱", "是否已填寫", "授課教師", "學分數", "選/必", "全半學年", "備註說明", ""],
                ["Course Number", "Course Title", "Writed", "Faculty", "Credits",
                 "Required Curriculum / Elective Curriculum", "Half / Full Semester", "Note", ""],
            ],
            // In Chinese on the English page too.
            withdrawnNotes: [NTUSTScoreParser.withdrawnNote]
        ),
        form: Form(
            scripts: ["jquery-3.3.1.js", "bootstrap.min.js", "modernizr-2.8.3.js", "jquery.blockUI.js", "bootstrap-notify.min.js"]
                .map { "/JudgeCourseServ/Scripts/" + $0 },
            inlineScripts: [
                "function refreshCaptcha() { var captchaImage = document.getElementById(\"captchaImage\"); "
                    + "captchaImage.src = '/JudgeCourseServ/Captcha/GenerateCaptcha' + '?t=' + new Date().getTime(); }",
            ],
            checkAttributes: [
                "required", "maxlength", "minlength", "pattern", "min", "max", "disabled", "readonly",
                "checked", "selected", "form", "formaction", "formmethod", "formenctype", "formnovalidate",
            ],
            formKeys: ["__RequestVerificationToken", "courseNo", "givelessonteach", "subKind"],
            hiddenKeys: ["Kind", "SubKind", "Semester", "CourseNo", "TitleNo", "QuestionNo"],
            layouts: [CourseEvaluationTerm.final.rawValue: [
                "s1.1 s1.2 s1.3 s1.4 s1.5 s1.6 s1.7 s1.8 t2.",
                "s1.1 s1.2 s1.3 s2.4 s2.5 s2.6 s2.7 s3.8 t3.9",
                "s1.1 s1.2 s1.3 s2.4 s2.5 s2.6 s2.7 s3.8 t3.9 sX.1 sX.2 tX.3",
                "s1.1 s1.2 s1.3 s1.4 s1.5 s1.6 s1.7 s1.8 s1.9 s1.10 t2.",
                "s1.1 s1.2 s1.3 s1.4 s1.5 t2. s3.6 s3.7 t4.",
                "s1.1 s1.2 s1.3 s1.4 s2.5 s2.6 s2.7 s2.8 t3.",
                "s1.1 s1.2 s1.3 s2.4 s2.5 s2.6 s2.7 s3.8 t3.9 sZ.1 sZ.2 sZ.3 sZ.4 sZ.5 sZ.6 sZ.7 tZ.8",
                "s1.1 s1.2 s1.3 s1.4 s1.5 s1.6 s1.7 s1.8 t2. sZ.1 sZ.2 sZ.3 sZ.4 sZ.5 sZ.6 sZ.7 tZ.8",
                "s1.1 s1.2 s1.3 s1.4 s2.5 t2.6",
                "s1.1 s1.2 s2.3 s2.4 s2.5 t3.",
            ], CourseEvaluationTerm.midterm.rawValue: []],
            notices: [
                finalNotice, finalNotice + " 本評估結果將提供為改進本教學之參考，請各位同學依據本學期個人之感受，據實填寫無需具名，謝謝您的合作。",
                englishFinalNotice, englishFinalNotice + " The result of this evaluation form will be used as a reference in order to improve teacher's teaching."
                    + " Please fill in this form (tick) according to your real personal feeling during this semester, and it will be anonymously collected. Thanks for your cooperation.",
                finalNotice + " 為瞭解本課程之教學內容與效果，以作為日後教學改進之參考，特舉行本調查。"
                    + "請同學們依據你個人的上課心得，不具名回答下列各項問題（請於每一問題後之適當空格內勾選）。"
                    + "調查結果將於學期成績評定後，轉送任課教師及教學單位主管參考。",
                englishSurveyNotice + "The results of this evaluation will be sent to the course instructor and department chair for reference",
                englishSurveyNotice + "This evaluation result will be sent to the course instructor and department chair for reference.",
            ],
            questions: CourseEvaluationBuiltInQuestions.all,
            bestOptions: [
                BestOption(options: ["優", "良", "可", "不佳", "差"], best: "優"),
                BestOption(options: ["優", "良", "尚可", "不佳", "差"], best: "優"),
                BestOption(options: ["優", "佳", "可", "不佳", "差"], best: "優"),
                BestOption(options: ["優", "佳", "可", "差", "劣"], best: "優"),
                BestOption(options: ["非常同意", "同意", "普通", "不同意", "非常不同意"], best: "非常同意"),
                BestOption(options: ["會", "不會", "沒意見"], best: "會"),
                BestOption(options: ["從不缺課", "缺課1-2次", "缺課3-4次", "缺課5-9次", "缺課10次 (含) 以上"], best: "從不缺課"),
                // The fourth option has an en dash where the others have a hyphen.
                BestOption(
                    options: ["0小時", "1小時以內 (包含1小時)", "超過1- 2小時以下", "超過2 – 3小時以下", "超過3 - 4小時以下", "超過4小時"],
                    best: "超過4小時"
                ),
                BestOption(options: ["5(同意)", "4", "3", "2", "1(不同意)"], best: "5(同意)"),
                BestOption(options: ["無", "有"], best: "無"),
                BestOption(options: ["Never", "1-2 times", "3-4 times", "5-9 times", "10 times or above"], best: "Never"),
                BestOption(
                    options: CourseEvaluationBuiltInQuestions.englishHours,
                    best: "More Than Four Hours"
                ),
                BestOption(options: ["Strongly agree", "Agree", "Neutral", "Disagree", "Strongly Disagree"], best: "Strongly agree"),
                BestOption(options: ["5(Agree)", "4", "3", "2", "1(Disagree)"], best: "5(Agree)"),
                BestOption(options: ["Yes", "No", "Neutral."], best: "Yes"),
                BestOption(options: ["5(Excellent)", "4", "3", "2", "1(Poor)"], best: "5(Excellent)"),
                BestOption(options: ["No(stop here)", "Yes(please proceed to next question)"], best: "No(stop here)"),
                BestOption(options: ["5(Good)", "4", "3", "2", "1(Bad)"], best: "5(Good)"),
                BestOption(options: ["非常同意", "同意", "沒意見", "不同意", "非常不同意"], best: "非常同意"),
                BestOption(options: ["Strongly agree", "Agree", "Neutral", "Disagree", "Strongly disagree"], best: "Strongly agree"),
            ],
            bestChecks: [],
            otherLabels: ["其他", "Other reason"],
            textLimit: 300
        )
    )

    private static let finalNotice = "★特別注意： 1.題目中若有問及『助教』或『實習設備』，但所修習課程並無『助教』或『實習設備』，"
        + "則該題可省略不勾選；若不小心勾選且存檔，則該題不予列計。 "
        + "2.為維持教學品質,請同學提供正向教學建言,請勿填寫謾罵言語及人身攻擊字眼。 "
        + "3.問答題，每題輸入以300字(中英文)為限。 4.輸入完教學評量問卷後，請點選問卷左下角之『儲存問卷結果』。"

    private static let englishFinalNotice = "★Note： 1.If there is no TA or internship equipment in the course, please skip the relevant questions. It will not be scored when you accidentally fill in the question. "
        + "2.Please give constructive feedback and avoid using emotional expressions or words. "
        + "3.Due to system limitation, only 300 letters (including spaces) are allowed for comments. If there are any problems, please contact with Curriculum Development Section or Computer Center. "
        + "4.Please click on the “Save” button after fill out the evaluation."

    private static let englishSurveyNotice = englishFinalNotice
        + " We conduct this survey to understand the effectiveness of the course’s content and teaching methods in order to improve the teaching of the course in the future. "
        + "Please answer the following questions based on your experience in the course. "
        + "Your identity will not be revealed and your answers will be treated with utmost confidentiality. "

}
