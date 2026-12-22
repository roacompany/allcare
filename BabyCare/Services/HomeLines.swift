import Foundation

/// 홈 판에 쓰는 글 — 디자인 개선 2판(PO 2026-12-22 확정). 화면은 여기서 준 글자를 그대로 그린다.
enum HomeLines {

    // MARK: - 관심 항목(150)

    /// 「수유」 아래 글 — 「마지막 1시간 48분 전, 오늘 섭취량 150ml」. 하루 합계가 마지막 양처럼 읽히지 않게 이름을 붙인다.
    static func feedingSupporting(lastFeedingStart: Date?, todayTotalMl: Double, now: Date) -> String {
        var parts: [String] = []
        if let lastFeedingStart { parts.append("마지막 \(lastFeedingStart.timeAgo(now: now))") }
        if todayTotalMl > 0 { parts.append("오늘 섭취량 \(Int(todayTotalMl))ml") }
        return parts.isEmpty ? "오늘 기록 없음" : parts.joined(separator: ", ")
    }

    /// 「수면」 아래 글 — 깬 시각부터 「깬 지 2시간 10분」, 잠 타이머가 돌면 「지금 자는 중」, 끝이 없으면 「잠든 지 …」.
    static func sleepSupporting(lastSleep: Activity?, isSleepTimerRunning: Bool, now: Date) -> String {
        if isSleepTimerRunning { return "지금 자는 중" }
        guard let last = lastSleep else { return "오늘 기록 없음" }
        if last.endTime == nil && last.duration == nil {
            return "잠든 지 \(elapsed(from: last.startTime, to: now))"
        }
        let woke = ActivityDayAttribution.effectiveEnd(startTime: last.startTime, endTime: last.endTime, duration: last.duration)
        guard now.timeIntervalSince(woke) >= 60 else { return "방금 깼어요" }
        return "깬 지 \(elapsed(from: woke, to: now))"
    }

    /// 「2시간 10분」 · 「47분」.
    static func elapsed(from start: Date, to end: Date) -> String {
        max(0, end.timeIntervalSince(start)).shortDuration
    }

    // MARK: - 기록 줄(93 · 94)

    /// 기록의 시각 — 오늘이면 「오후 2:10」, 어제면 「어제 오후 11:10」, 그보다 앞이면 「12월 18일 오후 2:10」.
    static func clock(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = DateFormatters.shortTime.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "어제 \(time)"
        }
        return DateFormatters.dateTime.string(from: date)
    }

    /// 기록의 내용 — 방향, 걸린 시간, 양 순서(「왼쪽 15분」 · 「140ml」). 없으면 빈 배열.
    static func details(_ activity: Activity) -> [String] {
        var parts: [String] = []
        if activity.type == .feedingBreast, let side = activity.side { parts.append(side.displayName) }
        if let duration = activity.durationText { parts.append(duration) }
        if let amount = activity.amountText { parts.append(amount) }
        return parts
    }

    /// 다음 수유 판의 「마지막」 줄 — 「오후 2:10, 모유 왼쪽 15분」(94).
    static func lastFeeding(_ activity: Activity, now: Date, calendar: Calendar = .current) -> String {
        let what = ([activity.displayLabel] + details(activity)).joined(separator: " ")
        return "\(clock(activity.startTime, now: now, calendar: calendar)), \(what)"
    }
}

// MARK: - 하이라이트 색과 글(159)

/// 이번 주 하이라이트 오른쪽 글의 색 — 열이 늘면 주황(살펴볼 것), 나머지는 회색. 초록 · 빨강 0곳(시안이 앞선다).
enum InsightTone: Equatable, Sendable {
    case watch
    case neutral

    static func tone(metricKey: String, changePercent: Double?) -> InsightTone {
        if metricKey == "health.fever", let changePercent, changePercent > 0 { return .watch }
        return .neutral
    }

    /// 오른쪽 글 — 지난주가 0이면 「새로 2일」 · 「새로 1회」, 아니면 「↑12%」 · 「↓6%」. 5% 안쪽 변화는 nil.
    static func changeText(metricKey: String, previousValue: Double?, currentValue: Double, changePercent: Double?) -> String? {
        if previousValue == 0, currentValue > 0 {
            let unit = metricKey == "health.fever" ? "일" : "회"
            return "새로 \(Int(currentValue.rounded()))\(unit)"
        }
        guard let changePercent, abs(changePercent) >= 5 else { return nil }
        return "\(changePercent > 0 ? "↑" : "↓")\(Int(abs(changePercent).rounded()))%"
    }
}
