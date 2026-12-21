import XCTest
@testable import BabyCare

/// 캘린더의 점과 하루 목록 — 초대받은 가족도, 하나를 못 불러와도, 아기를 바꿔도 맞다 (점검표 178 · 152).
///
/// 🩸 할 일은 본인만 읽는데 아기 주인의 자리에 묻고, 넷을 한 묶음으로 기다려 초대받은 가족의 캘린더에 점이 하나도 없었다.
@MainActor
final class CalendarLoadTests: XCTestCase {
    private let activities = MockActivityFirestore()
    private let health = MockHealthFirestore()
    private let todos = MockTodoFirestore()
    private lazy var vm = CalendarViewModel(activities: activities, health: health, todos: todos)

    private let today = Date().startOfDay
    private var noon: Date { today.addingTimeInterval(12 * 3_600) }
    private let denied = NSError(domain: "FIRFirestoreErrorDomain", code: 7)

    private func diaper(of babyId: String, at date: Date) -> Activity {
        Activity(babyId: babyId, type: .diaperWet, startTime: date)
    }

    private func loadWeek(_ babyId: String = "baby-a") async {
        await vm.loadWeekActivities(userId: "owner-1", babyId: babyId, currentUserId: "guest-1")
    }

    private func loadDay(_ babyId: String = "baby-a") async {
        await vm.loadActivitiesForDate(userId: "owner-1", babyId: babyId)
    }

    /// 기록을 한 번 더 물을 때까지 기다린다.
    private func untilAsked(after count: Int) async {
        while activities.fetchCalls.count <= count { await Task.yield() }
    }

    override func setUp() async throws {
        activities.activitiesByRange = [diaper(of: "baby-a", at: noon)]
        activities.activitiesByDate = activities.activitiesByRange
        health.visitsByBaby = ["baby-a": [HospitalVisit(babyId: "baby-a", hospitalName: "하늘소아과", visitDate: noon)]]
        health.vaccinationsByBaby = ["baby-a": [Vaccination(babyId: "baby-a", vaccine: .bcg, scheduledDate: noon)]]
        todos.todosResponse = [TodoItem(title: "기저귀 사기", dueDate: noon)]
    }

    // MARK: - 고른 날

    /// 🩸 앱을 켠 채 자정을 넘기면 고른 날이 어제에 머물러, 캘린더의 + 로 적은 기록이 어제로 들어갔다.
    func testToday_movesWithTheDate() {
        let tomorrow = noon.adding(days: 1)
        vm.followToday(now: noon)
        vm.previousWeek()
        vm.followToday(now: noon)
        XCTAssertFalse(vm.daysInWeek.contains(today), "같은 날이면 보던 주를 건드리지 않는다")

        vm.followToday(now: tomorrow)
        XCTAssertEqual(vm.selectedDate.startOfDay, tomorrow.startOfDay)
        XCTAssertTrue(vm.daysInWeek.contains(tomorrow.startOfDay))

        let picked = today.adding(days: -3)
        vm.selectDate(picked)
        vm.followToday(now: tomorrow.adding(days: 1))
        XCTAssertEqual(vm.selectedDate, picked, "사람이 고른 날은 그대로 둔다")
    }

    /// 켜 둔 채 자정을 넘긴 뒤 어제를 골랐다 — 어제를 적으려는 것이다.
    /// 🩸 + 를 누르는 순간 오늘로 옮겨져, 어제 것으로 적은 기록이 오늘로 들어갔다.
    func testToday_yesterdayChosenAfterMidnightStays() {
        let afterMidnight = today.adding(days: 1).addingTimeInterval(600)
        vm.followToday(now: noon)
        vm.selectDate(today.adding(days: -1), now: afterMidnight)
        vm.selectDate(today, now: afterMidnight)
        vm.followToday(now: afterMidnight)
        XCTAssertEqual(vm.selectedDate.startOfDay, today)
    }

    // MARK: - 점

    /// 할 일은 저마다 자기 것이다 — 아기 주인의 자리가 아니라 로그인한 사람의 자리에 묻는다.
    func testWeekDots_todosUseLoginUser() async {
        await loadWeek()
        XCTAssertEqual(todos.fetchUserIds, ["guest-1"])
        XCTAssertEqual(vm.eventDots[today], [.activity(.diaper), .hospitalVisit, .vaccination, .todo])
    }

    func testWeekDots_oneFailureKeepsTheOthers() async {
        let all: Set<CalendarEventType> = [.activity(.diaper), .hospitalVisit, .vaccination, .todo]
        let failures: [(CalendarEventType, (Error?) -> Void)] = [
            (.todo, { self.todos.errorOnFetch = $0 }),
            (.vaccination, { self.health.errorOnFetchVaccinations = $0 }),
            (.hospitalVisit, { self.health.errorOnFetchVisits = $0 }),
            (.activity(.diaper), { self.activities.errorOnFetch = $0 })
        ]
        for (missing, fail) in failures {
            let fresh = CalendarViewModel(activities: activities, health: health, todos: todos)
            fail(denied)
            await fresh.loadWeekActivities(userId: "owner-1", babyId: "baby-a", currentUserId: "guest-1")
            XCTAssertEqual(fresh.eventDots[today], all.subtracting([missing]), "\(missing) 만 못 불러왔다")
            XCTAssertFalse(fresh.isLoading)
            fail(nil)
        }
    }

    // MARK: - 아기 · 날 · 주를 바꿀 때

    func testCalendar_anotherBaby_clearsAtOnce() async {
        await loadWeek()
        await loadDay()
        XCTAssertEqual(vm.activitiesForDate.count, 1)
        XCTAssertEqual(vm.hospitalVisitsForDate.count, 1)

        vm.show(babyId: "baby-a")
        XCTAssertEqual(vm.activitiesForDate.count, 1, "같은 아기면 그대로")

        vm.show(babyId: "baby-b")
        XCTAssertTrue(vm.eventDots.isEmpty, "앞 아기의 점이 남지 않는다")
        XCTAssertTrue(vm.activitiesForDate.isEmpty)
        XCTAssertTrue(vm.hospitalVisitsForDate.isEmpty)
        XCTAssertTrue(vm.vaccinationsForDate.isEmpty)
        XCTAssertTrue(vm.isLoadingDate, "비워 둔 하루를 「기록 없음」으로 보이지 않는다")

        activities.activitiesByRange = []
        activities.activitiesByDate = []
        await loadWeek("baby-b")
        await loadDay("baby-b")
        XCTAssertFalse(vm.isLoadingDate)
        XCTAssertEqual(vm.eventDots[today], [.todo])
        XCTAssertTrue(vm.hospitalVisitsForDate.isEmpty)
    }

    func testCalendar_lateAnswerOfTheOtherBaby_isDropped() async {
        let late = AnswerGate()
        activities.heldAnswers["baby-a"] = late
        let oldWeek = Task { [vm] in
            await vm.loadWeekActivities(userId: "owner-1", babyId: "baby-a", currentUserId: "guest-1")
        }
        await untilAsked(after: 0)
        activities.activitiesByRange = []
        await loadWeek("baby-b")
        activities.activitiesByRange = [diaper(of: "baby-a", at: noon)]
        late.open()
        await oldWeek.value
        XCTAssertEqual(vm.eventDots[today], [.todo], "둘째의 점만 있다")
    }

    /// 로그아웃하면 들고 있던 병원 · 접종 · 할 일도, 늦게 온 답도 남지 않는다 (점검표 73).
    func testSignOut_forgetsEverything() async {
        await loadWeek()
        await loadDay()
        let late = AnswerGate()
        activities.heldAnswers["baby-a"] = late
        let asked = activities.fetchCalls.count
        let old = Task { [vm] in await vm.loadActivitiesForDate(userId: "owner-1", babyId: "baby-a") }
        await untilAsked(after: asked)

        vm.reset()
        late.open()
        await old.value
        XCTAssertTrue(vm.eventDots.isEmpty)
        XCTAssertTrue(vm.activitiesForDate.isEmpty)
        XCTAssertTrue(vm.todosForDate.isEmpty)
        XCTAssertFalse(vm.isLoadingDate)

        activities.heldAnswers = [:]
        activities.activitiesByDate = []
        await loadDay("baby-b")
        XCTAssertTrue(vm.hospitalVisitsForDate.isEmpty, "다음 사람의 캘린더에 앞사람의 병원이 보이지 않는다")
        XCTAssertTrue(vm.todosForDate.isEmpty)
    }

    func testSignOut_goesBackToToday() {
        vm.selectedDate = today.adding(days: -10)
        vm.currentMonth = vm.selectedDate
        vm.reset()
        XCTAssertTrue(vm.selectedDate.isToday)
        XCTAssertTrue(vm.daysInWeek.contains(today))
    }

    /// 날을 빨리 넘기면 앞 날의 답이 나중에 온다.
    func testDay_lateAnswerOfAnotherDay_isDropped() async {
        let yesterday = today.adding(days: -1)
        activities.recordsByDay = [yesterday: [diaper(of: "baby-a", at: noon.adding(days: -1))], today: []]
        await loadWeek()
        let late = AnswerGate()
        activities.heldAnswers["baby-a"] = late
        vm.selectDate(yesterday)
        let asked = activities.fetchCalls.count
        let old = Task { [vm] in await vm.loadActivitiesForDate(userId: "owner-1", babyId: "baby-a") }
        await untilAsked(after: asked)
        XCTAssertTrue(vm.isLoadingDate)
        activities.heldAnswers = [:]
        vm.selectDate(today)
        await loadDay()
        late.open()
        await old.value
        XCTAssertTrue(vm.activitiesForDate.isEmpty, "어제 기록이 오늘 목록에 보이지 않는다")
        XCTAssertEqual(vm.hospitalVisitsForDate.count, 1)
        XCTAssertFalse(vm.isLoadingDate)
    }

    /// 주를 빨리 넘기면 앞 주의 답이 나중에 온다.
    func testWeek_lateAnswerOfAnotherWeek_isDropped() async {
        let late = AnswerGate()
        activities.heldAnswers["baby-a"] = late
        vm.previousWeek()
        let old = Task { [vm] in
            await vm.loadWeekActivities(userId: "owner-1", babyId: "baby-a", currentUserId: "guest-1")
        }
        await untilAsked(after: 0)
        activities.heldAnswers = [:]
        vm.nextWeek()
        await loadWeek()
        late.open()
        await old.value
        XCTAssertEqual(vm.eventDots[today], [.activity(.diaper), .hospitalVisit, .vaccination, .todo], "보고 있는 주의 점이 그대로 있다")
        XCTAssertFalse(vm.isLoading)
    }
}

/// 62 나 — 한 주는 모두 일요일부터(PO 2026-12-21 「10:나」). 주간 리포트 · 여행 할 일 주 묶음은 월요일 그대로.
@MainActor
final class CalendarWeekTests: XCTestCase {
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testCalendarWeek_startsOnSunday() {
        let vm = CalendarViewModel(activities: MockActivityFirestore(), health: MockHealthFirestore(), todos: MockTodoFirestore())
        vm.currentMonth = day(2027, 5, 12, 12)  // 수요일
        XCTAssertEqual(vm.currentWeekStart, day(2027, 5, 9), "그 주 일요일")
        XCTAssertEqual(vm.daysInWeek.first, day(2027, 5, 9))
        XCTAssertEqual(vm.daysInWeek.last, day(2027, 5, 15), "토요일까지")
        vm.currentMonth = day(2027, 5, 9, 10)   // 일요일
        XCTAssertEqual(vm.currentWeekStart, day(2027, 5, 9))
        vm.currentMonth = day(2027, 5, 15, 23)  // 토요일
        XCTAssertEqual(vm.currentWeekStart, day(2027, 5, 9))
        vm.currentMonth = Date()
        XCTAssertTrue(vm.isCurrentWeek)
        XCTAssertEqual(CalendarViewModel.weekdayTitles, ["일", "월", "화", "수", "목", "금", "토"])
    }
}
