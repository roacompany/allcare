import Foundation
import WidgetKit

/// 위젯 전용 경량 활동 모델 (Firebase 의존 없음, JSON 직렬화).
struct WidgetActivity: Codable {
    let typeRaw: String       // "feeding_breast" 등
    let displayName: String   // "모유수유"
    let icon: String          // SF Symbol
    let colorHex: String      // "#FF9FB5"
    let startTime: Date
    let detail: String?       // "15분", "120ml" 등
}

/// 위젯 성장 백분위 모델 (App Group 공유).
struct WidgetGrowthPercentile: Codable {
    let weightKg: Double?
    let weightPercentile: Double?    // 0~100
    let heightCm: Double?
    let heightPercentile: Double?    // 0~100
    let measuredAt: Date?
}

/// 위젯 낮잠 예측 모델 (App Group 공유).
struct WidgetNapPrediction: Codable {
    let lastNapTime: Date?
    let nextNapTime: Date?
    let napIntervalMinutes: Int      // 예상 낮잠 간격 (분)
}

/// 메인 앱과 위젯 간 데이터 공유용 UserDefaults wrapper.
enum WidgetDataStore {
    static let suiteName: String? = "group.com.roacompany.allcare"

    static var defaults: UserDefaults {
        if let suiteName, let shared = UserDefaults(suiteName: suiteName) {
            return shared
        }
        return .standard
    }

    // MARK: - Keys

    enum Keys {
        static let babyId = "widget_babyId"
        static let babyName = "widget_babyName"
        static let babyAge = "widget_babyAge"
        static let lastFeedingTime = "widget_lastFeedingTime"
        static let lastFeedingType = "widget_lastFeedingType"
        static let lastSleepTime = "widget_lastSleepTime"
        static let lastDiaperTime = "widget_lastDiaperTime"
        static let feedingIntervalMinutes = "widget_feedingIntervalMinutes"
        // Phase 1 확장
        static let todayFeedingCount = "widget_todayFeedingCount"
        static let todaySleepMinutes = "widget_todaySleepMinutes"
        static let todayDiaperCount = "widget_todayDiaperCount"
        static let todayTotalMl = "widget_todayTotalMl"
        /// 홈과 같은 하루 섭취량 글(「320ml·g」) — 이유식 g 이 들어 숫자 하나로는 단위를 못 싣는다(2026-12-21).
        static let todayIntakeText = "widget_todayIntakeText"
        static let recentActivities = "widget_recentActivities"
        static let lastSleepDuration = "widget_lastSleepDuration"
        // Phase 2 — 위젯 강화
        static let nextFeedingEstimate = "widget_nextFeedingEstimate"
        /// 옛 판이 누구 것인지 안 적고 하나만 두던 성장 값 — 새로 적는 것은 아기마다 따로 둔다.
        static let growthPercentile = "widget_growthPercentile"
        static func growthPercentile(of babyId: String) -> String { "\(growthPercentile).\(babyId)" }
        static let napPrediction = "widget_napPrediction"
    }

    // MARK: - Write (from main app)

    /// 한 아기의 이름과 숫자를 한 벌로 적는다 — 값이 없으면 지운다(앞 아기의 것이 남지 않게).
    static func update(
        babyId: String,
        babyName: String,
        babyAge: String,
        lastFeeding: Date?,
        lastFeedingType: String?,
        lastSleep: Date?,
        lastDiaper: Date?,
        feedingIntervalMinutes: Int,
        todayFeedingCount: Int = 0,
        todaySleepMinutes: Int = 0,
        todayDiaperCount: Int = 0,
        todayTotalMl: Double = 0,
        todayIntakeText: String? = nil,
        recentActivities: [WidgetActivity] = [],
        lastSleepDuration: String? = nil,
        nextFeedingEstimate: Date? = nil,
        napPrediction: WidgetNapPrediction? = nil
    ) {
        // 옛 판의 성장 값은 누구 것인지 모른다 — 다른 아기로 바뀌면 버린다
        if let before = defaults.string(forKey: Keys.babyId), before != babyId {
            defaults.removeObject(forKey: Keys.growthPercentile)
        }
        defaults.set(babyId, forKey: Keys.babyId)
        defaults.set(babyName, forKey: Keys.babyName)
        defaults.set(babyAge, forKey: Keys.babyAge)
        defaults.set(lastFeeding, forKey: Keys.lastFeedingTime)
        defaults.set(lastFeedingType, forKey: Keys.lastFeedingType)
        defaults.set(lastSleep, forKey: Keys.lastSleepTime)
        defaults.set(lastDiaper, forKey: Keys.lastDiaperTime)
        defaults.set(feedingIntervalMinutes, forKey: Keys.feedingIntervalMinutes)
        // 확장 데이터
        defaults.set(todayFeedingCount, forKey: Keys.todayFeedingCount)
        defaults.set(todaySleepMinutes, forKey: Keys.todaySleepMinutes)
        defaults.set(todayDiaperCount, forKey: Keys.todayDiaperCount)
        defaults.set(todayTotalMl, forKey: Keys.todayTotalMl)
        defaults.set(todayIntakeText, forKey: Keys.todayIntakeText)
        defaults.set(lastSleepDuration, forKey: Keys.lastSleepDuration)

        if let data = try? JSONEncoder().encode(recentActivities) {
            defaults.set(data, forKey: Keys.recentActivities)
        }

        // Phase 2 데이터
        defaults.set(nextFeedingEstimate, forKey: Keys.nextFeedingEstimate)
        defaults.set(napPrediction.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.napPrediction)

        // 위젯 즉시 갱신
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 성장 백분위만 독립 업데이트 (GrowthViewModel save 시 호출).
    static func updateGrowthPercentile(_ percentile: WidgetGrowthPercentile, babyId: String) {
        if let data = try? JSONEncoder().encode(percentile) {
            defaults.set(data, forKey: Keys.growthPercentile(of: babyId))
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Read (from widget)

    static var babyName: String {
        defaults.string(forKey: Keys.babyName) ?? "아기"
    }

    static var babyAge: String {
        defaults.string(forKey: Keys.babyAge) ?? ""
    }

    static var lastFeedingTime: Date? {
        defaults.object(forKey: Keys.lastFeedingTime) as? Date
    }

    static var lastFeedingType: String? {
        defaults.string(forKey: Keys.lastFeedingType)
    }

    static var lastSleepTime: Date? {
        defaults.object(forKey: Keys.lastSleepTime) as? Date
    }

    static var lastDiaperTime: Date? {
        defaults.object(forKey: Keys.lastDiaperTime) as? Date
    }

    static var feedingIntervalMinutes: Int {
        let val = defaults.integer(forKey: Keys.feedingIntervalMinutes)
        return val > 0 ? val : 180
    }

    static var nextFeedingTime: Date? {
        // Phase 2: InsightService가 계산한 정밀 예측 우선 사용
        if let estimated = defaults.object(forKey: Keys.nextFeedingEstimate) as? Date {
            return estimated
        }
        // fallback: lastFeeding + interval
        guard let last = lastFeedingTime else { return nil }
        return last.addingTimeInterval(Double(feedingIntervalMinutes) * 60)
    }

    // 확장 읽기 프로퍼티

    static var todayFeedingCount: Int {
        defaults.integer(forKey: Keys.todayFeedingCount)
    }

    static var todaySleepMinutes: Int {
        defaults.integer(forKey: Keys.todaySleepMinutes)
    }

    static var todayDiaperCount: Int {
        defaults.integer(forKey: Keys.todayDiaperCount)
    }

    static var todayTotalMl: Double {
        defaults.double(forKey: Keys.todayTotalMl)
    }

    static var todayIntakeText: String? {
        defaults.string(forKey: Keys.todayIntakeText)
    }

    static var lastSleepDuration: String? {
        defaults.string(forKey: Keys.lastSleepDuration)
    }

    static var recentActivities: [WidgetActivity] {
        guard let data = defaults.data(forKey: Keys.recentActivities),
              let activities = try? JSONDecoder().decode([WidgetActivity].self, from: data) else {
            return []
        }
        return activities
    }

    // MARK: - Phase 2 Read

    /// 지금 위젯에 보이는 아기의 성장 값.
    static var growthPercentile: WidgetGrowthPercentile? {
        growthPercentile(of: defaults.string(forKey: Keys.babyId))
    }

    static func growthPercentile(of babyId: String?) -> WidgetGrowthPercentile? {
        let own = babyId.flatMap { defaults.data(forKey: Keys.growthPercentile(of: $0)) }
        guard let data = own ?? defaults.data(forKey: Keys.growthPercentile) else { return nil }
        return try? JSONDecoder().decode(WidgetGrowthPercentile.self, from: data)
    }

    static var napPrediction: WidgetNapPrediction? {
        guard let data = defaults.data(forKey: Keys.napPrediction) else { return nil }
        return try? JSONDecoder().decode(WidgetNapPrediction.self, from: data)
    }
}
