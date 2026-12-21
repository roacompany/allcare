import Foundation

// MARK: - 지난 끼니에서 꺼내는 것 (2026-12-21 시안 V3)
// 최근 먹인 것 · 만든 이유식 · 넣었던 재료 · 먹었던 간식 · 처음 먹은 재료.
// 따로 모아 두지 않고 끼니 기록에서 꺼낸다 — 가족 휴대폰에서도 같은 목록이 나온다.
// 받은 목록을 여러 개 합쳐 넘겨도 된다(오늘 · 최근 7일 · 처음부터) — 같은 기록은 한 번만 본다(day-attribution 「여러 목록」).

struct MealHistory {
    struct RecentMeal: Equatable {
        let recordId: String
        let servings: [FoodServing]
        let at: Date
    }

    struct RecentSnack: Equatable {
        let recordId: String
        let foods: [String]
        let amount: String?
        let at: Date
    }

    /// 이유식 · 간식 기록 — 새것부터.
    private let records: [Activity]

    init(records: [Activity]) {
        var seen = Set<String>()
        self.records = records
            .filter { $0.type == .feedingSolid || $0.type == .feedingSnack }
            .sorted { $0.startTime > $1.startTime }
            .filter { seen.insert($0.id).inserted }
    }

    /// 「최근 먹인 것」 — 같은 차림(만든 것 × 통)은 한 번.
    func recentMeals(limit: Int = 3) -> [RecentMeal] {
        var keys = Set<String>()
        var result: [RecentMeal] = []
        for record in records where record.type == .feedingSolid {
            guard let servings = record.foodServings, !servings.isEmpty else { continue }
            let key = servings.map { "\($0.batch.id)×\($0.count)" }.sorted().joined(separator: ",")
            guard keys.insert(key).inserted else { continue }
            result.append(RecentMeal(recordId: record.id, servings: servings, at: record.startTime))
            if result.count == limit { break }
        }
        return result
    }

    /// 「최근 먹인 것」(간식) — 같은 간식 · 같은 양은 한 번.
    func recentSnacks(limit: Int = 2) -> [RecentSnack] {
        var keys = Set<String>()
        var result: [RecentSnack] = []
        for record in records where record.type == .feedingSnack {
            let foods = Self.foods(in: record.foodName)
            guard !foods.isEmpty else { continue }
            let amount = record.foodAmount.flatMap { $0.isEmpty ? nil : $0 }
            let key = foods.map(FoodNutrients.canonicalName).sorted().joined(separator: ",") + "|" + (amount ?? "")
            guard keys.insert(key).inserted else { continue }
            result.append(RecentSnack(recordId: record.id, foods: foods, amount: amount, at: record.startTime))
            if result.count == limit { break }
        }
        return result
    }

    /// 고를 수 있는 만든 이유식 — 최근 `days` 일 안에 만든 것, 새것부터. 같은 것은 가장 최근 끼니에 적힌 그대로.
    func batches(now: Date, days: Int = 30) -> [FoodBatch] {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        var seen = Set<String>()
        var result: [FoodBatch] = []
        for record in records {
            for serving in record.foodServings ?? [] where serving.batch.madeAt >= since {
                if seen.insert(serving.batch.id).inserted { result.append(serving.batch) }
            }
        }
        return result.sorted { $0.madeAt > $1.madeAt }
    }

    /// 「넣었던 재료」 — 만든 이유식에 넣었던 재료(직접 적은 것까지), 최근에 넣은 것부터.
    var usedIngredients: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for record in records {
            for item in (record.foodServings ?? []).flatMap(\.batch.ingredients)
            where seen.insert(FoodNutrients.canonicalName(item.name)).inserted {
                result.append(item.name)
            }
        }
        return result
    }

    /// 「먹은 간식」 — 최근에 먹인 것부터.
    var eatenSnacks: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for record in records where record.type == .feedingSnack {
            for food in Self.foods(in: record.foodName) where seen.insert(FoodNutrients.canonicalName(food)).inserted {
                result.append(food)
            }
        }
        return result
    }

    /// 알레르기 반응과 함께 고른 재료 — 고른 재료가 없으면(「모르겠어요」 · 옛 기록) 그 끼니의 재료 모두.
    var allergyFoods: Set<String> {
        var names = Set<String>()
        for record in records where record.foodAllergyFlag {
            let chosen = record.foodAllergyIngredients.flatMap { $0.isEmpty ? nil : $0 } ?? Self.eatenFoodNames(of: record)
            chosen.forEach { names.insert(FoodNutrients.canonicalName($0)) }
        }
        return names
    }

    /// 알레르기로 적어 둔 음식인가 — 놓치지 않게 넓게 본다(식품 안전과 같은 견주기 · 검토 2026-12-21).
    /// 옛 판에 「소고기미음」으로 적은 반응은 「소고기」 칸에도 뜬다.
    static func isAllergyFood(_ food: String, among names: Set<String>) -> Bool {
        let key = foodKey(food)
        return names.contains { isSameFood(foodKey($0), key) }
    }

    /// 가장 최근에 만든 이유식 — 「지난번 재료로 시작」.
    var latestBatch: FoodBatch? {
        records.flatMap { $0.foodServings ?? [] }.map(\.batch).max { $0.madeAt < $1.madeAt }
    }

    /// 처음 먹는 재료 — 이 끼니(`excluding`)보다 **앞서** 먹인 기록만 본다. 같은 재료는 한 이름으로(달걀 = 계란).
    /// 고른 재료는 이름이 같을 때만 먹은 것이다(콩나물을 먹었어도 콩은 처음). 옛 판 · 간식이 적은 이름은 그 안에 들었으면
    /// 먹은 것이다(「소고기미음」의 소고기) — 다만 더 긴 재료 이름의 일부면 아니다(「감자죽」의 감 · 검토 2026-12-21).
    func newFoods(in names: [String], before date: Date, excluding recordId: String?) -> [String] {
        var picked = Set<String>()
        var written: [String] = []
        for record in records where record.startTime < date && record.id != recordId {
            if let servings = record.foodServings, !servings.isEmpty {
                MealMath.served(servings).forEach { picked.insert(Self.foodKey($0.name)) }
            } else {
                written += Self.foods(in: record.foodName).map(Self.foodKey)
            }
        }
        let known = Self.tableFoods.union(picked)
        var seen = Set<String>()
        return names.filter { name in
            let key = Self.foodKey(name)
            let eaten = picked.contains(key) || written.contains { Self.name($0, contains: key, known: known) }
            return !eaten && seen.insert(key).inserted
        }
    }

    /// 표에 있는 재료 — 옛 이름 속 짧은 이름이 더 긴 재료의 일부인지 가린다.
    private static let tableFoods = Set(FoodNutrients.table.keys.map(foodKey))

    /// 적힌 이름에 이 음식이 들었나 — 그 자리를 더 긴 아는 이름이 덮으면 아니다(「감자죽」의 감은 감자의 일부).
    static func name(_ text: String, contains food: String, known: Set<String>) -> Bool {
        let longer = known.filter { $0 != food && $0.contains(food) && text.contains($0) }
        return spots(of: food, in: text).contains { spot in
            !longer.contains { name in spots(of: name, in: text).contains { $0.contains(spot.lowerBound) && spot.upperBound <= $0.upperBound } }
        }
    }

    /// 글 안에서 그 이름이 나오는 자리 전부(겹쳐도).
    private static func spots(of name: String, in text: String) -> [Range<String.Index>] {
        guard !name.isEmpty else { return [] }
        var result: [Range<String.Index>] = []
        var from = text.startIndex
        while from < text.endIndex, let hit = text.range(of: name, range: from..<text.endIndex) {
            result.append(hit)
            from = text.index(after: hit.lowerBound)
        }
        return result
    }

    /// 같은 재료는 한 이름 — 공백을 덜고 「계란」은 「달걀」로.
    static func foodKey(_ name: String) -> String {
        FoodNutrients.canonicalName(name.trimmingCharacters(in: .whitespaces)).lowercased()
    }

    /// 같은 음식으로 보나 — 옛 판이 자유롭게 적은 이름까지, 한쪽이 다른 쪽을 품으면 같다(「소고기」 · 「소고기미음」).
    /// 식품 안전과 알레르기 표시가 같이 쓴다 — 놓치는 것보다 한 번 더 알리는 쪽으로 넓게 본다(「처음」은 좁게 · `newFoods`).
    /// 둘 다 `foodKey` 를 거친 이름을 받는다.
    static func isSameFood(_ a: String, _ b: String) -> Bool {
        !a.isEmpty && !b.isEmpty && (a == b || a.contains(b) || b.contains(a))
    }

    /// 그 기록에서 먹은 음식 이름 — 이유식은 차린 재료, 옛 기록과 간식은 적힌 이름.
    static func eatenFoodNames(of record: Activity) -> [String] {
        if let servings = record.foodServings, !servings.isEmpty {
            return MealMath.served(servings).map(\.name)
        }
        return foods(in: record.foodName)
    }

    /// 「떡뻥, 치즈」 → [떡뻥, 치즈].
    static func foods(in text: String?) -> [String] {
        (text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
