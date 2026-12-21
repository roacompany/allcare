import Foundation

/// 최근 7일 이유식 기록에 고기가 들었나 — 이름 없는 기록이 있으면 모름(연동 명세의 세 값 + 이유식 없음).
enum MeatPresence: String, Hashable, Sendable {
    case present
    case absent
    case unknown
    case noSolids
}

/// 할 일을 정하는 데 쓰는 아기 정보 — 앱 안의 기록에서 바로 만든다.
struct TripChildContext: Hashable, Sendable {
    var birthDate: Date
    var heightCm: Double?
    var weightKg: Double?
    var meat: MeatPresence
    var hasSolids: Bool
}

struct TripDeadline: Hashable, Sendable {
    let label: String
    /// 마감 시각. 날짜만 아는 마감은 그날 끝으로 친다(순서·D-day 용 · 글자는 text 로).
    let at: Date
    var hasTime = true

    /// 「5.8(토) 15:10」 · 날짜만 알면 「5.7(금)」.
    func text(calendar: Calendar) -> String {
        hasTime ? TripDateText.dayTime(at, calendar: calendar) : TripDateText.day(at, calendar: calendar)
    }

    /// 「가는 편 마감 5.8(토) 15:10」 · 「무료 취소 기한 5.10(월) 12:00」(시안 — 기한은 「마감」을 붙이지 않는다).
    func line(calendar: Calendar) -> String { "\(noun) \(text(calendar: calendar))" }

    /// 「가는 편 마감은 지났어요」 · 「무료 취소 기한은 지났어요」(시안 TB-Todo-After).
    var passedText: String { "\(noun)\(KoreanParticle.topic(after: noun)) 지났어요" }

    private var noun: String { label.hasSuffix("기한") ? label : "\(label) 마감" }
}

/// 할 일이 걸린 때 — 지나면 그 일은 홈에서 빠지고 준비의 「출발 전에 하지 못했어요」로 간다(269).
/// 가는 편 출발 · 체크인 · 렌터카 인수 · 모르면 출발일. 날짜만 알면 그날이 다 가야 지난다.
struct TripTaskAnchor: Hashable, Sendable {
    /// 「가는 편」 · 「교토 숙소」 · 「렌터카」 · 「출발일」
    let subject: String
    /// 「출발」 · 「체크인」 · 「인수」 — 출발일이면 nil.
    let event: String?
    let at: Date
    let hasTime: Bool

    init(subject: String, event: String?, when: TripWhen, calendar: Calendar) {
        self.subject = subject
        self.event = event
        self.at = when.time ?? when.startOfDay(calendar) ?? .distantFuture
        self.hasTime = when.time != nil
    }

    func hasPassed(now: Date, calendar: Calendar) -> Bool {
        if hasTime { return now > at }
        guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: at)) else { return false }
        return now >= next
    }

    /// 「가는 편 5.10(월) 15:10 출발로 지났어요」 · 「출발일 5.10(월)로 지났어요」(시안 TB-Todo-After).
    func passedText(calendar: Calendar) -> String {
        let when = hasTime ? TripDateText.dayTime(at, calendar: calendar) : TripDateText.day(at, calendar: calendar)
        guard let event else { return "\(subject) \(when)로 지났어요" }
        return "\(subject) \(when) \(event)\(KoreanParticle.direction(after: event)) 지났어요"
    }
}

/// 계산한 할 일 — 저장하지 않는다. id 는 규칙 키(+ 예약 id)라 다시 계산해도 완료 체크가 붙어 있다.
struct TripTask: Identifiable, Hashable, Sendable {
    let id: String
    /// 규칙 — 직접 적은 할 일은 nil(규칙 카드가 없다).
    let key: TripRuleKey?
    let title: String
    let detail: String?
    let deadlines: [TripDeadline]
    /// 출발 시각을 몰라 아직 못 낸 마감 — 「오는 편」.
    var openDeadlines: [String] = []
    let recommendedOn: Date
    let childNote: String?
    let childNoteIsAlert: Bool
    let bookingId: String?
    /// 걸린 때 — 배시넷 · 유아식처럼 마감으로만 정해지는 일은 nil(마감이 모두 지나면 지난 일).
    var anchor: TripTaskAnchor?
    /// 줄에 「5.7(금)쯤 하면 좋아요」를 단다 — 마감을 모르는 일(항공사에 묻기 · 시안 TB-Todo-Airline).
    var showsRecommended = false

    var earliestDeadline: Date? { deadlines.map(\.at).min() }

    /// 아직 안 지난 마감(시각으로 — 날짜만 아는 마감은 그날 끝).
    static func upcoming(_ deadlines: [TripDeadline], now: Date) -> [TripDeadline] { deadlines.filter { $0.at >= now } }

    /// 지난 일 — 걸린 때가 지났거나, 걸린 때 없이 마감이 모두 지났다(출발 시각을 모르는 편이 있으면 아직).
    func isPast(now: Date, calendar: Calendar) -> Bool {
        if let anchor { return anchor.hasPassed(now: now, calendar: calendar) }
        guard !deadlines.isEmpty, openDeadlines.isEmpty else { return false }
        return deadlines.allSatisfy { $0.at < now }
    }

    func pastText(calendar: Calendar) -> String {
        if let anchor { return anchor.passedText(calendar: calendar) }
        return deadlines.count == 1 ? deadlines[0].passedText : "마감은 모두 지났어요"
    }
}

/// 규칙과 예약에서 할 일을 만든다 — 설계서 §5. 순수 함수.
enum TripTaskEngine {

    static func tasks(trip: Trip, child: TripChildContext, now: Date, calendar: Calendar) -> [TripTask] {
        let start = Trip.date(fromDayKey: trip.startDay, calendar: calendar)
        let departure = start ?? calendar.startOfDay(for: now)
        let today = calendar.startOfDay(for: now)
        let isJapan = trip.isJapan

        /// 마감(없으면 출발) 7일 전 · 오늘보다 앞이면 오늘 · 걸린 때(없으면 마지막 마감)를 넘지 않는다(269 — 떠난 뒤 「오늘쯤」 막기).
        func recommended(_ deadlines: [TripDeadline], anchor: TripTaskAnchor? = nil, from start: Date? = nil) -> Date {
            let base = deadlines.map(\.at).min() ?? start ?? departure
            let day = calendar.startOfDay(for: base)
            let candidate = calendar.date(byAdding: .day, value: -7, to: day) ?? day
            let cap = calendar.startOfDay(for: anchor?.at ?? deadlines.map(\.at).max() ?? departure)
            return min(max(candidate, today), max(cap, day))
        }

        let startAnchor = TripTaskAnchor(subject: "출발일", event: nil, when: .day(trip.startDay), calendar: calendar)
        let outbound = trip.bookings
            .filter { $0.kind == .flight && $0.fromAirport.map(TripRoutePlace.homeAirports.contains) == true && $0.depart != nil }
            .min { ($0.depart?.sortKey(calendar) ?? "") < ($1.depart?.sortKey(calendar) ?? "") }
        let departureAnchor = outbound?.depart.map { TripTaskAnchor(subject: "가는 편", event: "출발", when: $0, calendar: calendar) }
            ?? startAnchor

        func legLabel(_ flight: TripBooking) -> String {
            flight.flightLeg ?? flight.flightNumber ?? "항공편"
        }

        var result: [TripTask] = []

        // 국제선만 — 두 공항이 모두 한국이면 국내선이라 배시넷 · 유아식 규칙(국제선)을 붙이지 않는다(257).
        let international = trip.bookings.filter { $0.kind == .flight && !isDomestic($0) }
        // 대한항공 편 — 시각 순. 출발 시각을 모르는 편은 마감을 지어내지 않고 「아직 못 낸 마감」으로 둔다(ADR-0001).
        let koreanAir = international.filter { $0.airline?.uppercased() == TripRuleCatalog.koreanAir }
        let flights: [(TripBooking, Date)] = koreanAir.compactMap { b in b.depart?.time.map { (b, $0) } }.sorted { $0.1 < $1.1 }
        let openLegs = koreanAir.filter { $0.depart?.time == nil }.map(legLabel)

        if !koreanAir.isEmpty {
            let bassinetDeadlines = flights.map { flight, at in
                TripDeadline(label: legLabel(flight),
                             at: at.addingTimeInterval(-TimeInterval(TripRuleCatalog.bassinetDeadlineHours * 3600)))
            }
            let note = bassinetNote(child)
            result.append(TripTask(id: TripRuleKey.bassinet.rawValue, key: .bassinet, title: "배시넷 신청", detail: nil,
                                   deadlines: bassinetDeadlines, openDeadlines: openLegs, recommendedOn: recommended(bassinetDeadlines),
                                   childNote: note.text, childNoteIsAlert: note.isAlert, bookingId: nil))

            if months(from: child.birthDate, to: departure, calendar: calendar) < 24 {
                let mealDeadlines = flights.map { flight, at in
                    TripDeadline(label: legLabel(flight),
                                 at: at.addingTimeInterval(-TimeInterval(TripRuleCatalog.infantMealDeadlineHours * 3600)))
                }
                result.append(TripTask(id: TripRuleKey.infantMeal.rawValue, key: .infantMeal, title: "유아식 신청", detail: nil,
                                       deadlines: mealDeadlines, openDeadlines: openLegs, recommendedOn: recommended(mealDeadlines),
                                       childNote: nil, childNoteIsAlert: false, bookingId: nil))
            }
        }

        // 대한항공이 아닌 국제선 — 기한 자료가 없으니 항공사에 묻는 일 하나(257 · 시안 TB-Todo-Airline). 유아(24개월 미만)만.
        let others = international.filter { $0.airline?.uppercased() != TripRuleCatalog.koreanAir }
            .sorted { $0.flightOrder(calendar) < $1.flightOrder(calendar) }
        if !others.isEmpty, months(from: child.birthDate, to: departure, calendar: calendar) < 24 {
            let names = others.map { [legLabel($0), $0.flightNumber].compactMap { $0 }.joined(separator: " ") }
            let departs = others.compactMap(\.depart)
            // 마지막 편이 떠나면 물을 일이 없다 — 그때 지난 일로 간다(269)
            let lastDeparting = others.last { $0.depart != nil }
            let anchor = lastDeparting.flatMap { flight in
                flight.depart.map { TripTaskAnchor(subject: legLabel(flight), event: "출발", when: $0, calendar: calendar) }
            }
            var ask = TripTask(id: TripRuleKey.airlineInfant.rawValue, key: .airlineInfant, title: TripRuleCatalog.card(.airlineInfant).title,
                               detail: "\(names.joined(separator: ", ")), 대한항공이 아니라 기한을 몰라요", deadlines: [],
                               recommendedOn: recommended([], anchor: anchor, from: departs.first?.startOfDay(calendar)),
                               childNote: nil, childNoteIsAlert: false, bookingId: nil, anchor: anchor)
            ask.showsRecommended = true
            result.append(ask)
        }

        if isJapan, child.hasSolids {
            let note = solidsNote(child.meat)
            result.append(TripTask(id: TripRuleKey.solidsQuarantine.rawValue, key: .solidsQuarantine, title: "이유식 반입 계획",
                                   detail: nil, deadlines: [], recommendedOn: recommended([], anchor: departureAnchor),
                                   childNote: note.text, childNoteIsAlert: note.isAlert, bookingId: nil, anchor: departureAnchor))
        }

        let underSix = months(from: child.birthDate, to: departure, calendar: calendar) < 72
        result += bookingTasks(trip, carSeat: isJapan && underSix, startAnchor: startAnchor, calendar: calendar,
                               recommended: { recommended($0, anchor: $1) })
        // 직접 적은 할 일(9 가) — 고른 날(지났으면 오늘) · 날이 없으면 출발 전 주. 마감 · 걸린 때가 없어 지난 일로 빼지 않는다.
        for custom in trip.customTasks {
            let day = custom.day.flatMap { Trip.date(fromDayKey: $0, calendar: calendar) }
            result.append(TripTask(id: custom.taskId, key: nil, title: custom.title,
                                   detail: day.map { "\(TripDateText.day($0, calendar: calendar))에 해요" },
                                   deadlines: [], recommendedOn: day.map { max($0, today) } ?? recommended([]),
                                   childNote: nil, childNoteIsAlert: false, bookingId: nil))
        }
        return result
    }

    /// 예약마다 — 렌터카 카시트(일본 · 6세 미만) · 숙소 아기침대. 예약 순서 그대로.
    private static func bookingTasks(_ trip: Trip, carSeat: Bool, startAnchor: TripTaskAnchor, calendar: Calendar,
                                     recommended: ([TripDeadline], TripTaskAnchor) -> Date) -> [TripTask] {
        trip.bookings.compactMap { booking in
            let cancel = freeCancelDeadline(booking, calendar: calendar).map { [$0] } ?? []
            switch booking.kind {
            case .rentalCar where carSeat:
                let anchor = booking.pickup.map { TripTaskAnchor(subject: "렌터카", event: "인수", when: $0, calendar: calendar) } ?? startAnchor
                return TripTask(id: "\(TripRuleKey.carSeat.rawValue)-\(booking.id)", key: .carSeat, title: "렌터카 카시트 확인",
                                detail: booking.company, deadlines: cancel, recommendedOn: recommended(cancel, anchor),
                                childNote: nil, childNoteIsAlert: false, bookingId: booking.id, anchor: anchor)
            case .hotel:
                let anchor = booking.checkIn.map { TripTaskAnchor(subject: booking.name ?? "숙소", event: "체크인", when: $0, calendar: calendar) }
                    ?? startAnchor
                return TripTask(id: "\(TripRuleKey.hotelCrib.rawValue)-\(booking.id)", key: .hotelCrib, title: "숙소에 아기침대 요청",
                                detail: booking.name, deadlines: cancel, recommendedOn: recommended(cancel, anchor),
                                childNote: nil, childNoteIsAlert: false, bookingId: booking.id, anchor: anchor)
            case .flight, .rentalCar, .unknown:
                return nil
            }
        }
    }

    /// 두 공항이 같은 나라 — 국내선(김포 → 제주 · 하네다 → 오키나와). 공항을 모르면 국제선으로 둔다(있던 할 일을 말없이 빼지 않게).
    private static func isDomestic(_ flight: TripBooking) -> Bool {
        guard let from = AirportFacilityCatalog.country(of: flight.fromAirport),
              let to = AirportFacilityCatalog.country(of: flight.toAirport) else { return false }
        return from == to
    }

    /// 날짜만 아는 기한은 그날 끝까지다.
    private static func freeCancelDeadline(_ booking: TripBooking, calendar: Calendar) -> TripDeadline? {
        guard let when = booking.freeCancel else { return nil }
        if let time = when.time { return TripDeadline(label: "무료 취소 기한", at: time) }
        guard let day = when.startOfDay(calendar), let end = calendar.date(byAdding: .second, value: 86_399, to: day) else { return nil }
        return TripDeadline(label: "무료 취소 기한", at: end, hasTime: false)
    }

    private static func months(from birth: Date, to day: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.month], from: birth, to: day).month ?? 0
    }

    private static func bassinetNote(_ child: TripChildContext) -> (text: String, isAlert: Bool) {
        guard let h = child.heightCm, let w = child.weightKg else { return ("키·체중을 입력하면 알려 드려요", false) }
        if h <= TripRuleCatalog.bassinetMaxHeightCm && w <= TripRuleCatalog.bassinetMaxWeightKg {
            return ("우리 아이 해당(키·체중 기준 안)", false)
        }
        return ("키 75cm·체중 11kg을 넘으면 기내에서 못 쓸 수 있어요", true)
    }

    private static func solidsNote(_ meat: MeatPresence) -> (text: String?, isAlert: Bool) {
        switch meat {
        case .present: return ("최근 7일 이유식 기록에 고기 든 것이 있어요", true)
        case .absent: return ("최근 7일 이유식 기록 이름에서 고기를 찾지 못했어요", false)
        case .unknown: return ("이름 없는 이유식 기록이 있어 고기가 들었는지 몰라요", false)
        case .noSolids: return (nil, false)
        }
    }
}
