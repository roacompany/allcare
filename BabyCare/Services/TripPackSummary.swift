import Foundation

/// 준비 「짐」 칸(시안 TB-Pack) — 기본 준비 셋 + 최근 7일 기록으로 센 아이 짐. 글자는 다 지어서 준다.
/// 체크 · 담당은 할 일과 같은 taskStates 에 둔다(`pack-*` 키 · 영구 계약).
/// 셈(설계 판단 6): 그 종류를 적은 날만 나눈다(안 적은 날을 0으로 치지 않는다) · 하루 평균은 반올림 × 여행 일수.
struct TripPackSummary: Equatable, Sendable {
    struct Item: Equatable, Sendable, Identifiable {
        /// taskStates 키 — 「pack-passport」 · 「pack-diapers」 …
        let id: String
        let title: String
        let detail: String
        /// 오른쪽 굵은 수 — 「35장」 · 「20번」 · 「10끼」. 기록이 없으면 nil.
        let count: String?
    }

    /// 「아이 짐, 4박 5일」
    let title: String
    let items: [Item]

    nonisolated static let insuranceId = "pack-insurance"

    /// 기본 준비 셋 — 체크 · 담당.
    static let basics: [Item] = [
        Item(id: "pack-passport", title: "아이 여권", detail: "아이 이름으로 된 여권이 있는지, 만료일을 확인해요", count: nil),
        Item(id: insuranceId, title: "여행자 보험", detail: "아이도 보험에 들었는지 확인해요", count: nil),
        Item(id: "pack-medicine", title: "상비약",
             detail: "평소 쓰던 해열제와 체온계를 챙겨요. 약은 소아과에서 들은 대로 써 주세요.", count: nil)
    ]

    static func build(activities: [Activity], window: DateInterval, trip: Trip, rhythm: BabyRhythm?, calendar: Calendar) -> TripPackSummary {
        let tripDays = max(trip.days(calendar: calendar).count, 1)
        var title = "아이 짐"
        if let s = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
           let e = Trip.date(fromDayKey: trip.endDay, calendar: calendar) {
            title += ", \(TripDateRangeText.nightsDays(start: s, end: e, calendar: calendar))"
        }
        // 같은 기록은 한 번 · 창에서 시작한 것만 · 같은 종류를 같은 분에 두 번 적었으면 한 번.
        var seenIds = Set<String>()
        var seenMinutes = Set<String>()
        let unique = activities.filter { seenIds.insert($0.id).inserted && $0.type != .unknown }
        let inWindow = ActivityDayAttribution.startedWithin(unique, from: window.start, to: window.end.addingTimeInterval(-0.001))
            .filter { seenMinutes.insert("\($0.type.rawValue)-\(Int($0.startTime.timeIntervalSince1970 / 60))").inserted }

        let diapers = inWindow.filter { $0.type.category == .diaper }
        let formula = inWindow.filter(\.isFormulaBottle)
        let solids = inWindow.filter { $0.type == .feedingSolid }

        var items: [Item] = []
        if let d = perDay(diapers, calendar) {
            items.append(Item(id: "pack-diapers", title: "기저귀",
                              detail: "하루 평균 \(d.average)장으로 \(tripDays)일이에요. \(d.days)일 동안 \(d.total)번 갈았어요.",
                              count: "\(d.average * tripDays)장"))
        } else {
            items.append(none("pack-diapers", "기저귀", kind: "기저귀"))
        }
        if let f = perDay(formula, calendar) {
            let amounts = formula.compactMap(\.amount).filter { $0 > 0 }
            let total = f.average * tripDays
            if amounts.isEmpty {
                items.append(Item(id: "pack-formula", title: "분유 소분",
                                  detail: "하루 \(f.average)번이에요. \(tripDays)일이면 \(total)번이에요.", count: "\(total)번"))
            } else {
                let ml = Int((amounts.reduce(0, +) / Double(amounts.count) / 10).rounded()) * 10
                items.append(Item(id: "pack-formula", title: "분유 소분",
                                  detail: "하루 \(f.average)번, 한 번에 약 \(ml)ml예요. \(tripDays)일이면 \(total)번이에요.",
                                  count: "\(total)번"))
            }
        } else {
            items.append(none("pack-formula", "분유 소분", kind: "분유"))
        }
        if let s = perDay(solids, calendar) {
            // 시각은 아이 리듬의 이유식 묶음 — 묶음 수가 하루 횟수와 맞을 때만 쓴다.
            let times = (rhythm?.solids ?? []).map(\.startMinute).sorted()
            let detail = !times.isEmpty && times.count == s.average
                ? "하루 \(s.average)번, \(joinTimes(times))쯤 먹었어요."
                : "하루 \(s.average)번 먹었어요."
            items.append(Item(id: "pack-solids", title: "이유식", detail: detail, count: "\(s.average * tripDays)끼"))
        } else {
            items.append(none("pack-solids", "이유식", kind: "이유식"))
        }
        return TripPackSummary(title: title, items: items)
    }

    // MARK: - 내부

    private static func none(_ id: String, _ title: String, kind: String) -> Item {
        Item(id: id, title: title, detail: "최근 \(BabyRhythmSummary.windowDays)일에 \(kind) 기록이 없어요", count: nil)
    }

    /// 그 종류를 적은 날 수 · 합 · 하루 평균(반올림 · 최소 1).
    private static func perDay(_ list: [Activity], _ calendar: Calendar) -> (days: Int, total: Int, average: Int)? {
        guard !list.isEmpty else { return nil }
        let days = Set(list.map { calendar.startOfDay(for: $0.startTime) }).count
        return (days, list.count, max(1, Int((Double(list.count) / Double(days)).rounded())))
    }

    /// 「08:10과 17:40」 · 「08:10, 12:30과 17:40」 — 정각은 「시」로 읽어 「와」.
    private static func joinTimes(_ minutes: [Int]) -> String {
        let texts = minutes.map(TravelChildText.clock)
        guard texts.count > 1, let lastMinute = minutes.dropLast().last else { return texts.first ?? "" }
        let particle = lastMinute % 60 == 0 ? "와" : "과"
        return texts.dropLast().joined(separator: ", ") + particle + " " + (texts.last ?? "")
    }
}
