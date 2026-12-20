import Foundation

/// 홈 「빠른 기록」 칸을 눌렀을 때 — 적을지, 잇달아 눌린 것으로 볼지, 한 번 더 적을지 물을지.
/// 🩸 점검표 151: 묻지도 거르지도 않아, 두 번 눌리면 같은 기록이 둘 남았다.
enum QuickSaveRule {
    enum Answer: Equatable {
        case save
        /// 잇달아 눌린 것 — 첫 기록이 이미 적혔다.
        case ignore
        /// 방금 같은 것을 적었다 — 사람에게 묻는다.
        case ask
    }

    static let doubleTapSeconds: TimeInterval = 1
    /// 기록 창의 「중복 기록」과 같은 1분.
    static let askSeconds: TimeInterval = 60

    static func answer(type: Activity.ActivityType, babyId: String, records: [Activity], now: Date) -> Answer {
        let gaps = records
            .filter { $0.type == type && $0.babyId == babyId }
            .map { abs(now.timeIntervalSince($0.startTime)) }
        guard let nearest = gaps.min(), nearest < askSeconds else { return .save }
        return nearest < doubleTapSeconds ? .ignore : .ask
    }
}
