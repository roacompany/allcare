import Foundation

/// 「할 일 적기」 창의 판정(시안 TB-Todo-Custom) — 날짜 칩 · 「추가」가 흐린 까닭.
enum TripCustomTaskForm {
    /// 「출발 전날」 칩의 날 — "yyyy-MM-dd".
    static func dayBeforeStart(_ trip: Trip, calendar: Calendar) -> String? {
        guard let start = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
              let before = calendar.date(byAdding: .day, value: -1, to: start) else { return nil }
        return Trip.dayKey(before, calendar: calendar)
    }

    /// 「출발 전날 5.9(일)」
    static func dayBeforeStartTitle(_ trip: Trip, calendar: Calendar) -> String? {
        dayBeforeStart(trip, calendar: calendar)
            .flatMap { Trip.date(fromDayKey: $0, calendar: calendar) }
            .map { "출발 전날 \(TripDateText.day($0, calendar: calendar))" }
    }

    static func problem(title: String) -> String? {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "할 일 이름을 적어 주세요" : nil
    }
}
