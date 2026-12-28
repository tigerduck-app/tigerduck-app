import Foundation
import TigerDuckCore

/// The department, graduate institute or program a student ID names, the one the student was
/// admitted to. A bachelor's ID starts with B, a master's with M and a doctoral student's with D,
/// then the entry year in three digits, the department's code in two and a serial in three. Each
/// case is the department's course code, which names its strings, under the name the school's
/// course department code table gives it (`app-translation/CONVENTIONS.md`).
nonisolated enum NTUSTDepartment: String, CaseIterable {
    case im = "01", et = "02", me = "03", tx = "04", ct = "05", ch = "06", ee = "07", ba = "08"
    case mi = "09", dt = "10", ve = "11", ac = "12", ad = "13", cs = "15", mg = "16", fl = "17"
    case fn = "18", eo = "19", tm = "20", ma = "21", en = "22", be = "23", pa = "24", ci = "25"
    case ic = "27", hc = "30", ce = "31", ec = "32", mb = "33", gd = "37"
    case si = "51", ai = "52", es = "53", `as` = "54"
    // No 34 or 35: a 2019 student list gives 34 to the English-taught program for foreign
    // students, yet the students in its TE courses have 35 in their IDs.

    init?(studentId: String?) {
        guard let match = studentId?.wholeMatch(of: /[BbMmDd][0-9]{3}([0-9]{2})[0-9]{3}/) else { return nil }
        self.init(rawValue: String(match.1))
    }

    /// The department the school writes as `schoolName`, which is how the zh-Hant strings name it.
    init?(schoolName: String) {
        let chinese = AppLanguage(tag: "zh-Hant")
        guard let match = Self.allCases.first(where: { chinese.string($0.nameKey) == schoolName }) else { return nil }
        self = match
    }

    var courseCode: String { "\(self)".uppercased() }

    var name: String { String(localized: nameKey) }

    private var nameKey: LocalizedStringResource {
        switch self {
        case .im: "course_member_department_im"
        case .et: "course_member_department_et"
        case .me: "course_member_department_me"
        case .tx: "course_member_department_tx"
        case .ct: "course_member_department_ct"
        case .ch: "course_member_department_ch"
        case .ee: "course_member_department_ee"
        case .ba: "course_member_department_ba"
        case .mi: "course_member_department_mi"
        case .dt: "course_member_department_dt"
        case .ve: "course_member_department_ve"
        case .ac: "course_member_department_ac"
        case .ad: "course_member_department_ad"
        case .cs: "course_member_department_cs"
        case .mg: "course_member_department_mg"
        case .fl: "course_member_department_fl"
        case .fn: "course_member_department_fn"
        case .eo: "course_member_department_eo"
        case .tm: "course_member_department_tm"
        case .ma: "course_member_department_ma"
        case .en: "course_member_department_en"
        case .be: "course_member_department_be"
        case .pa: "course_member_department_pa"
        case .ci: "course_member_department_ci"
        case .ic: "course_member_department_ic"
        case .hc: "course_member_department_hc"
        case .ce: "course_member_department_ce"
        case .ec: "course_member_department_ec"
        case .mb: "course_member_department_mb"
        case .gd: "course_member_department_gd"
        case .si: "course_member_department_si"
        case .ai: "course_member_department_ai"
        case .es: "course_member_department_es"
        case .`as`: "course_member_department_as"
        }
    }

    var shortName: String {
        switch self {
        case .im: String(localized: "course_member_department_im_short")
        case .et: String(localized: "course_member_department_et_short")
        case .me: String(localized: "course_member_department_me_short")
        case .tx: String(localized: "course_member_department_tx_short")
        case .ct: String(localized: "course_member_department_ct_short")
        case .ch: String(localized: "course_member_department_ch_short")
        case .ee: String(localized: "course_member_department_ee_short")
        case .ba: String(localized: "course_member_department_ba_short")
        case .mi: String(localized: "course_member_department_mi_short")
        case .dt: String(localized: "course_member_department_dt_short")
        case .ve: String(localized: "course_member_department_ve_short")
        case .ac: String(localized: "course_member_department_ac_short")
        case .ad: String(localized: "course_member_department_ad_short")
        case .cs: String(localized: "course_member_department_cs_short")
        case .mg: String(localized: "course_member_department_mg_short")
        case .fl: String(localized: "course_member_department_fl_short")
        case .fn: String(localized: "course_member_department_fn_short")
        case .eo: String(localized: "course_member_department_eo_short")
        case .tm: String(localized: "course_member_department_tm_short")
        case .ma: String(localized: "course_member_department_ma_short")
        case .en: String(localized: "course_member_department_en_short")
        case .be: String(localized: "course_member_department_be_short")
        case .pa: String(localized: "course_member_department_pa_short")
        case .ci: String(localized: "course_member_department_ci_short")
        case .ic: String(localized: "course_member_department_ic_short")
        case .hc: String(localized: "course_member_department_hc_short")
        case .ce: String(localized: "course_member_department_ce_short")
        case .ec: String(localized: "course_member_department_ec_short")
        case .mb: String(localized: "course_member_department_mb_short")
        case .gd: String(localized: "course_member_department_gd_short")
        case .si: String(localized: "course_member_department_si_short")
        case .ai: String(localized: "course_member_department_ai_short")
        case .es: String(localized: "course_member_department_es_short")
        case .`as`: String(localized: "course_member_department_as_short")
        }
    }
}
