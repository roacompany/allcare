import XCTest
@testable import BabyCare

/// 이유식 — 재료마다 g · 영양 · 하루 섭취량(2026-12-21 시안 V3). 순수 셈이라 화면 없이 잰다.
/// 날짜 · 이름은 가상이다(공개 저장소).
final class SolidFoodMathTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00 UTC 근처 · 가상

    private func batch(_ id: String, _ items: [(String, Double?)], portions: Int, grams: Double?,
                       madeDaysAgo: Double = 1) -> FoodBatch {
        let ingredients = items.map { FoodIngredient(name: $0.0, grams: $0.1) }
        return FoodBatch(id: id, name: FoodBatch.name(for: ingredients), ingredients: ingredients,
                         portions: portions, unit: FoodBatch.unit(for: ingredients), portionGrams: grams,
                         madeAt: day.addingTimeInterval(-madeDaysAgo * 86_400))
    }

    private var beefZucchini: FoodBatch {
        batch("b1", [("쌀", 50), ("소고기", 40), ("애호박", 30)], portions: 5, grams: 80)
    }
    private var beefCube: FoodBatch { batch("b4", [("소고기", 90)], portions: 8, grams: 15) }

    private func grams(_ list: [FoodIngredient]) -> [String: Double?] {
        Dictionary(uniqueKeysWithValues: list.map { ($0.name, $0.grams) })
    }

    // MARK: - 재료마다 g

    func testServed_mergesTheSameIngredientAcrossBatches() {
        let served = MealMath.served([FoodServing(batch: beefZucchini, count: 1), FoodServing(batch: beefCube, count: 1)])
        XCTAssertEqual(served.map(\.name), ["쌀", "소고기", "애호박"])   // 처음 나온 차례
        let g = grams(served)
        XCTAssertEqual(g["쌀"]!!, 10, accuracy: 0.0001)
        XCTAssertEqual(g["소고기"]!!, 8 + 11.25, accuracy: 0.0001)       // 40/5 + 90/8
        XCTAssertEqual(g["애호박"]!!, 6, accuracy: 0.0001)
    }

    func testEaten_scalesByShareAndKnowsNothingWithoutIt() {
        let servings = [FoodServing(batch: beefZucchini, count: 1)]
        let half = grams(MealMath.eaten(servings, share: 0.5))
        XCTAssertEqual(half["소고기"]!!, 4, accuracy: 0.0001)
        XCTAssertEqual(half["애호박"]!!, 3, accuracy: 0.0001)
        XCTAssertNil(grams(MealMath.eaten(servings, share: nil))["소고기"]!)   // 먹은 몫을 모르면 g 도 모른다
    }

    func testServed_unknownWeightStaysUnknown() {
        let noWeight = batch("b9", [("쌀", 50), ("시금치", nil)], portions: 5, grams: 80)
        let g = grams(MealMath.served([FoodServing(batch: noWeight, count: 1)]))
        XCTAssertEqual(g["쌀"]!!, 10, accuracy: 0.0001)
        XCTAssertNil(g["시금치"]!)
    }

    // MARK: - 영양 — 국가표준식품성분 DB 10.4 값 그대로

    func testNutrients_matchTheSourceTableByHand() {
        // 쌀 10g · 소고기 8g · 애호박 6g = 소고기애호박죽 1통(시안 대조 0.260mg / 2.28g / 54.3kcal)
        let n = MealMath.nutrients([FoodIngredient(name: "쌀", grams: 10), FoodIngredient(name: "소고기", grams: 8),
                                    FoodIngredient(name: "애호박", grams: 6)])
        XCTAssertEqual(n.iron, 0.024 + 0.2224 + 0.0138, accuracy: 0.00001)
        XCTAssertEqual(n.protein, 0.681 + 1.5336 + 0.0642, accuracy: 0.00001)
        XCTAssertEqual(n.kcal, 36.6 + 16.4 + 1.32, accuracy: 0.00001)
        XCTAssertEqual(n.topIronSources().map(\.name), ["소고기", "쌀", "애호박"])
    }

    func testNutrients_leaveOutIngredientsTheTableDoesNotHave() {
        let n = MealMath.nutrients([FoodIngredient(name: "비트", grams: 35), FoodIngredient(name: "쌀", grams: nil)])
        XCTAssertEqual(n, .zero)
    }

    func testSourceTable_holdsTheFifteenIngredientsAsCopied() {
        XCTAssertEqual(FoodNutrients.table.count, 15)
        XCTAssertEqual(FoodNutrients.per100g("소고기"), FoodNutrients(kcal: 205, protein: 19.17, iron: 2.78))
        XCTAssertEqual(FoodNutrients.per100g("시금치"), FoodNutrients(kcal: 29, protein: 3.35, iron: 2.49))
        XCTAssertEqual(FoodNutrients.per100g("바나나"), FoodNutrients(kcal: 77, protein: 1.11, iron: 0.25))
        // 고르는 단추에 있는 재료는 모두 표에 있다
        XCTAssertEqual(Set(FoodNutrients.groups.flatMap(\.foods)), Set(FoodNutrients.table.keys))
    }

    func testSameIngredient_isOneNameEverywhere() {
        XCTAssertEqual(FoodNutrients.canonicalName(" 계란 "), "달걀")
        XCTAssertEqual(FoodNutrients.canonicalName("쇠고기"), "소고기")
        XCTAssertEqual(FoodNutrients.per100g("계란"), FoodNutrients.per100g("달걀"))
        XCTAssertEqual(FoodNutrients.canonicalName("비트"), "비트")
    }

    // MARK: - 먹은 g — 섭취량에 더하는 것

    func testEatenGrams_isPortionWeightTimesCountTimesShare() {
        XCTAssertEqual(MealMath.eatenGrams([FoodServing(batch: beefZucchini, count: 1)], share: 1), 80)
        XCTAssertEqual(MealMath.eatenGrams([FoodServing(batch: beefZucchini, count: 1)], share: 0.5), 40)
        // (80 + 15×2) × 0.75 = 82.5 → 83
        XCTAssertEqual(MealMath.eatenGrams([FoodServing(batch: beefZucchini, count: 1),
                                            FoodServing(batch: beefCube, count: 2)], share: 0.75), 83)
        XCTAssertNil(MealMath.eatenGrams([FoodServing(batch: beefZucchini, count: 1)], share: nil))
        let noWeight = batch("b9", [("쌀", 50)], portions: 5, grams: nil)
        XCTAssertNil(MealMath.eatenGrams([FoodServing(batch: noWeight, count: 1)], share: 1))
    }

    func testBatchNameAndUnit_followTheIngredients() {
        func f(_ names: [String]) -> [FoodIngredient] { names.map { FoodIngredient(name: $0, grams: nil) } }
        XCTAssertEqual(FoodBatch.name(for: f(["쌀", "소고기", "애호박"])), "소고기애호박죽")
        XCTAssertEqual(FoodBatch.name(for: f(["쌀"])), "쌀죽")
        XCTAssertEqual(FoodBatch.name(for: f(["소고기"])), "소고기 큐브")
        XCTAssertEqual(FoodBatch.unit(for: f(["쌀", "시금치"])), .tub)
        XCTAssertEqual(FoodBatch.unit(for: f(["단호박"])), .cube)
        XCTAssertEqual(FoodPortionUnit.tub.label, "통")
        XCTAssertEqual(FoodPortionUnit.cube.label, "개")
    }

    /// 나중 판이 더한 단위 — 이 판에서 그 끼니 기록이 통째로 빠지지 않고 「통」으로 읽힌다.
    func testUnknownPortionUnit_fromALaterVersion_keepsTheMeal() throws {
        let json = #"{"babyId":"baby","type":"feeding_solid","startTime":0,"createdAt":0,"id":"m1","#
            + #""foodServings":[{"count":1,"batch":{"id":"b1","name":"소고기 큐브","ingredients":[{"name":"소고기","grams":30}],"#
            + #""portions":3,"unit":"spoon","madeAt":0}}]}"#
        let meal = try JSONDecoder().decode(Activity.self, from: Data(json.utf8))
        XCTAssertEqual(meal.foodServings?.first?.batch.unit, .tub)
        XCTAssertEqual(meal.foodServings?.first?.batch.ingredients, [FoodIngredient(name: "소고기", grams: 30)])
    }

    // MARK: - 하루 섭취량 — 분유 ml + 모유(병) ml + 이유식 g (PO 2026-11-16 「합쳐야지」)

    private func record(_ type: Activity.ActivityType, minutesAfter m: Double, amount: Double? = nil,
                        content: Activity.FeedingContent? = nil) -> Activity {
        Activity(babyId: "baby", type: type, startTime: day.addingTimeInterval(m * 60), amount: amount,
                 feedingContent: content)
    }

    private func meal(_ servings: [FoodServing], share: Double?, minutesAfter m: Double = 60) -> Activity {
        var a = record(.feedingSolid, minutesAfter: m)
        a.foodServings = servings
        a.foodEatenShare = share
        return a
    }

    func testIntake_addsFormulaBreastMilkBottleAndSolidGrams() {
        var breast = record(.feedingBreast, minutesAfter: 0)
        breast.duration = 17 * 60
        let records = [
            record(.feedingBottle, minutesAfter: 30, amount: 160, content: .formula),
            record(.feedingBottle, minutesAfter: 90, amount: 60, content: .breastMilk),
            meal([FoodServing(batch: beefZucchini, count: 1)], share: 1),
            breast,
            record(.feedingPumping, minutesAfter: 120, amount: 100),   // 짜낸 양 — 먹은 것이 아니다
            record(.feedingSnack, minutesAfter: 150)
        ]
        let total = IntakeTotal.of(records)
        XCTAssertEqual(total.formulaMl, 160)
        XCTAssertEqual(total.breastMilkMl, 60)
        XCTAssertEqual(total.solidGrams, 80)
        XCTAssertEqual(total.total, 300)
        XCTAssertEqual(total.partsText, "분유 160ml + 모유(병) 60ml + 이유식 80g")
        XCTAssertEqual(total.displayText, "300ml·g")
        XCTAssertEqual(IntakeTotal.of([record(.feedingBottle, minutesAfter: 0, amount: 150)]).displayText, "150ml")
    }

    func testIntake_readsGramsWrittenOnOldSolidRecords() {
        var old = record(.feedingSolid, minutesAfter: 0)
        old.foodAmount = "50g"
        var spoons = record(.feedingSolid, minutesAfter: 10)
        spoons.foodAmount = "3숟가락"   // 무게가 아니다 — 더하지 않는다
        let total = IntakeTotal.of([old, spoons, record(.feedingBottle, minutesAfter: 20, amount: 150)])
        XCTAssertEqual(total.solidGrams, 50)
        XCTAssertEqual(total.total, 200)
        XCTAssertEqual(total.partsText, "분유 150ml + 이유식 50g")
    }

    func testIntake_newRecordsAreNotCountedTwiceThroughTheirGramText() {
        var a = meal([FoodServing(batch: beefZucchini, count: 1)], share: 1)
        a.foodAmount = "80g"   // 옛 판이 읽으라고 함께 적는 글
        XCTAssertEqual(IntakeTotal.of([a]).solidGrams, 80)
    }

    func testIntake_countsAmountsOnlyOnTheDayTheyStarted() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: day)
        let lateBottle = Activity(babyId: "baby", type: .feedingBottle, startTime: today.addingTimeInterval(-10 * 60),
                                  endTime: today.addingTimeInterval(10 * 60), amount: 120)
        let morning = Activity(babyId: "baby", type: .feedingBottle, startTime: today.addingTimeInterval(8 * 3600), amount: 150)
        XCTAssertEqual(IntakeTotal.of([lateBottle, morning], startedOn: today).formulaMl, 150)
    }

    func testIntake_isEmptyWithoutAmounts() {
        XCTAssertEqual(IntakeTotal.of([]).total, 0)
        XCTAssertNil(IntakeTotal.of([]).partsText)
    }

    /// 이유식 · 간식에 ml 값이 들어 있어도 기록 줄에 「70ml」가 붙지 않는다 — 끼니의 양은 g 글로만 보인다.
    func testMealRows_neverShowMillilitres() {
        var solid = record(.feedingSolid, minutesAfter: 0, amount: 70)
        solid.foodName = "소고기미음"
        solid.foodAmount = "70"
        XCTAssertNil(solid.amountText)
        XCTAssertNil(record(.feedingSnack, minutesAfter: 0, amount: 30).amountText)
        XCTAssertEqual(MealText.rowLine(solid), "소고기미음 70")
        XCTAssertEqual(record(.feedingBottle, minutesAfter: 0, amount: 120).amountText, "120ml")
    }

    // MARK: - 알레르기 재료 · 「처음」 — 지금 먹은 것에 든 것만 (검토 2026-12-21)

    /// 재료를 바꾸면 앞서 고른 알레르기 재료가 숨은 채 남지 않는다. 고른 것이 다 빠지면 그 끼니의 재료 모두(「모르겠어요」와 같다).
    func testAllergyChoice_keepsOnlyFoodsStillInTheMeal() {
        let egg = batch("egg", [("달걀", 50)], portions: 5, grams: 10)
        var fields = MealFields()
        fields.servings = [FoodServing(batch: egg, count: 1)]
        fields.allergy = true
        fields.allergyIngredients = ["달걀"]
        fields.servings = [FoodServing(batch: beefZucchini, count: 1)]
        XCTAssertNil(fields.chosenAllergy(for: .feedingSolid), "보이지 않는 달걀이 남지 않는다")
        var meal = Activity(babyId: "b1", type: .feedingSolid, startTime: day)
        fields.write(into: &meal, newFoods: nil)
        XCTAssertEqual(meal.foodAllergyIngredients, [])

        fields.allergyIngredients = ["달걀", "소고기"]
        XCTAssertEqual(fields.chosenAllergy(for: .feedingSolid), ["소고기"])
        fields.allergyIngredients = []
        XCTAssertEqual(fields.chosenAllergy(for: .feedingSolid), [], "「모르겠어요」는 그대로")

        var snack = MealFields()
        snack.foodName = "딸기"
        snack.allergy = true
        snack.allergyIngredients = ["딸기"]
        snack.foodName = "바나나"
        XCTAssertNil(snack.chosenAllergy(for: .feedingSnack))
    }

    /// 고친 끼니의 「처음」 — 지난 기록을 모르면 앞서 붙인 것 중 지금도 먹은 것만 남긴다. 먹은 것을 다 빼면 없다.
    func testEditedMeal_withoutHistory_keepsOnlyFirstTimeTagsStillEaten() {
        var fields = MealFields()
        fields.servings = [FoodServing(batch: beefZucchini, count: 1)]
        XCTAssertEqual(fields.keptNewFoods(["시금치", "쌀"], for: .feedingSolid), ["쌀"])
        fields.servings = []
        XCTAssertNil(fields.keptNewFoods(["시금치"], for: .feedingSolid))
    }

    // MARK: - 수유 횟수에서 이유식이 빠진다 (결정 ④)

    func testSolidAndSnackAreTheirOwnKind_notFeeding() {
        XCTAssertEqual(Activity.ActivityType.feedingSolid.category, .solid)
        XCTAssertEqual(Activity.ActivityType.feedingSnack.category, .solid)
        XCTAssertEqual(Activity.ActivityType.feedingBreast.category, .feeding)
        XCTAssertEqual(Activity.ActivityType.feedingBottle.category, .feeding)
        XCTAssertEqual(Activity.ActivityCategory.solid.displayName, "이유식")
    }
}

/// 최근 끼니 · 만든 이유식 · 넣었던 재료 · 처음 먹은 재료 — 끼니 기록에서 꺼낸다.
final class MealHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func batch(_ id: String, _ names: [String], daysAgo: Double) -> FoodBatch {
        let items = names.map { FoodIngredient(name: $0, grams: 30) }
        return FoodBatch(id: id, name: FoodBatch.name(for: items), ingredients: items, portions: 5,
                         unit: FoodBatch.unit(for: items), portionGrams: 80, madeAt: now.addingTimeInterval(-daysAgo * 86_400))
    }

    private func meal(_ id: String, hoursAgo: Double, _ servings: [(FoodBatch, Int)], share: Double? = 1) -> Activity {
        var a = Activity(id: id, babyId: "baby", type: .feedingSolid, startTime: now.addingTimeInterval(-hoursAgo * 3600))
        a.foodServings = servings.map { FoodServing(batch: $0.0, count: $0.1) }
        a.foodEatenShare = share
        a.foodName = MealMath.served(a.foodServings ?? []).map(\.name).joined(separator: ", ")
        return a
    }

    private func snack(_ id: String, hoursAgo: Double, _ foods: String, amount: String?) -> Activity {
        var a = Activity(id: id, babyId: "baby", type: .feedingSnack, startTime: now.addingTimeInterval(-hoursAgo * 3600))
        a.foodName = foods
        a.foodAmount = amount
        return a
    }

    func testRecentMeals_areUniqueBySettingNewestFirst() {
        let rice = batch("r", ["쌀"], daysAgo: 6), beef = batch("c", ["소고기"], daysAgo: 6)
        let porridge = batch("p", ["쌀", "소고기", "애호박"], daysAgo: 1)
        let history = MealHistory(records: [
            meal("m1", hoursAgo: 30, [(rice, 1), (beef, 1)]),
            meal("m2", hoursAgo: 2, [(porridge, 1)]),
            meal("m3", hoursAgo: 6, [(beef, 1), (rice, 1)]),   // m1 과 같은 차림(차례만 다르다)
            meal("m4", hoursAgo: 4, [], share: nil)            // 시각만 적은 끼니 — 고를 것이 없다
        ])
        XCTAssertEqual(history.recentMeals().map(\.recordId), ["m2", "m3"])
    }

    func testBatches_newestFirstWithinThirtyDays_oncePerBatch() {
        let old = batch("old", ["쌀"], daysAgo: 40)
        let cube = batch("cube", ["단호박"], daysAgo: 6)
        let fresh = batch("fresh", ["쌀", "닭고기"], daysAgo: 1)
        let history = MealHistory(records: [
            meal("a", hoursAgo: 24 * 39, [(old, 1)]),
            meal("b", hoursAgo: 24 * 5, [(cube, 1)]),
            meal("c", hoursAgo: 3, [(fresh, 1), (cube, 1)]),
            meal("d", hoursAgo: 1, [(fresh, 1)])
        ])
        XCTAssertEqual(history.batches(now: now).map(\.id), ["fresh", "cube"])
    }

    func testUsedIngredients_includeTypedOnes_newestFirst() {
        let beet = batch("x", ["쌀", "비트"], daysAgo: 1)
        let old = batch("y", ["쌀", "감자"], daysAgo: 10)
        let history = MealHistory(records: [meal("a", hoursAgo: 240, [(old, 1)]), meal("b", hoursAgo: 2, [(beet, 1)])])
        XCTAssertEqual(history.usedIngredients, ["쌀", "비트", "감자"])
    }

    func testNewFoods_countOnlyRecordsBeforeThisMeal_andTheSameIngredientOnce() {
        var egg = snack("s", hoursAgo: 48, "계란", amount: nil)
        egg.foodName = "계란"
        let history = MealHistory(records: [
            meal("a", hoursAgo: 24, [(batch("p", ["쌀", "소고기"], daysAgo: 2), 1)]),
            egg,
            meal("later", hoursAgo: 1, [(batch("q", ["시금치"], daysAgo: 1), 1)])
        ])
        let at = now.addingTimeInterval(-5 * 3600)
        XCTAssertEqual(history.newFoods(in: ["쌀", "시금치", "달걀", "브로콜리"], before: at, excluding: nil),
                       ["시금치", "브로콜리"])   // 시금치는 이 끼니 뒤에 먹었다 · 달걀 = 계란
    }

    /// 옛 기록 이름에 든 재료는 처음이 아니다 — 「소고기미음」을 먹었으면 소고기는 처음이 아니다(식품 안전과 같은 잣대).
    func testNewFoods_anIngredientInsideAnOldDishNameWasTriedBefore() {
        var old = Activity(babyId: "baby", type: .feedingSolid, startTime: now.addingTimeInterval(-48 * 3600))
        old.foodName = "소고기미음"
        let history = MealHistory(records: [old])
        XCTAssertEqual(history.newFoods(in: ["쌀", "소고기", "애호박"], before: now, excluding: nil), ["쌀", "애호박"])
    }

    /// 고른 재료는 이름이 같을 때만 먹은 것이다 — 콩나물을 먹었어도 콩은 처음, 간식 배를 먹었어도 배추는 처음이다.
    /// 옛 이름 안에 들었어도 더 긴 재료 이름의 일부면 다른 음식이다(「감자죽」의 감).
    func testNewFoods_aShorterFoodInsideAnotherFoodsNameIsStillNew() {
        var oldPotato = Activity(babyId: "baby", type: .feedingSolid, startTime: now.addingTimeInterval(-72 * 3600))
        oldPotato.foodName = "감자죽"
        let history = MealHistory(records: [
            meal("a", hoursAgo: 24, [(batch("p", ["쌀", "콩나물"], daysAgo: 2), 1)]),
            snack("s", hoursAgo: 48, "배", amount: nil),
            oldPotato
        ])
        XCTAssertEqual(history.newFoods(in: ["콩", "배추", "감", "감자", "쌀"], before: now, excluding: nil),
                       ["콩", "배추", "감"])
    }

    /// 알레르기 표시는 놓치지 않게 넓게 본다 — 옛 판에 「소고기미음」으로 적은 반응은 「소고기」 칸에도 뜬다(식품 안전과 같다).
    func testAllergyMark_anOldDishNameReactionMarksItsIngredient() {
        var old = Activity(babyId: "baby", type: .feedingSolid, startTime: now.addingTimeInterval(-48 * 3600))
        old.foodName = "소고기미음"
        old.foodReaction = .allergy
        let names = MealHistory(records: [old]).allergyFoods
        XCTAssertTrue(MealHistory.isAllergyFood("소고기", among: names))
        XCTAssertTrue(MealHistory.isAllergyFood("소고기미음", among: names))
        XCTAssertFalse(MealHistory.isAllergyFood("쌀", among: names))
    }

    /// 망이 없어 이 휴대폰에 받아 둔 것만 왔으면 「처음」을 적지 않는다(빠진 옛 끼니가 있을 수 있다) — 받아 둔 것은 보인다.
    @MainActor
    func testFoodHistory_fromThisPhonesCacheOnly_isNotEnoughToSayFirstTime() async {
        let store = MockActivityFirestore()
        let beef = meal("old", hoursAgo: 24 * 21, [(batch("p", ["소고기"], daysAgo: 22), 1)])
        store.foodRecordsByBaby["baby"] = [beef]
        store.foodRecordsFromCache = ["baby"]
        let vm = ActivityViewModel(firestoreService: store)
        await vm.loadTodayActivities(userId: "owner-1", baby: Baby(id: "baby", name: "가상", birthDate: now, gender: .female)).value
        await vm.loadFoodHistory(userId: "owner-1", babyId: "baby")
        var fields = MealFields()
        fields.servings = [FoodServing(batch: batch("q", ["소고기"], daysAgo: 0), count: 1)]
        XCTAssertNil(vm.newFoods(of: fields, type: .feedingSolid, at: now, editing: nil), "모른다 — 「소고기 처음」을 적지 않는다")
        XCTAssertEqual(vm.mealHistory.recentMeals().map(\.recordId), ["old"], "받아 둔 끼니는 고를 수 있다")

        store.foodRecordsFromCache = []
        await vm.loadFoodHistory(userId: "owner-1", babyId: "baby")
        XCTAssertEqual(vm.newFoods(of: fields, type: .feedingSolid, at: now, editing: nil), [], "다시 물어 다 받으면 센다")
    }

    /// 지난 끼니를 받는 사이 고친 것이 서버에 거부되면, 받은 목록에 거부된 판을 얹지 않는다.
    @MainActor
    func testFoodHistory_doesNotReapplyAnEditTheServerRefused() async {
        let store = MockActivityFirestore()
        let served = meal("m", hoursAgo: 2, [(batch("p", ["쌀"], daysAgo: 1), 1)])
        store.foodRecordsByBaby["baby"] = [served]
        let vm = ActivityViewModel(firestoreService: store)
        await vm.loadTodayActivities(userId: "owner-1", baby: Baby(id: "baby", name: "가상", birthDate: now, gender: .female)).value
        let gate = AnswerGate()
        store.heldAnswers["baby"] = gate
        let loading = Task { await vm.loadFoodHistory(userId: "owner-1", babyId: "baby") }
        for _ in 0..<200 where !vm.isLoadingFoodHistory { await Task.yield() }
        XCTAssertTrue(vm.isLoadingFoodHistory, "받는 중이다")
        var edited = served
        edited.foodEatenShare = 0.25
        store.errorOnUpdate = NSError(domain: "test", code: 7)
        _ = await vm.updateActivity(edited, userId: "owner-1")
        gate.open()
        await loading.value
        XCTAssertEqual(vm.foodRecords.first { $0.id == "m" }?.foodEatenShare, 1, "거부된 「4분의 1」이 아니라 서버에 있는 그대로")
    }

    func testRecentSnacks_andEatenSnackFoods() {
        let history = MealHistory(records: [
            snack("a", hoursAgo: 30, "떡뻥, 치즈", amount: "1개"),
            snack("b", hoursAgo: 3, "바나나", amount: "반 개"),
            snack("c", hoursAgo: 50, "치즈, 떡뻥", amount: "1개")   // a 와 같은 간식
        ])
        XCTAssertEqual(history.recentSnacks().map(\.recordId), ["b", "a"])
        XCTAssertEqual(history.recentSnacks().first?.foods, ["바나나"])
        XCTAssertEqual(history.eatenSnacks, ["바나나", "떡뻥", "치즈"])
    }
}

/// 식품 안전 — 알레르기는 고른 재료만 「먹이지 않기」, 같이 먹은 재료는 「주의」(점검표 20) · 같은 재료는 한 이름 · 간식까지 전부(점검표 27).
final class FoodSafetyMealTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)   // 가상

    private func meal(_ foods: [String], allergy chosen: [String]?, daysAgo: Double = 1,
                      appetite: Activity.FoodReaction? = .good) -> Activity {
        let ingredients = foods.map { FoodIngredient(name: $0, grams: 10) }
        let batch = FoodBatch(id: UUID().uuidString, name: FoodBatch.name(for: ingredients), ingredients: ingredients,
                              portions: 1, unit: .tub, portionGrams: 30, madeAt: now.addingTimeInterval(-daysAgo * 86_400))
        var fields = MealFields()
        fields.servings = [FoodServing(batch: batch, count: 1)]
        fields.share = 1
        fields.appetite = appetite
        fields.allergy = chosen != nil
        fields.allergyIngredients = chosen
        var record = Activity(babyId: "b1", type: .feedingSolid, startTime: now.addingTimeInterval(-daysAgo * 86_400))
        fields.write(into: &record, newFoods: nil)
        return record
    }

    private func written(_ type: Activity.ActivityType, _ name: String, _ reaction: Activity.FoodReaction?, daysAgo: Double) -> Activity {
        var record = Activity(babyId: "b1", type: type, startTime: now.addingTimeInterval(-daysAgo * 86_400))
        record.foodName = name
        record.foodReaction = reaction
        return record
    }

    private func status(_ food: String, _ records: [Activity], allergies: [AllergyRecord] = []) -> FoodSafetyStatus {
        FoodSafetyService.classify(foodName: food, activities: records, allergyRecords: allergies)
    }

    func testAllergy_forbidsOnlyTheChosenIngredient_andCautionsTheRestOfThatMeal() {
        let goodRice = (2...4).map { meal(["쌀"], allergy: nil, daysAgo: Double($0)) }
        let records = goodRice + [meal(["쌀", "소고기", "애호박"], allergy: ["소고기"])]
        XCTAssertEqual(status("소고기", records), .forbidden)
        XCTAssertEqual(status("애호박", records), .caution)
        XCTAssertEqual(status("쌀", records), .caution, "잘 먹던 쌀도 반응이 난 끼니에 있었다 — 안전으로 두지 않는다")
    }

    func testAllergy_withoutAChosenIngredient_forbidsEveryFoodOfThatMeal() {
        for chosen in [[String](), nil] {
            var record = meal(["쌀", "달걀"], allergy: chosen ?? [])
            if chosen == nil { record.foodAllergyIngredients = nil }   // 옛 판이 적은 알레르기
            XCTAssertEqual(status("쌀", [record]), .forbidden)
            XCTAssertEqual(status("달걀", [record]), .forbidden)
        }
    }

    func testAppetiteBesideAnAllergy_doesNotMakeTheCauseSafe() {
        let records = (1...3).map { meal(["두부"], allergy: nil, daysAgo: Double($0 + 1)) }
            + [meal(["두부"], allergy: ["두부"], appetite: .good)]
        XCTAssertEqual(status("두부", records), .forbidden)
    }

    func testSameIngredient_isOneEntry_acrossOldRecordsAllergiesAndSnacks() {
        let records = [
            written(.feedingSolid, "계란", .good, daysAgo: 3),
            meal(["달걀", "쌀"], allergy: nil, daysAgo: 2),
            written(.feedingSnack, "바나나", .good, daysAgo: 1),
        ]
        let entries = FoodSafetyService.buildEntries(activities: records, allergyRecords: [])
        XCTAssertEqual(entries.map(\.foodName), ["달걀", "바나나", "쌀"])
        XCTAssertEqual(entries.first { $0.foodName == "달걀" }?.trialCount, 2)
        XCTAssertEqual(status("계란", records, allergies: [AllergyRecord(babyId: "b1", allergenName: "쇠고기, 계란")]), .forbidden)
    }

    func testAllergyRecordNamingTwoFoods_isTwoEntries() {
        let names = FoodSafetyService.allFoodNames(activities: [], allergyRecords: [AllergyRecord(babyId: "b1", allergenName: "쌀, 소고기")])
        XCTAssertEqual(names, ["소고기", "쌀"])
    }

    func testHistory_marksTheCauseAsAReaction_andTheRestAsTried() {
        let records = [meal(["쌀", "소고기"], allergy: ["소고기"])]
        XCTAssertEqual(FoodSafetyService.buildHistory(foodName: "소고기", activities: records, allergyRecords: []).map(\.kind), [.reaction])
        XCTAssertEqual(FoodSafetyService.buildHistory(foodName: "쌀", activities: records, allergyRecords: []).map(\.kind), [.tried])
    }

    /// 식품 안전은 석 달이 아니라 먹인 기록 전부를 본다 — 간식도 같이.
    @MainActor
    func testHealth_readsEveryMealAndSnack_notOnlyTheLastNinetyDays() async {
        let activities = MockActivityFirestore()
        let old = written(.feedingSolid, "달걀", .allergy, daysAgo: 200)
        let snack = written(.feedingSnack, "바나나", .good, daysAgo: 1)
        activities.foodRecordsByBaby["b1"] = [snack, old]
        let vm = HealthViewModel(firestoreService: MockHealthFirestore(), reminders: MockHospitalReminders(),
                                 allergies: MockAllergyFirestore(), activities: activities)
        let baby = Baby(id: "b1", name: "가상", birthDate: now.addingTimeInterval(-300 * 86_400), gender: .female)
        vm.show(baby)
        await vm.loadRecentSolidFoods(userId: "owner-1", baby: baby)
        XCTAssertEqual(activities.foodFetchCalls, ["b1"])
        XCTAssertEqual(vm.foodSafetyEntries.first { $0.foodName == "달걀" }?.status, .forbidden)
        XCTAssertNotNil(vm.foodSafetyEntries.first { $0.foodName == "바나나" })
    }
}

/// 이유식 · 간식을 수유에서 뺀 판(2026-12-21)부터 「수유 횟수 · 간격」의 뜻이 바뀌었다 — 옛 주와 견주지 않는다.
/// 견주면 이유식을 먹는 아기에게 「수유가 줄었다」가 거짓으로 뜬다(주간 인사이트 · 하이라이트 줄그래프).
final class WeeklyFeedingHistoryTests: XCTestCase {
    private func old(_ count: Double, interval: Double, volume: Double) -> WeeklyMetricSnapshot {
        let json = """
        {"weekKey":"2026W40","weekStartDate":0,"createdAt":0,
         "metrics":{"feeding.count":\(count),"feeding.interval":\(interval),"feeding.volume":\(volume),"diaper.wet":6}}
        """
        return try! JSONDecoder().decode(WeeklyMetricSnapshot.self, from: Data(json.utf8))   // 옛 판이 쓴 문서 — 표시가 없다
    }

    func testOldWeeks_areLeftOutOnlyForTheFeedingCountAndInterval() {
        let new = WeeklyMetricSnapshot(weekKey: "2026W50", weekStartDate: Date(),
                                       metrics: ["feeding.count": 6, "feeding.interval": 3, "feeding.volume": 700, "diaper.wet": 7])
        let history = WeeklyInsightService.metricHistory(from: [new, old(9, interval: 2, volume: 690)])
        XCTAssertEqual(history["feeding.count"], [6])
        XCTAssertEqual(history["feeding.interval"], [3])
        XCTAssertEqual(history["feeding.volume"], [700, 690], "옛 이유식은 ml 이 없었다 — 수유량은 그대로 견준다")
        XCTAssertEqual(history["diaper.wet"], [7, 6])
    }

    func testNewSnapshots_carryTheMark_throughFirestoreCoding() throws {
        let new = WeeklyMetricSnapshot(weekKey: "2026W50", weekStartDate: Date(), metrics: ["feeding.count": 6])
        let decoded = try JSONDecoder().decode(WeeklyMetricSnapshot.self, from: JSONEncoder().encode(new))
        XCTAssertEqual(decoded.comparableValue(for: "feeding.count"), 6)
        XCTAssertNil(old(9, interval: 2, volume: 1).comparableValue(for: "feeding.count"))
    }
}

/// 하루 섭취량은 어느 화면에서 물어도 같은 숫자다 — 홈 · 위젯 · 캘린더 · 통계 · 리포트(2026-12-21 결정 ④).
/// 🩸 화면마다 자기 식으로 더하면 홈은 300, 캘린더는 220 이 된다(이유식 g 을 빠뜨린 쪽).
@MainActor
final class IntakeEverySurfaceTests: XCTestCase {
    private var today: Date { Calendar.current.startOfDay(for: Date()).addingTimeInterval(9 * 3600) }

    private func day() -> [Activity] {
        var formula = Activity(babyId: "b1", type: .feedingBottle, startTime: today)
        formula.amount = 160
        var pumped = Activity(babyId: "b1", type: .feedingBottle, startTime: today.addingTimeInterval(3600))
        pumped.amount = 60
        pumped.feedingContent = .breastMilk
        let ingredients = [FoodIngredient(name: "쌀", grams: 50), FoodIngredient(name: "소고기", grams: 40)]
        let batch = FoodBatch(id: "b1", name: "소고기죽", ingredients: ingredients, portions: 5, unit: .tub,
                              portionGrams: 80, madeAt: today.addingTimeInterval(-86_400))
        var meal = Activity(babyId: "b1", type: .feedingSolid, startTime: today.addingTimeInterval(2 * 3600))
        var fields = MealFields()
        fields.servings = [FoodServing(batch: batch, count: 1)]
        fields.share = 1
        fields.write(into: &meal, newFoods: nil)
        var snack = Activity(babyId: "b1", type: .feedingSnack, startTime: today.addingTimeInterval(3 * 3600))
        snack.foodName = "바나나"
        return [formula, pumped, meal, snack]
    }

    func testEverySurface_showsTheSameDailyIntake() {
        let records = day()
        let home = ActivityViewModel()
        home.todayActivities = records
        XCTAssertEqual(home.todayIntake.displayText, "300ml·g")

        let calendar = CalendarViewModel()
        calendar.activitiesForDate = records
        calendar.selectedDate = today
        XCTAssertEqual(calendar.intake.displayText, home.todayIntake.displayText, "캘린더")

        let report = PatternAnalysisService.analyzeFeeding(activities: records, days: 1, startDate: today, endDate: today)
        XCTAssertEqual(report.dailyIntake.displayText, home.todayIntake.displayText, "통계")
        XCTAssertEqual(PDFReportService.intakeText(IntakeTotal.of(records), days: 1), "300ml·g (일평균 300ml·g)", "리포트")
        XCTAssertEqual(home.todayFeedingCount, 2, "수유는 모유와 분유만 센다 — 이유식 · 간식은 빠진다")
    }

    /// 이유식 · 간식만 먹은 날도 달력에 먹은 점이 찍힌다 — 지금 앱처럼 수유 점으로(결정 ④는 횟수만 가른다).
    @MainActor
    func testCalendar_aDayWithOnlyMealsStillGetsTheFeedingDot() {
        let meals = day().filter { $0.type.category == .solid }
        XCTAssertEqual(meals.count, 2)
        XCTAssertEqual(CalendarViewModel.eventDots(forActivities: meals)[today.startOfDay], [.activity(.feeding)])
    }

    func testExport_writesTheMealWithItsIngredientGrams_withoutBreakingColumns() {
        let csv = ExportService.makeCSVString(activities: day())
        let mealLine = csv.split(separator: "\n").first { $0.contains("이유식") }.map(String.init) ?? ""
        XCTAssertTrue(mealLine.contains("소고기죽 1통 / 다 먹음 80g (쌀 10g / 소고기 8g)"), mealLine)
        XCTAssertEqual(mealLine.split(separator: ",", omittingEmptySubsequences: false).count, 9, "칸 수가 머리줄과 같다")
    }
}
