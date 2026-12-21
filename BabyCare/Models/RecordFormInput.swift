import Foundation

/// 기록 창의 입력 칸 한 벌 — 처음 값과 통째로 견주어 「넣은 것이 있나」를 말한다.
/// 🩸 점검표 167: 창마다 몇 칸만 보고 정해, 대변 색 · 수면 상태 · 잠든 곳만 넣고 닫으면 묻지 않고 버렸다.
///    칸을 더할 때는 여기에 더한다 — 닫을 때 묻기 · 비우기 · 탭 옮기기가 같이 따라온다.
struct RecordFormInput: Equatable {
    var selectedSide: Activity.BreastSide = .left
    var amount = ""
    var selectedFeedingContent: Activity.FeedingContent = .formula   // 병수유 내용물(분유 기본)
    var selectedPumpStorage: PumpStorage = .fridge                   // 짜기 배치 보관(냉장 기본)
    var temperatureInput = ""
    var medicationName = ""
    var medicationDosage = ""
    var note = ""
    var foodName = ""
    var foodAmount = ""
    /// 먹은 모습(잘 먹음 · 보통 · 안 먹음) — 알레르기는 `foodAllergy` 로 따로 고른다(둘 다 고를 수 있다 · 2026-12-21).
    var foodReaction: Activity.FoodReaction?
    // 이유식 · 간식 — 재료마다 g · 영양 (2026-12-21 시안 V3)
    /// 차린 것 — 만든 이유식 몇 통(이유식).
    var foodServings: [FoodServing] = []
    /// 얼마나 먹었나(이유식) — 다 먹음 1 · 조금 남김 0.75 · 반 0.5 · 조금 0.25.
    var foodEatenShare: Double?
    /// 알레르기 반응.
    var foodAllergy = false
    /// 어느 재료 때문인 것 같나 — nil 은 아직 안 고름, 빈 배열은 「모르겠어요」.
    var foodAllergyIngredients: [String]?
    var stoolColor: Activity.StoolColor?
    var stoolConsistency: Activity.StoolConsistency?
    var hasRash = false
    var sleepQuality: Activity.SleepQualityType?
    var sleepMethod: Activity.SleepMethodType?
}
