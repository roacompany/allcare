import Foundation

// MARK: - 이유식 · 간식 (2026-12-21 시안 V3)
// 끼니 창은 지난 끼니에서 「최근 먹인 것」 · 만든 이유식 · 넣었던 재료 · 처음 먹은 재료를 꺼낸다.

@MainActor
extension ActivityViewModel {
    /// 받아 두는 끼니 수 — 하루 세 끼 · 간식 둘이면 1년 반쯤이다.
    nonisolated static let foodHistoryLimit = 2_000

    /// 지난 끼니 — 처음부터 받은 것 + 오늘 · 최근 7일 · 고른 날(받기 전이어도 보이는 것은 쓴다). 같은 기록은 한 번.
    var mealHistory: MealHistory {
        MealHistory(records: foodRecords + todayActivities + recentWeekActivities + knownRecords)
    }

    /// 끼니 창이 열릴 때 — 이 아기의 이유식 · 간식 기록을 처음부터 한 번 받는다.
    func loadFoodHistory(userId: String, babyId: String) async {
        guard shownBaby?.id == babyId, !isLoadingFoodHistory,
              !(isFoodHistoryKnown && foodRecordsBabyId == babyId) else { return }
        isLoadingFoodHistory = true
        foodHistoryChanges = RecordChanges()
        defer { if shownBaby?.id == babyId { isLoadingFoodHistory = false } }
        do {
            let answer = try await firestoreService.fetchFoodRecords(userId: userId, babyId: babyId,
                                                                     limit: Self.foodHistoryLimit)
            guard shownBaby?.id == babyId else { return }   // 늦은 답 — 그사이 다른 아기를 골랐다
            // 망이 없어 이 휴대폰에 받아 둔 것만 왔다 — 받은 것은 보이되 「처음」은 적지 않고, 다음에 창이 열릴 때 다시 묻는다
            guard answer.isComplete || !answer.records.isEmpty else { return }
            foodRecords = foodHistoryChanges.applied(to: answer.records) { $0.type.category == .solid }
            foodRecordsBabyId = babyId
            isFoodHistoryKnown = answer.isComplete
        } catch {
            logSilent("이유식 기록을 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
        }
    }

    /// 이 끼니에 처음 먹은 재료 — 지난 기록을 다 받았을 때만(모르면 nil · 「처음」이 틀리게 붙지 않게).
    func newFoods(in type: Activity.ActivityType, input: RecordFormInput, at date: Date, editing: String?) -> [String]? {
        newFoods(of: MealFields(input: input), type: type, at: date, editing: editing)
    }

    func newFoods(of fields: MealFields, type: Activity.ActivityType, at date: Date, editing: String?) -> [String]? {
        guard type.category == .solid, isFoodHistoryKnown, foodRecordsBabyId == shownBaby?.id else { return nil }
        let names = fields.foods(for: type)
        guard !names.isEmpty else { return nil }
        return mealHistory.newFoods(in: names, before: date, excluding: editing)
    }

    /// 끼니 창이 고른 것을 칸에 넣는다 — 바뀐 칸만(같은 값이면 `enter` 가 넘긴다).
    func enterMeal(_ fields: MealFields) {
        form.enter(\.foodServings, fields.servings)
        form.enter(\.foodEatenShare, fields.share)
        form.enter(\.foodReaction, fields.appetite)
        form.enter(\.foodAllergy, fields.allergy)
        form.enter(\.foodAllergyIngredients, fields.allergyIngredients)
        form.enter(\.foodName, fields.foodName)
        form.enter(\.foodAmount, fields.foodAmount)
    }

    var mealFields: MealFields { MealFields(input: form.input) }
}
