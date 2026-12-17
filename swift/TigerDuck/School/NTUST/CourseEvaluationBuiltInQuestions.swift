import Foundation

/// Each question of the forms `CourseEvaluationBuiltInRules` knows, by its title in either language,
/// with the options it shows.
nonisolated enum CourseEvaluationBuiltInQuestions {
    static let englishHours = [
        "0", "One Hour or Less", "More Than One Hour to Two Hours", "More Than Two Hours to Three Hours",
        "More Than Three Hours to Four Hours", "More Than Four Hours",
    ]

    static let all: [String: [String]] = {
        let fiveGood = ["優", "良", "可", "不佳", "差"]
        let fiveFair = ["優", "良", "尚可", "不佳", "差"]
        let fiveBetter = ["優", "佳", "可", "不佳", "差"]
        let fiveWorst = ["優", "佳", "可", "差", "劣"]
        var questions: [String: [String]] = [
            "1. 這門課我的出缺席狀況是：": ["從不缺課", "缺課1-2次", "缺課3-4次", "缺課5-9次", "缺課10次 (含) 以上"],
            "2. 我每週平均花多少時間進行本課程的課外學習 (預習或複習或其他相關學習活動)？":
                ["0小時", "1小時以內 (包含1小時)", "超過1- 2小時以下", "超過2 – 3小時以下", "超過3 - 4小時以下", "超過4小時"],
            "3. 本課程的學習活動對我很有幫助。": ["非常同意", "同意", "普通", "不同意", "非常不同意"],
            "1. 根據這門課程的學習經驗，您會不會推薦這位老師給其他同學?": ["會", "不會", "沒意見"],
            "我有話對老師說-感言或建議:": [],
            "2. 請寫下您對於修習這門課程的整體想法或具建設性的建議。(例如在課程中學習到最多/最深刻的部份、本課程需要改善之處、或者其他正向的意見。)": [],
            "針對業界師資協同教學授課部分，請填寫您的意見及建議": [],
            "二、其他具體評語或建議：": [],
        ]
        for title in [
            "1.教師課前準備與授課內容", "2.教學進度及份量與上課所用教材的適切", "3.課堂上與學生的互動",
            "4.教師之教學引起學生的學習興趣", "5.教師教學的認真程度", "6.教師的專業知識及擔任本課程之適切性",
            "7.修讀這門課程的收穫", "8.考試秩序(無作弊情形)",
        ] { questions[title] = fiveGood }
        for title in [
            "1. 教師態度認真，在教學過程中顯示其熱忱。", "2. 本課程內容充實，組織完善。",
            "3. 教師的教學方式與表達良好，有助於學生理解。", "4. 考試的秩序 (無作弊情形)。",
        ] { questions[title] = fiveFair }
        for title in ["1.業界師資安排之適切性", "2.業界師資協同教學有助於學生實務知識及技能之提升"] {
            questions[title] = fiveBetter
        }
        for title in [
            "1. 任課教師教學準備工作", "2. 任課教學所編教學大鋼", "3. 任課教師教學內容", "4. 任課教師上課內容進度控制",
            "5. 任課教師動作示範說明", "6. 任課教師教學方法及評量方式", "7. 任課教師回答學生之問題與解決說明",
            "8. 任課教師對本課程之專業知識", "9. 任課教師的教學敬業精神", "10. 任課教師對待學生之態度",
        ] { questions[title] = fiveWorst }
        for title in [
            "1.老師的教學內容深淺適中、方法和進度合理",
            "2.老師不無故缺課、遲到、早退",
            "3.老師的教學具有啟發性，能激發我的學習興趣",
            "4.老師上課態度認真、鼓勵學生發問並樂意回答問題",
            "5.整體而言，他(她)是一位好老師",
        ] { questions[title] = ["5(同意)", "4", "3", "2", "1(不同意)"] }
        for title in [
            "貳、我有話對老師說－感言與建議，希望是誠懇的、建設性的",
            "肆、考試秩序(若有作弊情形發生，請對教師提出誠懇且有建設性的意見。)",
            "B. Additional Comments or Suggestions",
            "D. Academic Integrity and Honesty[ What suggestion(s) would you offer to your course instructor to improve or prevent this cheating issue? ]",
            "Please write below any other comments or suggestions:",
            "2. Please share your learning experience of this course or provide your comments and constructive suggestions to the instructor.",
        ] { questions[title] = [] }
        for title in [
            "6.這門課是否有筆試？",
            "7.若有筆試，您認為同學是否有作弊的情形？(本課程若無筆試，則免作答)",
        ] { questions[title] = ["無", "有"] }
        for title in [
            "1. The pace and workload of the course are appropriate.",
            "2. The instructor is not absent from, late for, or cut short of classes without reason.",
            "3. The teaching of the instructor can motivate learning.",
            "4. The instructor is devoted to teaching and encourages questions.",
            "5. Overall, he (she) is a good teacher.",
            "1. Teacher's preparation for the course.",
            "2. The teaching outline and syllabus for the course.",
            "3. Teacher's teaching content.",
            "4. Teacher's control of the schedule and progress.",
            "5. Teacher's demonstration of the movements.",
            "6. Teacher's teaching and grading methods.",
            "7. Teacher's answering to and solving students' questions.",
            "8. Teacher's professional knowledge about the course.",
            "9. Teacher's dedication to his profession.",
            "10. Teacher's attitude toward students.",
        ] { questions[title] = ["5(Excellent)", "4", "3", "2", "1(Poor)"] }
        for title in [
            "6.Is there a written test for this course?",
            "7.Do you notice that any student is cheating during course exam?",
        ] { questions[title] = ["No(stop here)", "Yes(please proceed to next question)"] }
        for title in [
            "1. The teacher was well-prepared.",
            "2. The class was well-paced, and the material presented was appropriate and well-organized.",
            "3. The teacher encourages participation.",
            "4. The teacher is stimulating and interesting to listen to.",
            "5. The teacher is diligent in teaching.",
            "6. The teacher seems to understand the subject matter, and is qualified for this course.",
            "7.The students have learned a lot in this course.",
            "8. Students did not cheat in the course exams.",
            "1. The instructor was devoted to teaching.",
            "2. The course was rich and well-organized.",
            "3. The instructor utilized good instructional skills to make the course content understandable.",
            "4. Exams are well-proctored to prevent cheating",
        ] { questions[title] = ["5(Agree)", "4", "3", "2", "1(Disagree)"] }
        for title in [
            "1. How many times have I missed class?",
        ] { questions[title] = ["Never", "1-2 times", "3-4 times", "5-9 times", "10 times or above"] }
        for title in [
            "2. How many hours per week (on average) did I spend on this course outside the classroom?(Preview, review or other related learning activities.)",
        ] { questions[title] = englishHours }
        for title in [
            "3. The assignments and learning activities of this course were helpful.",
        ] { questions[title] = ["Strongly agree", "Agree", "Neutral", "Disagree", "Strongly Disagree"] }
        for title in [
            "1. Will you recommend the instructor to others?",
        ] { questions[title] = ["Yes", "No", "Neutral."] }
        for title in [
            "1. 上課所用教材的品質",
            "2. 教學進度及份量的適切性",
            "3. 考試、作業、報告及成績考評方式能否有效促進學習",
            "4. 考試的秩序（無作弊情形）",
            "5. 課堂上與學生的互動",
            "6. 教師之教學引起你的學習興趣",
            "7. 教師教學的認真程度",
            "8. 教師的專業知識程度",
        ] { questions[title] = fiveFair }
        for title in [
            "1. Quality of teaching Materials.",
            "2. The pace and workloads of the course are appropriate.",
            "3. Tests, assignments and grades support learning.",
            "4. Exams are well-proctored to prevent cheating.",
            "5. Interaction with students in class.",
            "6. Encourages/Motivates learning.",
            "7. Effort put into teaching.",
            "8. Professional knowledge.",
        ] { questions[title] = ["5(Excellent)",  "4",  "3",  "2",  "1(Poor)"] }
        questions["三、其他具體評語或建議"] = []
        questions["C. Additional Comments of Suggestions"] = []
        for title in [
            "1.相較傳統單向式教學，本教學方式能引起我的學習興趣",
            "2.本教學方式能提升獨立思考能力或問題解決能力",
            "3.本教學方式能有效促進學習",
            "4.本教學方式能培養自主學習能力",
            "5.本教學方式能提升我的表達能力及溝通能力",
            "6.相較其他課程，我在這門課付出的時間與到課率",
            "7.整體而言，我覺得修讀本門課程的學習成效提升程度",
        ] { questions[title] = fiveBetter }
        for title in [
            "1.Compared to the traditional one-way teaching method, this method can arouse my interest in learning better.",
            "2. This teaching method can enhance the independent thinking ability or problem solving ability.",
            "3. This teaching method can effectively promote learning.",
            "4. This teaching method can cultivate the ability of autonomous learning.",
            "5. This teaching method can improve my ability to express and communicate.",
            "6. I have made more efforts on this course than other courses.",
            "7. In general, taking this course has improved the degree of my learning efficiency and effectiveness.",
        ] { questions[title] = ["5(Excellent)", "4", "3", "2", "1(Poor)"] }
        questions["針對創新教學課程部分，其他具體評語或建議（本題請書寫於下方）"] = []
        questions["Additional Comments or Suggestions (Write in the blank below)"] = []
        for title in [
            "1.The relevance of industry expert arrangement.",
            "2.Collaborative teaching can help students to enhance practical knowledge and skills.",
        ] { questions[title] = ["5(Excellent)", "4", "3", "2", "1(Poor)"] }
        questions["Additional comments or suggestions for industry expert."] = []
        for title in [
            "1. 教學態度",
            "2. 教學內容",
            "3. 教學方式與表達能力",
            "4. 考試的秩序 (無作弊情形)",
        ] { questions[title] = fiveFair }
        for title in [
            "1. Teaching attitude.",
            "2. Teaching content.",
            "3. Teaching style and expression ability.",
            "4. Prevent cheating on exams.",
        ] { questions[title] = ["5(Good)", "4", "3", "2", "1(Bad)"] }
        for title in [
            "1. 相較於其他課程，這門課程我的付出很多",
            "2. 相較於其他類型課程，這門課程很有收獲",
            "3. 大多數演講(奏)者能深入淺出有效傳遞知識",
            "4. 大多數演講(奏)內容能激發進一步探索之慾望",
            "5. 我會建議其他同學修這門課",
            "3. 教師能注意學生反應，重視雙向溝通，並耐心解答",
            "4. 教師能清楚教導專題研究的過程和方法",
            "5. 專題研究過程產生的學習效果良好",
        ] { questions[title] = ["非常同意", "同意", "沒意見", "不同意", "非常不同意"] }
        for title in [
            "1. I have made more efforts on this course than other courses.",
            "2. I have learned more from this course than other kinds of courses.",
            "3. Most speakers were able to deliver knowledge orderly and effectively.",
            "4. Most speech contents aroused my interest in gaining more related knowledge.",
            "5. I will recommend this course to other students.",
            "3. The teacher paid attention to the students’ reaction, appreciated two-way communication and answered questions with patience.",
            "4. The teacher clearly instructed the procedures and methods of the project research.",
            "5. Through the procedures of this project research, the resulted learning effects are satisfactory.",
        ] { questions[title] = ["Strongly agree", "Agree", "Neutral", "Disagree", "Strongly disagree"] }
        questions["參、其他具體評語或建議（本題請書寫於下方）"] = []
        questions["C. Additional Comments or Suggestions (Write in the blank below)"] = []
        return questions
    }()
}
