import Foundation

// MARK: - 만든 이유식 (2026-12-21 시안 V3)
// 만든 날 넣은 재료와 무게를 한 번 적고, 끼니마다 몇 통을 먹였는지만 고른다.
// 만든 이유식은 따로 모아 두지 않고 **그 끼니 기록 안에 통째로** 적는다 — 가족 휴대폰과 「최근」 목록이 거기서 꺼낸다.
// 모든 칸은 Firestore 영구 계약이다(이름 · rawValue 를 바꾸면 쌓인 기록을 못 읽는다).

/// 재료 한 가지 — 날것 무게(쌀은 불리기 전). 무게를 모르면 nil(영양 셈에서 빠진다).
struct FoodIngredient: Codable, Hashable, Sendable {
    var name: String
    var grams: Double?
}

/// 나눠 담은 단위 — 죽은 통, 큐브는 개.
enum FoodPortionUnit: String, Codable, Hashable, Sendable {
    case tub
    case cube

    var label: String {
        switch self {
        case .tub: "통"
        case .cube: "개"
        }
    }

    /// 1통(개)에 담은 양으로 고르는 g.
    var portionChoices: [Double] {
        switch self {
        case .tub: [40, 60, 80, 100, 120]
        case .cube: [10, 15, 20, 25, 30]
        }
    }

    /// 새 판이 더한 단위를 옛 판이 만나도 기록을 버리지 않는다 — 통으로 읽는다.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FoodPortionUnit(rawValue: raw) ?? .tub
    }
}

/// 만든 이유식 한 번 — 「어제 5통 만든 소고기애호박죽」.
struct FoodBatch: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var ingredients: [FoodIngredient]
    /// 몇 통(개)으로 나눴나.
    var portions: Int
    var unit: FoodPortionUnit
    /// 1통(개)에 담은 양(g) — 먹은 g 을 섭취량에 더한다. 모르면 nil.
    var portionGrams: Double?
    var madeAt: Date

    /// 1통(개)에 든 재료와 g.
    var perPortion: [FoodIngredient] {
        let parts = Double(max(portions, 1))
        return ingredients.map { FoodIngredient(name: $0.name, grams: $0.grams.map { $0 / parts }) }
    }

    /// 쌀이 들면 죽(통), 아니면 큐브(개).
    static func unit(for ingredients: [FoodIngredient]) -> FoodPortionUnit {
        ingredients.contains { FoodNutrients.canonicalName($0.name) == "쌀" } ? .tub : .cube
    }

    /// 「소고기애호박죽」 · 「쌀죽」 · 「소고기 큐브」.
    static func name(for ingredients: [FoodIngredient]) -> String {
        let names = ingredients.map(\.name)
        guard unit(for: ingredients) == .tub else { return names.joined() + " 큐브" }
        let others = names.filter { FoodNutrients.canonicalName($0) != "쌀" }
        return others.isEmpty ? "쌀죽" : others.joined() + "죽"
    }
}

/// 한 끼에 차린 것 — 만든 이유식 몇 통.
struct FoodServing: Codable, Hashable, Sendable {
    var batch: FoodBatch
    var count: Int
}

/// 얼마나 먹었나 — 먹고 남은 것을 다시 달지 않고 넷 중 하나를 고른다.
enum MealShare {
    static let choices: [(share: Double, label: String)] = [(1, "다 먹음"), (0.75, "조금 남김"), (0.5, "반"), (0.25, "조금")]

    /// 기록 줄의 말 — 「다 먹음」 · 「반 먹음」.
    static func rowText(_ share: Double) -> String {
        switch share {
        case 0.75: "조금 남김"
        case 0.5: "반 먹음"
        case 0.25: "조금 먹음"
        default: "다 먹음"
        }
    }
}
