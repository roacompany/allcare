import XCTest
@testable import BabyCare

/// 기록 창 — 사람이 하는 일 순서로 잰다: 저장 · 「중복 기록」 물음 · 고른 날 · 잰 시간 · 「닫기」.
///
/// 유축과 목욕을 주로 쓰는 까닭: 저장 뒤 배지 판정이 실제 Firestore 를 부르지 않는 종류다(`BadgeEvaluator.eventKind`).
@MainActor
final class RecordFormTests: XCTestCase {
    private let mine = TimerOwner(dataUserId: "owner-1", babyId: "baby-a")

    override func setUp() {
        super.setUp()
        RunningTimerStore.clear()
    }

    override func tearDown() {
        RunningTimerStore.clear()
        super.tearDown()
    }

    private func save(_ type: Activity.ActivityType, in vm: ActivityViewModel,
                      confirmedDuplicate: Bool = false, now: Date = Date()) async -> RecordSaveOutcome {
        await vm.saveActivity(userId: mine.dataUserId, currentUserId: "me", babyId: mine.babyId, type: type,
                              confirmedDuplicate: confirmedDuplicate, now: now)
    }

    /// 기록 창에서 그 종류의 칸을 연다.
    private func open(_ type: Activity.ActivityType, in vm: ActivityViewModel) {
        vm.showKind(type, babyId: mine.babyId)
    }

    // MARK: - 「중복 기록」 — 저장하기 전에 묻고, 「취소」하면 넣은 것이 그대로 남는다 (점검표 173)

    /// 🩸 1분 안에 같은 기록을 적으면 저장도 안 됐는데 「저장됐어요」가 뜨고 칸이 비워져, 「저장」을 누르면 빈 기록이 남았다.
    func testDuplicate_keepsDraft() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        vm.amount = "120"
        guard case .saved = await save(.feedingPumping, in: vm) else { return XCTFail("첫 기록은 바로 저장된다") }

        vm.amount = "130"
        let asked = await save(.feedingPumping, in: vm)
        XCTAssertEqual(asked, .needsConfirm)
        XCTAssertEqual(vm.amount, "130", "묻는 동안 넣은 것이 그대로 있다")
        XCTAssertEqual(mock.saveActivityCalls.compactMap(\.amount), [120], "묻기만 했다")

        let confirmed = await save(.feedingPumping, in: vm, confirmedDuplicate: true)
        guard case .saved(let saved) = confirmed else { return XCTFail("「저장」을 눌렀는데 저장되지 않았다: \(confirmed)") }
        XCTAssertEqual(saved.amount, 130, "빈 기록이 아니라 넣은 그 기록")
        XCTAssertEqual(mock.saveActivityCalls.compactMap(\.amount), [120, 130])
        XCTAssertEqual(vm.amount, "", "저장한 뒤에 비운다")
    }

    /// 가족이 같은 목욕을 먼저 적었다(시작 20초 차이) — 묻는 동안 내 타이머는 계속 돈다.
    /// 견주는 시각은 「지금」이 아니라 저장될 시작 시각이다.
    func testDuplicate_cancelKeepsTimer() async {
        let mock = MockActivityFirestore()
        let startedAt = Date().addingTimeInterval(-40 * 60)
        RunningTimerStore.start(type: .bath, at: startedAt, owner: mine)
        let vm = ActivityViewModel(firestoreService: mock)
        vm.resumeTimerIfNeeded()
        vm.todayActivities = [Activity(babyId: mine.babyId, type: .bath, startTime: startedAt.addingTimeInterval(20))]

        let asked = await save(.bath, in: vm)
        XCTAssertEqual(asked, .needsConfirm)
        XCTAssertTrue(vm.isTimerRunning, "「취소」하면 이어서 잰다")
        XCTAssertEqual(RunningTimerStore.current()?.type, .bath)
        XCTAssertTrue(mock.saveActivityCalls.isEmpty)
        vm.stopTimer()
    }

    /// 🩸 「저장」이 잇달아 눌리면, 시작을 고쳐 적은 이유식 뒤에 비워진 칸이 빈 이유식으로 한 건 더 저장됐다.
    func testDoubleTap_savesOnce() async {
        let mock = MockActivityFirestore()
        let vm = quietViewModel(mock)
        vm.foodName = "소고기죽"
        vm.form.setStart(Date().addingTimeInterval(-1800))
        guard case .saved = await save(.feedingSolid, in: vm) else { return XCTFail("저장되지 않았다") }
        let second = await save(.feedingSolid, in: vm)
        XCTAssertEqual(second, .blocked)
        XCTAssertNil(vm.errorMessage, "첫 번째가 저장됐다 — 할 말이 없다")
        XCTAssertEqual(mock.saveActivityCalls.map(\.foodName), ["소고기죽"])

        guard case .saved = await save(.feedingSnack, in: vm) else { return XCTFail("다른 기록은 바로 적힌다") }
        guard case .saved = await save(.feedingSolid, in: vm, now: Date().addingTimeInterval(2)) else {
            return XCTFail("잠깐 뒤에 또 누르면 새 기록이다")
        }
    }

    /// 저장할 수 없는 값이면 묻지 않고 까닭부터 — 「저장」을 누르고 나서야 「오류」가 뜨지 않게.
    func testDuplicate_invalidInputShowsTheReasonFirst() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        vm.todayActivities = [Activity(babyId: mine.babyId, type: .feedingPumping)]
        vm.amount = "600"
        let outcome = await save(.feedingPumping, in: vm)
        XCTAssertEqual(outcome, .blocked)
        XCTAssertNotNil(vm.errorMessage)
    }

    func testSaveOutcome_blockedKeepsInput() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        vm.amount = "600"
        let outcome = await save(.feedingBottle, in: vm)
        XCTAssertEqual(outcome, .blocked)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertEqual(vm.amount, "600", "고쳐서 다시 누를 수 있게")
        XCTAssertTrue(mock.saveActivityCalls.isEmpty)
    }

    // MARK: - 고른 날 — 창을 닫을 때까지 그대로 간다 (점검표 165 · 177)

    /// 이틀 전 — 시험이 도는 날이 언제든 지난 날이다.
    private var pastDay: Date { Calendar.current.startOfDay(for: Date()).adding(days: -2) }

    private func at(_ hour: Int, _ minute: Int = 0, on day: Date) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    /// 배지 쪽이 답하지 않는 뷰모델 — 기저귀 · 잠을 저장해도 실제 서버를 부르지 않는다.
    private func quietViewModel(_ mock: MockActivityFirestore = MockActivityFirestore()) -> ActivityViewModel {
        let store = MockBadgeFirestore()
        store.neverAnswers = true
        return ActivityViewModel(firestoreService: mock, badges: BadgeAwarder(
            makeEvaluator: { BadgeEvaluator(firestoreService: store) }, celebrate: { _ in }
        ))
    }

    private func setTimes(_ vm: ActivityViewModel, from start: Date, to end: Date?) {
        vm.manualStartTime = start
        vm.manualEndTime = end
        vm.isTimeAdjusted = true
    }

    /// 🩸 12월 18일로 열고 기저귀 탭으로 옮기면 시각이 「지금」이 되어 오늘로 저장됐다.
    func testRecordingDay_survivesTabChange() async {
        let vm = quietViewModel()
        vm.resetForm(day: pastDay)
        XCTAssertFalse(vm.isTimeAdjusted, "연 것만으로는 고친 것이 아니다 — 닫을 때 묻지 않는다")
        XCTAssertEqual(vm.manualStartTime, at(12, on: pastDay))

        vm.moveTab(from: .feeding, to: .diaper)
        guard case .saved(let diaper) = await save(.diaperWet, in: vm) else { return XCTFail("기저귀가 저장되지 않았다") }
        XCTAssertEqual(diaper.startTime, at(12, on: pastDay))

        // 이어서 잠 — 한 건을 저장한 뒤에도 그날이다
        XCTAssertEqual(vm.manualStartTime, at(12, on: pastDay))
        setTimes(vm, from: at(22, on: pastDay), to: at(22, 40, on: pastDay))
        guard case .saved(let sleep) = await save(.sleep, in: vm) else { return XCTFail("잠이 저장되지 않았다") }
        XCTAssertEqual(sleep.startTime, at(22, on: pastDay))
        XCTAssertEqual(sleep.duration, 40 * 60)
        XCTAssertEqual(vm.recordingDay, pastDay)

        vm.resetForm()     // 창을 닫았다
        XCTAssertNil(vm.recordingDay)
        XCTAssertLessThan(abs(vm.manualStartTime.timeIntervalSinceNow), 5, "오늘은 지금부터")
    }

    /// 지난 날을 적는 창은 지금 도는 타이머와 상관이 없다 — 재는 중인 모유를 끝내거나 방향을 바꾸지 않는다.
    func testRecordingDay_leavesRunningTimerAlone() async {
        let startedAt = Date().addingTimeInterval(-20 * 60)
        RunningTimerStore.start(type: .feedingBreast, at: startedAt, owner: mine, side: .left)
        let vm = quietViewModel()
        vm.resumeTimerIfNeeded()
        vm.resetForm(day: pastDay)
        vm.prepareBreastSide(babyId: mine.babyId)
        XCTAssertEqual(vm.formStartTime(for: .feedingBreast, babyId: mine.babyId), at(12, on: pastDay), "보이는 시작도 그날")
        vm.chooseBreastSide(.right, babyId: mine.babyId)

        guard case .saved(let saved) = await save(.feedingBreast, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(saved.startTime, at(12, on: pastDay))
        XCTAssertNil(saved.duration, "지금 도는 타이머의 시간을 가져오지 않는다")
        XCTAssertEqual(saved.side, .right)
        XCTAssertEqual(vm.runningTimer?.type, .feedingBreast, "타이머는 계속 돈다")
        XCTAssertEqual(vm.runningTimer?.side, .left)
        vm.stopTimer()
    }

    /// 그날 밤잠 — 다음 날 아침에 깬 것까지 적는다.
    func testRecordingDay_overnightSleep() async {
        let vm = quietViewModel()
        vm.resetForm(day: pastDay)
        let nextDay = pastDay.adding(days: 1)
        setTimes(vm, from: at(22, on: pastDay), to: at(6, on: nextDay))
        guard case .saved(let sleep) = await save(.sleep, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(ActivityDayAttribution.totalClippedDuration([sleep], on: pastDay), 2 * 3600)
        XCTAssertEqual(ActivityDayAttribution.totalClippedDuration([sleep], on: nextDay), 6 * 3600)
    }

    /// 🩸 지난 날 기록이 저장하자마자 홈 「오늘의 기록」 맨 위에 끼어 있었다.
    func testRecordingDay_staysOutOfTodaysList() async {
        let mock = MockActivityFirestore()
        let vm = quietViewModel(mock)
        vm.resetForm(day: pastDay)
        guard case .saved(let saved) = await save(.diaperWet, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(vm.todayActivities, [], "오늘 목록에 끼지 않는다")
        XCTAssertEqual(vm.recentWeekActivities.map(\.id), [saved.id], "지난 7일에는 있다 — 「마지막 기저귀」가 이것을 본다")
        XCTAssertEqual(vm.lastDiaper?.id, saved.id)

        let again = await save(.diaperWet, in: vm, now: Date().addingTimeInterval(2))
        XCTAssertEqual(again, .needsConfirm, "같은 날 같은 시각은 지난 날에도 묻는다")
        XCTAssertEqual(mock.saveActivityCalls.count, 1)
    }

    /// 어제 잠들어 오늘 깬 잠은 오늘 목록에도 있다(불러왔을 때와 같은 모습).
    func testRecordingDay_sleepEndingTodayIsInToday() async {
        let vm = quietViewModel()
        let today = Calendar.current.startOfDay(for: Date())
        vm.resetForm(day: today.adding(days: -1))
        setTimes(vm, from: at(22, on: today.adding(days: -1)), to: today.addingTimeInterval(1))
        guard case .saved(let saved) = await save(.sleep, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(vm.todayActivities.map(\.id), [saved.id])
    }

    /// 🩸 앞날로 적힌 기록을 열면 끝 시각 고르기의 범위가 뒤집혀 앱이 꺼졌다.
    func testEndRange_neverInverted() {
        let now = Date()
        let tomorrow = now.addingTimeInterval(86_400)
        XCTAssertEqual(RecordForm.endRange(from: tomorrow, now: now), tomorrow...tomorrow)
        XCTAssertEqual(RecordForm.endRange(from: now.addingTimeInterval(-60), now: now), now.addingTimeInterval(-60)...now)
    }

    /// 지난 날에 끝 시각을 켜면 그 시작에서 출발한다 — 「지금」으로 채우면 며칠짜리 기록이 된다.
    func testDefaultEnd_onPastDayStartsAtTheStart() {
        let now = Date()
        XCTAssertEqual(RecordForm(day: pastDay, now: now).defaultEnd(now: now), at(12, on: pastDay))
        var today = RecordForm(now: now)
        today.startTime = now.addingTimeInterval(-600)
        XCTAssertEqual(today.defaultEnd(now: now), now)
    }

    /// 창을 닫은 때의 시각이 다음에 열 때까지 남아 「시작 세 시간 전」으로 열렸다.
    func testRefreshBaseTime_onlyWhenUntouched() {
        let vm = quietViewModel()
        let now = Date()
        vm.form = RecordForm(now: now.addingTimeInterval(-3 * 3600))
        vm.refreshBaseTime(now: now)
        XCTAssertEqual(vm.manualStartTime, now)

        setTimes(vm, from: now.addingTimeInterval(-1800), to: nil)
        vm.refreshBaseTime(now: now.addingTimeInterval(60))
        XCTAssertEqual(vm.manualStartTime, now.addingTimeInterval(-1800), "고친 시각은 그대로")

        vm.resetForm(day: pastDay)
        vm.refreshBaseTime(now: now)
        XCTAssertEqual(vm.manualStartTime, at(12, on: pastDay), "지난 날은 그날 정오 그대로")
    }

    func testRecordingDayText() {
        let vm = quietViewModel()
        XCTAssertNil(vm.recordingDayText)
        vm.resetForm(day: Date())
        XCTAssertNil(vm.recordingDayText, "오늘을 골라 열면 따로 말하지 않는다")
        vm.resetForm(day: pastDay)
        let day = Calendar.current.dateComponents([.month, .day], from: pastDay)
        XCTAssertEqual(vm.recordingDayText, "\(day.month ?? 0)월 \(day.day ?? 0)일에 적는 중")
    }

    func testDayPolicy_future() {
        let now = at(12, on: Date())
        XCTAssertTrue(DayPolicy.isFuture(now.addingTimeInterval(86_400), now: now))
        XCTAssertFalse(DayPolicy.isFuture(at(23, 59, on: now), now: now), "오늘 밤은 오늘이다")
        XCTAssertFalse(DayPolicy.isFuture(pastDay, now: now))
    }

    // MARK: - 잠 — 잠든 시각과 깬 시각 (점검표 168)

    /// 🩸 타이머 없이 적은 잠은 끝 없이 저장돼 그날 수면이 0분이었다.
    func testSleepForm_needsWakeTime() async {
        let mock = MockActivityFirestore()
        let vm = quietViewModel(mock)
        vm.resetForm()
        XCTAssertTrue(vm.needsWakeTime(babyId: mine.babyId), "열기만 했다 — 잔 시간이 0분")
        let tooEarly = await save(.sleep, in: vm)
        XCTAssertEqual(tooEarly, .blocked)
        XCTAssertEqual(vm.errorMessage, RecordValidationError.needsWakeTime.message)
        XCTAssertTrue(mock.saveActivityCalls.isEmpty)

        // 잠든 시각만 앞당기면 깬 시각은 창을 연 때 — 보이는 그대로 저장된다
        let opened = vm.form.baseTime
        vm.form.setStart(opened.addingTimeInterval(-90 * 60))
        XCTAssertEqual(vm.formEndTime(for: .sleep, babyId: mine.babyId), opened)
        XCTAssertFalse(vm.needsWakeTime(babyId: mine.babyId))
        guard case .saved(let sleep) = await save(.sleep, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(sleep.startTime, opened.addingTimeInterval(-90 * 60))
        XCTAssertEqual(sleep.endTime, opened, "보이던 깬 시각 = 저장된 깬 시각")
        XCTAssertEqual(sleep.duration, 90 * 60)
    }

    /// 지난 날은 깬 시각을 지어내지 않는다 — 정오로 채우면 9시에 잠든 아기가 세 시간 잔 것이 된다.
    func testSleepForm_onPastDay_waitsForBothTimes() async {
        let vm = quietViewModel()
        vm.resetForm(day: pastDay)
        vm.form.setStart(at(9, on: pastDay))
        XCTAssertTrue(vm.needsWakeTime(babyId: mine.babyId))
        XCTAssertEqual(vm.formEndTime(for: .sleep, babyId: mine.babyId), at(9, on: pastDay))

        vm.form.setStart(at(21, on: pastDay))
        vm.form.setEnd(at(22, 30, on: pastDay))
        XCTAssertFalse(vm.needsWakeTime(babyId: mine.babyId))
        guard case .saved(let sleep) = await save(.sleep, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(sleep.duration, 90 * 60)
        XCTAssertEqual(ActivityDayAttribution.totalClippedDuration([sleep], on: pastDay), 90 * 60)
    }

    /// 🩸 「깬 시각을 넣어 주세요」를 눌러 깬 시각부터 넣으면, 보이던 잠든 시각(지금)보다 앞으로 못 가 넣은 시각이 버려졌다.
    func testSleepForm_wakeTimeFirst() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.sleep, in: vm)
        let now = Date()
        func at(_ minutesAgo: Double) -> Date { now.addingTimeInterval(-minutesAgo * 60) }
        func setWakeTime(_ minutesAgo: Double) { vm.setFormEnd(at(minutesAgo), for: .sleep, babyId: mine.babyId, now: now) }

        XCTAssertEqual(vm.missingSleepTime(babyId: mine.babyId), "깬 시각을 넣어 주세요")
        XCTAssertTrue(vm.formEndRange(for: .sleep, babyId: mine.babyId, now: now).contains(at(30)), "고를 수 있다")
        setWakeTime(60)   // 시각 고르기는 시와 분을 따로 돌린다 — 지나가는 값이 남지 않는다
        setWakeTime(30)
        XCTAssertEqual(vm.formEndTime(for: .sleep, babyId: mine.babyId), at(30))
        XCTAssertEqual(vm.formStartTime(for: .sleep, babyId: mine.babyId), at(30), "안 넣은 잠든 시각은 지어내지 않는다")
        XCTAssertEqual(vm.missingSleepTime(babyId: mine.babyId), "잠든 시각을 넣어 주세요")

        vm.form.setStart(at(120), now: now)
        XCTAssertNil(vm.missingSleepTime(babyId: mine.babyId))
        XCTAssertFalse(vm.formEndRange(for: .sleep, babyId: mine.babyId, now: now).contains(at(130)), "넣은 잠든 시각보다 앞은 아니다")
        guard case .saved(let sleep) = await save(.sleep, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(sleep.startTime, at(120))
        XCTAssertEqual(sleep.endTime, at(30))
    }

    /// 지난 날은 정오부터 보인다 — 깬 시각만 넣고 저장하면 정오부터 잔 것이 됐다.
    func testSleepForm_onPastDay_noonIsNotTheStart() {
        let vm = quietViewModel()
        vm.resetForm(day: pastDay)
        open(.sleep, in: vm)
        vm.setFormEnd(at(22, 30, on: pastDay), for: .sleep, babyId: mine.babyId)
        XCTAssertEqual(vm.missingSleepTime(babyId: mine.babyId), "잠든 시각을 넣어 주세요")
        vm.form.setStart(at(21, on: pastDay))
        XCTAssertNil(vm.missingSleepTime(babyId: mine.babyId))
        XCTAssertEqual(vm.formEndTime(for: .sleep, babyId: mine.babyId), at(22, 30, on: pastDay))
    }

    /// 수유도 같다 — 끝만 22:30 으로 넣으면 정오부터 10시간 반 먹인 것이 됐다.
    func testTypedEnd_onPastDay_noonIsNotTheStart() {
        var form = RecordForm(day: pastDay)
        form.setEnd(at(22, 30, on: pastDay))
        XCTAssertEqual(form.startTime, at(22, 30, on: pastDay))
        form.setStart(at(22, 10, on: pastDay))
        form.setEnd(at(22, 40, on: pastDay))
        XCTAssertEqual(form.startTime, at(22, 10, on: pastDay), "넣은 시작은 움직이지 않는다")
        XCTAssertEqual(form.endTime, at(22, 40, on: pastDay))
    }

    /// 잠이 아니면 보이던 시작에 시작한 것으로 본다 — 끝을 그보다 앞으로 옮길 때만 시작이 따라간다.
    func testTypedEnd_keepsTheShownStart() {
        let now = Date()
        var form = RecordForm(now: now.addingTimeInterval(-600))
        form.setEnd(now.addingTimeInterval(-120), now: now)
        XCTAssertEqual(form.startTime, now.addingTimeInterval(-600))
        form.setEnd(now.addingTimeInterval(-3600), now: now)
        XCTAssertEqual(form.startTime, now.addingTimeInterval(-3600))
        form.removeEnd()
        form.setEnd(now.addingTimeInterval(-1800), now: now)
        XCTAssertEqual(form.startTime, now.addingTimeInterval(-3600), "끝을 껐다 다시 넣으면 남아 있던 시작부터다")
        form.setStart(now.addingTimeInterval(-5400), now: now)
        form.setEnd(now.addingTimeInterval(-7200), now: now)
        XCTAssertEqual(form.startTime, now.addingTimeInterval(-5400), "넣은 시작은 움직이지 않는다")
        XCTAssertEqual(form.endTime, now.addingTimeInterval(-5400))
    }

    /// 깬 시각 「1시간 전」, 잠든 시각 「2시간 전」을 30초 사이로 눌러도 1시간이다(59분으로 보이고 저장됐다).
    func testQuickTimes_areWholeMinutes() throws {
        let pressed = try XCTUnwrap(Calendar.current.date(bySettingHour: 10, minute: 2, second: 5, of: Date().adding(days: -1)))
        var form = RecordForm(now: pressed)
        form.setEnd(RecordForm.quickTime(minutesAgo: 60, now: pressed), isSleep: true, now: pressed)
        let later = pressed.addingTimeInterval(30)
        form.setStart(RecordForm.quickTime(minutesAgo: 120, now: later), now: later)
        XCTAssertEqual(form.endTime?.timeIntervalSince(form.startTime), 3_600)
        XCTAssertEqual(form.startTime, pressed.addingTimeInterval(-7_205), "화면에 보이는 8시 2분 그대로")
    }

    /// 재는 중에 끝을 넣으면 타이머의 시작부터다.
    func testTypedEnd_whileTiming_startsAtTheTimer() {
        let vm = viewModelTiming(.sleep, minutes: 40)
        open(.sleep, in: vm)
        let start = vm.formStartTime(for: .sleep, babyId: mine.babyId)
        XCTAssertFalse(vm.formEndRange(for: .sleep, babyId: mine.babyId).contains(start.addingTimeInterval(-60)))
        vm.setFormEnd(Date().addingTimeInterval(-300), for: .sleep, babyId: mine.babyId)
        XCTAssertEqual(vm.formStartTime(for: .sleep, babyId: mine.babyId), start)
        XCTAssertNil(vm.missingSleepTime(babyId: mine.babyId))
        vm.stopTimer()
    }

    /// 재는 중이면 지금까지와 같다 — 「저장」이 타이머를 멈추고 지금을 깬 시각으로 적는다.
    func testSleepForm_runningTimerAsksNothing() {
        RunningTimerStore.start(type: .sleep, at: Date().addingTimeInterval(-40 * 60), owner: mine, side: nil)
        let vm = quietViewModel()
        vm.resumeTimerIfNeeded()
        vm.resetForm()
        XCTAssertFalse(vm.needsWakeTime(babyId: mine.babyId))
        XCTAssertNil(vm.formEndTime(for: .sleep, babyId: mine.babyId), "끝은 저장할 때 정해진다")
        XCTAssertTrue(vm.needsWakeTime(babyId: "baby-b"), "쌍둥이 — 다른 아기의 타이머는 이 창과 상관없다")
        vm.stopTimer()
    }

    /// 잠이 아닌 기록은 끝을 넣었을 때만 끝이 있다.
    func testFormEndTime_onlySleepFillsItself() {
        let vm = quietViewModel()
        vm.resetForm()
        vm.form.setStart(Date().addingTimeInterval(-1800))
        XCTAssertNil(vm.formEndTime(for: .feedingBreast, babyId: mine.babyId))
        XCTAssertNil(vm.formEndTime(for: .bath, babyId: mine.babyId))
    }

    /// 🩸 끝을 넣은 뒤 시작을 그보다 뒤로 옮기면 끝이 시작보다 앞선 기록이 저장됐다.
    func testRecordForm_startNeverPassesTheEnd() {
        let now = Date()
        var form = RecordForm(now: now)
        form.setStart(now.addingTimeInterval(-1800), now: now)
        form.setEnd(now.addingTimeInterval(-600), now: now)
        form.setStart(now.addingTimeInterval(-300), now: now)
        XCTAssertEqual(form.endTime, now.addingTimeInterval(-300))
        form.setStart(now.addingTimeInterval(3600), now: now)
        XCTAssertEqual(form.startTime, now, "앞날로는 못 간다")
    }

    /// 끝 없이 적힌 옛 잠은 하루가 지나면 자는 중이 아니다.
    func testOldOpenSleep_isNotSleeping() {
        let now = Date()
        func sleep(hoursAgo: Double, end: Date? = nil) -> Activity {
            var activity = Activity(babyId: mine.babyId, type: .sleep)
            activity.startTime = now.addingTimeInterval(-hoursAgo * 3600)
            activity.endTime = end
            return activity
        }
        XCTAssertTrue(sleep(hoursAgo: 2).isOngoingSleep(at: now))
        XCTAssertFalse(sleep(hoursAgo: 25).isOngoingSleep(at: now))
        XCTAssertFalse(sleep(hoursAgo: 2, end: now).isOngoingSleep(at: now))
        XCTAssertFalse(Activity(babyId: mine.babyId, type: .diaperWet).isOngoingSleep(at: now))

        // 그 뒤에 또 잤으면 앞의 것은 끝난 잠이다 — 끝 없는 잠 하나가 다음 낮잠 카드를 하루 종일 막았다
        let card = InsightService().makeSleepInsight(
            todayActivities: [sleep(hoursAgo: 5), sleep(hoursAgo: 2, end: now.addingTimeInterval(-3600))],
            recentActivities: [], baby: nil
        )
        XCTAssertNotNil(card)
        XCTAssertNil(InsightService().makeSleepInsight(todayActivities: [sleep(hoursAgo: 1)], recentActivities: [], baby: nil),
                     "정말 자는 중이면 다음 낮잠을 말하지 않는다")
        XCTAssertNil(InsightService().makeSleepInsight(todayActivities: [], recentActivities: [sleep(hoursAgo: 1)], baby: nil),
                     "자정을 넘겨 자는 중")
    }

    // MARK: - 넣은 것이 있으면 묻고 닫는다 (점검표 167)

    /// 🩸 대변 색 · 수면 상태 · 잠든 곳만 넣고 닫으면 묻지 않고 버렸다 — 무엇이든 하나면 묻는다.
    func testHasUnsavedInput_anyFieldCounts() {
        let vm = quietViewModel()
        vm.resetForm()
        XCTAssertFalse(vm.hasUnsavedInput, "열기만 했다")
        let fills: [(String, (ActivityViewModel) -> Void)] = [
            ("수유 방향", { $0.selectedSide = .right }), ("양", { $0.amount = "120" }),
            ("내용물", { $0.selectedFeedingContent = .breastMilk }), ("보관", { $0.selectedPumpStorage = .freezer }),
            ("체온", { $0.temperatureInput = "36.5" }), ("약", { $0.medicationName = "해열제" }),
            ("용량", { $0.medicationDosage = "5ml" }), ("메모", { $0.note = "ㅁ" }), ("음식", { $0.foodName = "쌀미음" }),
            ("먹은 양", { $0.foodAmount = "조금" }), ("반응", { $0.foodReaction = .good }),
            ("대변 색", { $0.stoolColor = .yellow }), ("묽기", { $0.stoolConsistency = .soft }), ("발진", { $0.hasRash = true }),
            ("수면 상태", { $0.sleepQuality = .good }), ("잠든 곳", { $0.sleepMethod = .bed }),
            ("시각", { $0.form.setStart(Date().addingTimeInterval(-600)) })
        ]
        for (name, fill) in fills {
            vm.resetForm()
            fill(vm)
            XCTAssertTrue(vm.hasUnsavedInput, name)
        }
        vm.resetForm(day: pastDay)
        XCTAssertFalse(vm.hasUnsavedInput, "지난 날로 열기만 했다")
    }

    /// 저절로 채워진 값(지난 분유 양 · 지난번 잠든 곳 · 반대쪽 방향)은 넣은 것이 아니다 — 닫을 때마다 묻지 않는다.
    func testHasUnsavedInput_ignoresWhatWasFilledIn() {
        let vm = quietViewModel()
        vm.resetForm()
        vm.form.prefill { $0.amount = "120" }
        vm.form.prefill { $0.sleepMethod = .bed }
        XCTAssertEqual(vm.amount, "120", "칸에는 나온다")
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.amount = "100"
        XCTAssertTrue(vm.hasUnsavedInput)

        vm.resetForm()
        vm.lastFeeding = Activity(babyId: mine.babyId, type: .feedingBreast, side: .left)
        vm.prepareBreastSide(babyId: mine.babyId)
        XCTAssertEqual(vm.selectedSide, .right, "지난 수유의 반대쪽")
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.chooseBreastSide(.left, babyId: mine.babyId)
        XCTAssertTrue(vm.hasUnsavedInput, "사람이 고른 방향")
    }

    /// 두 창(기록하기 · 홈의 빠른 기록)이 같은 규칙으로 채운다. 타일이 정한 내용물이 지난 기록보다 앞선다.
    func testPrefillFeeding_fillsFromTheLastRecord() {
        let vm = quietViewModel()
        var bottle = Activity(babyId: mine.babyId, type: .feedingBottle, amount: 130)
        bottle.feedingContent = .breastMilk
        vm.todayActivities = [bottle]

        vm.resetForm()
        vm.prefillFeeding(.feedingBottle, babyId: mine.babyId)
        XCTAssertEqual(vm.amount, "130")
        XCTAssertEqual(vm.selectedFeedingContent, .breastMilk)
        XCTAssertFalse(vm.hasUnsavedInput)

        vm.resetForm()
        vm.prefillFeeding(.feedingBottle, babyId: mine.babyId, content: .formula)
        XCTAssertEqual(vm.selectedFeedingContent, .formula)

        vm.resetForm()
        vm.prefillFeeding(.feedingPumping, babyId: mine.babyId)
        XCTAssertEqual(vm.selectedSide, .both)
        XCTAssertEqual(vm.amount, "", "분유 양을 유축 양으로 채우지 않는다")
        XCTAssertFalse(vm.hasUnsavedInput)
    }

    /// 먹이는 중에 바꾼 방향은 타이머가 들고 있다 — 창을 닫아도 남으니 묻지 않는다.
    func testHasUnsavedInput_sideHeldByTheTimerIsNotLost() {
        RunningTimerStore.start(type: .feedingBreast, at: Date().addingTimeInterval(-300), owner: mine, side: .left)
        let vm = quietViewModel()
        vm.resumeTimerIfNeeded()
        vm.resetForm()
        vm.prepareBreastSide(babyId: mine.babyId)
        vm.chooseBreastSide(.right, babyId: mine.babyId)
        XCTAssertEqual(vm.selectedSide, .right)
        XCTAssertEqual(vm.runningTimer?.side, .right)
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.stopTimer()
    }

    /// 방향부터 고르고 「시작」을 눌러도 같다.
    func testHasUnsavedInput_sidePickedBeforeStartingIsNotLost() {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingBreast, in: vm)
        vm.chooseBreastSide(.right, babyId: mine.babyId)
        XCTAssertEqual(vm.requestTimerStart(type: .feedingBreast, owner: mine, side: vm.selectedSide), .start)
        XCTAssertEqual(vm.runningTimer?.side, .right)
        XCTAssertEqual(vm.selectedSide, .right)
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.stopTimer()
    }

    /// 🩸 수유에 100ml 을 넣고 기저귀 탭에 다녀오면 말없이 지난 양(120)으로 바뀌어 있었다.
    func testMovingTabs_keepsWhatWasTyped() async {
        let vm = quietViewModel()
        vm.resetForm()
        vm.form.prefill { $0.amount = "120" }
        vm.amount = "100"
        vm.note = "조금 토함"
        let start = Date().addingTimeInterval(-20 * 60)
        vm.form.setStart(start)

        vm.moveTab(from: .feeding, to: .diaper)
        XCTAssertEqual(vm.note, "", "수유 메모가 기저귀에 섞이지 않는다")
        XCTAssertFalse(vm.isTimeAdjusted)
        guard case .saved(let diaper) = await save(.diaperWet, in: vm) else { return XCTFail("기저귀가 저장되지 않았다") }
        XCTAssertNil(diaper.note)
        XCTAssertLessThan(abs(diaper.startTime.timeIntervalSinceNow), 5)
        XCTAssertTrue(vm.hasUnsavedInput, "수유에 넣던 것이 남아 있다")
        XCTAssertEqual(vm.unsavedInputText, "수유 탭에 입력한 내용이 저장되지 않습니다.")
        XCTAssertEqual(vm.afterSave, .stay(left: "수유 탭에 입력한 내용이 남아 있어요"), "닫으면 수유에 넣던 것이 사라진다")

        vm.moveTab(from: .diaper, to: .feeding)
        vm.form.prefill { $0.amount = "120" }   // 수유 칸이 다시 뜨며 지난 양을 채우려 한다
        XCTAssertEqual(vm.amount, "100")
        XCTAssertEqual(vm.note, "조금 토함")
        XCTAssertEqual(vm.manualStartTime, start)
        XCTAssertEqual(vm.unsavedInputText, "입력한 내용이 저장되지 않습니다.")

        vm.resetForm()   // 창을 닫았다
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.moveTab(from: .diaper, to: .feeding)
        XCTAssertEqual(vm.note, "", "닫은 창의 것은 다음 창에 나오지 않는다")
    }

    func testUnsavedInputText_namesEveryTab() {
        let vm = quietViewModel()
        vm.resetForm()
        XCTAssertEqual(vm.unsavedInputText, "입력한 내용이 저장되지 않습니다.")
        vm.note = "ㅁ"
        vm.moveTab(from: .feeding, to: .health)
        vm.temperatureInput = "37.2"
        vm.moveTab(from: .health, to: .sleep)
        XCTAssertEqual(vm.unsavedInputText, "수유, 건강 탭에 입력한 내용이 저장되지 않습니다.")
        vm.sleepQuality = .good
        XCTAssertEqual(vm.unsavedInputText, "수유, 수면, 건강 탭에 입력한 내용이 저장되지 않습니다.", "지금 탭도 함께 말한다")
    }

    // MARK: - 하나 저장하면 창을 닫는다 — 넣던 것이 남았으면 닫지 않는다 (PO 2026-12-21)

    func testAfterSave_closesTheWindow_whenNothingElseIsTyped() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.diaperWet, in: vm)
        guard case .saved = await save(.diaperWet, in: vm) else { return XCTFail("기저귀가 저장되지 않았다") }
        XCTAssertEqual(vm.afterSave, .close)

        vm.note = "ㅁ"   // 저장을 기다리는 사이 새로 넣었다
        XCTAssertEqual(vm.afterSave, .stay(left: "입력한 내용이 남아 있어요"))
    }

    // MARK: - 「정지」로 잰 시간 — 저장하거나 창을 닫을 때까지 그 기록 칸에 남는다 (점검표 167)

    private func viewModelTiming(_ type: Activity.ActivityType, minutes: Double) -> ActivityViewModel {
        RunningTimerStore.start(type: type, at: Date().addingTimeInterval(-minutes * 60), owner: mine)
        let vm = quietViewModel()
        vm.resumeTimerIfNeeded()
        vm.resetForm()
        return vm
    }

    /// 🩸 잠을 「정지」한 뒤 기저귀 탭에 다녀오면 잰 시간이 사라졌다.
    func testMeasuredTime_survivesTabChange() async {
        let vm = viewModelTiming(.sleep, minutes: 40)
        vm.stopTimer()
        XCTAssertEqual(vm.measuredDuration(for: .sleep) ?? 0, 40 * 60, accuracy: 3)
        let start = vm.manualStartTime
        let end = vm.manualEndTime

        vm.moveTab(from: .sleep, to: .diaper)
        guard case .saved(let diaper) = await save(.diaperWet, in: vm) else { return XCTFail("기저귀가 저장되지 않았다") }
        XCTAssertLessThan(abs(diaper.startTime.timeIntervalSinceNow), 5, "잠든 시각이 기저귀에 섞이지 않는다")
        XCTAssertTrue(vm.hasUnsavedInput, "잰 잠이 남아 있다")

        vm.moveTab(from: .diaper, to: .sleep)
        XCTAssertEqual(vm.manualStartTime, start)
        XCTAssertEqual(vm.manualEndTime, end)
        guard case .saved(let sleep) = await save(.sleep, in: vm) else { return XCTFail("잠이 저장되지 않았다") }
        XCTAssertEqual(sleep.duration ?? 0, 40 * 60, accuracy: 3)
        XCTAssertFalse(vm.hasUnsavedInput)
    }

    /// 🩸 모유를 「정지」하고 분유 칸으로 옮기면 모유를 잰 시각이 분유 기록에 들어가고 모유는 사라졌다.
    func testMeasuredTime_staysWithItsRecord() async {
        let vm = viewModelTiming(.feedingBreast, minutes: 12)
        vm.form.show(.feedingBreast)
        vm.stopTimer()

        vm.form.show(.feedingBottle)   // 분유 칸
        XCTAssertFalse(vm.isTimeAdjusted)
        XCTAssertNil(vm.measuredDuration(for: .feedingBottle))
        vm.amount = "40"
        guard case .saved(let bottle) = await save(.feedingBottle, in: vm) else { return XCTFail("분유가 저장되지 않았다") }
        XCTAssertNil(bottle.endTime)
        XCTAssertLessThan(abs(bottle.startTime.timeIntervalSinceNow), 5)
        XCTAssertTrue(vm.hasUnsavedInput, "잰 모유가 남아 있다")

        vm.form.show(.feedingBreast)
        XCTAssertEqual(vm.measuredDuration(for: .feedingBreast) ?? 0, 12 * 60, accuracy: 3)
        guard case .saved(let breast) = await save(.feedingBreast, in: vm) else { return XCTFail("모유가 저장되지 않았다") }
        XCTAssertEqual(breast.duration ?? 0, 12 * 60, accuracy: 3)
        XCTAssertFalse(vm.hasUnsavedInput)
    }

    /// 손으로 맞춘 시각은 칸을 바꿔도 그대로 — 시각부터 맞추고 분유를 고르는 사람도 있다.
    func testTypedTime_staysWhenTheKindChanges() {
        let vm = quietViewModel()
        vm.resetForm()
        let start = Date().addingTimeInterval(-3600)
        vm.form.show(.feedingBreast)
        vm.form.setStart(start)
        vm.form.show(.feedingBottle)
        XCTAssertEqual(vm.manualStartTime, start)
        XCTAssertTrue(vm.isTimeAdjusted)
    }

    /// 🩸 모유를 「정지」하고 분유 시작을 30분 전으로 맞춘 뒤 모유 칸을 보고 오면, 맞춘 시각이 「지금」으로 돌아가 있었다.
    func testTimes_eachKindKeepsItsOwn() {
        let vm = viewModelTiming(.feedingBreast, minutes: 12)
        open(.feedingBreast, in: vm)
        vm.stopTimer()
        open(.feedingBottle, in: vm)
        let start = Date().addingTimeInterval(-1800)
        vm.form.setStart(start)
        for _ in 0..<2 {
            open(.feedingSolid, in: vm)   // 지나가며 본 종류가 시각을 가져가지 않는다
            open(.feedingBreast, in: vm)
            XCTAssertEqual(vm.measuredDuration(for: .feedingBreast) ?? 0, 12 * 60, accuracy: 3)
            open(.feedingBottle, in: vm)
            XCTAssertEqual(vm.manualStartTime, start)
            XCTAssertTrue(vm.isTimeAdjusted)
            XCTAssertNil(vm.measuredDuration(for: .feedingBottle))
        }
    }

    /// 🩸 목욕의 끝을 넣고 체온 칸으로 옮기면, 보이지 않는 끝 시각이 체온 기록에 들어갔다.
    func testTypedEnd_staysOutOfAKindWithoutOne() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.bath, in: vm)
        let start = Date().addingTimeInterval(-1800)
        vm.form.setStart(start)
        vm.form.setEnd(start.addingTimeInterval(600))
        open(.temperature, in: vm)
        vm.temperatureInput = "36.8"
        guard case .saved(let temperature) = await save(.temperature, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertNil(temperature.endTime)
        XCTAssertNil(temperature.duration)
        XCTAssertTrue(vm.hasUnsavedInput, "목욕에 넣던 것이 남아 있다")
        open(.bath, in: vm)
        XCTAssertEqual(vm.manualStartTime, start)
        XCTAssertEqual(vm.manualEndTime, start.addingTimeInterval(600))
    }

    /// 재는 중에 고친 시작은 그 기록의 것이다 — 🩸 분유 칸으로 옮기면 분유에 따라 들어갔다.
    func testEditedStart_staysWithTheRunningKind() {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        open(.feedingBreast, in: vm)
        let start = Date().addingTimeInterval(-15 * 60)
        vm.form.setStart(start)
        open(.feedingBottle, in: vm)
        XCTAssertFalse(vm.isTimeAdjusted)
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.formStartTime(for: .feedingBreast, babyId: mine.babyId), start)
        vm.stopTimer()
    }

    /// 🩸 모유를 재는 중에 유축 시작을 한 시간 전으로 맞추고 모유 칸으로 돌아오면, 10분 잰 모유가 한 시간으로 저장됐다.
    func testTypedStart_staysOutOfTheRunningKind() async {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        open(.feedingBreast, in: vm)
        open(.feedingPumping, in: vm)
        let start = Date().addingTimeInterval(-3600)
        vm.form.setStart(start)
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.formStartTime(for: .feedingBreast, babyId: mine.babyId), vm.runningTimer?.startedAt)
        guard case .saved(let breast) = await save(.feedingBreast, in: vm) else { return XCTFail("모유가 저장되지 않았다") }
        XCTAssertEqual(breast.duration ?? 0, 600, accuracy: 3)
        open(.feedingPumping, in: vm)
        XCTAssertEqual(vm.manualStartTime, start, "유축에 넣은 시작은 유축에 남는다")
    }

    /// 🩸 유축 시작을 맞춰 두고 모유를 켠 뒤 돌아오면, 유축 시작이 「지금」이 되어 있었다.
    func testTypedStart_survivesStartingAnotherKind() {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingPumping, in: vm)
        vm.selectedSide = .both
        let start = Date().addingTimeInterval(-3600)
        vm.form.setStart(start)
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.requestTimerStart(type: .feedingBreast, owner: mine, side: .left), .start)
        XCTAssertEqual(vm.formStartTime(for: .feedingBreast, babyId: mine.babyId), vm.runningTimer?.startedAt)
        open(.feedingPumping, in: vm)
        XCTAssertEqual(vm.manualStartTime, start)
        XCTAssertEqual(vm.selectedSide, .both, "방향도 유축의 것이다")
        vm.stopTimer()
    }

    /// 🩸 시작과 끝을 넣은 분유를 두고 모유와 간식을 보고 오면, 넣은 시각이 모유에 가 있고 분유는 「지금」이었다.
    func testTypedTimes_goBackToWhereTheyWereTyped() {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingBottle, in: vm)
        let start = Date().addingTimeInterval(-3600)
        vm.form.setStart(start)
        vm.form.setEnd(start.addingTimeInterval(900))
        for kind in [Activity.ActivityType.feedingBreast, .feedingSnack, .feedingBottle] { open(kind, in: vm) }
        XCTAssertEqual(vm.manualStartTime, start)
        XCTAssertEqual(vm.manualEndTime, start.addingTimeInterval(900))
    }

    // MARK: - 값을 넣은 기록 — 같은 탭의 다른 종류를 저장해도 제 종류에 남는다

    /// 🩸 체온 38.5 를 넣고 투약을 저장하면, 저장 안 된 체온이 말없이 지워지고 닫을 때도 묻지 않았다.
    func testTypedValue_survivesSavingAnotherKind() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.temperature, in: vm)
        vm.temperatureInput = "38.5"
        let start = Date().addingTimeInterval(-1800)
        vm.form.setStart(start)
        open(.medication, in: vm)
        XCTAssertFalse(vm.isTimeAdjusted, "체온을 잰 시각이지 약 먹은 시각이 아니다")
        vm.medicationName = "해열제"
        guard case .saved(let medication) = await save(.medication, in: vm) else { return XCTFail("투약이 저장되지 않았다") }
        XCTAssertLessThan(abs(medication.startTime.timeIntervalSinceNow), 5)
        XCTAssertTrue(vm.hasUnsavedInput)
        XCTAssertEqual(vm.unsavedInputText, "체온에 입력한 내용이 저장되지 않습니다.", "방금 저장한 투약이 안 된 것으로 읽히지 않게")
        XCTAssertEqual(vm.afterSave, .stay(left: "체온에 입력한 내용이 남아 있어요"), "닫으면 체온이 사라진다")

        open(.temperature, in: vm)
        guard case .saved(let temperature) = await save(.temperature, in: vm) else { return XCTFail("체온이 저장되지 않았다") }
        XCTAssertEqual(temperature.temperature, 38.5)
        XCTAssertEqual(temperature.startTime, start)
        XCTAssertFalse(vm.hasUnsavedInput)
        XCTAssertEqual(vm.afterSave, .close, "넣던 것을 다 저장했다")
    }

    /// 체온과 약을 둘 다 적어 두고 번갈아 봐도 서로의 자리를 덮지 않는다.
    func testTwoEntries_stayApartWhileBrowsing() {
        let vm = quietViewModel()
        vm.resetForm()
        open(.temperature, in: vm)
        vm.temperatureInput = "38.5"
        open(.medication, in: vm)
        vm.medicationName = "해열제"
        for kind in [Activity.ActivityType.temperature, .bath, .medication] { open(kind, in: vm) }
        XCTAssertEqual(vm.medicationName, "해열제")
        open(.temperature, in: vm)
        XCTAssertEqual(vm.temperatureInput, "38.5")
    }

    /// 🩸 재는 모유에 적은 메모가, 이어서 「저장하고 시작」한 분유에 들어가고 모유에는 없었다.
    func testNote_staysWithTheRunningKind() throws {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        open(.feedingBreast, in: vm)
        vm.note = "왼쪽만 먹음"
        open(.feedingBottle, in: vm)
        XCTAssertEqual(vm.note, "")
        let breast = try XCTUnwrap(switchTimer(to: .feedingBottle, in: vm))
        XCTAssertEqual(breast.note, "왼쪽만 먹음")
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.stopTimer()
    }

    /// 분유에서 적은 메모를 들고 와 모유를 재기 시작했다 — 이제 모유의 메모다.
    func testFollowedNote_belongsToTheKindBeingTimed() {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingBottle, in: vm)
        vm.note = "새벽"
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.requestTimerStart(type: .feedingBreast, owner: mine, side: .left), .start)
        open(.feedingBottle, in: vm)
        XCTAssertEqual(vm.note, "")
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.note, "새벽")
        vm.stopTimer()
    }

    /// 거꾸로, 다른 종류에 적던 메모는 재는 기록에 들어가지 않는다.
    func testNote_staysOutOfTheRunningKind() async {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        open(.feedingSnack, in: vm)
        vm.note = "치즈 반 장"
        open(.feedingBreast, in: vm)
        guard case .saved(let breast) = await save(.feedingBreast, in: vm) else { return XCTFail("모유가 저장되지 않았다") }
        XCTAssertNil(breast.note)
        open(.feedingSnack, in: vm)
        XCTAssertEqual(vm.note, "치즈 반 장")
    }

    /// 같은 칸을 쓰는 종류끼리는 바꿔 고른 것이다 — 양이 따라가고, 저장하면 남는 것이 없다. 메모만 적은 것도 따라간다.
    func testTypedAmount_followsToAKindWithTheSameField() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingBreast, in: vm)
        vm.note = "새벽"
        open(.feedingBottle, in: vm)
        vm.amount = "80"
        open(.feedingPumping, in: vm)
        XCTAssertEqual(vm.amount, "80")
        guard case .saved(let pumped) = await save(.feedingPumping, in: vm) else { return XCTFail("유축이 저장되지 않았다") }
        XCTAssertEqual(pumped.amount, 80)
        XCTAssertEqual(pumped.note, "새벽")
        XCTAssertFalse(vm.hasUnsavedInput)
    }

    /// 🩸 이유식에 양과 「알레르기」를 적다 간식을 고르면, 간식 화면에 안 보이는 「50g」이 간식으로 저장되고 반응은 말없이 빠졌다.
    /// 이유식과 간식은 고르는 것이 달라(만든 이유식 · 먹은 몫 / 간식 이름 · 양) 이름도 따라가지 않는다(2026-12-21).
    func testFoodDetails_stayWithTheirKind() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingSolid, in: vm)
        vm.foodName = "땅콩죽"
        open(.feedingSnack, in: vm)
        XCTAssertEqual(vm.foodName, "", "이유식에 적은 이름은 간식으로 따라가지 않는다")
        open(.feedingSolid, in: vm)
        XCTAssertEqual(vm.foodName, "땅콩죽")
        vm.foodAmount = "50g"
        vm.foodReaction = .allergy
        open(.feedingSnack, in: vm)
        guard case .saved(let snack) = await save(.feedingSnack, in: vm) else { return XCTFail("간식이 저장되지 않았다") }
        XCTAssertNil(snack.foodAmount)
        XCTAssertEqual(vm.unsavedInputText, "이유식에 입력한 내용이 저장되지 않습니다.")

        open(.feedingSolid, in: vm)
        guard case .saved(let solid) = await save(.feedingSolid, in: vm) else { return XCTFail("이유식이 저장되지 않았다") }
        XCTAssertEqual(solid.foodName, "땅콩죽")
        XCTAssertEqual(solid.foodAmount, "50g")
        XCTAssertEqual(solid.foodReaction, .allergy)
        XCTAssertFalse(vm.hasUnsavedInput)
    }

    /// 따라온 시각에 이 종류의 값을 넣었으면 이제 이 종류의 기록이다 — 다른 종류를 보고 와도 시각까지 그대로다.
    func testFollowedTime_belongsToTheKindThatGotAValue() {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        open(.feedingBottle, in: vm)
        let start = Date().addingTimeInterval(-3600)
        vm.form.setStart(start)
        open(.feedingSolid, in: vm)
        vm.foodName = "소고기죽"
        open(.feedingBreast, in: vm)
        open(.feedingSolid, in: vm)
        XCTAssertEqual(vm.foodName, "소고기죽")
        XCTAssertEqual(vm.manualStartTime, start)
        vm.stopTimer()
    }

    /// 다른 종류에 남은 값이 있어도 — 「저장」이 두 번 눌리면 한 건이고, 이어 적을 모유는 반대편이다.
    func testLeftoverValue_changesNothingForTheOthers() async {
        let mock = MockActivityFirestore()
        let vm = quietViewModel(mock)
        vm.resetForm()
        open(.feedingSolid, in: vm)
        vm.foodName = "소고기죽"
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.selectedSide, .left)
        vm.form.setStart(Date().addingTimeInterval(-1800))
        guard case .saved = await save(.feedingBreast, in: vm) else { return XCTFail("모유가 저장되지 않았다") }
        XCTAssertEqual(vm.selectedSide, .right)
        let second = await save(.feedingBreast, in: vm)
        XCTAssertEqual(second, .blocked)
        XCTAssertEqual(mock.saveActivityCalls.count, 1)
        open(.feedingSolid, in: vm)
        XCTAssertEqual(vm.foodName, "소고기죽")
    }

    // MARK: - 모유 방향 — 다른 기록을 저장하거나 탭을 옮겨도 그 모유의 것이다

    /// 🩸 모유를 「정지」하고 분유를 저장한 뒤 돌아오면 방향이 「왼쪽」으로 바뀌어 그대로 저장됐다.
    func testMeasuredSide_survivesSavingAnotherKind() async {
        let vm = viewModelTiming(.feedingBreast, minutes: 12)
        open(.feedingBreast, in: vm)
        vm.chooseBreastSide(.right, babyId: mine.babyId)
        vm.stopTimer()
        open(.feedingBottle, in: vm)
        vm.amount = "40"
        guard case .saved = await save(.feedingBottle, in: vm) else { return XCTFail("분유가 저장되지 않았다") }
        open(.feedingBreast, in: vm)
        guard case .saved(let breast) = await save(.feedingBreast, in: vm) else { return XCTFail("모유가 저장되지 않았다") }
        XCTAssertEqual(breast.side, .right)
    }

    func testRunningSide_survivesSavingAnotherKind() async {
        let vm = viewModelTiming(.feedingBreast, minutes: 12)
        open(.feedingBreast, in: vm)
        vm.chooseBreastSide(.right, babyId: mine.babyId)
        open(.feedingBottle, in: vm)
        vm.amount = "40"
        guard case .saved = await save(.feedingBottle, in: vm) else { return XCTFail("분유가 저장되지 않았다") }
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.selectedSide, .right)
        guard case .saved(let breast) = await save(.feedingBreast, in: vm) else { return XCTFail("모유가 저장되지 않았다") }
        XCTAssertEqual(breast.side, .right)
    }

    /// 🩸 잰 모유를 두고 기저귀 탭에 다녀오면, 지난 수유의 반대편으로 다시 골라져 있었다.
    func testMeasuredSide_survivesTabChange() {
        let vm = viewModelTiming(.feedingBreast, minutes: 12)
        vm.lastFeeding = Activity(babyId: mine.babyId, type: .feedingBreast, side: .right)
        open(.feedingBreast, in: vm)
        vm.chooseBreastSide(.right, babyId: mine.babyId)
        vm.stopTimer()
        vm.moveTab(from: .feeding, to: .diaper)
        vm.moveTab(from: .diaper, to: .feeding)
        open(.feedingBreast, in: vm)
        vm.prefillFeeding(.feedingBreast, babyId: mine.babyId)
        XCTAssertEqual(vm.selectedSide, .right)
    }

    /// 한쪽을 저장하고 이어 적으면 반대쪽이 골라져 있다.
    func testBreastSide_afterSaving_suggestsTheOther() async {
        let vm = quietViewModel()
        vm.resetForm()
        open(.feedingBreast, in: vm)
        XCTAssertEqual(vm.selectedSide, .left)
        guard case .saved = await save(.feedingBreast, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(vm.selectedSide, .right)
        XCTAssertFalse(vm.hasUnsavedInput)
    }

    // MARK: - 「저장하고 시작」 — 창에 보이던 그대로 저장된다

    private func switchTimer(to type: Activity.ActivityType, owner: TimerOwner? = nil, in vm: ActivityViewModel) -> ActivityDraft? {
        guard case .started(pendingSave: let pending?) = vm.switchRunningTimer(to: type, owner: owner ?? mine) else { return nil }
        return pending.draft
    }

    /// 🩸 잠의 시작을 고쳐 놓고 수유 탭에서 「저장하고 시작」을 누르면, 고치기 전 시각으로 저장되고 잠 탭에는 같은 잠이 또 남았다.
    func testSaveAndStart_savesWhatTheOtherTabShows() throws {
        let vm = viewModelTiming(.sleep, minutes: 40)
        open(.sleep, in: vm)
        let start = Date().addingTimeInterval(-60 * 60)
        vm.form.setStart(start)
        vm.note = "코감기"
        vm.moveTab(from: .sleep, to: .feeding)
        open(.feedingBreast, in: vm)
        guard case .saveRunningFirst(let asked) = vm.requestTimerStart(type: .feedingBreast, owner: mine) else {
            return XCTFail("돌던 잠을 묻는다")
        }
        XCTAssertEqual(asked.startedAt, start, "「1시간 잰 수면」이라고 묻는다")

        let sleep = try XCTUnwrap(switchTimer(to: .feedingBreast, in: vm))
        XCTAssertEqual(sleep.startTime, start)
        XCTAssertEqual(sleep.duration ?? 0, 60 * 60, accuracy: 3)
        XCTAssertNotNil(sleep.endTime)
        XCTAssertEqual(sleep.note, "코감기")
        XCTAssertFalse(vm.hasUnsavedInput, "같은 잠을 또 적게 되지 않는다")
        vm.stopTimer()
    }

    /// 같은 탭의 다른 종류 — 고친 시각만 가져가고, 그 칸에 넣던 양과 메모는 섞지 않는다.
    func testSaveAndStart_leavesTheOtherKindsInput() throws {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        open(.feedingBreast, in: vm)
        vm.chooseBreastSide(.right, babyId: mine.babyId)
        let start = Date().addingTimeInterval(-15 * 60)
        vm.form.setStart(start)
        open(.feedingBottle, in: vm)
        vm.amount = "80"
        vm.note = "새 젖병"
        let breast = try XCTUnwrap(switchTimer(to: .feedingBottle, in: vm))
        XCTAssertEqual(breast.startTime, start)
        XCTAssertEqual(breast.side, .right)
        XCTAssertEqual(breast.note, "")
        XCTAssertEqual(vm.amount, "80")
        XCTAssertEqual(vm.note, "새 젖병")
        open(.feedingBreast, in: vm)
        XCTAssertFalse(vm.isTimeAdjusted, "저장한 모유의 시각은 남지 않는다")
        vm.stopTimer()
    }

    /// 재는 중에 끝까지 고쳐 두었으면 그것도 — 1분이 안 되는 잠이면 묻지 않고 먼저 끝내 달라고 한다.
    /// 🩸 묻고 나서 저장할 수 없다고 판정하면 「저장하고 시작」을 눌러도 아무 일이 없다.
    func testSaveAndStart_asksOnlyWhenItCanSave() {
        let vm = viewModelTiming(.sleep, minutes: 40)
        open(.sleep, in: vm)
        let start = vm.formStartTime(for: .sleep, babyId: mine.babyId)
        vm.setFormEnd(start, for: .sleep, babyId: mine.babyId)
        vm.moveTab(from: .sleep, to: .feeding)
        open(.feedingBreast, in: vm)
        guard case .finishRunningFirst = vm.requestTimerStart(type: .feedingBreast, owner: mine) else {
            return XCTFail("저장할 수 없는 잠을 저장하겠다고 묻는다")
        }
        XCTAssertEqual(vm.runningTimer?.type, .sleep, "타이머는 그대로다")
        vm.stopTimer()
    }

    /// 분유는 그 창에서 저장한다 — 분유 재고를 빼는 일이 거기서만 된다.
    func testSaveAndStart_bottleIsSavedInItsOwnForm() {
        let vm = viewModelTiming(.feedingBottle, minutes: 10)
        open(.feedingBottle, in: vm)
        vm.amount = "80"
        vm.moveTab(from: .feeding, to: .sleep)
        open(.sleep, in: vm)
        guard case .finishRunningFirst = vm.requestTimerStart(type: .sleep, owner: mine) else {
            return XCTFail("분유를 먼저 끝내 달라고 한다")
        }
        guard case .needsForm = vm.switchRunningTimer(to: .sleep, owner: mine) else { return XCTFail("아무것도 바꾸지 않는다") }
        vm.moveTab(from: .sleep, to: .feeding)
        XCTAssertEqual(vm.amount, "80")
        vm.stopTimer()
    }

    /// 쌍둥이 — 둘째 창에 적던 잠은 첫째의 타이머와 상관없다.
    func testSaveAndStart_keepsTheTwinsSleep() throws {
        let vm = viewModelTiming(.sleep, minutes: 40)
        let timer = try XCTUnwrap(vm.runningTimer)
        let twin = TimerOwner(dataUserId: mine.dataUserId, babyId: "baby-b")
        vm.showKind(.sleep, babyId: twin.babyId)
        vm.form.setStart(Date().addingTimeInterval(-3 * 3600))
        vm.moveTab(from: .sleep, to: .feeding)
        vm.showKind(.feedingBreast, babyId: twin.babyId)
        let sleep = try XCTUnwrap(switchTimer(to: .feedingBreast, owner: twin, in: vm))
        XCTAssertEqual(sleep.babyId, mine.babyId)
        XCTAssertEqual(sleep.startTime, timer.startedAt)
        XCTAssertTrue(vm.hasUnsavedInput, "둘째의 잠은 그대로 남아 있다")
        vm.stopTimer()
    }

    /// 🩸 재는 중에 시작을 앞당기고 「정지」하면 끝이 안 적혀, 모유는 걸린 시간 없이 저장됐다.
    func testStopTimer_afterEditingTheStart_keepsBothEnds() async {
        let vm = viewModelTiming(.feedingBreast, minutes: 10)
        let start = Date().addingTimeInterval(-15 * 60)
        vm.form.setStart(start)
        vm.stopTimer()
        XCTAssertEqual(vm.manualStartTime, start, "고친 시작은 그대로")
        guard case .saved(let saved) = await save(.feedingBreast, in: vm) else { return XCTFail("저장되지 않았다") }
        XCTAssertEqual(saved.duration ?? 0, 15 * 60, accuracy: 3)
    }

    /// 창을 닫으면(버리기를 골랐다) 잰 시간도 끝이다 — 다른 아기 창에 나오지 않는다.
    func testMeasuredTime_endsWithTheWindow() {
        let vm = viewModelTiming(.sleep, minutes: 30)
        vm.stopTimer()
        vm.moveTab(from: .sleep, to: .diaper)
        vm.resetForm()
        XCTAssertFalse(vm.hasUnsavedInput)
        vm.moveTab(from: .diaper, to: .sleep)
        vm.form.show(.sleep)
        XCTAssertNil(vm.measuredDuration(for: .sleep))
        XCTAssertFalse(vm.isTimeAdjusted)
    }

    /// 「초기화」는 사람이 고른 버리기다.
    func testMeasuredTime_resetDropsIt() {
        let vm = viewModelTiming(.bath, minutes: 8)
        vm.form.show(.bath)
        vm.stopTimer()
        vm.form.resetTimes()
        XCTAssertNil(vm.measuredDuration(for: .bath))
        vm.form.show(.temperature)
        vm.form.show(.bath)
        XCTAssertNil(vm.measuredDuration(for: .bath))
        XCTAssertFalse(vm.hasUnsavedInput)

        vm.form.setStart(Date().addingTimeInterval(-600))
        vm.form.setEnd(Date())
        XCTAssertNil(vm.measuredDuration(for: .bath), "손으로 맞춘 시각이지 잰 시간이 아니다")
    }
}
