import XCTest
import SwiftUI
import UIKit
@testable import BabyCare

// MARK: - 여행 공간(빌드 110 · 설계 2026-11-05) — 홈 요약 · 담당 · 아이 문구 · 알림 켜고 끄기

private enum TS {
    static let cal = TravelTestClock.cal
    static func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { TravelTestClock.at(y, m, d, h, mi) }

    static func task(_ id: String, key: TripRuleKey = .bassinet, recommended: Date, deadlines: [Date] = []) -> TripTask {
        TripTask(id: id, key: key, title: id, detail: nil,
                 deadlines: deadlines.enumerated().map { TripDeadline(label: "마감\($0.offset)", at: $0.element) },
                 recommendedOn: recommended, childNote: nil, childNoteIsAlert: false, bookingId: nil)
    }

    static func done(_ id: String, _ assignee: TripAssignee? = nil) -> TripTaskState {
        TripTaskState(taskId: id, isDone: true, assignee: assignee)
    }

    static func assigned(_ id: String, _ assignee: TripAssignee) -> TripTaskState {
        TripTaskState(taskId: id, isDone: false, assignee: assignee)
    }
}

final class TravelHomeSummaryTests: XCTestCase {
    private let today = TS.at(2027, 5, 6, 10, 0)

    private func summary(_ tasks: [TripTask], _ states: [TripTaskState] = []) -> TravelHomeSummary {
        TravelHomeSummary.build(tasks: TripTaskOrdering.ordered(tasks, states: states), states: states, today: today, calendar: TS.cal)
    }

    // 다음 할 일 = 안 끝난 일 중 마감이 가장 가까운 것(권장일 순서가 아니라)
    func testNextIsTheOpenTaskWithTheNearestUpcomingDeadline() {
        let s = summary([
            TS.task("a", recommended: TS.at(2027, 5, 6), deadlines: [TS.at(2027, 5, 9, 15, 10)]),
            TS.task("b", recommended: TS.at(2027, 5, 7), deadlines: [TS.at(2027, 5, 8, 15, 10)]),
            TS.task("c", recommended: TS.at(2027, 5, 5))
        ])
        XCTAssertEqual(s.next?.id, "b")
    }

    // 끝난 일과 이미 지난 마감은 「다음」이 아니다
    func testNextSkipsDoneTasksAndPassedDeadlines() {
        let s = summary([
            TS.task("a", recommended: TS.at(2027, 5, 2), deadlines: [TS.at(2027, 5, 5, 9, 0)]),
            TS.task("b", recommended: TS.at(2027, 5, 3), deadlines: [TS.at(2027, 5, 7, 9, 0)]),
            TS.task("d", recommended: TS.at(2027, 5, 4), deadlines: [TS.at(2027, 5, 11, 9, 0)])
        ], [TS.done("b")])
        XCTAssertEqual(s.next?.id, "d")
    }

    // 다가오는 마감이 하나도 없으면 권장일 순 첫째
    func testNextFallsBackToFirstOpenTaskWithoutUpcomingDeadline() {
        let s = summary([
            TS.task("late", recommended: TS.at(2027, 5, 8)),
            TS.task("early", recommended: TS.at(2027, 5, 5))
        ])
        XCTAssertEqual(s.next?.id, "early")
    }

    // 이번 주 할 일 = 다음 할 일을 뺀 안 끝난 일 · 순서 그대로 · 3개까지
    func testWeekExcludesNextKeepsOrderAndLimitsToThree() {
        let s = summary([
            TS.task("n", recommended: TS.at(2027, 5, 9), deadlines: [TS.at(2027, 5, 7, 9, 0)]),
            TS.task("w1", recommended: TS.at(2027, 5, 5)),
            TS.task("w2", recommended: TS.at(2027, 5, 6)),
            TS.task("w3", recommended: TS.at(2027, 5, 7)),
            TS.task("w4", recommended: TS.at(2027, 5, 8))
        ])
        XCTAssertEqual(s.next?.id, "n")
        XCTAssertEqual(s.week.map(\.id), ["w1", "w2", "w3"])
        XCTAssertEqual(s.openCount, 5)
    }

    // 7일 안에 할 일만 — 권장일이 멀어도 마감이 7일 안이면 넣는다
    func testWeekIncludesOnlyTasksDueWithinSevenDays() {
        let s = summary([
            TS.task("n", recommended: TS.at(2027, 5, 6), deadlines: [TS.at(2027, 5, 7, 9, 0)]),
            TS.task("far", recommended: TS.at(2027, 5, 21)),
            TS.task("dueSoon", recommended: TS.at(2027, 5, 21), deadlines: [TS.at(2027, 5, 12, 23, 0)]),
            TS.task("edge", recommended: TS.at(2027, 5, 13))
        ])
        XCTAssertEqual(s.week.map(\.id), ["dueSoon"])
    }

    // 남은 수는 끝난 일을 뺀다 · 다 끝나면 다음 할 일이 없다
    func testAllDoneLeavesNothing() {
        let s = summary([TS.task("a", recommended: TS.at(2027, 5, 6))], [TS.done("a")])
        XCTAssertNil(s.next)
        XCTAssertEqual(s.week, [])
        XCTAssertEqual(s.openCount, 0)
    }
}

final class TravelAssigneeTests: XCTestCase {
    private let tasks = ["a", "b", "c", "d", "e", "f"].map { TS.task($0, recommended: TS.at(2027, 5, 6)) }
    private let states = [TS.assigned("a", .mother), TS.assigned("b", .father), TS.assigned("c", .both),
                          TS.assigned("d", .unknown), TS.done("f", .mother)]

    // 안 끝난 일만 센다 · 정하지 않았거나 모르는 담당은 「담당 없음」
    func testCountsOpenTasksByAssigneeWithMissingAsUnassigned() {
        let counts = TravelAssigneeSplit.counts(tasks: tasks, states: states)
        XCTAssertEqual(counts[.mother], 1)
        XCTAssertEqual(counts[.father], 1)
        XCTAssertEqual(counts[.both], 1)
        XCTAssertEqual(counts[.unassigned], 2)
        XCTAssertNil(counts[.unknown])
    }

    func testUnassignedOpenTasksKeepOrder() {
        XCTAssertEqual(TravelAssigneeSplit.unassignedOpen(tasks: tasks, states: states).map(\.id), ["d", "e"])
    }

    // 거르기는 끝난 일도 담당대로 남긴다(할 일 칸은 끝난 일을 아래에 보여 준다)
    func testFilterKeepsTasksOfThatAssigneeIncludingDone() {
        XCTAssertEqual(TripAssigneeFilter.mother.apply(tasks, states: states).map(\.id), ["a", "f"])
        XCTAssertEqual(TripAssigneeFilter.unassigned.apply(tasks, states: states).map(\.id), ["d", "e"])
        XCTAssertEqual(TripAssigneeFilter.all.apply(tasks, states: states).map(\.id), ["a", "b", "c", "d", "e", "f"])
    }

    func testFilterLabelsMatchDesign() {
        XCTAssertEqual(TripAssigneeFilter.allCases.map(\.label), ["전체", "엄마", "아빠", "함께", "담당 없음"])
    }
}

final class TravelChildTextTests: XCTestCase {
    // 출발일 월령 = 그날까지 꽉 채운 달 수
    func testMonthsAtDeparture() {
        XCTAssertEqual(TravelChildText.months(at: TS.at(2027, 5, 10), birthDate: TS.at(2026, 8, 30), calendar: TS.cal), 8)
        // 출발일(10일) 다음 날이 생일 — 여덟째 달을 아직 다 못 채웠다
        XCTAssertEqual(TravelChildText.months(at: TS.at(2027, 5, 10), birthDate: TS.at(2026, 9, 11), calendar: TS.cal), 7)
    }

    func testClock() {
        XCTAssertEqual(TravelChildText.clock(580), "09:40")
        XCTAssertEqual(TravelChildText.clock(0), "00:00")
        XCTAssertEqual(TravelChildText.clock(1230), "20:30")
    }

    func testNaps() {
        let blocks = [BabyRhythm.Block(startMinute: 580, minutes: 70, share: 1.0),
                      BabyRhythm.Block(startMinute: 850, minutes: 80, share: 0.86)]
        XCTAssertEqual(TravelChildText.naps(blocks), "09:40부터 70분, 14:10부터 80분")
        XCTAssertNil(TravelChildText.naps([]))
    }

    func testSleep() {
        XCTAssertEqual(TravelChildText.sleep(bedtime: 1210, wake: 410), "20:10에 자고 06:50에 깨요")
        XCTAssertEqual(TravelChildText.sleep(bedtime: 1210, wake: nil), "20:10에 자요")
        XCTAssertEqual(TravelChildText.sleep(bedtime: nil, wake: 410), "06:50에 깨요")
        XCTAssertNil(TravelChildText.sleep(bedtime: nil, wake: nil))
    }

    func testFeedInterval() {
        XCTAssertEqual(TravelChildText.feedInterval(230), "낮 수유 약 3시간 50분마다")
        XCTAssertEqual(TravelChildText.feedInterval(180), "낮 수유 약 3시간마다")
        XCTAssertEqual(TravelChildText.feedInterval(45), "낮 수유 약 45분마다")
        XCTAssertNil(TravelChildText.feedInterval(nil))
    }

    // 268 — 홈 「낮잠」 줄 · 아이 칸 낮잠 줄
    func testNapLines_varyDayToDay() {
        let blocks = [BabyRhythm.Block(startMinute: 580, minutes: 70, share: 1.0),
                      BabyRhythm.Block(startMinute: 850, minutes: 80, share: 0.86)]
        XCTAssertEqual(TravelChildText.napStarts(rhythm(blocks)), "09:40, 14:10쯤")
        XCTAssertEqual(TravelChildText.napStarts(rhythm([], vary: true)), "날마다 달라요")
        XCTAssertEqual(TravelChildText.napStarts(rhythm([])), "기록 없음")
        XCTAssertEqual(TravelChildText.napStarts(nil), "기록 없음")
        XCTAssertEqual(TravelChildText.napDetail(rhythm(blocks)), "09:40부터 70분, 14:10부터 80분")
        XCTAssertEqual(TravelChildText.napDetail(rhythm([], vary: true)), "날마다 달라요")
        XCTAssertEqual(TravelChildText.napDetail(rhythm([])), "낮잠 기록 없음")
    }

    private func rhythm(_ naps: [BabyRhythm.Block], vary: Bool = false) -> BabyRhythm {
        BabyRhythm(naps: naps, bedtimeMinute: nil, wakeMinute: nil, dayFeedIntervalMin: nil, solids: [], carSeatNaps: 0,
                   daysWithRecords: 7, meat: .noSolids, hasSolids: false, napsVary: vary)
    }

    func testCoverage() {
        XCTAssertEqual(TravelChildText.coverage(daysWithRecords: 7), "7일 모두 기록이 있어요")
        XCTAssertEqual(TravelChildText.coverage(daysWithRecords: 3), "7일 중 3일 기록이 있어요")
        XCTAssertEqual(TravelChildText.coverage(daysWithRecords: 0), "최근 7일 기록이 없어요")
    }
}

/// 여행 중 홈 아이 칸(시안 TB-Home-Trip) — 다음 낮잠 · 다음 수유 · 밤잠.
final class TravelChildNowTests: XCTestCase {
    private func rhythm(interval: Int? = 230) -> BabyRhythm {
        BabyRhythm(naps: [BabyRhythm.Block(startMinute: 580, minutes: 70, share: 1), BabyRhythm.Block(startMinute: 850, minutes: 80, share: 1)],
                   bedtimeMinute: 1210, wakeMinute: 410, dayFeedIntervalMin: interval,
                   solids: [], carSeatNaps: 0, daysWithRecords: 7, meat: .absent, hasSolids: false)
    }
    private func now(_ h: Int, _ m: Int) -> Date { TS.at(2027, 5, 11, h, m) }

    func testChildNow_nextNap() throws {
        let card = try XCTUnwrap(TravelChildNow.build(rhythm: rhythm(), lastFeedAt: nil, now: now(13, 20), calendar: TS.cal))
        XCTAssertEqual(card.nap, TravelChildNow.Nap(clock: "14:10", length: "약 80분", wait: "50분 뒤"))
        XCTAssertEqual(card.bedtime, "20:10")
        XCTAssertNil(card.feed, "오늘 수유 기록이 없으면 셈하지 않는다")
        XCTAssertEqual(TravelChildNow.build(rhythm: rhythm(), lastFeedAt: nil, now: now(8, 0), calendar: TS.cal)?.nap?.wait, "1시간 40분 뒤")
        XCTAssertEqual(TravelChildNow.build(rhythm: rhythm(), lastFeedAt: nil, now: now(12, 10), calendar: TS.cal)?.nap?.wait, "2시간 뒤")
        XCTAssertNil(TravelChildNow.build(rhythm: rhythm(), lastFeedAt: nil, now: now(16, 0), calendar: TS.cal)?.nap, "오늘 낮잠이 끝났다")
        XCTAssertNil(TravelChildNow.build(rhythm: nil, lastFeedAt: nil, now: now(13, 20), calendar: TS.cal), "기록이 없으면 칸을 바꾸지 않는다")
    }

    func testChildNow_nextFeedAfterNap() {
        func feed(_ last: Date, now: Date? = nil, interval: Int? = 230) -> String? {
            TravelChildNow.build(rhythm: rhythm(interval: interval), lastFeedAt: last, now: now ?? self.now(13, 20), calendar: TS.cal)?.feed
        }
        XCTAssertEqual(feed(now(11, 0)), "15:30쯤, 낮잠에서 깬 뒤", "14:50 은 낮잠(14:10–15:30) 안")
        XCTAssertEqual(feed(now(13, 0)), "16:50쯤")
        XCTAssertEqual(feed(now(12, 57)), "16:50쯤", "10분 단위로")
        XCTAssertNil(feed(now(8, 0)), "11:50 — 이미 지난 때는 말하지 않는다")
        XCTAssertNil(feed(TS.at(2027, 5, 10, 23, 50), now: now(1, 0)), "어제 수유로는 셈하지 않는다")
        XCTAssertNil(feed(now(11, 0), interval: nil), "수유 간격을 모른다")
    }

    // 🩸 2026-12-22 새 눈 검토 — 낮잠 · 수유 · 밤잠을 모두 모르면 빈 회색 칸이 섰다
    func testChildNow_nothingToSayIsNil() {
        let empty = BabyRhythm(naps: [], bedtimeMinute: nil, wakeMinute: nil, dayFeedIntervalMin: nil,
                               solids: [], carSeatNaps: 0, daysWithRecords: 7, meat: .absent, hasSolids: false)
        XCTAssertNil(TravelChildNow.build(rhythm: empty, lastFeedAt: nil, now: now(13, 20), calendar: TS.cal))
        XCTAssertNotNil(TravelChildNow.build(rhythm: rhythm(), lastFeedAt: nil, now: now(21, 0), calendar: TS.cal), "밤잠 시각만 있어도 칸을 낸다")
    }

    // 🩸 2026-12-22 새 눈 검토 — 낮 수유 간격으로 밤잠 뒤 · 자정 넘은 시각까지 셈했다
    func testChildNow_noDayFeedAfterBedtime() {
        func feed(_ rhythm: BabyRhythm, _ last: Date, now: Date) -> String? {
            TravelChildNow.build(rhythm: rhythm, lastFeedAt: last, now: now, calendar: TS.cal)?.feed
        }
        XCTAssertNil(feed(rhythm(), now(17, 0), now: now(18, 0)), "20:50 — 밤잠(20:10) 뒤")
        XCTAssertEqual(feed(rhythm(), now(16, 0), now: now(16, 30)), "19:50쯤", "밤잠 전이면 그대로")
        let noBedtime = BabyRhythm(naps: [], bedtimeMinute: nil, wakeMinute: nil, dayFeedIntervalMin: 230,
                                   solids: [], carSeatNaps: 0, daysWithRecords: 7, meat: .absent, hasSolids: false)
        XCTAssertNil(feed(noBedtime, now(23, 0), now: now(23, 10)), "02:50 — 자정을 넘는다")
    }
}

final class TripReminderOptionsTests: XCTestCase {
    private func reminders(_ options: TripReminderOptions) -> [TripReminder] {
        let now = TS.at(2027, 5, 2, 10, 0)
        let trip = TravelFixtures.osakaTrip()
        let child = TripChildContext(birthDate: TS.at(2026, 8, 30), heightCm: 70.5, weightKg: 8.4, meat: .present, hasSolids: true)
        let tasks = TripTaskEngine.tasks(trip: trip, child: child, now: now, calendar: TS.cal)
        return TripReminderPlanner.reminders(trip: trip, tasks: tasks, states: [], now: now, calendar: TS.cal, options: options)
    }

    func testThreeDaysBeforeOffKeepsOnlyDayBefore() {
        let list = reminders(TripReminderOptions(threeDaysBefore: false, dayBefore: true))
        XCTAssertFalse(list.isEmpty)
        XCTAssertTrue(list.allSatisfy { $0.identifier.hasSuffix("-d1") })
    }

    func testDayBeforeOffKeepsOnlyThreeDaysBefore() {
        let list = reminders(TripReminderOptions(threeDaysBefore: true, dayBefore: false))
        XCTAssertFalse(list.isEmpty)
        XCTAssertTrue(list.allSatisfy { $0.identifier.hasSuffix("-d3") })
    }

    func testBothOffGivesNoReminders() {
        XCTAssertEqual(reminders(TripReminderOptions(threeDaysBefore: false, dayBefore: false)), [])
    }

    func testDefaultKeepsBoth() {
        let ids = reminders(.all).map(\.identifier)
        XCTAssertTrue(ids.contains { $0.hasSuffix("-d3") })
        XCTAssertTrue(ids.contains { $0.hasSuffix("-d1") })
    }

    // 이 폰에만 저장 · 처음엔 둘 다 켜짐 · 다시 열어도 그대로
    @MainActor
    func testPreferencesDefaultOnAndPersist() {
        let suite = "travel-reminder-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = TripReminderPreferences(defaults: defaults)
        XCTAssertEqual(first.options, .all)
        first.options = TripReminderOptions(threeDaysBefore: false, dayBefore: true)
        XCTAssertEqual(TripReminderPreferences(defaults: defaults).options, TripReminderOptions(threeDaysBefore: false, dayBefore: true))
    }
}

@MainActor
final class TravelSpaceViewModelTests: XCTestCase {
    // 267 — 여행 공간을 닫으면 베이비케어 홈이 여행을 다시 읽을 신호
    @MainActor
    func testTravelSpaceRouter_closeBumpsCount() {
        let router = TravelSpaceRouter()
        router.close()
        router.close()
        XCTAssertEqual(router.closeCount, 2)
    }

    // 🩸 2026-12-22 새 눈 검토 — 넣는 창에 적는 중에 마감 알림을 누르면 다른 여행으로 바뀌어 적던 것이 사라졌다
    func testTravelSpaceRouter_waitsWhileTyping() {
        let router = TravelSpaceRouter()
        router.setTyping("w1", true)
        router.openTasks(tripId: "t2")
        XCTAssertNil(router.takeTasksTripId(), "적는 중에는 받아 가지 않는다")
        router.setTyping("w1", false)
        XCTAssertFalse(router.isTyping)
        XCTAssertEqual(router.takeTasksTripId(), "t2", "창을 닫으면 그 여행 준비 칸으로")
        XCTAssertNil(router.takeTasksTripId())
    }

    // 262 — 마감 알림을 누르면 그 여행의 준비 칸 · 받아 가면 비운다 · 그냥 열면 준비로 가지 않는다
    @MainActor
    func testNotificationRoute_tripDeadlineOpensPrep() {
        NotificationRouter.shared.handleNotification(userInfo: ["type": TripReminderPlanner.notificationType, "tripId": "t1"])
        guard case .tripTasks(let tripId)? = NotificationRouter.shared.consumeDestination() else {
            return XCTFail("여행 마감 알림은 그 여행의 할 일로")
        }
        XCTAssertEqual(tripId, "t1")

        let router = TravelSpaceRouter()
        router.openTasks(tripId: "t1")
        XCTAssertTrue(router.isPresented)
        XCTAssertEqual(router.initialTripId, "t1")
        XCTAssertEqual(router.takeTasksTripId(), "t1")
        XCTAssertNil(router.takeTasksTripId(), "한 번만 받는다")
        router.openTasks(tripId: "t2")
        router.open()
        XCTAssertNil(router.takeTasksTripId(), "그냥 열면 홈")
    }

    // 여행 중이면 오늘 기록까지 읽어 마지막 수유를 안다(리듬은 출발 전 7일 그대로)
    func testLoadChild_duringTripKeepsTodaysLastFeed() async {
        let childData = MockTripChildData()
        childData.activities = RhythmFixtures.week() + [
            Activity(id: "today-feed", babyId: "b1", type: .feedingBottle, startTime: TS.at(2027, 5, 11, 11, 0)),
            Activity(id: "later", babyId: "b1", type: .feedingBottle, startTime: TS.at(2027, 5, 11, 14, 0))
        ]
        let vm = TripDetailViewModel(trip: TravelFixtures.osakaTrip(), ownerUserId: "o", currentUserId: "p",
                                     babyBirthDate: TS.at(2026, 8, 30), provider: MockTripFirestore(), childData: childData,
                                     reminders: MockTripReminderScheduler(), reminderPreferences: MemoryPreferences(),
                                     now: { TS.at(2027, 5, 11, 13, 20) }, calendar: TS.cal)
        await vm.loadChild()
        XCTAssertEqual(childData.capturedTo, TS.at(2027, 5, 11, 13, 20), "오늘 지금까지")
        XCTAssertEqual(vm.lastFeedAt, TS.at(2027, 5, 11, 11, 0))
        XCTAssertEqual(vm.childNow?.feed, "15:30쯤, 낮잠에서 깬 뒤")
    }

    // 266 — 휴대폰 알림이 꺼져 있으면 준비 칸이 안다
    func testReminderSettings_knowsNotificationsDenied() async {
        let scheduler = MockTripReminderScheduler()
        let vm = detail(scheduler: scheduler, preferences: MemoryPreferences())
        await vm.refreshNotificationStatus()
        XCTAssertFalse(vm.notificationsDenied)
        scheduler.denied = true
        await vm.refreshNotificationStatus()
        XCTAssertTrue(vm.notificationsDenied)
    }


    private func detail(scheduler: MockTripReminderScheduler, childData: MockTripChildData = MockTripChildData(),
                        preferences: TripReminderPreferencesStoring) -> TripDetailViewModel {
        TripDetailViewModel(trip: TravelFixtures.osakaTrip(), ownerUserId: "o", currentUserId: "p",
                            babyBirthDate: TS.at(2026, 8, 30), provider: MockTripFirestore(), childData: childData,
                            reminders: scheduler, reminderPreferences: preferences,
                            now: { TS.at(2027, 5, 2, 10, 0) }, calendar: TS.cal)
    }

    private final class MemoryPreferences: TripReminderPreferencesStoring {
        var options: TripReminderOptions = .all
    }

    // 키·체중은 잰 날과 함께 — 아이 칸이 「키 70.5cm, 4.3 측정」을 쓴다
    func testLatestGrowthKeepsMeasurementDates() async {
        let childData = MockTripChildData()
        childData.growth = [GrowthRecord(babyId: "b1", date: TS.at(2027, 4, 3), height: 70.5),
                            GrowthRecord(babyId: "b1", date: TS.at(2027, 4, 15), weight: 8.4),
                            GrowthRecord(babyId: "b1", date: TS.at(2027, 3, 2), height: 66, weight: 7.6)]
        let vm = detail(scheduler: MockTripReminderScheduler(), childData: childData, preferences: MemoryPreferences())
        await vm.loadChild()
        XCTAssertEqual(vm.latestHeight, TripGrowthReading(value: 70.5, measuredOn: TS.at(2027, 4, 3)))
        XCTAssertEqual(vm.latestWeight, TripGrowthReading(value: 8.4, measuredOn: TS.at(2027, 4, 15)))
    }

    // 알림을 끄면 바로 다시 걸고, 끈 종류는 빠진다 · 설정은 이 폰에 남는다
    func testTurningOffThreeDaysBeforeReplansWithoutIt() async {
        let scheduler = MockTripReminderScheduler()
        let prefs = MemoryPreferences()
        let vm = detail(scheduler: scheduler, preferences: prefs)
        await vm.setReminderOptions(TripReminderOptions(threeDaysBefore: false, dayBefore: true))
        XCTAssertEqual(prefs.options, TripReminderOptions(threeDaysBefore: false, dayBefore: true))
        XCTAssertEqual(vm.reminderOptions, TripReminderOptions(threeDaysBefore: false, dayBefore: true))
        let last = scheduler.replaced.last?.reminders ?? []
        XCTAssertFalse(last.isEmpty)
        XCTAssertTrue(last.allSatisfy { $0.identifier.hasSuffix("-d1") })
    }
}

// MARK: - 그려 보기 — 여행 공간 칸들(로그인 없이 목으로 · /tmp/babycare_screenshots/travel_*.png)

@MainActor
final class TravelSpaceRenderTests: XCTestCase {
    private let dir = "/tmp/babycare_screenshots"

    /// stayFrom — 그날 22:00 체크인하는 교토 숙소를 5.12 까지 더한다(여행 중 「오늘 밤」 그림).
    /// records = false — 아이 기록이 0건인 사람(리듬 · 짐 수를 못 셈).
    private func model(now: Date = TravelTestClock.at(2027, 5, 6, 10, 0), stayFrom: Int? = nil,
                       notificationsDenied: Bool = false, records: Bool = true,
                       routeTime: RouteTimeProviding? = nil) async -> TripDetailViewModel {
        let scheduler = MockTripReminderScheduler()
        scheduler.denied = notificationsDenied
        let childData = MockTripChildData()
        // 짐 칸 그림 — 병수유 180ml · 기저귀 하루 7번(5/2~5/8)
        childData.activities = RhythmFixtures.week().map { a -> Activity in
            var a = a
            if a.type == .feedingBottle { a.amount = 180 }
            return a
        } + (2...8).flatMap { d in
            [7, 9, 11, 13, 15, 17, 19].map { h in
                Activity(id: "dp-\(d)-\(h)", babyId: "b1", type: .diaperWet, startTime: TravelTestClock.at(2027, 5, d, h, 0))
            }
        }
        if stayFrom != nil {
            // 여행 중 그림 — 오늘 11:00 병수유를 적었다(「다음 수유 15:30쯤, 낮잠에서 깬 뒤」)
            childData.activities.append(Activity(id: "feed-today", babyId: "b1", type: .feedingBottle, startTime: TravelTestClock.at(2027, 5, 11, 11, 0)))
        }
        if !records { childData.activities = [] }
        childData.growth = [GrowthRecord(babyId: "b1", date: TravelTestClock.at(2027, 4, 3), height: 70.5),
                            GrowthRecord(babyId: "b1", date: TravelTestClock.at(2027, 4, 15), weight: 8.4)]
        var trip = TravelFixtures.osakaTrip()
        if let stayFrom {
            trip.bookings.append(TripBooking(id: "h2", kind: .hotel, name: "교토 숙소", address: "교토",
                                             checkIn: .at(TravelTestClock.at(2027, 5, stayFrom, 22, 0)),
                                             checkOut: .at(TravelTestClock.at(2027, 5, 12, 10, 0))))
        }
        let vm = TripDetailViewModel(trip: trip, ownerUserId: "o", currentUserId: "p",
                                     babyBirthDate: TravelTestClock.at(2026, 8, 30),
                                     provider: MockTripFirestore(), childData: childData,
                                     reminders: scheduler, routeTime: routeTime,
                                     now: { now }, calendar: TravelTestClock.cal)
        await vm.loadChild()
        await vm.refreshNotificationStatus()
        if let first = vm.tasks.first { await vm.setAssignee(.mother, for: first.id) }
        if vm.tasks.count > 1 { await vm.setAssignee(.father, for: vm.tasks[1].id) }
        return vm
    }

    private func render<V: View>(_ view: V, height: CGFloat) throws -> UIImage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: height)
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        return image
    }

    /// 망이 끊긴 지도 — 모든 길을 「인터넷 연결 없음」으로 답한다.
    private struct OfflineRoutes: RouteTimeProviding {
        func drivingRoute(from: String, to: String, near area: TripRouteArea) async throws -> RouteEstimate {
            throw URLError(.notConnectedToInternet)
        }
    }

    private func save(_ image: UIImage, _ name: String) throws {
        XCTAssertGreaterThan(image.size.height, 0)
        try image.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    func testTravelSpaceScreensRender() async throws {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let vm = await model()
        try save(render(NavigationStack {
            TravelHomeView(vm: vm, trips: [vm.trip], onSelect: { _ in }, onCreate: {}, onDelete: { _ in },
                           onShowSchedule: { _ in }, onShowTasks: {}, onShowChild: {})
                .navigationBarTitleDisplayMode(.inline)
        }, height: 1500), "travel_home")
        try save(render(NavigationStack { TravelChildView(vm: vm).navigationBarTitleDisplayMode(.inline) }, height: 1300), "travel_child")
        try save(render(NavigationStack {
            TravelPrepView(vm: vm, section: .constant(.tasks), filter: .constant(.all)).navigationBarTitleDisplayMode(.inline)
        }, height: 1700), "travel_prep_tasks")
        try save(render(NavigationStack {
            TravelPrepView(vm: vm, section: .constant(.pack), filter: .constant(.all)).navigationBarTitleDisplayMode(.inline)
        }, height: 1100), "travel_prep_pack")
        // 직접 적은 할 일 — 같은 목록 · 담당 아빠(시안 TB-Todo-Custom)
        await vm.saveCustomTask(TripCustomTask(id: "c1", title: "유모차 비닐 커버 사기", day: nil, createdAt: TravelTestClock.at(2027, 5, 1)),
                                assignee: .father)
        try save(render(NavigationStack {
            TravelPrepView(vm: vm, section: .constant(.tasks), filter: .constant(.all)).navigationBarTitleDisplayMode(.inline)
        }, height: 1900), "travel_prep_custom")
        // 오는 편이 대한항공이 아니면(시안 TB-Todo-Airline) — 「항공사에 배시넷과 유아식 신청 기한 묻기」
        let other = await model()
        await other.upsertBooking(TravelFixtures.inbound(airline: "OZ"))
        XCTAssertTrue(other.tasks.contains { $0.key == .airlineInfant })
        try save(render(NavigationStack {
            TravelPrepView(vm: other, section: .constant(.tasks), filter: .constant(.all)).navigationBarTitleDisplayMode(.inline)
        }, height: 1700), "travel_prep_airline")
        try save(render(NavigationStack { TravelEmptyView(canCreate: true, onCreate: {}).navigationTitle("") }, height: 844), "travel_empty")
        try save(render(MoreTabView(selection: .constant(nil)), height: 844), "more_list")
    }

    // 여행 2일째(5.11) — 지난 할 일은 홈에서 빠지고 준비의 「출발 전에 하지 못했어요」로(269)
    func testTravelSpaceDuringTripRender() async throws {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let vm = await model(now: TravelTestClock.at(2027, 5, 11, 13, 20), stayFrom: 10, notificationsDenied: true)
        if let crib = vm.tasks.first(where: { $0.key == .hotelCrib }) { await vm.toggleDone(crib.id) }
        try save(render(NavigationStack {
            TravelHomeView(vm: vm, trips: [vm.trip], onSelect: { _ in }, onCreate: {}, onDelete: { _ in },
                           onShowSchedule: { _ in }, onShowTasks: {}, onShowChild: {})
                .navigationBarTitleDisplayMode(.inline)
        }, height: 1500), "travel_home_during")
        // 기록이 0건이어도 여행 중엔 아이 칸이 맨 위 · 「아이가 아플 때」가 닿는다 · 짐은 셀 수 없는 줄을 한 줄 글로(검토 2026-12-22)
        let empty = await model(now: TravelTestClock.at(2027, 5, 11, 13, 20), stayFrom: 10, notificationsDenied: true, records: false)
        XCTAssertNil(empty.childNow, "기록 0건 — 리듬 카드 없음")
        XCTAssertNotNil(empty.sickGuide, "여행 중 — 아플 때 안내는 기록과 상관없이")
        XCTAssertTrue(empty.isTravelingNow)
        try save(render(NavigationStack {
            TravelHomeView(vm: empty, trips: [empty.trip], onSelect: { _ in }, onCreate: {}, onDelete: { _ in },
                           onShowSchedule: { _ in }, onShowTasks: {}, onShowChild: {})
                .navigationBarTitleDisplayMode(.inline)
        }, height: 1500), "travel_home_during_norecords")
        try save(render(NavigationStack {
            TravelPrepView(vm: empty, section: .constant(.pack), filter: .constant(.all)).navigationBarTitleDisplayMode(.inline)
        }, height: 1100), "travel_prep_pack_norecords")
        // 망이 끊긴 날(시안 TB-Day-Offline) — 숙소를 옮기는 3일차 이동 줄은 「연결되면 이동 시간을 다시 계산해요」
        let offline = await model(now: TravelTestClock.at(2027, 5, 11, 13, 20), stayFrom: 10, notificationsDenied: true,
                                  routeTime: OfflineRoutes())
        await offline.loadRoutes()
        XCTAssertTrue(offline.itinerary.days.flatMap(\.lines).contains { $0.detail == "연결되면 이동 시간을 다시 계산해요" })
        try save(render(NavigationStack {
            TravelPlanView(vm: offline, day: .constant(TravelTestClock.at(2027, 5, 12))).navigationBarTitleDisplayMode(.inline)
        }, height: 1700), "travel_plan_offline")
        try save(render(NavigationStack {
            TravelPrepView(vm: vm, section: .constant(.tasks), filter: .constant(.all)).navigationBarTitleDisplayMode(.inline)
        }, height: 1500), "travel_prep_during")
        // 넣은 관광(8 가) — 일정 칸 그날 줄 · 예약 칸 「일정」
        await vm.upsertPlan(TripPlan(id: "p1", kind: .sightseeing, name: "시험 신사", address: "교토 시험 주소", day: "2027-05-11",
                                     time: TravelTestClock.at(2027, 5, 11, 15, 30)))
        await vm.upsertPlan(TripPlan(id: "p2", kind: .restaurant, name: "시험 식당", address: nil, day: "2027-05-11", time: nil))
        try save(render(NavigationStack {
            TravelPlanView(vm: vm, day: .constant(TravelTestClock.at(2027, 5, 11))).navigationBarTitleDisplayMode(.inline)
        }, height: 1700), "travel_plan_sight")
        try save(render(NavigationStack {
            TravelBookingsView(vm: vm).navigationBarTitleDisplayMode(.inline)
        }, height: 1700), "travel_bookings_sight")
        // 아이가 아플 때(6 가) — 보험 연락처 전 · 후
        try save(render(NavigationStack { TravelSickView(vm: vm).navigationBarTitleDisplayMode(.inline) }, height: 900), "travel_sick_empty")
        await vm.setInsuranceContact("시험 보험 02-555-0100")
        try save(render(NavigationStack { TravelSickView(vm: vm).navigationBarTitleDisplayMode(.inline) }, height: 900), "travel_sick_insurance")
    }
}

// MARK: - 새 눈 검토 고침(11/5) — 알림 끄기는 모든 여행에 · 지운 여행 알림을 다시 걸지 않는다

@MainActor
final class TravelReviewFixTests: XCTestCase {
    private final class MemoryPreferences: TripReminderPreferencesStoring {
        var options: TripReminderOptions = .all
    }

    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // 「이 폰에만」 설정이라 끈 종류는 열지 않은 다른 여행에서도 빠져야 한다 → 그 종류를 한꺼번에 지운다
    func testTurningOffAKindClearsItFromEveryTrip() async {
        let scheduler = MockTripReminderScheduler()
        let vm = TripDetailViewModel(trip: TravelFixtures.osakaTrip(), ownerUserId: "o", currentUserId: "p",
                                     babyBirthDate: TS.at(2026, 8, 30), provider: MockTripFirestore(), childData: MockTripChildData(),
                                     reminders: scheduler, reminderPreferences: MemoryPreferences(),
                                     now: { TS.at(2027, 5, 2, 10, 0) }, calendar: TS.cal)
        await vm.setReminderOptions(TripReminderOptions(threeDaysBefore: false, dayBefore: true))
        XCTAssertEqual(scheduler.cancelledKinds, ["d3"])
        await vm.setReminderOptions(TripReminderOptions(threeDaysBefore: true, dayBefore: true))
        XCTAssertEqual(scheduler.cancelledKinds, ["d3"], "켤 때는 지우지 않는다")
        await vm.setReminderOptions(TripReminderOptions(threeDaysBefore: true, dayBefore: false))
        XCTAssertEqual(scheduler.cancelledKinds, ["d3", "d1"])
    }

    // 아이 기록 읽기가 지우기보다 늦게 끝나도 지운 여행의 알림을 다시 걸지 않는다
    func testLateChildLoadAfterDeletionDoesNotRearmReminders() async {
        let store = MockTripFirestore()
        store.seed([TravelFixtures.osakaTrip()], userId: "o", babyId: "b1")
        let scheduler = MockTripReminderScheduler()
        let vm = TripDetailViewModel(trip: TravelFixtures.osakaTrip(), ownerUserId: "o", currentUserId: "p",
                                     babyBirthDate: TS.at(2026, 8, 30), provider: store, childData: MockTripChildData(),
                                     reminders: scheduler, reminderPreferences: MemoryPreferences(),
                                     now: { TS.at(2027, 5, 2, 10, 0) }, calendar: TS.cal)
        let watching = Task { await vm.observe() }
        await eventually { !scheduler.replaced.isEmpty }
        try? await store.deleteTrip("t1", userId: "o", babyId: "b1")
        await eventually { vm.isDeleted }
        let armedBefore = scheduler.replaced.count
        await vm.loadChild()
        XCTAssertEqual(scheduler.replaced.count, armedBefore, "지운 여행의 알림을 다시 걸면 지울 길이 없다")
        watching.cancel()
    }
}

// MARK: - 짜임 바꿈(캔버스 Version 84 · PO 11/6 「네 시안.」) — 아래 바 홈·일정·예약·준비 · 홈 「다음 일정」

final class TravelTabStructureTests: XCTestCase {
    func testBottomBarIsHomePlanBookingsPrep() {
        XCTAssertEqual(TravelTab.allCases, [.home, .plan, .bookings, .prep])
        XCTAssertEqual(TravelTab.allCases.map(\.title), ["홈", "일정", "예약", "준비"])
        XCTAssertEqual(TravelTab.allCases.map(\.rawValue), ["home", "plan", "bookings", "prep"], "UI 테스트 식별자 travel.tab.<rawValue>")
    }

    // 없는 기호 이름이면 빈칸으로 그려진다 — 이름이 실제로 있는지 잰다
    func testEveryTabIconExists() {
        for tab in TravelTab.allCases {
            XCTAssertNotNil(UIImage(systemName: tab.icon), tab.icon)
        }
    }

    // 4 가 — 준비 = 할 일 · 짐 · 규칙(시안 TB-Pack)
    func testPrepHasTasksPackThenRules() {
        XCTAssertEqual(TravelPrepSection.allCases.map(\.title), ["할 일", "짐", "규칙"])
    }
}

final class TripHeaderTextTests: XCTestCase {
    private let trip = TravelFixtures.osakaTrip()

    func testBadgeBeforeOnDuringAfter() {
        XCTAssertEqual(TripHeaderText.badge(trip, today: TS.at(2027, 4, 19, 10), calendar: TS.cal), "D-21")
        XCTAssertEqual(TripHeaderText.badge(trip, today: TS.at(2027, 5, 9, 23, 59), calendar: TS.cal), "D-1")
        XCTAssertEqual(TripHeaderText.badge(trip, today: TS.at(2027, 5, 10, 9, 12), calendar: TS.cal), "오늘 출발")
        XCTAssertEqual(TripHeaderText.badge(trip, today: TS.at(2027, 5, 12, 10), calendar: TS.cal), "여행 3일째")
        XCTAssertEqual(TripHeaderText.badge(trip, today: TS.at(2027, 5, 14, 20), calendar: TS.cal), "여행 5일째")
        XCTAssertEqual(TripHeaderText.badge(trip, today: TS.at(2027, 5, 15, 8), calendar: TS.cal), "다녀왔어요")
    }

    // 디자인 개선 2판 홈 머리 — 날짜와 「4박 5일」을 두 줄로 나눈다.
    func testHomeHeaderSplitsDatesAndNights() {
        XCTAssertEqual(TripHeaderText.dates(trip, calendar: TS.cal), "5.10(월)–5.14(금)")
        XCTAssertEqual(TripHeaderText.nights(trip, calendar: TS.cal), "4박 5일")
    }

    // 263 · 264 — 여행 고르기 메뉴 줄 · 베이비케어 홈 카드 둘째 줄에 아이 이름
    func testTripLines_nameChildAndDates() {
        XCTAssertEqual(TripHeaderText.menuLine(trip, childName: "첫째", calendar: TS.cal), "5.10(월)–5.14(금) · 첫째")
        XCTAssertEqual(TripHeaderText.menuLine(trip, childName: nil, calendar: TS.cal), "5.10(월)–5.14(금)")
        XCTAssertEqual(TripHeaderText.cardLine(trip, childName: "첫째", today: TS.at(2027, 4, 19, 10), calendar: TS.cal),
                       "첫째 · 5.10(월)–5.14(금) · 출발까지 21일")
        XCTAssertEqual(TripHeaderText.cardLine(trip, childName: nil, today: TS.at(2027, 4, 19, 10), calendar: TS.cal),
                       "5.10(월)–5.14(금) · 출발까지 21일")
    }

    // 55 · 264 — 여행을 지우기 전에 어느 여행인지
    func testDeleteQuestion_namesTrip() {
        XCTAssertEqual(TripDeleteText.trip(trip, calendar: TS.cal),
                       "오사카·교토 · 5.10(월)–5.14(금)\n예약과 체크한 할 일도 함께 삭제돼요. 되돌릴 수 없어요.")
    }

    // 259 — 예약 · 일정을 지우기 전에 이름과 날짜
    func testDeleteQuestion_namesBooking() {
        let kyoto = TripBooking(id: "h2", kind: .hotel, name: "교토 숙소", checkIn: .at(TS.at(2027, 5, 10, 15)), checkOut: .day("2027-05-12"))
        XCTAssertEqual(TripDeleteText.booking(kyoto, calendar: TS.cal), "교토 숙소, 5.10(월)–5.12(수)\n되돌릴 수 없어요.")
        XCTAssertEqual(TripDeleteText.booking(TravelFixtures.outbound(), calendar: TS.cal), "KE725 가는 편, 5.10(월)\n되돌릴 수 없어요.")
        XCTAssertEqual(TripDeleteText.booking(TravelFixtures.car, calendar: TS.cal), "렌터카, 5.10(월)–5.14(금)\n되돌릴 수 없어요.")
        XCTAssertEqual(TripDeleteText.booking(TripBooking(id: "h3", kind: .hotel), calendar: TS.cal), "숙소\n되돌릴 수 없어요.")
        let move = TripMove(id: "m1", startAt: TS.at(2027, 5, 11, 10), minutes: 60, fromLabel: "교토 숙소", toLabel: "오사카 숙소")
        XCTAssertEqual(TripDeleteText.move(move, calendar: TS.cal), "교토 숙소에서 오사카 숙소까지, 5.11(화)\n되돌릴 수 없어요.")
    }

    // 홈 머리의 날짜와 「4박 5일」은 testHomeHeaderSplitsDatesAndNights 가 본다(2판에서 두 줄로 나눔 · 한 줄 판은 지움).
    func testTabSubtitle() {
        XCTAssertEqual(TripHeaderText.subtitle(trip, calendar: TS.cal), "오사카·교토 · 5.10(월)–5.14(금)")
    }
}

final class TravelHomeScheduleTests: XCTestCase {
    private let cal = TS.cal
    private let kyoto = TripBooking(id: "h2", kind: .hotel, name: "교토 숙소", address: "京都市", checkIn: .at(TS.at(2027, 5, 10, 22, 0)))

    private func move(_ id: String, _ from: String, _ to: String, _ start: Date, _ minutes: Int) -> TripMove {
        TripMove(id: id, startAt: start, minutes: minutes, fromLabel: from, toLabel: to)
    }

    /// 낮잠 09:40 70분 · 14:10 80분 · 밤잠 20:10(RhythmFixtures 와 같은 리듬).
    private func rhythm(naps: [(Int, Int)] = [(580, 70), (850, 80)], bedtime: Int? = 1210) -> BabyRhythm {
        BabyRhythm(naps: naps.map { BabyRhythm.Block(startMinute: $0.0, minutes: $0.1, share: 1) },
                   bedtimeMinute: bedtime, wakeMinute: 410, dayFeedIntervalMin: 230,
                   solids: [], carSeatNaps: 0, daysWithRecords: 7, meat: .absent, hasSolids: false)
    }

    private func firstDay(_ bookings: [TripBooking], moves: [TripMove] = [], rhythm: BabyRhythm? = nil, day: Date = TS.at(2027, 5, 10)) -> [Itinerary.HomeLine] {
        let plan = Itinerary(trip: TravelFixtures.osakaTrip(bookings: bookings, moves: moves), rhythm: rhythm, calendar: cal)
        return plan.days.first { $0.date == day }?.homeLines ?? []
    }

    func testFocusDayIsFirstDayBeforeTodayDuringNoneAfter() {
        let days = TravelFixtures.osakaTrip().days(calendar: cal)
        XCTAssertEqual(TravelHomeSchedule.focusDay(days: days, today: TS.at(2027, 4, 19, 10), calendar: cal), TS.at(2027, 5, 10))
        XCTAssertEqual(TravelHomeSchedule.focusDay(days: days, today: TS.at(2027, 5, 12, 10), calendar: cal), TS.at(2027, 5, 12))
        XCTAssertNil(TravelHomeSchedule.focusDay(days: days, today: TS.at(2027, 5, 15, 8), calendar: cal))
    }

    func testTitleSaysNextOrTodayWithDayNumber() {
        let days = TravelFixtures.osakaTrip().days(calendar: cal)
        XCTAssertEqual(TravelHomeSchedule.title(day: TS.at(2027, 5, 10), days: days, today: TS.at(2027, 4, 19, 10), calendar: cal),
                       "다음 일정 · 1일차 5.10(월)")
        XCTAssertEqual(TravelHomeSchedule.title(day: TS.at(2027, 5, 12), days: days, today: TS.at(2027, 5, 12, 10), calendar: cal),
                       "오늘 일정 · 3일차 5.12(수)")
    }

    func testTaskTitleBeforeAndFromDeparture() {
        let days = TravelFixtures.osakaTrip().days(calendar: cal)
        XCTAssertEqual(TravelHomeSchedule.taskTitle(days: days, today: TS.at(2027, 5, 9, 23), calendar: cal), "출발 전 할 일")
        XCTAssertEqual(TravelHomeSchedule.taskTitle(days: days, today: TS.at(2027, 5, 10, 6), calendar: cal), "남은 할 일")
    }

    // 아기 리듬(낮잠·수유·이유식) 줄은 일정 칸에만 — 홈은 예약·이동만
    func testRowsAreBookingsAndMovesOnly() {
        let rows = firstDay([TravelFixtures.outbound(), TravelFixtures.inbound(), TravelFixtures.car, kyoto, TravelFixtures.hotel],
                            moves: [move("m1", "간사이공항", "교토 숙소", TS.at(2027, 5, 10, 18, 30), 90)], rhythm: rhythm())
        XCTAssertEqual(rows.map(\.title), ["KE725 인천 → 간사이", "렌터카 인수", "간사이공항 → 교토 숙소", "교토 숙소 도착"])
        XCTAssertEqual(rows.map(\.detail), ["가는 편 · 17:00 도착", "간사이공항", "약 1시간 30분", "체크인 22:00부터"])
        XCTAssertEqual(rows.map(\.clock), ["15:10", "18:00", "18:30", "20:00"])
    }

    // 체크아웃은 시간대라 반납 앞에 온다(그 숙소를 나서야 차를 돌려준다)
    func testReturnDayShowsCheckoutReturnAndInboundFlight() {
        let rows = firstDay([TravelFixtures.inbound(), TravelFixtures.car, TravelFixtures.hotel], day: TS.at(2027, 5, 14))
        XCTAssertEqual(rows.map(\.title), ["오사카 숙소 체크아웃", "렌터카 반납", "KE724 간사이 → 인천"])
        XCTAssertEqual(rows.map(\.detail), [nil, "간사이공항", "오는 편 · 14:00 도착"])
    }

    // 전날 밤 떠나 이날 내리는 편 — 도착 줄 하나
    func testOvernightFlightShowsArrivalOnNextDay() {
        let late = TripBooking(id: "f9", kind: .flight, airline: "KE", flightNumber: "KE999", fromAirport: "ICN", toAirport: "KIX",
                               depart: .at(TS.at(2027, 5, 10, 23, 0)), arrive: .at(TS.at(2027, 5, 11, 1, 30)))
        XCTAssertEqual(firstDay([late]).map(\.title), ["KE999 인천 → 간사이"])
        let next = firstDay([late], day: TS.at(2027, 5, 11))
        XCTAssertEqual(next.map(\.title), ["KE999 간사이 도착"])
        XCTAssertEqual(next.map(\.detail), ["가는 편"])
    }

    func testChipNapOverlapsBoarding() {
        let rows = firstDay([TravelFixtures.outbound()], rhythm: rhythm())
        XCTAssertEqual(rows.first?.childNote, "낮잠 14:10과 탑승이 겹쳐요")
    }

    func testChipNapOverlapsMove() {
        let rows = firstDay([], moves: [move("m1", "숙소", "공원", TS.at(2027, 5, 10, 13, 30), 60)], rhythm: rhythm())
        XCTAssertEqual(rows.first?.childNote, "낮잠 14:10과 이동이 겹쳐요")
    }

    func testChipBedtimeDuringMoveOrFlight() {
        let drive = firstDay([], moves: [move("m1", "간사이공항", "교토 숙소", TS.at(2027, 5, 10, 19, 30), 60)], rhythm: rhythm())
        XCTAssertEqual(drive.first?.childNote, "밤잠 20:10 — 이동 중이에요")
        let evening = TripBooking(id: "f8", kind: .flight, airline: "KE", flightNumber: "KE723", fromAirport: "ICN", toAirport: "KIX",
                                  depart: .at(TS.at(2027, 5, 10, 19, 30)), arrive: .at(TS.at(2027, 5, 10, 21, 30)))
        XCTAssertEqual(firstDay([evening], rhythm: rhythm()).first?.childNote, "밤잠 20:10 — 비행 중이에요")
    }

    func testChipPickupOrMoveNearBedtime() {
        let car = TripBooking(id: "c2", kind: .rentalCar, pickupPlace: "간사이공항", pickup: .at(TS.at(2027, 5, 10, 19, 50)))
        XCTAssertEqual(firstDay([car], rhythm: rhythm()).first?.childNote, "밤잠 20:10 무렵이에요")
        // 18:30에 떠나 20:00에 닿는 운전 — 밤잠 20:10 앞뒤에 걸친다
        let drive = firstDay([], moves: [move("m1", "간사이공항", "교토 숙소", TS.at(2027, 5, 10, 18, 30), 90)], rhythm: rhythm())
        XCTAssertEqual(drive.first?.childNote, "밤잠 20:10 무렵이에요")
    }

    func testNoChipWhenNothingTouchesSleep() {
        let rows = firstDay([TravelFixtures.car, kyoto], rhythm: rhythm())
        XCTAssertEqual(rows.map(\.childNote), [nil, nil], "18:00 인수 · 22:00 체크인은 밤잠 20:10 앞뒤(20분·60분) 밖")
        XCTAssertEqual(firstDay([TravelFixtures.outbound()], rhythm: nil).first?.childNote, nil, "아이 기록이 없으면 칩도 없다")
    }

    func testAtMostFiveRows() {
        let moves = (0..<7).map { move("m\($0)", "가", "나", TS.at(2027, 5, 10, 9 + $0, 0), 30) }
        XCTAssertEqual(firstDay([], moves: moves).count, 5)
    }

    func testTodayFlightIsOnlyTheFlightDepartingToday() {
        let trip = TravelFixtures.osakaTrip()
        XCTAssertNil(TravelHomeSchedule.todayFlight(in: trip, today: TS.at(2027, 4, 19, 10), calendar: cal))
        XCTAssertEqual(TravelHomeSchedule.todayFlight(in: trip, today: TS.at(2027, 5, 10, 9, 12), calendar: cal)?.id, "f1")
        XCTAssertNil(TravelHomeSchedule.todayFlight(in: trip, today: TS.at(2027, 5, 12, 9), calendar: cal))
        XCTAssertEqual(TravelHomeSchedule.todayFlight(in: trip, today: TS.at(2027, 5, 14, 8), calendar: cal)?.id, "f2")
    }

    // 홈 할 일 = 다음 할 일 + 이번 주, 앞 3개
    func testHomeTaskRowsAreNextThenWeekUpToThree() {
        let day = TS.at(2027, 5, 6, 10)
        let tasks = (1...5).map { TS.task("t\($0)", recommended: TS.at(2027, 5, 6 + $0), deadlines: [TS.at(2027, 5, 7 + $0)]) }
        let summary = TravelHomeSummary.build(tasks: tasks, states: [], today: day, calendar: cal)
        XCTAssertEqual(summary.homeRows.map(\.id), ["t1", "t2", "t3"])
        XCTAssertEqual(TravelHomeSummary.build(tasks: [], states: [], today: day, calendar: cal).homeRows, [])
    }

    // 출발 3주 전 — 이번 주 일이 없어도 3개를 채운다(가장 가까운 마감 → 준비 칸과 같은 화면 순서) · 끝난 일은 빼고
    func testHomeTaskRowsFillFromScreenOrderWhenWeekIsEmpty() {
        let day = TS.at(2027, 4, 19, 10)
        let tasks = [
            TS.task("a", recommended: TS.at(2027, 4, 27), deadlines: [TS.at(2027, 5, 8, 15, 10)]),
            TS.task("b", recommended: TS.at(2027, 4, 28), deadlines: [TS.at(2027, 5, 7, 18)]),
            TS.task("c", recommended: TS.at(2027, 4, 29), deadlines: [TS.at(2027, 5, 9, 15, 10)]),
            TS.task("d", recommended: TS.at(2027, 5, 4))
        ]
        let summary = TravelHomeSummary.build(tasks: tasks, states: [], today: day, calendar: cal)
        XCTAssertTrue(summary.week.isEmpty)
        XCTAssertEqual(summary.homeRows.map(\.id), ["b", "a", "c"])
        let afterA = TravelHomeSummary.build(tasks: tasks, states: [TS.done("a")], today: day, calendar: cal)
        XCTAssertEqual(afterA.homeRows.map(\.id), ["b", "c", "d"])
    }

    // 272 — 묵는 날 「오늘 밤 {숙소}」 · 다음 날 다른 숙소면 「내일 … 옮겨요」 · 체크인 날은 체크인 줄이 있어 뺀다
    func testHomeSchedule_stayNightShowsHotel() {
        var kyotoStay = kyoto
        kyotoStay.checkOut = .at(TS.at(2027, 5, 12, 10, 0))
        let plan = Itinerary(trip: TravelFixtures.osakaTrip(bookings: [kyotoStay, TravelFixtures.hotel]), rhythm: nil, calendar: cal)
        func stay(_ d: Int) -> Itinerary.Stay? { plan.days.first { $0.date == TS.at(2027, 5, d) }?.stay }
        XCTAssertNil(stay(10), "체크인 날 — 체크인 줄이 이미 있다")
        XCTAssertEqual(stay(11), Itinerary.Stay(bookingId: "h2", name: "교토 숙소", next: "내일 5.12(수) 오사카 숙소로 옮겨요"))
        XCTAssertNil(stay(12), "오사카 숙소 체크인 날")
        XCTAssertEqual(stay(13), Itinerary.Stay(bookingId: "h1", name: "오사카 숙소", next: nil), "돌아오는 날은 숙소가 없다 — 옮김 말 없음")
        XCTAssertNil(stay(14))
    }

    func testHomeSchedule_emptyDayText() {
        XCTAssertEqual(TravelHomeSchedule.emptyText(day: TS.at(2027, 5, 11), today: TS.at(2027, 5, 11, 9, 0), calendar: cal),
                       "오늘 넣은 예약과 이동은 없어요")
        XCTAssertEqual(TravelHomeSchedule.emptyText(day: TS.at(2027, 5, 10), today: TS.at(2027, 5, 2, 9, 0), calendar: cal),
                       "이날 넣은 예약과 이동은 없어요")
    }
}

/// 아이가 아플 때(6 가 · 시안 TB-Sick-Ga) — 구급 번호는 공식 자료와 확인한 날을 같이, 확인하지 않은 나라는 번호를 지어내지 않는다.
@MainActor
final class TripSickGuideTests: XCTestCase {
    private let cal = TravelTestClock.cal

    private final class MemoryPreferences: TripReminderPreferencesStoring {
        var options: TripReminderOptions = .all
    }

    private final class Clock: @unchecked Sendable {
        var now = TravelTestClock.at(2027, 5, 12, 13, 0)
    }

    func testEmergency_japanIs119WithSource() {
        let japan = TripEmergencyCatalog.number(for: "jp")
        XCTAssertEqual(japan?.number, "119")
        XCTAssertEqual(japan?.line, "일본에서 구급차와 소방은 119예요")
        XCTAssertEqual(Set(japan?.sources.compactMap { $0.url.host } ?? []), ["www.jnto.go.jp", "www.fdma.go.jp"])
        XCTAssertEqual(japan?.sources.map(\.checkedOn), ["2026.12.21", "2026.12.21"])
        XCTAssertNil(TripEmergencyCatalog.number(for: "US"), "확인하지 않은 나라는 번호를 지어내지 않는다")
        var guam = TravelFixtures.osakaTrip()
        guam.countryCode = "GU"
        guam.city = "괌"
        let guide = TripSickGuide.build(trip: guam, tonight: nil, today: TravelTestClock.at(2027, 5, 11, 9, 0), calendar: cal)
        XCTAssertNil(guide.emergency)
        XCTAssertEqual(guide.subtitle, "괌 여행 중")
        XCTAssertEqual(guide.disclaimer, "이 안내는 진료를 대신하지 않아요.")
        XCTAssertNil(guide.sourceLine)
    }

    func testSickGuide_insuranceFromPack() async throws {
        let store = MockTripFirestore()
        let start = TravelFixtures.osakaTrip()
        try await store.createTrip(start, userId: "o")
        let clock = Clock()
        let vm = TripDetailViewModel(trip: start, ownerUserId: "o", currentUserId: "p", babyBirthDate: TravelTestClock.at(2026, 8, 30),
                                     provider: store, childData: MockTripChildData(), reminders: MockTripReminderScheduler(),
                                     reminderPreferences: MemoryPreferences(), now: { clock.now }, calendar: cal)
        let guide = try XCTUnwrap(vm.sickGuide)
        XCTAssertEqual(guide.subtitle, "오사카·교토 여행 중, 일본")
        XCTAssertEqual(guide.emergency?.number, "119")
        XCTAssertEqual(guide.clinicLine, "오늘 밤 오사카 숙소 근처 소아과를 지도에서 찾아요")
        XCTAssertEqual(guide.clinicURL, GoogleMapsLink.place("小児科 오사카"))
        XCTAssertNil(guide.insurance)
        XCTAssertEqual(guide.disclaimer, "이 안내는 진료를 대신하지 않아요. 급하면 먼저 119에 전화하세요.")
        XCTAssertEqual(guide.sourceLine, "119는 2026.12.21에 일본정부관광국과 총무성 소방청 안내로 확인했어요.")
        await vm.setInsuranceContact("  시험 보험 02-555-0100 ")
        XCTAssertEqual(vm.sickGuide?.insurance, "시험 보험 02-555-0100", "짐 칸에 적은 연락처가 그대로")
        // 숙소를 넣지 않은 밤은 도시 근처로
        clock.now = TravelTestClock.at(2027, 5, 11, 9, 0)
        XCTAssertEqual(vm.sickGuide?.clinicLine, "오사카·교토 근처 소아과를 지도에서 찾아요")
        XCTAssertEqual(vm.sickGuide?.clinicURL, GoogleMapsLink.place("小児科 오사카·교토"))
        // 여행 전에는 홈에 내지 않는다
        clock.now = TravelTestClock.at(2027, 5, 1, 9, 0)
        XCTAssertNil(vm.sickGuide)
    }

    // 🩸 2026-12-22 새 눈 검토 — 여행은 모두 나라 「JP」로 만들어져, 일본인지 모르는 여행에도 119가 섰다
    func testSickGuide_119OnlyWhenJapanIsConfirmed() {
        let day = TravelTestClock.at(2027, 5, 11, 9, 0)
        var unknown = TravelFixtures.osakaTrip(bookings: [])
        unknown.city = "시험 도시"
        let guide = TripSickGuide.build(trip: unknown, tonight: nil, today: day, calendar: cal)
        XCTAssertNil(guide.emergency, "도시도 편도 일본이라고 말해 주지 않는다")
        XCTAssertEqual(guide.subtitle, "시험 도시 여행 중")
        XCTAssertEqual(guide.clinicURL, GoogleMapsLink.place("pediatric clinic 시험 도시"))
        XCTAssertEqual(guide.disclaimer, "이 안내는 진료를 대신하지 않아요.")
        var flown = unknown
        flown.bookings = [TravelFixtures.outbound()]
        XCTAssertEqual(TripSickGuide.build(trip: flown, tonight: nil, today: day, calendar: cal).emergency?.number, "119", "간사이에 내리는 편 = 일본")
        XCTAssertEqual(TripSickGuide.build(trip: TravelFixtures.osakaTrip(bookings: []), tonight: nil, today: day, calendar: cal).emergency?.number,
                       "119", "오사카 · 교토 = 자주 가는 일본 도시")
    }

    // 🩸 2026-12-22 새 눈 검토 — 자정이 지나면 아직 묵는 숙소 대신 오늘 밤 옮길 숙소 근처를 찾았다
    func testSickGuide_beforeCheckoutLooksNearTheStayYouAreIn() async throws {
        let kyoto = TripBooking(id: "h0", kind: .hotel, name: "교토 숙소", address: "교토 시험 주소",
                                checkIn: .at(TravelTestClock.at(2027, 5, 10, 15, 0)), checkOut: .at(TravelTestClock.at(2027, 5, 12, 10, 0)))
        let store = MockTripFirestore()
        let start = TravelFixtures.osakaTrip(bookings: [kyoto, TravelFixtures.hotel])
        try await store.createTrip(start, userId: "o")
        let clock = Clock()
        let vm = TripDetailViewModel(trip: start, ownerUserId: "o", currentUserId: "p", babyBirthDate: TravelTestClock.at(2026, 8, 30),
                                     provider: store, childData: MockTripChildData(), reminders: MockTripReminderScheduler(),
                                     reminderPreferences: MemoryPreferences(), now: { clock.now }, calendar: cal)
        clock.now = TravelTestClock.at(2027, 5, 12, 1, 0)
        XCTAssertEqual(vm.sickGuide?.clinicLine, "교토 숙소 근처 소아과를 지도에서 찾아요", "새벽 1시 — 아직 교토 숙소에 있다")
        XCTAssertEqual(vm.sickGuide?.clinicURL, GoogleMapsLink.place("小児科 교토 시험 주소"))
        clock.now = TravelTestClock.at(2027, 5, 12, 11, 0)
        XCTAssertEqual(vm.sickGuide?.clinicLine, "오늘 밤 오사카 숙소 근처 소아과를 지도에서 찾아요", "체크아웃 뒤에는 오늘 밤 숙소")
        // 체크아웃 시각을 모르면 12시까지 묵는 곳으로 본다
        var dayOnly = kyoto
        dayOnly.checkOut = .day("2027-05-12")
        await vm.upsertBooking(dayOnly)
        XCTAssertEqual(vm.sickGuide?.clinicLine, "교토 숙소 근처 소아과를 지도에서 찾아요", "11시 — 체크아웃 시각 미정")
        clock.now = TravelTestClock.at(2027, 5, 12, 12, 30)
        XCTAssertEqual(vm.sickGuide?.clinicLine, "오늘 밤 오사카 숙소 근처 소아과를 지도에서 찾아요")
    }
}
