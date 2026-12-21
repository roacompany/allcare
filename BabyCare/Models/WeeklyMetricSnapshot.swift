import Foundation

/// 주간 metric 스냅샷. 통계적 이상치 탐지(Phase 1) + 미래 ML 학습(Phase 2/3)의 history input.
///
/// Firestore 경로: `users/{uid}/babies/{bid}/weeklyMetrics/{weekKey}`
/// `weekKey` = ISO week (예: "2026W19"). 같은 주 재생성 시 idempotent overwrite.
///
/// metrics 사전 키는 InsightCandidate.metricKey와 1:1 (예: "feeding.count", "diaper.dirty").
struct WeeklyMetricSnapshot: Identifiable, Codable, Hashable {
    /// `weekKey` 와 동일 (Firestore 문서 ID).
    var id: String { weekKey }
    let weekKey: String
    let weekStartDate: Date
    let metrics: [String: Double]
    let createdAt: Date
    /// 이유식 · 간식을 수유에서 뺀 판(2026-12-21)이 쓴 주인가 — 옛 판 문서엔 없다(nil).
    /// 그 판부터 「수유 횟수 · 간격」이 모유 · 분유만 센다. 옛 주의 값은 이유식이 섞여 있어 견주지 않는다.
    let feedingExcludesSolids: Bool?

    init(weekKey: String, weekStartDate: Date, metrics: [String: Double], createdAt: Date = Date(),
         feedingExcludesSolids: Bool? = true) {
        self.weekKey = weekKey
        self.weekStartDate = weekStartDate
        self.metrics = metrics
        self.createdAt = createdAt
        self.feedingExcludesSolids = feedingExcludesSolids
    }

    /// 이유식이 수유에 섞여 센 값 — 옛 주에서는 견주지 않는다(수유량은 옛 이유식에 ml 이 없어 그대로다).
    nonisolated static let solidSensitiveKeys: Set<String> = ["feeding.count", "feeding.interval"]

    /// 지금 주와 견줄 수 있는 값 — 옛 판이 이유식을 섞어 센 「수유 횟수 · 간격」은 nil.
    func comparableValue(for key: String) -> Double? {
        if Self.solidSensitiveKeys.contains(key), feedingExcludesSolids != true { return nil }
        return metrics[key]
    }

    // MARK: - Week Key

    /// `Date`를 ISO 주차 키로 변환. 예: 2026-05-10 (월요일 시작 주) → "2026W19".
    static func weekKey(for date: Date, calendar: Calendar = .iso8601Calendar) -> String {
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        let year = components.yearForWeekOfYear ?? 1970
        let week = components.weekOfYear ?? 1
        return String(format: "%04dW%02d", year, week)
    }
}

extension Calendar {
    /// ISO 주차 계산용 캘린더 (월요일 시작, 첫 주 = 1월 4일 포함).
    static let iso8601Calendar: Calendar = {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        cal.firstWeekday = 2  // Monday
        cal.minimumDaysInFirstWeek = 4
        return cal
    }()
}
