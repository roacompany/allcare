import Foundation

/// 예약 입력의 규칙 — 다듬기 · 저장 막는 까닭 · 기본값. 순수 함수(시트가 부른다).
enum TripBookingForm {
    /// 넣는 창의 물음 — 새 렌터카는 업체부터 묻는다(54 · 시안 TB-Entry-Rental).
    /// ⛔ 같이 쓰는 problem 에 넣지 않는다 — Babycare AI로 읽은 렌터카 · 업체 없이 저장된 렌터카를 고칠 때까지 막힌다.
    static func entryProblem(_ booking: TripBooking, isNew: Bool, calendar: Calendar) -> String? {
        if isNew, booking.kind == .rentalCar, (booking.company ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "업체 이름을 입력해 주세요"
        }
        return problem(booking, calendar: calendar)
    }

    /// 일정 「추가」가 흐린 까닭(266) — 위에서 아래 순서로 처음 빈 것.
    static func moveProblem(_ move: TripMove, hasStart: Bool) -> String? {
        if move.fromLabel.trimmingCharacters(in: .whitespaces).isEmpty { return "출발지를 넣어 주세요" }
        if move.toLabel.trimmingCharacters(in: .whitespaces).isEmpty { return "도착지를 넣어 주세요" }
        if !hasStart { return "출발 시각을 넣어 주세요" }
        if move.minutes <= 0 { return "소요 시간을 넣어 주세요" }
        return nil
    }

    /// 코드의 공백을 지우고 대문자로 — 「 KE」라고 넣어도 대한항공 규칙·공항 안내가 꺼지지 않게.
    static func normalized(_ booking: TripBooking) -> TripBooking {
        var b = booking
        b.airline = code(b.airline)
        b.flightNumber = code(b.flightNumber)
        b.fromAirport = code(b.fromAirport)
        b.toAirport = code(b.toAirport)
        b.name = text(b.name)
        b.address = text(b.address)
        b.company = text(b.company)
        b.pickupPlace = text(b.pickupPlace)
        b.returnPlace = text(b.returnPlace)
        b.pickupAddress = text(b.pickupAddress)
        b.returnAddress = text(b.returnAddress)
        return b
    }

    // MARK: - 렌터카 인수·반납 · 일정 출발·도착 — 찾아 고른 곳은 주소까지(숙소와 같은 규칙)

    enum RentalSpot { case pickup, carReturn }
    enum MoveEnd { case from, to }

    /// 렌터카 인수·반납 장소를 찾아 골랐다 — 이름과 주소를 함께(숙소 `pickingHotel` 과 같은 규칙:
    /// 지도가 주소를 안 줬어도 같은 이름을 다시 고른 것뿐이면 지닌 주소를 지킨다).
    static func pickingRentalPlace(_ pick: PlaceSearchModel.Pick, at spot: RentalSpot, into booking: TripBooking) -> TripBooking {
        var b = booking
        switch spot {
        case .pickup:
            if pick.address != nil || pick.name != booking.pickupPlace { b.pickupAddress = pick.address }
            b.pickupPlace = pick.name
        case .carReturn:
            if pick.address != nil || pick.name != booking.returnPlace { b.returnAddress = pick.address }
            b.returnPlace = pick.name
        }
        return b
    }

    /// 칩·직접 입력으로 이름만 바뀌었다 — 다른 이름이면 그 칸의 주소를 비운다(옛 주소로 길을 찾으면 다른 곳으로 간다).
    static func typingRentalPlace(_ text: String?, at spot: RentalSpot, into booking: TripBooking) -> TripBooking {
        var b = booking
        switch spot {
        case .pickup:
            if text != booking.pickupPlace { b.pickupAddress = nil }
            b.pickupPlace = text
        case .carReturn:
            if text != booking.returnPlace { b.returnAddress = nil }
            b.returnPlace = text
        }
        return b
    }

    /// 일정 출발지·도착지를 찾아 골랐다 — 이름과 주소를 함께(같은 규칙).
    static func pickingMovePlace(_ pick: PlaceSearchModel.Pick, at end: MoveEnd, into move: TripMove) -> TripMove {
        var m = move
        switch end {
        case .from:
            if pick.address != nil || pick.name != move.fromLabel { m.fromAddress = pick.address }
            m.fromLabel = pick.name
        case .to:
            if pick.address != nil || pick.name != move.toLabel { m.toAddress = pick.address }
            m.toLabel = pick.name
        }
        return m
    }

    /// 칩·직접 입력으로 이름만 바뀌었다 — 다른 이름이면 그 칸의 주소를 비운다.
    static func typingMovePlace(_ text: String, at end: MoveEnd, into move: TripMove) -> TripMove {
        var m = move
        switch end {
        case .from:
            if text != move.fromLabel { m.fromAddress = nil }
            m.fromLabel = text
        case .to:
            if text != move.toLabel { m.toAddress = nil }
            m.toLabel = text
        }
        return m
    }

    /// 일정 넣는 창이 차 시간을 물을 글자 — 찾아 고른 주소가 있으면 주소, 없으면 이름.
    static func routeText(for move: TripMove, at end: MoveEnd) -> String {
        let (label, address) = end == .from ? (move.fromLabel, move.fromAddress) : (move.toLabel, move.toAddress)
        return text(address) ?? label
    }

    /// 숙소를 고른 결과 — 이름과 주소를 함께 바꾼다.
    /// 🔴 다른 이름을 직접 입력하면 주소를 비운다: 주소 칸이 없어 고칠 길이 없고, 길찾기는 주소를 먼저 봐서 옛 숙소로 간다.
    ///    같은 이름을 다시 누른 것뿐이면 주소를 지킨다.
    static func pickingHotel(_ pick: PlaceSearchModel.Pick, into booking: TripBooking) -> TripBooking {
        var b = booking
        if pick.address != nil || pick.name != booking.name {
            b.address = pick.address
        }
        b.name = pick.name
        return b
    }

    /// 저장을 막는 까닭(nil = 저장 가능). 다듬은 값으로 본다.
    /// ⛔ 시각을 요구하지 않는다 — 날짜만 알면 저장하고 일정표가 「미정」으로 묻는다(ADR-0001).
    static func problem(_ booking: TripBooking, calendar: Calendar) -> String? {
        let b = normalized(booking)
        switch b.kind {
        case .flight:
            if b.airline == nil { return "항공사 코드를 입력해 주세요" }
            if b.flightNumber == nil { return "편명을 입력해 주세요" }
            if b.depart == nil && b.arrive == nil { return "날짜를 골라 주세요" }
            if let dep = b.depart?.time, let arr = b.arrive?.time, arr <= dep { return "도착이 출발보다 늦어야 해요" }
        case .hotel:
            if b.name == nil { return "숙소 이름을 입력해 주세요" }
            guard let start = b.checkIn else { return "체크인 날짜를 골라 주세요" }
            if let end = b.checkOut, !isAfter(end, start, calendar: calendar) { return "체크아웃이 체크인보다 늦어야 해요" }
        case .rentalCar:
            guard let start = b.pickup else { return "인수 날짜를 골라 주세요" }
            if let end = b.carReturn, !isAfter(end, start, sameDayIsFine: true, calendar: calendar) { return "반납이 인수보다 늦어야 해요" }
        case .unknown:
            return "이 예약은 새 버전 앱에서 수정할 수 있어요"
        }
        return nil
    }

    /// 둘 다 시각을 알면 시각으로, 아니면 날짜로 잰다. 시각을 모르는 같은 날은 앞뒤를 모른다 — 당일 렌터카는 막지 않는다.
    private static func isAfter(_ later: TripWhen, _ earlier: TripWhen, sameDayIsFine: Bool = false, calendar: Calendar) -> Bool {
        if let a = later.time, let b = earlier.time { return a > b }
        let (a, b) = (later.dayKey(calendar), earlier.dayKey(calendar))
        return sameDayIsFine ? a >= b : a > b
    }

    /// 새 예약 — 날짜만 여행 첫날로 두고 시각은 비운다. 🩸 14:00 을 넣어 두었더니 일정표에 지어낸 시각이 나왔다(2026-11-06).
    /// 항공사·편명도 비워 둔다(미리 채우면 다른 항공사가 대한항공 마감을 물려받는다).
    static func newBooking(_ kind: TripBooking.Kind, tripStart: Date, calendar: Calendar) -> TripBooking {
        let first = TripWhen.day(Trip.dayKey(tripStart, calendar: calendar))
        let next = (calendar.date(byAdding: .day, value: 1, to: tripStart)).map { TripWhen.day(Trip.dayKey($0, calendar: calendar)) }
        switch kind {
        case .flight: return TripBooking(kind: .flight)
        case .hotel: return TripBooking(kind: .hotel, checkIn: first, checkOut: next)
        case .rentalCar: return TripBooking(kind: .rentalCar, pickup: first, carReturn: next)
        case .unknown: return TripBooking(kind: .hotel)
        }
    }

    private static func code(_ s: String?) -> String? {
        guard let s else { return nil }
        let v = s.uppercased().filter { !$0.isWhitespace }
        return v.isEmpty ? nil : v
    }

    private static func text(_ s: String?) -> String? {
        guard let s else { return nil }
        let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }
}

/// 넣는 창을 닫기 전에 물을지(255) — 처음 값과 다르면 묻는다. 적었다 지운 빈칸은 처음과 같다.
enum TripEntryDraft {
    static func changed(_ initial: TripBooking, _ current: TripBooking) -> Bool {
        TripBookingForm.normalized(initial) != TripBookingForm.normalized(current)
    }

    /// 일정 — 넣지 않은 시각(시각 고르기의 시작점일 뿐)은 바뀐 것으로 치지 않는다.
    static func changed(_ initial: TripMove, hadStart: Bool, _ current: TripMove, hasStart: Bool, calendar: Calendar = .current) -> Bool {
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if trimmed(initial.fromLabel) != trimmed(current.fromLabel) || trimmed(initial.toLabel) != trimmed(current.toLabel) { return true }
        if initial.minutes != current.minutes || hadStart != hasStart { return true }
        if hasStart, initial.startAt != current.startAt { return true }
        // 시각 없이 날짜만 고른 것도 바뀐 것
        return !calendar.isDate(initial.startAt, inSameDayAs: current.startAt)
    }
}
