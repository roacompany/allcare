import Foundation

// MARK: - FoodSafetyService
// 이유식 · 간식 기록 + 알레르기 기록을 결합하여 식품별 안전 분류 및 히스토리를 제공합니다.
// 참고용 기록 기반 분류이며 의학적 진단이 아닙니다.
//
// 2026-12-21(시안 V3 · 점검표 20 · 27):
// - 같은 재료는 한 이름으로 센다(달걀 = 계란 · `FoodNutrients.canonicalName`).
// - 알레르기 반응은 **고른 재료만** 「먹이지 않기」, 같은 끼니에 같이 먹은 다른 재료는 「주의」.
//   고른 재료가 없으면(「모르겠어요」 · 옛 판 기록) 그 끼니의 재료 모두 「먹이지 않기」.
// - 먹은 모습(잘 먹음 · 보통 · 안 먹음)은 알레르기와 따로 읽는다(`foodEatingReaction`).

enum FoodSafetyService {

    // MARK: - Status Classification

    /// - forbidden: 알레르기 기록에 있거나, 알레르기 반응의 탓으로 고른 재료
    /// - caution: 안 먹은 적이 있거나, 알레르기 반응이 난 끼니에 같이 먹은 재료 · 기록이 3번 미만
    /// - safe: 3회 이상 먹었고 위 두 가지가 없는 재료
    static func classify(
        foodName: String,
        activities: [Activity],
        allergyRecords: [AllergyRecord]
    ) -> FoodSafetyStatus {
        let food = key(foodName)

        if allergyRecords.contains(where: { allergen($0, names: food) }) { return .forbidden }

        // 이 재료를 담은 기록 — 옛 판이 자유롭게 적은 이름(「소고기죽」)도 놓치지 않게 넓게 찾는다
        let related = activities.filter { record in
            isFoodRecord(record) && foods(of: record).contains { similar($0, food) }
        }
        if related.contains(where: { isAllergyCause(food, in: $0) }) { return .forbidden }

        guard !related.isEmpty else { return .caution }

        if related.contains(where: { $0.foodEatingReaction == .refused || $0.foodAllergyFlag }) { return .caution }

        let positiveTrials = related.filter {
            $0.foodEatingReaction == .good || $0.foodEatingReaction == .normal || $0.foodEatingReaction == nil
        }
        return positiveTrials.count >= 3 ? .safe : .caution
    }

    // MARK: - All Food Names

    /// 기록 + 알레르기 기록에서 고유 음식 이름 목록(같은 재료는 한 이름 · 「쌀, 소고기」는 둘로)
    static func allFoodNames(activities: [Activity], allergyRecords: [AllergyRecord]) -> [String] {
        var names = Set<String>()
        for record in activities where isFoodRecord(record) {
            foods(of: record).forEach { names.insert($0) }
        }
        for record in allergyRecords {
            MealHistory.foods(in: record.allergenName).forEach { names.insert(key($0)) }
        }
        return names.sorted()
    }

    // MARK: - FoodSafetyEntry List

    /// 전체 음식 이름에 대한 FoodSafetyEntry 배열 반환
    static func buildEntries(
        activities: [Activity],
        allergyRecords: [AllergyRecord]
    ) -> [FoodSafetyEntry] {
        let names = allFoodNames(activities: activities, allergyRecords: allergyRecords)

        return names.map { name in
            let relatedActivities = activitiesForFood(name: name, activities: activities)
            let status = classify(foodName: name, activities: activities, allergyRecords: allergyRecords)
            let reactionCount = relatedActivities.filter {
                isAllergyCause(name, in: $0) || $0.foodEatingReaction == .refused
            }.count
            let dates = relatedActivities.map(\.startTime).sorted()

            return FoodSafetyEntry(
                foodName: name,
                status: status,
                trialCount: relatedActivities.count,
                reactionCount: reactionCount,
                firstTriedDate: dates.first,
                lastTriedDate: dates.last
            )
        }
    }

    // MARK: - Food History

    /// 특정 식품의 시도 타임라인을 FoodHistoryEvent 배열로 반환
    static func buildHistory(
        foodName: String,
        activities: [Activity],
        allergyRecords: [AllergyRecord]
    ) -> [FoodHistoryEvent] {
        let food = key(foodName)
        var events: [FoodHistoryEvent] = []
        var consecutiveGoodCount = 0

        for activity in activitiesForFood(name: foodName, activities: activities).sorted(by: { $0.startTime < $1.startTime }) {
            let kind: FoodHistoryEventKind
            if isAllergyCause(food, in: activity) {
                kind = .reaction
                consecutiveGoodCount = 0
            } else if activity.foodAllergyFlag || activity.foodEatingReaction == .refused {
                kind = .tried   // 반응이 난 끼니에 같이 먹었거나 안 먹었다 — 「안전」 연속을 끊는다
                consecutiveGoodCount = 0
            } else {
                consecutiveGoodCount += 1
                kind = consecutiveGoodCount == 3 ? .safe : .tried   // 3회 연속 good/normal → safe 이벤트
            }
            events.append(FoodHistoryEvent(foodName: foodName, date: activity.startTime, kind: kind, note: activity.note))
        }

        for record in allergyRecords where allergen(record, names: food) {
            events.append(FoodHistoryEvent(foodName: foodName, date: record.date, kind: .reaction, note: record.note))
        }

        return events.sorted { $0.date < $1.date }
    }

    // MARK: - Private Helpers

    private static func key(_ name: String) -> String { MealHistory.foodKey(name) }

    private static func similar(_ a: String, _ b: String) -> Bool { MealHistory.isSameFood(a, b) }

    private static func isFoodRecord(_ record: Activity) -> Bool {
        record.type == .feedingSolid || record.type == .feedingSnack
    }

    /// 그 기록에서 먹은 음식 — 이유식은 차린 재료, 간식 · 옛 기록은 적힌 이름.
    private static func foods(of record: Activity) -> [String] {
        MealHistory.eatenFoodNames(of: record).map(key)
    }

    /// 알레르기 기록이 이 재료를 가리키나 — 「쌀, 소고기」 처럼 여럿을 적었으면 하나씩.
    private static func allergen(_ record: AllergyRecord, names food: String) -> Bool {
        MealHistory.foods(in: record.allergenName).contains { similar(key($0), food) }
    }

    /// 알레르기 반응의 탓으로 고른 재료인가 — 고른 것이 없으면(「모르겠어요」 · 옛 판) 그 끼니 모두.
    private static func isAllergyCause(_ food: String, in record: Activity) -> Bool {
        guard record.foodAllergyFlag else { return false }
        let food = key(food)
        guard let chosen = record.foodAllergyIngredients, !chosen.isEmpty else {
            return foods(of: record).contains { similar($0, food) }
        }
        return chosen.contains { similar(key($0), food) }
    }

    /// 이 재료를 먹은 기록 — 횟수 · 이력은 이름이 꼭 같은 것만 센다.
    private static func activitiesForFood(name: String, activities: [Activity]) -> [Activity] {
        let target = key(name)
        return activities.filter { isFoodRecord($0) && foods(of: $0).contains(target) }
    }
}
