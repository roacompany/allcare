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
    var foodReaction: Activity.FoodReaction?
    var stoolColor: Activity.StoolColor?
    var stoolConsistency: Activity.StoolConsistency?
    var hasRash = false
    var sleepQuality: Activity.SleepQualityType?
    var sleepMethod: Activity.SleepMethodType?
}
