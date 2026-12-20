import Foundation

/// 지우기 전에 묻는 글 — 무엇을 지우는지 보인다. 어느 화면에서나 같은 말로 묻는다.
enum DeleteQuestion {
    /// 「오후 3:20 분유 120ml를 지울까요?」
    static func record(_ activity: Activity) -> String {
        let name = activity.type == .unknown ? "기록" : activity.displayLabel
        let what = ([name] + details(of: activity)).joined(separator: " ")
        let time = DateFormatters.shortTime.string(from: activity.startTime)
        return "\(time) \(what)\(KoreanParticle.object(after: what)) 지울까요?"
    }

    /// 「하늘소아과 4월 15일 기록을 지울까요?」
    static func hospitalVisit(_ visit: HospitalVisit) -> String {
        "\(visit.hospitalName) \(DateFormatters.shortDate.string(from: visit.visitDate)) 기록을 지울까요?"
    }

    /// 「12월 3일 일기를 지울까요?」
    static func diary(_ entry: DiaryEntry) -> String {
        "\(DateFormatters.shortDate.string(from: entry.date)) 일기를 지울까요?"
    }

    /// 「우유 알레르기 기록을 지울까요?」
    static func allergy(_ record: AllergyRecord) -> String {
        "\(record.allergenName) 알레르기 기록을 지울까요?"
    }

    /// 「아침 루틴을 지울까요? 5일 연속 기록도 함께 사라집니다.」 — 이어 온 날은 화면처럼 이틀부터 적는다.
    static func routine(_ routine: Routine) -> String {
        let name = routine.name.hasSuffix("루틴") ? routine.name : "\(routine.name) 루틴"
        let streak = routine.currentStreak ?? 0
        return "\(name)을 지울까요?" + (streak >= 2 ? " \(streak)일 연속 기록도 함께 사라집니다." : "")
    }

    /// 「끝낸 할 일 12개를 지울까요?」
    static func completedTodos(_ todos: [TodoItem]) -> String {
        "끝낸 할 일 \(todos.count)개를 지울까요?"
    }

    /// 「손수건을 지울까요?」
    static func product(_ product: BabyProduct) -> String {
        "\(product.name)\(KoreanParticle.object(after: product.name)) 지울까요?"
    }

    /// 비슷한 기록과 가려낼 만큼만 — 종류마다 한두 가지.
    private static func details(of activity: Activity) -> [String] {
        let texts: [String?] = switch activity.type {
        case .feedingBottle, .feedingPumping: [activity.amountText]
        case .feedingBreast, .sleep, .bath: [activity.durationText]
        case .feedingSolid, .feedingSnack: [activity.foodName]
        case .temperature: [activity.temperature.map { String(format: "%.1f도", $0) }]
        case .medication: [activity.medicationName, activity.medicationDosage]
        case .diaperWet, .diaperDirty, .diaperBoth, .unknown: []
        }
        return texts.compactMap(\.self).filter { !$0.isEmpty }
    }
}
