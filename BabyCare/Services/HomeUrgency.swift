import Foundation

// 홈 맨 위 「급한 알림」 판과 체온 줄의 판정 — 화면은 여기서 준 글자를 그대로 그린다.
// 기준(PO 2026-12-22 「네」): 아이 몸에 닿는 일이고, 때가 이미 지났거나 지금 일어나는 것
// = 접종 지연 · 열 · 35.5도 이하 체온 · 유통기한이 지난 분유. 나머지 띠는 「관심 항목」 아래로 간다.

// MARK: - 체온 기록

/// 체온 기록 하나. 같은 기록이 여러 목록(오늘 · 지난 7일 · 48시간)에 들어 있어도 한 번만 센다.
struct TemperatureReading: Equatable, Sendable {
    let id: String
    let celsius: Double
    let time: Date

    static let feverThreshold = AppConstants.feverThresholdCelsius
    /// 기록 창의 저체온 경고와 같은 값(`ActivityViewModel.temperatureWarning`).
    static let hypothermiaThreshold = 35.5

    var isFever: Bool { celsius >= Self.feverThreshold }
    var isHypothermia: Bool { celsius <= Self.hypothermiaThreshold }

    /// 여러 목록을 합쳐 받는다 — 자정을 넘긴 목록 겹침은 여기서 id 로 걸러낸다(day-attribution.md).
    static func from(_ lists: [Activity]...) -> [TemperatureReading] {
        var seen = Set<String>()
        var out: [TemperatureReading] = []
        for activity in lists.joined() where activity.type == .temperature {
            guard let celsius = activity.temperature, seen.insert(activity.id).inserted else { continue }
            out.append(TemperatureReading(id: activity.id, celsius: celsius, time: activity.startTime))
        }
        return out.sorted { $0.time < $1.time }
    }
}

// MARK: - 발열 일수

/// 38도 이상을 잰 날 — 홈 급한 판과 「이번 주 하이라이트」가 같이 쓴다(18 · 같은 열에 같은 일수).
struct FeverDays: Equatable, Sendable {
    /// 열을 잰 날(그날 0시) — 오래된 것부터.
    let days: [Date]
    /// 마지막으로 열을 잰 날까지 하루도 빠짐없이 이어진 날 수(어제 · 오늘 → 2, 그제 · 오늘 → 1). 열이 없으면 0.
    let streak: Int

    var count: Int { days.count }

    /// `since` 부터 `now` 까지(오늘 넣음) 잰 열을 센다.
    static func count(readings: [TemperatureReading], since: Date, now: Date,
                      calendar: Calendar = .current) -> FeverDays {
        let days = Set(readings
            .filter { $0.isFever && $0.time >= since && $0.time <= now }
            .map { calendar.startOfDay(for: $0.time) })
            .sorted()
        guard var cursor = days.last else { return FeverDays(days: [], streak: 0) }
        var streak = 1
        let daySet = Set(days)
        while let before = calendar.date(byAdding: .day, value: -1, to: cursor), daySet.contains(before) {
            streak += 1
            cursor = before
        }
        return FeverDays(days: days, streak: streak)
    }

    /// 이번 주(지난 6일 + 오늘 = 7일)의 시작 — 지난주(7일)와 같은 자로 잰다(day-attribution.md 「두 기간을 같은 자로」).
    static func weekStart(now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -6, to: today) ?? today
    }
}

// MARK: - 지금 체온 상태

/// 마지막으로 잰 체온으로 정한다(160) — 정상 체온을 적으면 열 안내가 내려간다.
enum TemperatureStatus: Equatable, Sendable {
    /// 48시간 안에 잰 체온 0건.
    case none
    /// 마지막 체온이 정상. `recentHigh` = 48시간 안에 그보다 먼저 잰 열(없으면 nil).
    case normal(last: TemperatureReading, recentHigh: TemperatureReading?)
    /// 마지막 체온이 38도 이상.
    case fever(last: TemperatureReading, days: FeverDays)
    /// 마지막 체온이 35.5도 이하.
    case hypothermia(last: TemperatureReading)

    /// 판에 그릴 두 줄.
    struct Line: Equatable, Sendable {
        let title: String
        let subtitle: String
    }

    static let window: TimeInterval = 2 * 24 * 60 * 60

    static func make(readings: [TemperatureReading], now: Date, calendar: Calendar = .current) -> TemperatureStatus {
        let recent = readings.filter { $0.time <= now && now.timeIntervalSince($0.time) <= window }
        guard let last = recent.max(by: { $0.time < $1.time }) else { return .none }
        if last.isFever {
            let days = FeverDays.count(readings: readings, since: FeverDays.weekStart(now: now, calendar: calendar),
                                       now: now, calendar: calendar)
            return .fever(last: last, days: days)
        }
        if last.isHypothermia { return .hypothermia(last: last) }
        let high = recent.filter { $0.isFever && $0.time < last.time }.max { $0.celsius < $1.celsius }
        return .normal(last: last, recentHigh: high)
    }

    /// 급한 판 줄 — 열 · 저체온일 때만.
    func urgentLine(now: Date, calendar: Calendar = .current) -> Line? {
        switch self {
        case .none, .normal:
            return nil
        case let .fever(last, days):
            if days.streak >= 2 {
                return Line(title: String(format: NSLocalizedString("insight.health.fever.consecutive", comment: ""), days.streak),
                            subtitle: NSLocalizedString("insight.health.fever.consecutive.sub", comment: ""))
            }
            if calendar.isDate(last.time, inSameDayAs: now) {
                return Line(title: String(format: NSLocalizedString("insight.health.fever.today", comment: ""), Self.degrees(last.celsius)),
                            subtitle: NSLocalizedString("insight.health.fever.today.sub", comment: ""))
            }
            return Line(title: String(format: NSLocalizedString("insight.health.fever.past", comment: ""),
                                      Self.dayWord(last.time, now: now, calendar: calendar), Self.degrees(last.celsius)),
                        subtitle: NSLocalizedString("insight.health.fever.today.sub", comment: ""))
        case let .hypothermia(last):
            let subtitle = NSLocalizedString("insight.health.hypothermia.sub", comment: "")
            if calendar.isDate(last.time, inSameDayAs: now) {
                return Line(title: String(format: NSLocalizedString("insight.health.hypothermia", comment: ""), Self.degrees(last.celsius)),
                            subtitle: subtitle)
            }
            // 어제 잰 것은 「어제 체온 35.3도였어요」 — 지금 일어나는 일처럼 읽히지 않게(열과 같은 말).
            return Line(title: String(format: NSLocalizedString("insight.health.hypothermia.past", comment: ""),
                                      Self.dayWord(last.time, now: now, calendar: calendar), Self.degrees(last.celsius)),
                        subtitle: subtitle)
        }
    }

    /// 오늘의 인사이트 줄 — 열이 났다가 정상으로 돌아온 때만(「마지막 체온 36.8도」).
    func insightLine(now: Date, calendar: Calendar = .current) -> Line? {
        guard case let .normal(last, high?) = self else { return nil }
        return Line(title: String(format: NSLocalizedString("insight.health.lastNormal", comment: ""), Self.degrees(last.celsius)),
                    subtitle: String(format: NSLocalizedString("insight.health.lastNormal.sub", comment: ""),
                                     Self.dayWord(high.time, now: now, calendar: calendar), Self.degrees(high.celsius)))
    }

    static func degrees(_ celsius: Double) -> String { String(format: "%.1f", celsius) }

    /// 「오늘」 · 「어제」 · 「그제」, 그보다 앞이면 「12월 20일」.
    static func dayWord(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "오늘"
        case 1: return "어제"
        case 2: return "그제"
        default: return DateFormatters.shortDate.string(from: date)
        }
    }
}

// MARK: - 급한 판

enum HomeUrgency {
    struct Item: Identifiable, Equatable {
        enum Kind: Equatable {
            /// 누르면 접종 목록.
            case overdueVaccinations
            /// 누르지 않는 줄(시안).
            case temperature
            /// 누르면 그 용품.
            case expiredFormula(productId: String)
        }

        let kind: Kind
        let icon: String
        let title: String
        let subtitle: String?

        var id: String {
            switch kind {
            case .overdueVaccinations: "vaccination"
            case .temperature: "temperature"
            case let .expiredFormula(productId): "formula-\(productId)"
            }
        }
    }

    /// 급한 판 줄 — 접종 지연, 체온, 지난 분유(전부 — 급한 것은 줄여 그리지 않는다) 순서.
    static func items(overdueVaccinationCount: Int, temperature: TemperatureStatus,
                      expiredFormula: [BabyProduct], now: Date, calendar: Calendar = .current) -> [Item] {
        var out: [Item] = []
        if overdueVaccinationCount > 0 {
            out.append(Item(kind: .overdueVaccinations, icon: "syringe.fill",
                            title: "접종 지연 \(overdueVaccinationCount)건", subtitle: nil))
        }
        if let line = temperature.urgentLine(now: now, calendar: calendar) {
            out.append(Item(kind: .temperature, icon: "thermometer.medium", title: line.title, subtitle: line.subtitle))
        }
        for product in expiredFormula {
            let until = product.expiryDate.map { "\(DateFormatters.shortDate.string(from: $0))까지" }
            out.append(Item(kind: .expiredFormula(productId: product.id), icon: product.category.icon,
                            title: "유통기한이 지난 분유",
                            subtitle: [product.name, until].compactMap { $0 }.joined(separator: ", ")))
        }
        return out
    }

    /// 유통기한이 지난 분유 — 급한 판으로 간다. 사용 완료로 바꾼 것은 뺀다.
    static func expiredFormula(in products: [BabyProduct]) -> [BabyProduct] {
        let expired: [BabyProduct] = products.filter { $0.isActive && $0.category == .formula && $0.isExpired }
        return expired.sorted { (a: BabyProduct, b: BabyProduct) -> Bool in
            (a.expiryDate ?? .distantPast) < (b.expiryDate ?? .distantPast)
        }
    }

    /// 임박 띠에 그릴 것 — 두 줄까지와 남은 수.
    static func noticeProducts(in products: [BabyProduct], limit: Int = 2) -> (shown: [BabyProduct], more: Int) {
        let all = expiringNotice(in: products)
        return (Array(all.prefix(limit)), max(0, all.count - limit))
    }

    /// 「유통기한 임박」 띠 — 곧 지나는 것과 이미 지난 것 가운데 분유가 아닌 것(지난 분유는 급한 판에 있다).
    /// 사용 완료로 바꾼 것은 빼고, 곧 지나는 것부터.
    static func expiringNotice(in products: [BabyProduct]) -> [BabyProduct] {
        let urgentIds = Set(expiredFormula(in: products).map(\.id))
        let notice: [BabyProduct] = products.filter {
            $0.isActive && ($0.isExpiringSoon || $0.isExpired) && !urgentIds.contains($0.id)
        }
        return notice.sorted { (a: BabyProduct, b: BabyProduct) -> Bool in
            (a.expiryDate ?? .distantFuture) < (b.expiryDate ?? .distantFuture)
        }
    }
}
