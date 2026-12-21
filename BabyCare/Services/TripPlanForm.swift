import Foundation

/// 일정 추가 창의 관광 · 식당(8 가 · 시안 TB-Plan-Ga) — 처음 값 · 빠진 것 · 장소 칩.
enum TripPlanForm {
    /// 새 일정 — 그날 · 시각 미정 · 장소 빈칸.
    static func newPlan(_ kind: TripPlan.Kind, day: Date, calendar: Calendar) -> TripPlan {
        TripPlan(id: UUID().uuidString, kind: kind, name: "", address: nil, day: Trip.dayKey(day, calendar: calendar), time: nil)
    }

    /// 「추가」가 흐린 까닭 — 없으면 저장할 수 있다.
    static func problem(_ plan: TripPlan) -> String? {
        plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "장소를 넣어 주세요" : nil
    }

    /// 찾아 고른 곳 — 이름과 주소를 같이.
    static func picking(_ pick: PlaceSearchModel.Pick, into plan: TripPlan) -> TripPlan {
        var p = plan
        if pick.address != nil || pick.name != plan.name { p.address = pick.address }
        p.name = pick.name
        return p
    }

    /// 칩 · 직접 입력으로 이름만 바뀌었다 — 다른 이름이면 주소를 비운다.
    static func typing(_ name: String, into plan: TripPlan) -> TripPlan {
        var p = plan
        if name != plan.name { p.address = nil }
        p.name = name
        return p
    }

    /// 닫기 전에 물을 만큼 바뀌었나 — 새 일정은 종류 칩만 누른 것을 넣은 것으로 치지 않는다.
    static func changed(_ initial: TripPlan, _ now: TripPlan, countsKind: Bool) -> Bool {
        if countsKind, initial.kind != now.kind { return true }
        return initial.name != now.name || initial.address != now.address || initial.day != now.day || initial.time != now.time
    }

    /// 예약 칸 「일정」 줄 — 「5.11(화) 10:30, 관광」 · 시각 미정이면 「5.11(화), 관광」.
    static func line(_ plan: TripPlan, calendar: Calendar) -> String {
        let when = plan.when.map { TripDateText.when($0, calendar: calendar) } ?? plan.day
        return "\(when), \(plan.kind.label)"
    }

    /// 장소 칩 — 숙소와 넣은 일정의 장소(공항 · 렌터카 장소는 빼고).
    static func places(in trip: Trip, with plan: TripPlan, calendar: Calendar) -> [String] {
        var out: [String] = []
        func add(_ s: String?) {
            guard let v = s?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty, !out.contains(v) else { return }
            out.append(v)
        }
        for hotel in trip.bookings.filter({ $0.kind == .hotel }).sorted(by: { $0.checkIn.sortKey(calendar) < $1.checkIn.sortKey(calendar) }) {
            add(hotel.name)
        }
        for other in trip.plans where other.id != plan.id && other.kind != .unknown { add(other.name) }
        return out
    }
}
