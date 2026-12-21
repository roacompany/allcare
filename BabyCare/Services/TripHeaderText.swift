import Foundation

/// 여행 머리 문구 — 홈 · 일정 · 예약 · 준비 · 베이비케어 홈 카드가 같이 쓴다. 순수 함수.
enum TripHeaderText {
    /// 「5.10(월)–5.14(금)」.
    static func dates(_ trip: Trip, calendar: Calendar) -> String {
        guard let s = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
              let e = Trip.date(fromDayKey: trip.endDay, calendar: calendar) else { return "" }
        return "\(TripDateText.day(s, calendar: calendar))–\(TripDateText.day(e, calendar: calendar))"
    }

    /// 「출발까지 5일」 · 「여행 2일째」 · 「다녀왔어요」.
    static func status(_ trip: Trip, today: Date, calendar: Calendar) -> String {
        guard let s = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
              let e = Trip.date(fromDayKey: trip.endDay, calendar: calendar) else { return "" }
        let day = calendar.startOfDay(for: today)
        if day < s {
            let n = calendar.dateComponents([.day], from: day, to: s).day ?? 0
            return "출발까지 \(n)일"
        }
        if day <= e {
            let n = (calendar.dateComponents([.day], from: s, to: day).day ?? 0) + 1
            return "여행 \(n)일째"
        }
        return "다녀왔어요"
    }

    /// 홈 머리 칩(시안 Main 「D-21」) — 출발 전 「D-n」 · 출발일 「오늘 출발」 · 여행 중 「여행 n일째」 · 다녀온 뒤 「다녀왔어요」.
    static func badge(_ trip: Trip, today: Date, calendar: Calendar) -> String {
        guard let s = Trip.date(fromDayKey: trip.startDay, calendar: calendar) else { return "" }
        let day = calendar.startOfDay(for: today)
        if day < s {
            let n = calendar.dateComponents([.day], from: day, to: s).day ?? 0
            return "D-\(n)"
        }
        if day == s { return "오늘 출발" }
        return status(trip, today: today, calendar: calendar)
    }

    /// 홈 머리 둘째 줄(시안 Main) — 「5.10(월)–5.14(금) · 4박 5일」.
    static func homeDates(_ trip: Trip, calendar: Calendar) -> String {
        guard let s = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
              let e = Trip.date(fromDayKey: trip.endDay, calendar: calendar) else { return "" }
        return "\(dates(trip, calendar: calendar)) · \(TripDateRangeText.nightsDays(start: s, end: e, calendar: calendar))"
    }

    /// 여행 고르기 메뉴 둘째 줄(263 · 264) — 「5.10(월)–5.14(금) · 첫째」.
    static func menuLine(_ trip: Trip, childName: String?, calendar: Calendar) -> String {
        [dates(trip, calendar: calendar), childName].compactMap { $0 }.joined(separator: " · ")
    }

    /// 베이비케어 홈 카드 둘째 줄 — 「첫째 · 5.10(월)–5.14(금) · 출발까지 21일」.
    static func cardLine(_ trip: Trip, childName: String?, today: Date, calendar: Calendar) -> String {
        [childName, dates(trip, calendar: calendar), status(trip, today: today, calendar: calendar)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// 일정 · 예약 · 준비 머리 아래 줄(시안) — 「오사카·교토 · 5.10(월)–5.14(금)」.
    static func subtitle(_ trip: Trip, calendar: Calendar) -> String {
        let span = dates(trip, calendar: calendar)
        return span.isEmpty ? trip.city : "\(trip.city) · \(span)"
    }
}

/// 지우기 물음 글(55 · 259 · 264 · 시안 TB-Trip-Delete · TB-Booking-Delete) — 무엇을 지우는지 이름과 날짜로. 순수 함수.
enum TripDeleteText {
    static let undoable = "되돌릴 수 없어요."

    /// 「오사카·교토 · 5.10(월)–5.14(금)\n예약과 체크한 할 일도 함께 삭제돼요. 되돌릴 수 없어요.」
    static func trip(_ trip: Trip, calendar: Calendar) -> String {
        "\(TripHeaderText.subtitle(trip, calendar: calendar))\n예약과 체크한 할 일도 함께 삭제돼요. \(undoable)"
    }

    /// 「교토 숙소, 5.10(월)–5.12(수)\n되돌릴 수 없어요.」 · 항공편 「KE725 가는 편, 5.10(월)」 · 렌터카 「{업체}, 인수일–반납일」.
    static func booking(_ b: TripBooking, calendar: Calendar) -> String {
        let name: String
        let when: String?
        switch b.kind {
        case .flight:
            name = CaptureBookingText.title(b)
            when = span(b.depart ?? b.arrive, nil, calendar)
        case .hotel:
            name = b.name ?? "숙소"
            when = span(b.checkIn, b.checkOut, calendar)
        case .rentalCar:
            name = b.company ?? "렌터카"
            when = span(b.pickup, b.carReturn, calendar)
        case .unknown:
            name = "예약"
            when = nil
        }
        return [name, when].compactMap { $0 }.joined(separator: ", ") + "\n" + undoable
    }

    /// 「교토 숙소에서 오사카 숙소까지, 5.11(화)\n되돌릴 수 없어요.」
    static func move(_ m: TripMove, calendar: Calendar) -> String {
        "\(m.fromLabel)에서 \(m.toLabel)까지, \(TripDateText.day(m.startAt, calendar: calendar))\n\(undoable)"
    }

    /// 「시험 신사, 5.11(화)\n되돌릴 수 없어요.」
    static func plan(_ p: TripPlan, calendar: Calendar) -> String {
        let day = p.when.map { TripDateText.day($0, calendar: calendar) } ?? p.day
        return "\(p.name), \(day)\n\(undoable)"
    }

    /// 「5.10(월)」 · 다른 날에 끝나면 「5.10(월)–5.12(수)」.
    private static func span(_ start: TripWhen?, _ end: TripWhen?, _ calendar: Calendar) -> String? {
        guard let start else { return nil }
        let first = day(start, calendar)
        guard let end, end.dayKey(calendar) != start.dayKey(calendar) else { return first }
        return "\(first)–\(day(end, calendar))"
    }

    private static func day(_ when: TripWhen, _ calendar: Calendar) -> String {
        let key = when.dayKey(calendar)
        guard let date = Trip.date(fromDayKey: key, calendar: calendar) else { return key }
        return TripDateText.day(date, calendar: calendar)
    }
}
