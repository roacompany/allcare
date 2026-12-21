import Foundation

// MARK: - 여행 수정·만들기 — 여행 일정 앱처럼(PO 2026-11-06 「여행일정 앱처럼... 제발....」) · 순수 판정

/// 여행 기간 고르기 — 달력에서 시작·끝을 차례로 누른다.
/// 첫 탭 = 시작(끝 비움) · 둘째 탭 = 끝(시작보다 앞이면 새 시작) · 셋째 탭 = 다시 시작.
struct TripDateRangeSelection: Equatable, Sendable {
    var start: Date?
    var end: Date?

    /// 달력 칸 하나가 기간에서 맡은 자리 — 그리기용.
    enum Role: Equatable, Sendable {
        case none
        /// 시작만 골랐거나 당일 여행 — 동그라미 하나(띠 없음).
        case single
        case start
        case inside
        case end
    }

    init(start: Date? = nil, end: Date? = nil) {
        self.start = start
        self.end = end
    }

    var isComplete: Bool { start != nil && end != nil }

    mutating func tap(_ date: Date, calendar: Calendar) {
        let day = calendar.startOfDay(for: date)
        if let start, end == nil, day >= start {
            end = day
        } else {
            start = day
            end = nil
        }
    }

    func role(of date: Date, calendar: Calendar) -> Role {
        let day = calendar.startOfDay(for: date)
        guard let start else { return .none }
        guard let end, end != start else { return day == start ? .single : .none }
        if day == start { return .start }
        if day == end { return .end }
        return day > start && day < end ? .inside : .none
    }
}

/// 기간 글자 — 「5.10(월) – 5.14(금)」 · 「4박 5일」 · 하루면 「당일」.
enum TripDateRangeText {
    static func span(start: Date, end: Date, calendar: Calendar) -> String {
        "\(TripDateText.day(start, calendar: calendar)) – \(TripDateText.day(end, calendar: calendar))"
    }

    static func nightsDays(start: Date, end: Date, calendar: Calendar) -> String {
        let nights = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
        return nights <= 0 ? "당일" : "\(nights)박 \(nights + 1)일"
    }
}

/// 여행지 — 저장은 「·」로 이은 글자 그대로(Trip.city · 예: 「오사카·교토」). 화면은 도시 칩.
enum TripCityList {
    static let separator = "·"

    /// 자주 가는 일본 도시 — 「+ 도시 추가」 아래 칩.
    static let common = ["오사카", "교토", "도쿄", "후쿠오카", "삿포로", "오키나와", "나고야", "고베", "나라", "요코하마"]

    static func split(_ city: String) -> [String] {
        let parts = city.split(whereSeparator: { "·,/、".contains($0) }).map { String($0) }
        return clean(parts)
    }

    static func join(_ cities: [String]) -> String {
        clean(cities).joined(separator: separator)
    }

    static func adding(_ name: String, to cities: [String]) -> [String] {
        clean(cities + [name])
    }

    static func suggestions(excluding chosen: [String]) -> [String] {
        let taken = Set(clean(chosen))
        return common.filter { !taken.contains($0) }
    }

    /// 앞뒤 공백 · 빈칸 · 중복(먼저 나온 것만) 빼기.
    private static func clean(_ names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }
}

/// 달력 한 달 — 일요일 시작 · 1일 앞은 빈칸(nil).
enum TripMonthGrid {
    static func monthStart(_ date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: parts) ?? calendar.startOfDay(for: date)
    }

    static func cells(month: Date, calendar: Calendar) -> [Date?] {
        let first = monthStart(month, calendar: calendar)
        guard let days = calendar.range(of: .day, in: .month, for: first)?.count else { return [] }
        // weekday 1 = 일요일 — 기기 설정(첫 요일)과 상관없이 일요일 시작.
        let leading = calendar.component(.weekday, from: first) - 1
        let dates: [Date?] = (0..<days).map { calendar.date(byAdding: .day, value: $0, to: first) }
        return Array(repeating: nil, count: max(0, leading)) + dates
    }

    static func shift(_ month: Date, by months: Int, calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: months, to: monthStart(month, calendar: calendar)) ?? month
    }

    static func title(_ month: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: month)
        return "\(parts.year ?? 0)년 \(parts.month ?? 0)월"
    }
}

/// 기간을 바꾸면 밖으로 나가는 예약 — 저장 전에 묻는다(270 · 시안 TB-Edit-Ask).
struct TripOutsideBookings: Equatable, Sendable, Identifiable {
    struct Row: Equatable, Sendable, Identifiable {
        let id: String
        let title: String
        let detail: String
    }

    let title: String
    let message: String
    let rows: [Row]
    let widenTitle: String
    let widenStart: Date
    let widenEnd: Date

    var id: String { rows.map(\.id).joined(separator: ",") + widenTitle }
}

enum TripEditForm {
    /// 옛 기간 안에 있다가 새 기간 밖으로 나가는 예약 — 없으면 nil(묻지 않는다).
    /// 이미 밖에 있던 예약은 세지 않는다. 순서 = 항공 · 숙소 · 렌터카, 같은 종류는 날짜순.
    static func outsideBookings(trip: Trip, start: Date, end: Date, calendar: Calendar) -> TripOutsideBookings? {
        guard let oldStart = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
              let oldEnd = Trip.date(fromDayKey: trip.endDay, calendar: calendar) else { return nil }
        let newStart = calendar.startOfDay(for: start)
        let newEnd = calendar.startOfDay(for: max(end, start))
        func leaving(_ when: TripWhen?) -> Leaving? {
            guard let when, let day = when.startOfDay(calendar),
                  day >= oldStart, day <= oldEnd, day < newStart || day > newEnd else { return nil }
            return Leaving(when: when, day: day)
        }
        let found = trip.bookings.compactMap { leavingRow($0, leaving: leaving, calendar: calendar) }
            .sorted { ($0.order, $0.days.first ?? .distantPast) < ($1.order, $1.days.first ?? .distantPast) }
        guard let first = found.first else { return nil }

        let days = found.flatMap(\.days)
        let widenStart = min(newStart, days.min() ?? newStart)
        let widenEnd = max(newEnd, days.max() ?? newEnd)
        let shrinking = newStart >= oldStart && newEnd <= oldEnd
        let span = "\(TripDateText.day(newStart, calendar: calendar))–\(TripDateText.day(newEnd, calendar: calendar))"
        return TripOutsideBookings(
            title: "\(first.subject)\(KoreanParticle.subject(after: first.subject)) 새 기간 밖이에요",
            message: "여행을 \(span)로 \(shrinking ? "줄이면" : "바꾸면") 아래 \(countWord(found.count)) 기간 밖에 남아요.",
            rows: found.map(\.row),
            widenTitle: widenTitle(from: widenStart, to: widenEnd, start: newStart, end: newEnd, calendar: calendar),
            widenStart: widenStart, widenEnd: widenEnd)
    }

    private struct Leaving {
        let when: TripWhen
        let day: Date
    }

    private struct LeavingRow {
        let order: Int
        let subject: String
        let row: TripOutsideBookings.Row
        let days: [Date]
    }

    private static func leavingRow(_ b: TripBooking, leaving: (TripWhen?) -> Leaving?, calendar: Calendar) -> LeavingRow? {
        func row(_ order: Int, _ subject: String, _ title: String, _ detail: String, _ days: [Date]) -> LeavingRow {
            LeavingRow(order: order, subject: subject, row: .init(id: b.id, title: title, detail: detail), days: days)
        }
        func at(_ l: Leaving, place: String? = nil) -> String {
            [[TripDateText.day(l.day, calendar: calendar), l.when.time.map { TripDateText.time($0, calendar: calendar) }]
                .compactMap { $0 }.joined(separator: " "), place].compactMap { $0 }.joined(separator: ", ")
        }
        switch b.kind {
        case .flight:
            guard let l = leaving(b.depart ?? b.arrive) else { return nil }
            let home = TripRoutePlace.homeAirports
            let direction = b.fromAirport.map(home.contains) == true ? "가는 편" : (b.toAirport.map(home.contains) == true ? "오는 편" : nil)
            let route = (b.fromAirport == nil && b.toAirport == nil) ? nil : "\(shortAirport(b.fromAirport)) → \(shortAirport(b.toAirport))"
            let title = [direction, b.flightNumber, route].compactMap { $0 }.joined(separator: " ")
            return row(0, direction ?? "항공편", title, "\(at(l)) \(b.depart == nil ? "도착" : "출발")", [l.day])
        case .hotel:
            let name = b.name ?? "숙소"
            switch (leaving(b.checkIn), leaving(b.checkOut)) {
            case let (checkIn?, checkOut?):
                return row(1, "숙소", name, "\(TripDateText.day(checkIn.day, calendar: calendar))–\(TripDateText.day(checkOut.day, calendar: calendar))",
                           [checkIn.day, checkOut.day])
            case let (checkIn?, nil): return row(1, "숙소", "\(name) 체크인", at(checkIn), [checkIn.day])
            case let (nil, checkOut?): return row(1, "숙소", "\(name) 체크아웃", at(checkOut), [checkOut.day])
            case (nil, nil): return nil
            }
        case .rentalCar:
            switch (leaving(b.pickup), leaving(b.carReturn)) {
            case let (pickup?, back?):
                return row(2, "렌터카", "렌터카", "\(TripDateText.day(pickup.day, calendar: calendar))–\(TripDateText.day(back.day, calendar: calendar))",
                           [pickup.day, back.day])
            case let (pickup?, nil): return row(2, "렌터카", "렌터카 인수", at(pickup, place: b.pickupPlace), [pickup.day])
            case let (nil, back?): return row(2, "렌터카", "렌터카 반납", at(back, place: b.returnPlace), [back.day])
            case (nil, nil): return nil
            }
        case .unknown:
            return nil
        }
    }

    /// 「KIX」 → 「간사이」 — 모르는 코드는 그대로, 없으면 「?」.
    private static func shortAirport(_ code: String?) -> String {
        guard let code = code?.uppercased() else { return "?" }
        return TripRoutePlace.airports.first { $0.code == code }?.names.first ?? code
    }

    private static func countWord(_ n: Int) -> String {
        switch n {
        case 1: return "예약이"
        case 2: return "두 예약이"
        case 3: return "세 예약이"
        case 4: return "네 예약이"
        default: return "예약 \(n)개가"
        }
    }

    private static func widenTitle(from widenStart: Date, to widenEnd: Date, start: Date, end: Date, calendar: Calendar) -> String {
        let s = TripDateText.day(widenStart, calendar: calendar)
        let e = TripDateText.day(widenEnd, calendar: calendar)
        switch (widenStart < start, widenEnd > end) {
        case (true, true): return "기간을 \(s)–\(e)로"
        case (true, false): return "기간을 \(s)부터로"
        default: return "기간을 \(e)까지로"
        }
    }

    /// 「만들기 · 저장」이 흐린 까닭(271 · 시안 TB-Trip-New) — 위에서 아래 순서로 처음 빈 것.
    /// countries = 도시 → 지도가 답한 나라 · kept = 고치기 전부터 있던 도시(그대로 둔다 · PO 2026-12-21 「7:가」).
    static func problem(cities: [String], selection: TripDateRangeSelection,
                        countries: [String: String] = [:], kept: [String] = []) -> String? {
        if cities.isEmpty { return "여행지를 넣어 주세요" }
        if !outsideJapan(cities: cities, countries: countries, kept: kept).isEmpty { return "지금은 일본 여행만 만들 수 있어요" }
        if selection.start == nil { return "출발일을 골라 주세요" }
        if selection.end == nil { return "귀국일을 골라 주세요" }
        return nil
    }

    /// 저장(만들기) 가능 — 도시 하나 이상 · 일본 밖 새 도시 없음 · 시작·끝 모두.
    static func canSave(cities: [String], selection: TripDateRangeSelection,
                        countries: [String: String] = [:], kept: [String] = []) -> Bool {
        guard !cities.isEmpty, outsideJapan(cities: cities, countries: countries, kept: kept).isEmpty,
              let start = selection.start, let end = selection.end else { return false }
        return end >= start
    }

    /// 도시 칩 아래 한 줄씩 — 「다낭은 베트남에 있어요.」(시안 TB-City-Ga).
    static func countryLines(cities: [String], countries: [String: String], kept: [String]) -> [String] {
        let names = Locale(identifier: "ko_KR")
        return outsideJapan(cities: cities, countries: countries, kept: kept).compactMap { city, code in
            guard let country = names.localizedString(forRegionCode: code), country != city else { return nil }
            return "\(city)\(KoreanParticle.topic(after: city)) \(country)에 있어요."
        }
    }

    /// 지도가 일본 밖이라고 답한 새 도시 — 답을 못 받은 도시 · 고치기 전부터 있던 도시(kept)는 막지 않는다(254 가).
    private static func outsideJapan(cities: [String], countries: [String: String], kept: [String]) -> [(city: String, code: String)] {
        cities.compactMap { city in
            guard !kept.contains(city), let code = countries[city]?.uppercased(), code != "JP" else { return nil }
            return (city, code)
        }
    }
}
