import Foundation

// MARK: - 끼니 셈 (2026-12-21 시안 V3)
// 차린 것(만든 이유식 몇 통) × 먹은 몫 = 재료마다 먹은 g → 영양.
// 먹은 g(1통에 담은 양 × 통 × 먹은 몫)은 하루 섭취량에 분유와 함께 더한다(`IntakeTotal`).

enum MealMath {
    /// 차린 것에 든 재료마다 g — 여러 통에 같은 재료가 있으면 합친다. 무게를 모르는 재료는 nil.
    static func served(_ servings: [FoodServing]) -> [FoodIngredient] {
        var order: [String] = []
        var names: [String: String] = [:]
        var grams: [String: Double?] = [:]
        for serving in servings {
            for item in serving.batch.perPortion {
                let key = FoodNutrients.canonicalName(item.name)
                let value = item.grams.map { $0 * Double(serving.count) }
                if let current = grams[key] {
                    grams[key] = current.flatMap { lhs in value.map { lhs + $0 } }
                } else {
                    order.append(key)
                    names[key] = item.name
                    grams[key] = value
                }
            }
        }
        return order.map { FoodIngredient(name: names[$0] ?? $0, grams: grams[$0] ?? nil) }
    }

    /// 먹은 재료마다 g — 먹은 몫을 모르면 g 도 모른다.
    static func eaten(_ servings: [FoodServing], share: Double?) -> [FoodIngredient] {
        served(servings).map { item in
            FoodIngredient(name: item.name, grams: share.flatMap { s in item.grams.map { $0 * s } })
        }
    }

    /// 재료의 영양 합 — 표에 없거나 무게를 모르는 재료는 뺀다.
    static func nutrients(_ ingredients: [FoodIngredient]) -> NutrientTotal {
        var total = NutrientTotal.zero
        for item in ingredients {
            guard let grams = item.grams, let per = FoodNutrients.per100g(item.name) else { continue }
            let name = FoodNutrients.canonicalName(item.name)
            total.kcal += grams * per.kcal / 100
            total.protein += grams * per.protein / 100
            total.iron += grams * per.iron / 100
            total.ironBySource[name, default: 0] += grams * per.iron / 100
        }
        return total
    }

    /// 차린 무게(1통에 담은 양 × 통) — 담은 양을 아는 것만 더한다. 하나도 모르면 nil.
    static func servedGrams(_ servings: [FoodServing]) -> Double? {
        let known = servings.compactMap { s in s.batch.portionGrams.map { $0 * Double(s.count) } }
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    /// 먹은 무게(g, 반올림) — 섭취량에 더한다.
    static func eatenGrams(_ servings: [FoodServing], share: Double?) -> Double? {
        guard let share, let served = servedGrams(servings) else { return nil }
        return (served * share).rounded()
    }
}

extension Activity {
    /// 먹은 재료와 g — 차린 것이 없으면 빈 목록.
    var eatenIngredients: [FoodIngredient] {
        MealMath.eaten(foodServings ?? [], share: foodEatenShare)
    }

    /// 이번 끼니 영양 — 차린 것과 먹은 몫을 알 때만.
    var mealNutrients: NutrientTotal? {
        guard let servings = foodServings, !servings.isEmpty, foodEatenShare != nil else { return nil }
        return MealMath.nutrients(eatenIngredients)
    }

    /// 먹은 이유식 g — 차린 것이 있으면 앱이 센 값, 옛 기록은 적힌 「50g」을 읽는다(「3숟가락」은 무게가 아니다).
    var solidEatenGrams: Double? {
        guard type == .feedingSolid else { return nil }
        if let servings = foodServings, !servings.isEmpty {
            return MealMath.eatenGrams(servings, share: foodEatenShare)
        }
        return foodAmount.flatMap(Self.grams(in:))
    }

    /// 「50g」 · 「80 g」 → 50 · 80. 무게 글이 아니면 nil.
    static func grams(in text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasSuffix("g") else { return nil }
        let number = trimmed.dropLast().trimmingCharacters(in: .whitespaces)
        guard let value = Double(number), value > 0 else { return nil }
        return value
    }

    /// 기록에 적힌 반응 — 알레르기와 먹은 모습을 따로 본다(둘 다 고를 수 있다).
    var foodAllergyFlag: Bool { foodReaction == .allergy }
    var foodEatingReaction: FoodReaction? { foodReaction == .allergy ? foodAppetite : foodReaction }
}

// MARK: - 끼니 창이 고르는 것 한 벌

/// 새 끼니(기록 창의 칸)와 고치기가 같은 화면을 쓴다 — 화면은 이것만 읽고 쓴다.
struct MealFields: Equatable {
    var servings: [FoodServing] = []
    var share: Double?
    /// 먹은 모습(잘 먹음 · 보통 · 안 먹음).
    var appetite: Activity.FoodReaction?
    var allergy = false
    /// nil 은 아직 안 고름, 빈 배열은 「모르겠어요」.
    var allergyIngredients: [String]?
    /// 간식 이름 · 옛 이유식 이름(「, 」로 잇는다).
    var foodName = ""
    /// 간식 양 · 옛 이유식 양.
    var foodAmount = ""

    init() {}

    init(input: RecordFormInput) {
        servings = input.foodServings
        share = input.foodEatenShare
        appetite = input.foodReaction == .allergy ? nil : input.foodReaction
        allergy = input.foodAllergy || input.foodReaction == .allergy
        allergyIngredients = input.foodAllergyIngredients
        foodName = input.foodName
        foodAmount = input.foodAmount
    }

    init(draft: ActivityDraft) {
        servings = draft.foodServings
        share = draft.foodEatenShare
        appetite = draft.foodReaction == .allergy ? nil : draft.foodReaction
        allergy = draft.foodAllergy || draft.foodReaction == .allergy
        allergyIngredients = draft.foodAllergyIngredients
        foodName = draft.foodName
        foodAmount = draft.foodAmount
    }

    /// 적힌 기록 — 앱이 만든 이름 · g 글은 칸에 넣지 않는다(고른 것을 다 빼면 「시각만」이 된다).
    init(record: Activity) {
        servings = record.foodServings ?? []
        share = record.foodEatenShare
        appetite = record.foodEatingReaction
        allergy = record.foodAllergyFlag
        allergyIngredients = record.foodAllergyFlag ? record.foodAllergyIngredients : nil
        if servings.isEmpty {
            foodName = record.foodName ?? ""
            foodAmount = record.foodAmount ?? ""
        }
    }

    /// 먹은 것 — 이유식은 차린 재료, 간식 · 옛 기록은 적힌 이름.
    func foods(for type: Activity.ActivityType) -> [String] {
        type == .feedingSolid && !servings.isEmpty ? MealMath.served(servings).map(\.name) : MealHistory.foods(in: foodName)
    }

    /// 고른 알레르기 재료 — 지금 먹은 것에 든 것만(재료를 바꾸면 앞서 고른 것이 숨은 채 남지 않게 · 검토 2026-12-21).
    /// 고른 것이 다 빠지면 아직 안 고른 것(nil), 「모르겠어요」(빈 배열)는 그대로.
    func chosenAllergy(for type: Activity.ActivityType) -> [String]? {
        guard let chosen = allergyIngredients, !chosen.isEmpty else { return allergyIngredients }
        let kept = eatenOnly(chosen, for: type)
        return kept.isEmpty ? nil : kept
    }

    /// 고친 끼니의 「처음」 — 지난 기록을 모를 때, 앞서 붙인 것 중 지금도 먹은 것만. 남는 것이 없으면 nil.
    func keptNewFoods(_ old: [String]?, for type: Activity.ActivityType) -> [String]? {
        let kept = eatenOnly(old ?? [], for: type)
        return kept.isEmpty ? nil : kept
    }

    private func eatenOnly(_ names: [String], for type: Activity.ActivityType) -> [String] {
        let eaten = Set(foods(for: type).map(MealHistory.foodKey))
        return names.filter { eaten.contains(MealHistory.foodKey($0)) }
    }

    /// 아무것도 안 골랐다 — 「시각만 저장」.
    var isEmpty: Bool {
        servings.isEmpty && share == nil && appetite == nil && !allergy && foodName.isEmpty && foodAmount.isEmpty
    }

    /// 기록에 적는다 — 알레르기면 `foodReaction` 을 `.allergy` 로 적어 옛 판도 알레르기로 본다(먹은 모습은 `foodAppetite`).
    func write(into a: inout Activity, newFoods: [String]?) {
        if a.type == .feedingSolid, !servings.isEmpty {
            a.foodServings = servings
            a.foodEatenShare = share
            // 옛 판 · 식품 안전 · 내보내기가 읽는 글 — 셈은 `foodServings` 로만 한다
            a.foodName = MealMath.served(servings).map(\.name).joined(separator: ", ")
            a.foodAmount = MealMath.eatenGrams(servings, share: share).map { "\(Int($0))g" }
        } else {
            a.foodServings = nil
            a.foodEatenShare = nil
            a.foodName = foodName.isEmpty ? nil : foodName
            a.foodAmount = foodAmount.isEmpty ? nil : foodAmount
        }
        a.foodReaction = allergy ? .allergy : appetite
        a.foodAppetite = allergy ? appetite : nil
        a.foodAllergyIngredients = allergy ? (chosenAllergy(for: a.type) ?? []) : nil
        a.foodNewIngredients = newFoods.flatMap { $0.isEmpty ? nil : $0 }
    }
}

// MARK: - 끼니 글 — 창 · 기록 줄 · 저장 막대가 같은 말을 쓴다

enum MealText {
    /// 「1통 80g에 쌀 10g, 소고기 8g, 애호박 6g」 — 담은 양을 모르면 「1통에 …」.
    static func portionLine(_ batch: FoodBatch) -> String {
        let head = "1\(batch.unit.label)" + (batch.portionGrams.map { " \(Int($0))g" } ?? "") + "에 "
        return head + ingredientsLine(batch.perPortion)
    }

    /// 「쌀 10g, 소고기 8g」 — 무게를 모르는 재료는 이름만.
    static func ingredientsLine(_ items: [FoodIngredient]) -> String {
        items.map { item in item.grams.map { "\(item.name) \(NutrientText.grams($0))" } ?? item.name }
            .joined(separator: ", ")
    }

    /// 「소고기애호박죽 1통」 · 「소고기애호박죽 1통, 단호박 큐브 2개」.
    static func servingsLine(_ servings: [FoodServing]) -> String {
        servings.map { "\($0.batch.name) \($0.count)\($0.batch.unit.label)" }.joined(separator: ", ")
    }

    /// 기록 줄 — 「소고기애호박죽 1통, 다 먹음 80g」. 고른 것이 없으면 nil.
    static func mealLine(_ servings: [FoodServing], share: Double?) -> String? {
        guard !servings.isEmpty else { return nil }
        var line = servingsLine(servings)
        if let share {
            line += ", " + MealShare.rowText(share)
            if let grams = MealMath.eatenGrams(servings, share: share) { line += " \(Int(grams))g" }
        }
        return line
    }

    /// 「오늘 점심」 · 「어제 저녁」 · 「18일」.
    static func whenLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let part = hour < 12 ? "아침" : (hour < 15 ? "점심" : "저녁")
        if calendar.isDate(date, inSameDayAs: now) { return "오늘 \(part)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "어제 \(part)"
        }
        return "\(calendar.component(.day, from: date))일"
    }

    /// 만든 날 — 「오늘」 · 「어제」 · 「18일」.
    static func dayLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "오늘" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "어제"
        }
        return "\(calendar.component(.day, from: date))일"
    }

    /// 만든 것 목록 한 줄 — 「어제 5통 만듦, 1통 80g에 철분 0.26mg」.
    static func batchLine(_ batch: FoodBatch, now: Date = Date()) -> String {
        let iron = MealMath.nutrients(batch.perPortion).iron
        let weight = batch.portionGrams.map { " \(Int($0))g" } ?? ""
        return "\(dayLabel(batch.madeAt, now: now)) \(batch.portions)\(batch.unit.label) 만듦, 1\(batch.unit.label)\(weight)에 철분 \(NutrientText.iron(iron))"
    }

    /// 이번 끼니 영양 — 「이번 끼니 80g, 철분 0.26mg, 단백질 2.3g, 54kcal」.
    static func mealNutrientsLine(_ servings: [FoodServing], share: Double) -> String {
        let n = MealMath.nutrients(MealMath.eaten(servings, share: share))
        let grams = MealMath.eatenGrams(servings, share: share).map { " \(Int($0))g," } ?? ""
        return "이번 끼니\(grams) 철분 \(NutrientText.iron(n.iron)), 단백질 \(NutrientText.number(n.protein))g, \(Int(n.kcal.rounded()))kcal"
    }

    /// 저장 막대의 한 줄.
    static func saveLine(_ fields: MealFields, kind: Activity.ActivityType) -> String {
        if fields.isEmpty { return "고른 것이 없으면 먹인 시각만 남습니다" }
        if kind == .feedingSnack || (!fields.foodName.isEmpty && fields.servings.isEmpty) {
            let text = [fields.foodName, fields.foodAmount].filter { !$0.isEmpty }.joined(separator: " ")
            if !text.isEmpty { return text }
        }
        if fields.servings.isEmpty { return "먹인 것을 고르면 영양이 셈해집니다" }
        guard let share = fields.share else { return "먹은 양을 고르면 영양이 셈해집니다" }
        return mealNutrientsLine(fields.servings, share: share)
    }
}

// MARK: - 하루 영양 · 기록 줄

extension MealMath {
    /// 그 기록들의 이유식 영양 합 — 차린 것과 먹은 몫을 아는 끼니만(간식 · 「시각만」은 영양을 모른다).
    static func dayNutrients(_ records: [Activity]) -> (meals: Int, total: NutrientTotal) {
        let known = records.compactMap(\.mealNutrients)
        return (known.count, known.reduce(.zero, +))
    }
}

extension MealText {
    /// 기록 줄 첫 줄 — 「소고기애호박죽 1통, 다 먹음 80g」 · 「바나나 반 개」 · 「먹인 시각만 적음」.
    static func rowLine(_ record: Activity) -> String {
        if let line = mealLine(record.foodServings ?? [], share: record.foodEatenShare) { return line }
        let text = [record.foodName, record.foodAmount].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? "먹인 시각만 적음" : text
    }

    /// 기록 줄 둘째 줄 — 먹은 재료와 g(먹은 몫을 알 때만).
    static func rowIngredients(_ record: Activity) -> String? {
        guard record.mealNutrients != nil else { return nil }
        let line = ingredientsLine(record.eatenIngredients)
        return line.isEmpty ? nil : line
    }

    /// 기록 줄 표 — 「시금치 처음」 · 「잘 먹음」 · 「알레르기 반응: 달걀」.
    static func rowTags(_ record: Activity) -> [String] {
        var tags = (record.foodNewIngredients ?? []).map { "\($0) 처음" }
        if let appetite = record.foodEatingReaction { tags.append(appetite.displayName) }
        if record.foodAllergyFlag {
            let chosen = record.foodAllergyIngredients.flatMap { $0.isEmpty ? nil : $0 }
            tags.append("알레르기 반응: " + (chosen?.joined(separator: ", ") ?? "재료 모름"))
        }
        return tags
    }

    /// 빠진 것 — 누르면 고치기 창이 열린다(「먹은 것 적기」 · 「먹은 양 적기」 · 「반응 적기」).
    static func rowAsks(_ record: Activity) -> [String] {
        var asks: [String] = []
        let hasServings = !(record.foodServings ?? []).isEmpty
        if !hasServings, (record.foodName ?? "").isEmpty { asks.append("먹은 것 적기") }
        if record.type == .feedingSolid, hasServings, record.foodEatenShare == nil { asks.append("먹은 양 적기") }
        if record.foodEatingReaction == nil, !record.foodAllergyFlag { asks.append("반응 적기") }
        return asks
    }
}
