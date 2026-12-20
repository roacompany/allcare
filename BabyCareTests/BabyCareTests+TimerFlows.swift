import XCTest
@testable import BabyCare

/// 타이머 흐름 — 사람이 하는 일로 잰다: 어디서 켰든 배너 ■ 가 저장한다 · 다른 「시작」은 묻는다 · 쌍둥이 · 로그아웃 ·
/// 시리와 맞추기 · 화면이 몰래 끄지 않는다.
///
/// 🩸 2026-11-16 점검(우선순위 1): 기록 창에서 켠 수면·분유·모유·목욕 타이머와 앱을 다시 켠 뒤의 타이머는 배너 ■ 에서
///    저장 없이 꺼졌고, 다른 「시작」은 돌던 잠을 덮어썼고, 탭·칸·아기를 바꾸면 잰 시간을 버렸다.
///
/// `ActivityViewModel` 을 써서 시뮬레이터에서 돈다(CI). 순수 판정은 `BabyCareTests+TimerRules.swift`(맥에서도 돈다).
/// 목욕을 주로 쓰는 까닭: 저장 뒤 배지 판정이 실제 Firestore 를 부르지 않는 종류다(`BadgeEvaluator.eventKind`).
@MainActor
final class TimerFlowTests: XCTestCase {
    private let mine = TimerOwner(dataUserId: "owner-1", babyId: "baby-a")
    /// 공유받은 아기 — 저장 경로(주인 uid)가 내 것과 다르다.
    private let shared = TimerOwner(dataUserId: "owner-2", babyId: "baby-z")

    override func setUp() {
        super.setUp()
        RunningTimerStore.clear()
    }

    override func tearDown() {
        RunningTimerStore.clear()
        super.tearDown()
    }

    /// `minutesAgo` 전에 켠 타이머를 띄운 VM — 앱을 다시 켠 뒤와 같은 길(`resumeTimerIfNeeded`)로 띄운다.
    private func vmWithTimer(_ type: Activity.ActivityType, minutesAgo: Double, owner: TimerOwner?,
                             mock: MockActivityFirestore) -> ActivityViewModel {
        RunningTimerStore.start(type: type, at: Date().addingTimeInterval(-minutesAgo * 60), owner: owner)
        let vm = ActivityViewModel(firestoreService: mock)
        vm.resumeTimerIfNeeded()
        return vm
    }

    // MARK: - 배너 ■ — 어디서 켰든 저장한다

    func test_bannerStop_savesATimerStartedInARecordForm() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        XCTAssertEqual(vm.requestTimerStart(type: .bath, owner: mine), .start)   // 기록 창(목욕)에서 「시작」

        let outcome = await vm.stopAndSaveRunningTimer(currentUserId: "me", fallbackOwner: nil,
                                                       now: Date().addingTimeInterval(12 * 60))
        guard case .saved(let saved) = outcome else { return XCTFail("배너 ■ 가 저장하지 않았다: \(outcome)") }
        XCTAssertEqual(saved.type, .bath)
        XCTAssertEqual(saved.babyId, "baby-a")
        XCTAssertEqual(saved.duration ?? 0, 12 * 60, accuracy: 2)
        XCTAssertEqual(saved.createdBy, "me")
        XCTAssertEqual(mock.saveActivityUserIds, ["owner-1"])
        XCTAssertFalse(vm.isTimerRunning)
        XCTAssertNil(RunningTimerStore.current())
    }

    func test_bannerStop_afterRelaunch_savesToTheBabyItWasStartedFor() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: shared, mock: mock)   // 앱이 꺼졌다 다시 켜졌다

        let outcome = await vm.stopAndSaveRunningTimer(currentUserId: "me", fallbackOwner: mine)
        guard case .saved(let saved) = outcome else { return XCTFail("다시 켠 뒤의 타이머를 저장하지 않았다: \(outcome)") }
        XCTAssertEqual(saved.babyId, "baby-z")
        XCTAssertEqual(mock.saveActivityUserIds, ["owner-2"], "켤 때의 아기(공유 아기 주인 경로)에 — 지금 고른 아기가 아니라")
        XCTAssertEqual(saved.duration ?? 0, 10 * 60, accuracy: 3)
    }

    func test_bannerStop_timerFromOlderBuild_savesToTheCurrentBaby() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: nil, mock: mock)   // 주인을 안 남기던 판이 켠 타이머

        let outcome = await vm.stopAndSaveRunningTimer(currentUserId: "me", fallbackOwner: mine)
        guard case .saved(let saved) = outcome else { return XCTFail("옛 타이머를 저장하지 않았다: \(outcome)") }
        XCTAssertEqual(saved.babyId, "baby-a")
        XCTAssertEqual(mock.saveActivityUserIds, ["owner-1"])
    }

    func test_bannerStop_bottle_keepsRunningAndAsksForTheForm() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.feedingBottle, minutesAgo: 8, owner: mine, mock: mock)

        let outcome = await vm.stopAndSaveRunningTimer(currentUserId: "me", fallbackOwner: nil)
        guard case .needsForm(let running) = outcome else { return XCTFail("분유 양 없이 저장하거나 버렸다: \(outcome)") }
        XCTAssertEqual(running.type, .feedingBottle)
        XCTAssertTrue(vm.isTimerRunning, "창에서 양을 넣을 때까지 타이머는 그대로")
        XCTAssertEqual(RunningTimerStore.current()?.type, .feedingBottle)
        XCTAssertTrue(mock.saveActivityCalls.isEmpty)
        vm.stopTimer()
    }

    // MARK: - 다른 「시작」 — 묻고, 고르면 돌던 것을 저장한 뒤에 켠다

    func test_startWhileAnotherRuns_asksThenSavesTheFirstAndStartsTheSecond() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: mine, mock: mock)

        guard case .saveRunningFirst(let running) = vm.requestTimerStart(type: .sleep, owner: mine) else {
            return XCTFail("묻지 않고 덮어쓰려 했다")
        }
        XCTAssertEqual(running.type, .bath)
        XCTAssertEqual(vm.activeTimerType, .bath, "묻기만 했다 — 아직 아무것도 바꾸지 않았다")

        await vm.saveRunningTimerThenStart(type: .sleep, owner: mine, currentUserId: "me")
        XCTAssertEqual(mock.saveActivityCalls.map(\.type), [.bath], "돌던 목욕이 저장됐다")
        XCTAssertEqual(vm.activeTimerType, .sleep)
        XCTAssertEqual(RunningTimerStore.current()?.owner, mine)
        vm.stopTimer()
    }

    func test_startWhileBottleRuns_neitherStartsNorSaves() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.feedingBottle, minutesAgo: 5, owner: mine, mock: mock)

        guard case .finishRunningFirst = vm.requestTimerStart(type: .sleep, owner: mine) else {
            return XCTFail("양이 없는 분유를 두고 새 타이머를 켜려 했다")
        }
        let outcome = await vm.saveRunningTimerThenStart(type: .sleep, owner: mine, currentUserId: "me")
        guard case .needsForm = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(vm.activeTimerType, .feedingBottle)
        XCTAssertTrue(mock.saveActivityCalls.isEmpty)
        vm.stopTimer()
    }

    /// 먼저 끝내 달라는 까닭은 사실이어야 한다 — 하루를 넘긴 잠과, 시작을 방금으로 고쳐 1분이 안 된 잠은 다르다.
    /// 🩸 방금 든 잠에도 「24시간이 넘어 그대로는 저장되지 않아요」라고 했다.
    func test_finishFirst_tellsTheRealReason() {
        let vm = vmWithTimer(.sleep, minutesAgo: 40, owner: mine, mock: MockActivityFirestore())
        func message(now: Date) -> String? {
            TimerStartPrompt(decision: vm.requestTimerStart(type: .feedingBreast, owner: mine, now: now),
                             newType: .feedingBreast, owner: mine, babies: [])?.message(now: now)
        }
        XCTAssertEqual(message(now: Date().addingTimeInterval(24 * 3600)),
                       "24시간이 넘어 그대로는 저장되지 않아요. 수면 기록에서 시간을 고쳐 먼저 저장해 주세요.")
        vm.showKind(.sleep, babyId: mine.babyId)
        vm.form.setStart(Date().addingTimeInterval(-20))
        XCTAssertEqual(message(now: Date()), "1분이 안 돼 그대로는 저장되지 않아요. 수면 기록에서 시간을 고쳐 먼저 저장해 주세요.")
        vm.stopTimer()
    }

    /// 🩸 2026-11-16 검토: 돌던 것의 저장(배지 쓰기 = 서버 답을 기다림)을 다 기다린 뒤 켜면, 망이 끊긴 때 몇 시간 뒤에야
    /// 켜지며 그사이 켠 타이머를 덮어썼다 — 새 타이머는 저장을 기다리지 않고 바로 켜진다.
    func test_saveAndStart_startsTheNewTimerBeforeTheSaveFinishes() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: mine, mock: mock)

        guard case .started(pendingSave: let pending?) = vm.switchRunningTimer(to: .sleep, owner: mine) else {
            return XCTFail("돌던 목욕을 넘기고 바로 켜야 한다")
        }
        XCTAssertEqual(vm.activeTimerType, .sleep, "저장을 기다리지 않고 켜졌다")
        XCTAssertTrue(mock.saveActivityCalls.isEmpty, "저장은 아직")

        await vm.savePendingTimer(pending, currentUserId: "me")
        XCTAssertEqual(mock.saveActivityCalls.map(\.type), [.bath])
        XCTAssertEqual(vm.activeTimerType, .sleep, "저장이 끝나도 새 타이머는 그대로")
        vm.stopTimer()
    }

    // MARK: - 쌍둥이 — 기록 창은 제 아기 타이머만

    func test_recordForm_onlyTakesItsOwnBabysTimer() {
        let vm = vmWithTimer(.sleep, minutesAgo: 30, owner: mine, mock: MockActivityFirestore())

        let twinDraft = vm.makeDraft(type: .sleep, babyId: "baby-b")
        XCTAssertEqual(twinDraft.duration ?? 0, 0, accuracy: 3, "동생 창이 형의 잠을 가져가 저장하면 안 된다")
        XCTAssertEqual(ActivityDraftBuilder.build(twinDraft), .failure(.needsWakeTime), "동생 잠은 제 시각을 받는다")
        XCTAssertTrue(vm.isTimerRunning)

        let ownDraft = vm.makeDraft(type: .sleep, babyId: "baby-a")
        XCTAssertEqual(ownDraft.duration ?? 0, 30 * 60, accuracy: 3)
        XCTAssertFalse(vm.isTimerRunning)
    }

    /// 탭을 옮겼다 오거나 배너로 다시 열면 입력 칸이 비워진다 — 그래도 보이는 시작은 타이머 시작이고,
    /// 끝 시각을 넣으면 그 시작에서 잰다(전엔 창을 연 시각이 시작이 돼 「0분 잤다」로 저장될 수 있었다).
    func test_recordForm_addingAnEndTimeMeasuresFromTheTimersStart() {
        let vm = vmWithTimer(.sleep, minutesAgo: 30, owner: mine, mock: MockActivityFirestore())
        vm.resetForm()
        XCTAssertEqual(vm.formStartTime(for: .sleep, babyId: "baby-a").timeIntervalSinceNow, -30 * 60, accuracy: 3)

        vm.pinFormStart(for: .sleep, babyId: "baby-a")   // 시간 칸에서 「종료 시간」을 켠다
        vm.manualEndTime = Date()
        vm.isTimeAdjusted = true
        let draft = vm.makeDraft(type: .sleep, babyId: "baby-a")
        XCTAssertEqual(draft.duration ?? 0, 30 * 60, accuracy: 3)
        XCTAssertEqual(draft.startTime.timeIntervalSinceNow, -30 * 60, accuracy: 3)
    }

    func test_bannerStop_otherBabysRecordStaysOutOfThisBabysToday() async {
        let mock = MockActivityFirestore()
        let older = TimerOwner(dataUserId: "owner-1", babyId: "baby-b")
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: older, mock: mock)
        // 홈은 지금 동생 것을 보여 준다
        await vm.loadTodayActivities(userId: "owner-1", baby: Baby(id: "baby-a", name: "동생", birthDate: Date(), gender: .male)).value

        let outcome = await vm.stopAndSaveRunningTimer(currentUserId: "me", fallbackOwner: mine)
        guard case .saved(let saved) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(saved.babyId, "baby-b")
        XCTAssertEqual(mock.saveActivityCalls.count, 1, "형에게는 저장된다")
        XCTAssertFalse(vm.todayActivities.contains { $0.id == saved.id }, "동생 홈 오늘의 기록·합계에는 안 들어간다")
    }

    // MARK: - 모유 방향 — 창에서 고른 방향이 띠 ■ 저장까지

    func test_breastTimer_keepsTheSideChosenInTheFormAfterTheFormCloses() {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore())
        vm.selectedSide = .right
        XCTAssertEqual(vm.requestTimerStart(type: .feedingBreast, owner: mine, side: vm.selectedSide), .start)
        vm.chooseBreastSide(.left, babyId: "baby-a")   // 먹이는 중에 방향을 바꿨다
        vm.resetForm()                                 // 창을 닫았다(입력 칸은 비워진다)

        XCTAssertEqual(RunningTimerStore.current()?.side, .left, "앱이 다시 켜져도 남는다")
        vm.prepareBreastSide(babyId: "baby-a")         // 띠를 눌러 다시 열면
        XCTAssertEqual(vm.selectedSide, .left, "반대편 제안 대신 고른 방향이 보인다")
        guard let running = vm.runningTimer else { return XCTFail("타이머가 돌아야 한다") }
        XCTAssertEqual(TimerRules.outsideDraft(for: running, babyId: "baby-a", now: Date()).side, .left, "■ 로 저장해도 왼쪽 그대로")
        vm.stopTimer()
    }

    // MARK: - 아기 지우기

    func test_deletingABaby_endsOnlyThatBabysTimer() {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: mine, mock: mock)
        vm.discardRunningTimer(ofBaby: "baby-b")
        XCTAssertTrue(vm.isTimerRunning, "다른 아기를 지웠다 — 이 타이머는 그대로")
        vm.discardRunningTimer(ofBaby: "baby-a")
        XCTAssertFalse(vm.isTimerRunning)
        XCTAssertNil(RunningTimerStore.current())
        XCTAssertTrue(mock.saveActivityCalls.isEmpty, "지운 아기 경로에 쓰지 않는다(계정을 지워도 못 지우는 찌꺼기)")
    }

    // MARK: - 기록 창 저장 — 저장 안 되는 값이면 타이머를 멈추지 않는다

    func test_formSave_invalidAmount_keepsTheTimerRunning() {
        let vm = vmWithTimer(.feedingBottle, minutesAgo: 8, owner: mine, mock: MockActivityFirestore())
        vm.amount = "600"
        _ = vm.makeDraft(type: .feedingBottle, babyId: "baby-a")
        XCTAssertTrue(vm.isTimerRunning, "「수유량을 올바르게」 뒤에도 타이머는 그대로 — 양을 고쳐 다시 저장")

        vm.amount = "150"
        let draft = vm.makeDraft(type: .feedingBottle, babyId: "baby-a")
        XCTAssertFalse(vm.isTimerRunning)
        XCTAssertEqual(draft.duration ?? 0, 8 * 60, accuracy: 3)
    }

    // MARK: - 로그아웃 · 시리와 맞추기

    func test_signOut_endsTheTimerWithoutSavingIt() {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.bath, minutesAgo: 10, owner: mine, mock: mock)
        vm.reset()   // AppState.resetUserScopedState
        XCTAssertFalse(vm.isTimerRunning)
        XCTAssertNil(RunningTimerStore.current())
        XCTAssertTrue(mock.saveActivityCalls.isEmpty)
    }

    func test_foreground_picksUpTheSleepSiriStarted() {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore())
        RunningTimerStore.start(type: .sleep, at: Date().addingTimeInterval(-300), owner: mine)   // 「잠들었어」
        vm.syncRunningTimerFromStore()
        XCTAssertEqual(vm.runningTimer?.type, .sleep, "앱이 뒤에 있는 동안 시리가 켠 잠이 배너에 떠야 한다")
        XCTAssertEqual(vm.runningTimer?.owner, mine)
        vm.stopTimer()
    }

    func test_foreground_dropsTheSleepSiriAlreadySaved() {
        let vm = vmWithTimer(.sleep, minutesAgo: 50, owner: mine, mock: MockActivityFirestore())
        RunningTimerStore.clear()   // 「깼어」가 저장하고 지웠다
        vm.syncRunningTimerFromStore()
        XCTAssertFalse(vm.isTimerRunning, "띠가 사라져야 한다")
    }

    /// 앱이 앞에 떠 있는 채로 「깼어」가 돌면(단축어 자동화 등) 화면이 다시 활성화되지 않을 수 있다 — ■ 가 또 저장하면 잠이 둘.
    func test_bannerStop_afterSiriSavedWhileAppStayedOpen_doesNotSaveAgain() async {
        let mock = MockActivityFirestore()
        let vm = vmWithTimer(.sleep, minutesAgo: 50, owner: mine, mock: mock)
        RunningTimerStore.clear()
        let outcome = await vm.stopAndSaveRunningTimer(currentUserId: "me", fallbackOwner: mine)
        XCTAssertEqual(outcome, .nothingRunning)
        XCTAssertTrue(mock.saveActivityCalls.isEmpty, "시리가 이미 저장한 잠을 또 저장하지 않는다")
    }

    func test_start_afterSiriStartedSleepWhileAppStayedOpen_asksInsteadOfOverwriting() {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore())
        RunningTimerStore.start(type: .sleep, at: Date().addingTimeInterval(-300), owner: mine)   // 「잠들었어」
        guard case .saveRunningFirst(let running) = vm.requestTimerStart(type: .feedingBreast, owner: mine) else {
            return XCTFail("시리가 켠 잠을 묻지 않고 덮어쓰려 했다")
        }
        XCTAssertEqual(running.type, .sleep)
        XCTAssertEqual(RunningTimerStore.current()?.type, .sleep)
        vm.stopTimer()
    }

    func test_siriWake_savesToTheBabyWhoFellAsleep() {
        let now = Date()
        let running = RunningTimer(type: .sleep, startedAt: now.addingTimeInterval(-3600), owner: shared)
        let selected = SiriRecordContext.ready(ownerUserId: "owner-1", babyId: "baby-a", babyName: "서아")
        guard case .save(let plan) = SiriSleepPlanner.planStop(context: selected, running: running, now: now) else {
            return XCTFail("깼어가 저장하지 않았다")
        }
        XCTAssertEqual(plan.activity.babyId, "baby-z")
        XCTAssertEqual(plan.collectionPath, FirestoreCollections.babyChildPath(
            userId: "owner-2", babyId: "baby-z", collection: FirestoreCollections.activities))
        XCTAssertFalse(plan.dialog.contains("서아"), "지금 고른 아기 이름으로 남의 잠을 말하지 않는다")
    }

    func test_siriSleep_whileTwinSleeps_isBusyNotAlreadySleeping() {
        let twinSleeping = RunningTimer(type: .sleep, startedAt: Date().addingTimeInterval(-600),
                                        owner: TimerOwner(dataUserId: "owner-1", babyId: "baby-b"))
        let selected = SiriRecordContext.ready(ownerUserId: "owner-1", babyId: "baby-a", babyName: "서아")
        guard case .busy = SiriSleepPlanner.planStart(context: selected, running: twinSleeping, now: Date()) else {
            return XCTFail("동생이 자는 걸 「서아가 이미 자고 있다」고 답했다")
        }
    }

    // MARK: - 게이트 — 화면이 몰래 끄지 않는다

    /// 화면이 타이머를 직접 끄지 않는다 — 끄는 곳은 기록 창 타이머의 「정지」(`TimerView`) 하나.
    /// 🩸 2026-11-16: 탭 옮기기 · 칸 옮기기 · 건강 칸 옮기기 · 아기 바꾸기 · 창 닫기가 각자 `stopTimer()` 를 불러 잰 시간을 버렸다.
    /// 켜기는 `requestTimerStart` 만 열려 있다(`startTimer` 는 private — 컴파일러가 막는다).
    func test_screensNeverStopTheTimerBehindTheUsersBack() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let forbidden = ["activityVM.stopTimer(", "vm.stopTimer(", "timerManager.stopTimer("]
        var offenders: [String] = []
        var scanned = 0
        for folder in ["BabyCare/Views", "BabyCare/App"] {
            let dir = repoRoot.appendingPathComponent(folder)
            guard let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else {
                XCTFail("화면 폴더를 못 읽었다: \(dir.path)")
                continue
            }
            for case let url as URL in files where url.pathExtension == "swift" {
                scanned += 1
                guard url.lastPathComponent != "TimerView.swift" else { continue }
                let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: .newlines)
                for (index, line) in lines.enumerated() {
                    let code = line.components(separatedBy: "//").first ?? line
                    if forbidden.contains(where: code.contains) {
                        offenders.append("\(url.lastPathComponent):\(index + 1)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(scanned, 50, "화면 파일을 거의 못 읽었다 — 0건을 「없다」로 읽지 말 것")
        XCTAssertEqual(offenders, [], "화면이 타이머를 직접 끈다 — 끄기는 TimerView 「정지」, 창 밖 저장은 stopAndSaveRunningTimer 로")
    }
}
