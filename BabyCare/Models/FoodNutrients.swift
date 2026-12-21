import Foundation

// MARK: - 재료 영양표 (2026-12-21 시안 V3)
// 100g(날것)당 열량 kcal · 단백질 g · 철 mg.
// 출처: 국가표준식품성분 DB 10.4(2026, 농촌진흥청 국립식량과학원, 공공누리 제1유형 — 출처를 밝히면 상업 이용 가능), 2026-12-21 옮김.
// 식품 코드: 쌀=멥쌀 백미 생것 A008000A030a · 소고기=한우(1등급) 안심 생것 I027006D200a · 닭고기=가슴 생것 I008000D020a ·
// 대구=생것 K0440000000a · 달걀=생것 J0030000000a · 두부 D0150000009a · 애호박 F1980050000a · 브로콜리 F0920000000a ·
// 시금치 F1150000000a · 단호박 F1980040000a · 고구마 B0060000000a · 감자=수미 B0010140000a · 당근 F041000B090a ·
// 사과 H0500000000a · 바나나 H0370000000a.
// ⛔ 값을 어림하거나 고치지 말 것 — 바꾸려면 출처에서 다시 옮기고 날짜와 코드를 함께 고친다.

struct FoodNutrients: Equatable, Sendable {
    let kcal: Double
    let protein: Double
    let iron: Double

    static let source = "국가표준식품성분 DB 10.4(농촌진흥청 국립식량과학원, 2026)"

    static let table: [String: FoodNutrients] = [
        "쌀": FoodNutrients(kcal: 366, protein: 6.81, iron: 0.24),
        "소고기": FoodNutrients(kcal: 205, protein: 19.17, iron: 2.78),
        "닭고기": FoodNutrients(kcal: 106, protein: 22.97, iron: 0.28),
        "대구": FoodNutrients(kcal: 86, protein: 19.5, iron: 0.4),
        "달걀": FoodNutrients(kcal: 140, protein: 12.86, iron: 1.9),
        "두부": FoodNutrients(kcal: 97, protein: 9.62, iron: 1.54),
        "애호박": FoodNutrients(kcal: 22, protein: 1.07, iron: 0.23),
        "브로콜리": FoodNutrients(kcal: 32, protein: 3.08, iron: 0.8),
        "시금치": FoodNutrients(kcal: 29, protein: 3.35, iron: 2.49),
        "단호박": FoodNutrients(kcal: 57, protein: 1.19, iron: 0.36),
        "고구마": FoodNutrients(kcal: 147, protein: 1.09, iron: 0.48),
        "감자": FoodNutrients(kcal: 70, protein: 1.93, iron: 0.4),
        "당근": FoodNutrients(kcal: 31, protein: 1.02, iron: 0.28),
        "사과": FoodNutrients(kcal: 52, protein: 0.26, iron: 0.11),
        "바나나": FoodNutrients(kcal: 77, protein: 1.11, iron: 0.25)
    ]

    /// 만든 이유식 창의 재료 고르기 칸 — 표에 있는 재료만 둔다.
    static let groups: [(name: String, foods: [String])] = [
        ("곡류", ["쌀"]),
        ("고기, 생선", ["소고기", "닭고기", "대구"]),
        ("달걀, 두부", ["달걀", "두부"]),
        ("채소", ["애호박", "브로콜리", "시금치", "단호박", "고구마", "감자", "당근"]),
        ("과일", ["사과", "바나나"])
    ]

    /// 같은 재료의 다른 이름 — 식품 안전 · 「처음」 · 영양이 한 재료로 본다.
    private static let sameNames: [String: String] = ["계란": "달걀", "쇠고기": "소고기"]

    static func canonicalName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return sameNames[trimmed] ?? trimmed
    }

    static func per100g(_ name: String) -> FoodNutrients? { table[canonicalName(name)] }
}

/// 먹은 영양의 합 — 철분은 어느 재료에서 왔는지도 든다.
struct NutrientTotal: Equatable, Sendable {
    var kcal: Double = 0
    var protein: Double = 0
    var iron: Double = 0
    var ironBySource: [String: Double] = [:]

    static let zero = NutrientTotal()

    static func + (lhs: NutrientTotal, rhs: NutrientTotal) -> NutrientTotal {
        NutrientTotal(kcal: lhs.kcal + rhs.kcal, protein: lhs.protein + rhs.protein, iron: lhs.iron + rhs.iron,
                      ironBySource: lhs.ironBySource.merging(rhs.ironBySource, uniquingKeysWith: +))
    }

    /// 철분이 많이 온 재료부터.
    func topIronSources(_ count: Int = 3) -> [(name: String, iron: Double)] {
        ironBySource.filter { $0.value > 0 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(count)
            .map { (name: $0.key, iron: $0.value) }
    }
}

/// 화면에 쓰는 영양 숫자 — 0.1 아래는 소수 둘째 자리까지.
enum NutrientText {
    static func number(_ value: Double) -> String {
        if value <= 0 { return "0" }
        return value < 0.1 ? String(format: "%.2f", value) : String(format: "%.1f", value)
    }

    static func iron(_ mg: Double) -> String {
        if mg <= 0 { return "0mg" }
        return mg < 0.005 ? "0.01mg 미만" : number(mg) + "mg"
    }

    static func grams(_ g: Double) -> String {
        g < 10 ? String(format: "%g", (g * 10).rounded() / 10) + "g" : "\(Int(g.rounded()))g"
    }
}

/// 하루 권장섭취량 한 줄 — 2025 한국인 영양소 섭취기준(보건복지부, 공공누리 제2유형 「출처표시, 상업적 이용 금지」 · 2026-12-21 옮김).
/// 6~11개월: 철 6mg · 단백질 15g · 에너지 필요추정량 600kcal / 1~2세: 6mg · 20g · 900kcal.
/// 6개월 전 · 3세부터는 이 창이 다루지 않아 띄우지 않는다. ⛔ 부족 · 충분 같은 판단 글은 쓰지 않는다(safety.md).
enum NutrientReference {
    static func text(ageInMonths months: Int) -> String? {
        let (who, protein, kcal): (String, Int, Int)
        switch months {
        case 6...11: (who, protein, kcal) = ("6~11개월 아기", 15, 600)
        case 12...35: (who, protein, kcal) = ("1~2세 아이", 20, 900)
        default: return nil
        }
        return "참고로 2025 한국인 영양소 섭취기준(보건복지부)에서 \(who)의 하루 권장섭취량은 철분 6mg, 단백질 \(protein)g이고, "
            + "에너지 필요추정량은 \(kcal)kcal입니다. 모유와 분유로 먹는 양까지 더한 하루 양입니다."
    }

    /// 영양 숫자 아래의 면책 — 「의학 데이터: 면책 문구 필수」.
    static let disclaimer = "넣은 재료의 날것 무게와 \(FoodNutrients.source)로 어림한 값입니다. "
        + "분유와 모유의 영양은 넣지 않았습니다. 아기 영양이 걱정되면 소아청소년과 의사와 상의하세요."
}
