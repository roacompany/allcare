import Foundation

/// 캘린더에서 고른 날에 무엇을 넣을 수 있나.
/// 앞날에는 수유나 잠 대신 할 일과 병원 예약만 넣는다 — 일어나지 않은 일은 기록이 아니다(점검표 177).
enum DayPolicy {
    static func isFuture(_ day: Date, now: Date, calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: day) > calendar.startOfDay(for: now)
    }

    /// 앞날에 넣는 할 일 · 병원 예약의 첫 시각 — 그날 오전 9시(앱의 다른 알림과 같은 때).
    static func morning(of day: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }
}
