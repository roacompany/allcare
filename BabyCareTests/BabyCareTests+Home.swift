import XCTest
@testable import BabyCare

// 분리: 홈 첫 화면의 판정 — 디자인 개선 2판(PO 2026-12-22 확정).
// 급한 알림(157 · 17 · 160) · 발열 일수(18) · 하이라이트 색과 글(159) · 관심 항목 글(150) · 마지막 수유 줄(94).
// 날짜는 가상의 2027-05-12(수) 오전 10시를 「지금」으로 둔다.

final class HomeUrgencyTests: XCTestCase {

    private let cal = Calendar.current

    private func at(day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2027, month: 5, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private var now: Date { at(day: 12, 10) }

    private func temp(_ celsius: Double, _ time: Date, id: String = UUID().uuidString) -> Activity {
        Activity(id: id, babyId: "b1", type: .temperature, startTime: time, temperature: celsius)
    }

    private func readings(_ list: [Activity]) -> [TemperatureReading] {
        TemperatureReading.from(list)
    }

    // MARK: - 160 마지막 체온으로 정한다

    /// 어제 38.4 뒤 오늘 36.8 → 급한 판에 열 0건 · 인사이트에 「마지막 체온 36.8도」.
    func testTemperatureStatus_normalAfterFever_leavesUrgentCard() {
        let status = TemperatureStatus.make(readings: readings([temp(38.4, at(day: 11, 22)), temp(36.8, at(day: 12, 8))]), now: now)

        XCTAssertNil(status.urgentLine(now: now), "정상 체온을 적으면 급한 판에서 빠진다")
        XCTAssertEqual(status.insightLine(now: now),
                       TemperatureStatus.Line(title: "마지막 체온 36.8도", subtitle: "어제 가장 높았던 체온 38.4도"))
        let items = HomeUrgency.items(overdueVaccinationCount: 0, temperature: status, expiredFormula: [], now: now)
        XCTAssertTrue(items.isEmpty)
    }

    /// 열 없이 정상만 → 어디에도 0건.
    func testTemperatureStatus_normalOnly_showsNothing() {
        let status = TemperatureStatus.make(readings: readings([temp(36.6, at(day: 12, 7))]), now: now)
        XCTAssertNil(status.urgentLine(now: now))
        XCTAssertNil(status.insightLine(now: now))
    }

    /// 48시간 안에 잰 체온이 없으면 0건(사흘 전 열은 지금 상태가 아니다).
    func testTemperatureStatus_noReadingIn48h_isNone() {
        let status = TemperatureStatus.make(readings: readings([temp(38.9, at(day: 9, 9))]), now: now)
        XCTAssertEqual(status, .none)
        XCTAssertNil(status.urgentLine(now: now))
    }

    /// 오늘 35.3 → 저체온 줄.
    func testTemperatureStatus_hypothermia() {
        let status = TemperatureStatus.make(readings: readings([temp(36.9, at(day: 12, 6)), temp(35.3, at(day: 12, 9))]), now: now)
        XCTAssertEqual(status.urgentLine(now: now)?.title, "체온 35.3도 — 35.5도 이하입니다")
        XCTAssertEqual(status.urgentLine(now: now)?.subtitle, "저체온 상태일 수 있으니 즉시 확인하세요")
    }

    /// 어제 잰 열은 「오늘 발열」이 아니라 「어제 체온 38.4도였어요」.
    func testTemperatureStatus_feverYesterday_saysYesterday() {
        let status = TemperatureStatus.make(readings: readings([temp(38.4, at(day: 11, 21))]), now: now)
        XCTAssertEqual(status.urgentLine(now: now)?.title, "어제 체온 38.4도였어요")
    }

    /// 오늘 잰 열 하루 → 「오늘 발열」 글(값 포함).
    func testTemperatureStatus_feverToday() {
        let status = TemperatureStatus.make(readings: readings([temp(38.5, at(day: 12, 9))]), now: now)
        XCTAssertEqual(status.urgentLine(now: now)?.title, "체온 38.5도 — 오늘 발열이 감지됐어요")
    }

    /// 같은 기록이 오늘 목록과 48시간 목록에 다 있어도 한 번만 센다.
    func testTemperatureReading_dedupesAcrossLists() {
        let one = temp(38.2, at(day: 12, 9), id: "t1")
        XCTAssertEqual(TemperatureReading.from([one], [one]).count, 1)
    }

    // MARK: - 18 같은 열에 같은 일수

    /// 어제 · 오늘 38.2 → 급한 판 「2일 연속」, 이번 주 하이라이트 「발열 2일 발생」.
    func testFeverDays_sameOnHome() {
        let list = readings([temp(38.2, at(day: 11, 20)), temp(38.2, at(day: 12, 8))])
        let status = TemperatureStatus.make(readings: list, now: now)
        XCTAssertEqual(status.urgentLine(now: now)?.title, "체온 38도 이상이 2일 연속입니다")

        let week = FeverDays.count(readings: list, since: FeverDays.weekStart(now: now), now: now)
        XCTAssertEqual(week.count, 2)
        let loaded = WeeklyInsightService.Insight(category: .health, metricKey: "health.fever", title: "발열 1일 발생",
                                                  detail: "0일 → 1일 (전주 대비)", changePercent: 300, trend: .increasing,
                                                  currentValue: 1, previousValue: 0)
        let shown = loaded.display(liveFeverDays: week.count)
        XCTAssertEqual(shown?.title, "발열 2일 발생", "불러온 뒤 오늘 잰 열도 센다")
        XCTAssertEqual(shown?.detail, "0일 → 2일 (전주 대비)")
        XCTAssertEqual(shown?.change, "새로 2일")
        XCTAssertEqual(shown?.tone, .watch)
    }

    /// 사흘 전과 오늘 → 이어지지 않았으니 「연속」이 아니다(일수는 2).
    func testFeverDays_gapIsNotConsecutive() {
        let list = readings([temp(38.6, at(day: 9, 11)), temp(38.5, at(day: 12, 9))])
        let days = FeverDays.count(readings: list, since: FeverDays.weekStart(now: now), now: now)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days.streak, 1)
        XCTAssertEqual(TemperatureStatus.make(readings: list, now: now).urgentLine(now: now)?.title,
                       "체온 38.5도 — 오늘 발열이 감지됐어요")
    }

    /// 열을 모두 지웠으면 하이라이트 발열 줄을 뺀다.
    func testWeeklyDisplay_feverRemoved_hidesRow() {
        let loaded = WeeklyInsightService.Insight(category: .health, metricKey: "health.fever", title: "발열 1일 발생",
                                                  detail: "0일 → 1일 (전주 대비)", changePercent: 300, trend: .increasing,
                                                  currentValue: 1, previousValue: 0)
        XCTAssertNil(loaded.display(liveFeverDays: 0))
    }

    // MARK: - 157 급한 판에 오는 것

    /// 지난 분유 1, 임박 분유 1, 지난 기저귀 1 → 급한 판 1건, 임박 띠 2건.
    func testHomeUrgency_expiredFormulaMovesUp() {
        let day: TimeInterval = 86_400
        let expired = BabyProduct(name: "순한 분유 2단계", category: .formula, expiryDate: Date().addingTimeInterval(-3 * day))
        let soon = BabyProduct(name: "새 분유 1단계", category: .formula, expiryDate: Date().addingTimeInterval(3 * day))
        let wipes = BabyProduct(name: "물티슈", category: .diaper, expiryDate: Date().addingTimeInterval(-2 * day))
        let products = [expired, soon, wipes]

        XCTAssertEqual(HomeUrgency.expiredFormula(in: products).map(\.id), [expired.id])
        XCTAssertEqual(Set(HomeUrgency.expiringNotice(in: products).map(\.id)), [soon.id, wipes.id])

        let items = HomeUrgency.items(overdueVaccinationCount: 0, temperature: .none,
                                      expiredFormula: HomeUrgency.expiredFormula(in: products), now: Date())
        XCTAssertEqual(items.map(\.kind), [.expiredFormula(productId: expired.id)])
        XCTAssertEqual(items.first?.title, "유통기한이 지난 분유")
        XCTAssertTrue(items.first?.subtitle?.hasPrefix("순한 분유 2단계, ") ?? false)
    }

    /// 접종 지연 → 체온 → 지난 분유 순서.
    func testHomeUrgency_order() {
        let status = TemperatureStatus.make(readings: readings([temp(38.3, at(day: 12, 9))]), now: now)
        let formula = BabyProduct(name: "분유", category: .formula, expiryDate: Date().addingTimeInterval(-86_400))
        let items = HomeUrgency.items(overdueVaccinationCount: 2, temperature: status, expiredFormula: [formula], now: now)
        XCTAssertEqual(items.map(\.kind), [.overdueVaccinations, .temperature, .expiredFormula(productId: formula.id)])
        XCTAssertEqual(items.first?.title, "접종 지연 2건")
    }

    // MARK: - 159 하이라이트 색과 글

    func testInsightTone() {
        XCTAssertEqual(InsightTone.tone(metricKey: "health.fever", changePercent: 300), .watch, "열이 늘면 주황")
        XCTAssertEqual(InsightTone.tone(metricKey: "health.fever", changePercent: -100), .neutral, "열이 줄면 회색(초록 0곳)")
        XCTAssertEqual(InsightTone.tone(metricKey: "health.medication", changePercent: 200), .neutral, "약은 회색(시안)")
        XCTAssertEqual(InsightTone.tone(metricKey: "sleep.hours", changePercent: -6), .neutral)

        XCTAssertEqual(InsightTone.changeText(metricKey: "health.medication", previousValue: 0, currentValue: 1, changePercent: 200), "새로 1회")
        XCTAssertEqual(InsightTone.changeText(metricKey: "health.fever", previousValue: 0, currentValue: 2, changePercent: 300), "새로 2일")
        XCTAssertEqual(InsightTone.changeText(metricKey: "sleep.hours", previousValue: 10.1, currentValue: 9.5, changePercent: -6.2), "↓6%")
        XCTAssertNil(InsightTone.changeText(metricKey: "feeding.count", previousValue: 8, currentValue: 8.2, changePercent: 3))
    }

    /// 지난주 0회 → 「약 복용 1회」(퍼센트 0곳), 점수용 200 은 그대로.
    func testHealthInsightProvider_medicationFromZero_titleIsCount() {
        let start = at(day: 5, 0)
        let report = PatternAnalysisService.analyze(
            activities: [Activity(babyId: "b1", type: .medication, startTime: at(day: 8, 9), medicationName: "해열제")],
            period: "지난 7일", startDate: start, endDate: at(day: 12, 0))
        let ctx = InsightContext(current: report, previousActivities: [], previousDays: 7, weights: .default,
                                 currentDays: 7, metricHistory: [:])
        let medication = HealthInsightProvider.candidates(ctx).first { $0.metricKey == "health.medication" }
        XCTAssertEqual(medication?.title, "약 복용 1회")
        XCTAssertEqual(medication?.previousValue, 0)
        XCTAssertEqual(medication?.changePercent, 200)
    }

    // MARK: - 150 관심 항목 글

    /// 수유 14:00 120ml, 10:00 30ml, 지금 15:48 → 「마지막 1시간 48분 전, 오늘 섭취량 150ml」.
    func testFeedingSupportingText() {
        XCTAssertEqual(HomeLines.feedingSupporting(lastFeedingStart: at(day: 12, 14), todayTotalMl: 150, now: at(day: 12, 15, 48)),
                       "마지막 1시간 48분 전, 오늘 섭취량 150ml")
        XCTAssertEqual(HomeLines.feedingSupporting(lastFeedingStart: nil, todayTotalMl: 0, now: now), "오늘 기록 없음")
    }

    /// 어제 21:00~오늘 6:00, 지금 8:10 → 「깬 지 2시간 10분」 · 잠 타이머 → 「지금 자는 중」 · 끝 없음 → 「잠든 지 …」.
    func testSleepSupportingText() {
        let night = Activity(babyId: "b1", type: .sleep, startTime: at(day: 11, 21), endTime: at(day: 12, 6))
        XCTAssertEqual(HomeLines.sleepSupporting(lastSleep: night, isSleepTimerRunning: false, now: at(day: 12, 8, 10)), "깬 지 2시간 10분")
        XCTAssertEqual(HomeLines.sleepSupporting(lastSleep: night, isSleepTimerRunning: true, now: at(day: 12, 8, 10)), "지금 자는 중")
        let open = Activity(babyId: "b1", type: .sleep, startTime: at(day: 12, 9, 20))
        XCTAssertEqual(HomeLines.sleepSupporting(lastSleep: open, isSleepTimerRunning: false, now: now), "잠든 지 40분")
        XCTAssertEqual(HomeLines.sleepSupporting(lastSleep: nil, isSleepTimerRunning: false, now: now), "오늘 기록 없음")
    }

    // MARK: - 94 · 93 기록 줄

    /// 모유 왼쪽 14:10 15분 → 「오후 2:10, 모유 왼쪽 15분」 · 방향 없음 · 어제 · 분유 양.
    func testLastFeedingLine() {
        let left = Activity(babyId: "b1", type: .feedingBreast, startTime: at(day: 12, 14, 10), duration: 900, side: .left)
        XCTAssertEqual(HomeLines.lastFeeding(left, now: at(day: 12, 15)), "오후 2:10, 모유 왼쪽 15분")

        let noSide = Activity(babyId: "b1", type: .feedingBreast, startTime: at(day: 12, 14, 10), duration: 900)
        XCTAssertEqual(HomeLines.lastFeeding(noSide, now: at(day: 12, 15)), "오후 2:10, 모유 15분")

        let lastNight = Activity(babyId: "b1", type: .feedingBreast, startTime: at(day: 11, 23, 10), duration: 900, side: .left)
        XCTAssertEqual(HomeLines.lastFeeding(lastNight, now: at(day: 12, 7)), "어제 오후 11:10, 모유 왼쪽 15분")

        let bottle = Activity(babyId: "b1", type: .feedingBottle, startTime: at(day: 12, 5, 40), amount: 140)
        XCTAssertEqual(HomeLines.lastFeeding(bottle, now: now), "오전 5:40, 분유 140ml")
    }

    // MARK: - 새 눈 검토에서 찾은 것(2026-12-22)

    /// 이번 주 = 오늘 넣어 7일 — 지난주(7일)와 같은 자. 7일 전 열은 지난주 몫이다.
    func testFeverDays_weekIsSevenDaysWithToday() {
        let list = readings((5...12).map { temp(38.3, at(day: $0, 9)) })
        let week = FeverDays.count(readings: list, since: FeverDays.weekStart(now: now), now: now)
        XCTAssertEqual(week.count, 7, "날마다 열이면 이번 주는 7일(8일이면 지난주 7일과 다른 자)")
        XCTAssertEqual(week.days.first, cal.startOfDay(for: at(day: 6, 0)))
    }

    /// 어제 잰 저체온도 「어제 …」 — 지금 일어나는 일처럼 읽히지 않게(160 과 같은 말).
    func testTemperatureStatus_hypothermiaYesterday_saysYesterday() {
        let status = TemperatureStatus.make(readings: readings([temp(35.3, at(day: 11, 9))]), now: now)
        XCTAssertEqual(status.urgentLine(now: now)?.title, "어제 체온 35.3도였어요")
        XCTAssertEqual(status.urgentLine(now: now)?.subtitle, "저체온 상태일 수 있으니 즉시 확인하세요")
    }

    /// 사용 완료로 바꾼 용품은 급한 판에도 임박 띠에도 0건.
    func testHomeUrgency_finishedProductsStayOff() {
        let day: TimeInterval = 86_400
        let finishedFormula = BabyProduct(name: "다 쓴 분유", category: .formula, isActive: false,
                                          expiryDate: Date().addingTimeInterval(-3 * day))
        let finishedWipes = BabyProduct(name: "다 쓴 물티슈", category: .diaper, isActive: false,
                                        expiryDate: Date().addingTimeInterval(3 * day))
        XCTAssertTrue(HomeUrgency.expiredFormula(in: [finishedFormula]).isEmpty)
        XCTAssertTrue(HomeUrgency.expiringNotice(in: [finishedFormula, finishedWipes]).isEmpty)
    }

    /// 지난 분유가 셋이면 급한 판에 셋 다 — 어느 판에서도 빠지지 않는다.
    func testHomeUrgency_everyExpiredFormulaIsShown() {
        let day: TimeInterval = 86_400
        let formulas = (1...3).map {
            BabyProduct(name: "분유 \($0)", category: .formula, expiryDate: Date().addingTimeInterval(-Double($0) * day))
        }
        let items = HomeUrgency.items(overdueVaccinationCount: 0, temperature: .none,
                                      expiredFormula: HomeUrgency.expiredFormula(in: formulas), now: Date())
        XCTAssertEqual(items.count, 3)
        XCTAssertTrue(HomeUrgency.expiringNotice(in: formulas).isEmpty)
    }

    /// 임박 띠는 두 줄까지 — 남은 것은 마지막 줄에 「외 N건」(전엔 「유통기한 임박 N건」으로 다 셌다).
    func testHomeNotice_moreThanTwoSaysHowManyMore() {
        let day: TimeInterval = 86_400
        let products = (1...4).map {
            BabyProduct(name: "물티슈 \($0)", category: .diaper, expiryDate: Date().addingTimeInterval(Double($0 + 1) * day))
        }
        let notice = HomeUrgency.noticeProducts(in: products.reversed())
        XCTAssertEqual(notice.shown.map(\.name), ["물티슈 1", "물티슈 2"], "곧 지나는 것부터")
        XCTAssertEqual(notice.more, 2)
        guard notice.shown.count == 2 else { return }
        XCTAssertTrue(HomeNotice.expiryLine(notice.shown[1], more: notice.more).hasSuffix(" 외 2건"))
        XCTAssertFalse(HomeNotice.expiryLine(notice.shown[0], more: 0).contains("외"))
    }
}
