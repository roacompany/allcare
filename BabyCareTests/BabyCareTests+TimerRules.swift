import XCTest
@testable import BabyCare

/// 「타이머는 저장되거나, 사람이 버리기를 고를 때만 끝난다」 — 판정(`TimerRules`)과 그것을 기억하는 곳(`RunningTimerStore`).
///
/// 🩸 2026-11-16 점검: 배너 ■ 는 홈 「모유」로 켠 타이머만 저장하고, 기록 창 · 시리 · 앱을 다시 켠 뒤의 타이머는
///    저장 없이 껐다(낮잠·밤잠이 말없이 사라짐). 다른 「시작」은 돌던 타이머를 덮어썼다.
///
/// 자체 클래스(도메인 분리 파일). 화면·Firebase 없이 돌아 맥에서도 잰다:
/// `.superpowers/mac-xctest/run.sh BabyCareTests/BabyCareTests+TimerRules.swift`
final class TimerRulesTests: XCTestCase {
    private let mine = TimerOwner(dataUserId: "owner-1", babyId: "baby-a")
    private let twin = TimerOwner(dataUserId: "owner-1", babyId: "baby-b")
    /// 고정 시각(정수 초) — 저장소 왕복에서 소수점 오차가 끼지 않게.
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        RunningTimerStore.clear()
    }

    override func tearDown() {
        RunningTimerStore.clear()
        super.tearDown()
    }

    private func running(_ type: Activity.ActivityType, minutes: Double, owner: TimerOwner? = nil) -> RunningTimer {
        RunningTimer(type: type, startedAt: now.addingTimeInterval(-minutes * 60), owner: owner)
    }

    // MARK: - 켜려는 순간 — 돌던 것을 말없이 덮어쓰지 않는다

    func test_start_nothingRunning_startsRightAway() {
        XCTAssertEqual(TimerRules.startDecision(type: .sleep, owner: mine, running: nil, now: now), .start)
    }

    func test_start_sameRecordAlreadyRunning_leavesItAlone() {
        let sleeping = running(.sleep, minutes: 40, owner: mine)
        XCTAssertEqual(TimerRules.startDecision(type: .sleep, owner: mine, running: sleeping, now: now), .alreadyRunning)
    }

    func test_start_whileAnotherRecordRuns_asksToSaveItFirst() {
        let sleeping = running(.sleep, minutes: 40, owner: mine)
        XCTAssertEqual(TimerRules.startDecision(type: .feedingBreast, owner: mine, running: sleeping, now: now),
                       .saveRunningFirst(sleeping))
    }

    func test_start_twinsSameKind_asksToSaveTheOtherBabysFirst() {
        let aSleeping = running(.sleep, minutes: 40, owner: mine)
        XCTAssertEqual(TimerRules.startDecision(type: .sleep, owner: twin, running: aSleeping, now: now),
                       .saveRunningFirst(aSleeping), "다른 아기의 잠을 이 아기 것으로 이어 받거나 덮어쓰면 안 된다")
    }

    func test_start_whileBottleRuns_asksToFinishItInTheForm() {
        let bottle = running(.feedingBottle, minutes: 10, owner: mine)
        XCTAssertEqual(TimerRules.startDecision(type: .sleep, owner: mine, running: bottle, now: now),
                       .finishRunningFirst(bottle), "분유는 양을 넣어야 저장된다 — 대신 저장할 수 없으니 먼저 끝내 달라고 한다")
    }

    func test_start_overATimerUnderOneSecond_replacesIt() {
        let blip = running(.sleep, minutes: 0.005, owner: mine)   // 0.3초 — 잰 것이 없다
        XCTAssertEqual(TimerRules.startDecision(type: .feedingBreast, owner: mine, running: blip, now: now), .start)
    }

    func test_start_legacyTimerWithoutOwner_countsAsThisBabys() {
        let old = running(.sleep, minutes: 40)   // 주인을 안 남기던 판이 켠 타이머
        XCTAssertEqual(TimerRules.startDecision(type: .sleep, owner: mine, running: old, now: now), .alreadyRunning)
        XCTAssertEqual(TimerRules.startDecision(type: .feedingBreast, owner: mine, running: old, now: now),
                       .saveRunningFirst(old))
    }

    // MARK: - 창 밖에서(배너 ■ · 「저장하고 시작」) 멈출 때

    func test_stop_sleep_savesStartEndAndDuration() {
        let sleeping = running(.sleep, minutes: 40, owner: mine)
        let draft = TimerRules.outsideDraft(for: sleeping, babyId: mine.babyId, now: now)
        XCTAssertEqual(draft.type, .sleep)
        XCTAssertEqual(draft.babyId, "baby-a")
        XCTAssertEqual(draft.startTime, sleeping.startedAt)
        XCTAssertEqual(draft.endTime, now)
        XCTAssertEqual(draft.duration, 40 * 60)
        XCTAssertFalse(draft.wasManuallyAdjusted)
        XCTAssertEqual(TimerRules.stopDecision(for: draft, now: now), .save)
    }

    func test_stop_breastAndBath_saveWithMeasuredTime() {
        for type in [Activity.ActivityType.feedingBreast, .bath] {
            let timer = running(type, minutes: 12, owner: mine)
            let draft = TimerRules.outsideDraft(for: timer, babyId: mine.babyId, now: now)
            XCTAssertEqual(draft.duration, 12 * 60, "\(type)")
            XCTAssertEqual(draft.startTime, timer.startedAt, "\(type)")
            XCTAssertEqual(TimerRules.stopDecision(for: draft, now: now), .save, "\(type)")
        }
    }

    func test_stop_bottle_opensTheFormInsteadOfInventingAnAmount() {
        let bottle = running(.feedingBottle, minutes: 10, owner: mine)
        XCTAssertEqual(TimerRules.stopDecision(for: TimerRules.outsideDraft(for: bottle, babyId: mine.babyId, now: now), now: now),
                       .openForm)
    }

    func test_stop_underOneSecond_discards() {
        let blip = running(.bath, minutes: 0.005, owner: mine)
        XCTAssertEqual(TimerRules.stopDecision(for: TimerRules.outsideDraft(for: blip, babyId: mine.babyId, now: now), now: now),
                       .discard)
    }

    func test_stop_sleepOver24Hours_opensTheFormToFixTheTime() {
        let forgotten = running(.sleep, minutes: 25 * 60, owner: mine)
        XCTAssertEqual(TimerRules.stopDecision(for: TimerRules.outsideDraft(for: forgotten, babyId: mine.babyId, now: now), now: now),
                       .openForm)
    }

    // MARK: - 누구의 타이머인가

    func test_belongs_matchesKindAndBaby() {
        let sleeping = running(.sleep, minutes: 40, owner: mine)
        XCTAssertTrue(TimerRules.belongs(sleeping, type: .sleep, babyId: "baby-a"))
        XCTAssertFalse(TimerRules.belongs(sleeping, type: .sleep, babyId: "baby-b"), "쌍둥이의 다른 아기 폼이 남의 잠을 가져가면 안 된다")
        XCTAssertFalse(TimerRules.belongs(sleeping, type: .feedingBreast, babyId: "baby-a"))
        XCTAssertFalse(TimerRules.belongs(nil, type: .sleep, babyId: "baby-a"))
        XCTAssertTrue(TimerRules.belongs(running(.sleep, minutes: 40), type: .sleep, babyId: "baby-b"), "주인 없는 옛 타이머 = 지금 아기 것")
    }

    // MARK: - 모유 방향 — 창에서 고른 방향이 띠 ■ 저장까지 간다

    /// 🩸 2026-11-16 검토: 창 밖 저장이 방향을 몰라 늘 「왼쪽」으로 저장됐다(다음 수유 「반대편」 제안까지 틀어짐).
    func test_stop_breast_keepsTheSidePickedInTheForm() {
        var feeding = running(.feedingBreast, minutes: 12, owner: mine)
        feeding.side = .right
        let draft = TimerRules.outsideDraft(for: feeding, babyId: mine.babyId, now: now)
        XCTAssertEqual(try? ActivityDraftBuilder.build(draft, now: now).get().side, .right)
    }

    func test_store_keepsSideAndLeavesNoStaleSide() {
        RunningTimerStore.start(type: .feedingBreast, at: now, owner: mine, side: .right)
        XCTAssertEqual(RunningTimerStore.current()?.side, .right)
        RunningTimerStore.updateSide(.left)
        XCTAssertEqual(RunningTimerStore.current()?.side, .left)
        RunningTimerStore.start(type: .sleep, at: now, owner: mine)
        XCTAssertNil(RunningTimerStore.current()?.side, "앞 수유의 방향이 잠에 붙으면 안 된다")
        RunningTimerStore.clear()
        RunningTimerStore.updateSide(.right)
        let leftovers = WidgetDataStore.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("siri_timer") }
        XCTAssertTrue(leftovers.isEmpty, "도는 타이머가 없으면 방향 칸도 남지 않는다: \(leftovers.sorted())")
    }

    // MARK: - 쌍둥이 — 다른 아기 기록은 지금 아기 오늘 목록에 넣지 않는다

    func test_showsInToday_onlyForTheBabyWhoseListIsShown() {
        XCTAssertTrue(TimerRules.showsInToday(savedBabyId: "baby-a", todayBabyId: "baby-a"))
        XCTAssertFalse(TimerRules.showsInToday(savedBabyId: "baby-b", todayBabyId: "baby-a"),
                       "형의 잠이 동생 홈의 오늘의 기록·합계·「마지막 수면」에 끼면 안 된다")
        XCTAssertTrue(TimerRules.showsInToday(savedBabyId: "baby-a", todayBabyId: nil), "목록을 아직 안 불렀으면 넣는다(다음 불러오기가 바로잡는다)")
    }

    // MARK: - 기록 창 저장의 시각 — 타이머 값과 사람이 고친 값

    func test_formTimes_timerOnly() {
        let times = TimerRules.formTimes(timerDuration: 40 * 60, manualStart: now, manualEnd: nil,
                                         wasManuallyAdjusted: false, isSleep: true, now: now)
        XCTAssertEqual(times.start, now.addingTimeInterval(-40 * 60))
        XCTAssertEqual(times.end, now)
        XCTAssertEqual(times.duration, 40 * 60)
    }

    /// 🩸 2026-11-16 검토: 잠이 22:00 에 켜졌는데 시작만 21:45 로 고치면 21:45~06:00 · 8시간으로 저장됐다(8시간 15분이어야).
    func test_formTimes_startEditedWhileTimerRan_measuresFromTheEditedStart() {
        let edited = now.addingTimeInterval(-(8 * 3600 + 15 * 60))
        let times = TimerRules.formTimes(timerDuration: 8 * 3600, manualStart: edited, manualEnd: nil,
                                         wasManuallyAdjusted: true, isSleep: true, now: now)
        XCTAssertEqual(times.start, edited)
        XCTAssertEqual(times.end, now)
        XCTAssertEqual(times.duration, 8 * 3600 + 15 * 60)
    }

    func test_formTimes_manualStartAndEndWin() {
        let start = now.addingTimeInterval(-3600), end = now.addingTimeInterval(-600)
        let times = TimerRules.formTimes(timerDuration: 40 * 60, manualStart: start, manualEnd: end,
                                         wasManuallyAdjusted: true, isSleep: true, now: now)
        XCTAssertEqual(times.start, start)
        XCTAssertEqual(times.end, end)
        XCTAssertEqual(times.duration, 50 * 60)
    }

    func test_formTimes_breastTimerHasNoEndLikeBefore() {
        let times = TimerRules.formTimes(timerDuration: 600, manualStart: now, manualEnd: nil,
                                         wasManuallyAdjusted: false, isSleep: false, now: now)
        XCTAssertNil(times.end, "끝 시각은 수면만 — 옛 저장과 같은 모양")
        XCTAssertEqual(times.duration, 600)
    }

    func test_formTimes_noTimer() {
        let typed = now.addingTimeInterval(-900)
        XCTAssertEqual(TimerRules.formTimes(timerDuration: nil, manualStart: typed, manualEnd: nil,
                                            wasManuallyAdjusted: false, isSleep: false, now: now).start, now)
        let adjusted = TimerRules.formTimes(timerDuration: nil, manualStart: typed, manualEnd: nil,
                                            wasManuallyAdjusted: true, isSleep: false, now: now)
        XCTAssertEqual(adjusted.start, typed)
        XCTAssertNil(adjusted.duration)
    }

    // MARK: - 기록 창 시간 칸 — 보이는 시작 = 저장되는 시작

    /// 탭을 옮겼다 돌아오거나 배너로 창을 다시 열면 입력 칸이 비워져 「시작」이 지금이 된다 — 저장은 타이머 시작으로 되는데.
    func test_formStart_showsWhenTheTimerStarted() {
        let sleeping = running(.sleep, minutes: 40, owner: mine)
        XCTAssertEqual(TimerRules.formStart(manual: now, isAdjusted: false, running: sleeping, type: .sleep, babyId: "baby-a"),
                       sleeping.startedAt)
    }

    func test_formStart_keepsWhatThePersonTypedOrOtherRecords() {
        let sleeping = running(.sleep, minutes: 40, owner: mine)
        let typed = now.addingTimeInterval(-15 * 60)
        XCTAssertEqual(TimerRules.formStart(manual: typed, isAdjusted: true, running: sleeping, type: .sleep, babyId: "baby-a"),
                       typed, "사람이 고친 시각이 이긴다")
        XCTAssertEqual(TimerRules.formStart(manual: now, isAdjusted: false, running: sleeping, type: .diaperWet, babyId: "baby-a"),
                       now, "다른 기록 창은 잠 시작을 쓰지 않는다")
        XCTAssertEqual(TimerRules.formStart(manual: now, isAdjusted: false, running: sleeping, type: .sleep, babyId: "baby-b"),
                       now, "쌍둥이 다른 아기 창")
        XCTAssertEqual(TimerRules.formStart(manual: now, isAdjusted: false, running: nil, type: .sleep, babyId: "baby-a"), now)
        XCTAssertEqual(TimerRules.formStart(manual: now, isAdjusted: false, running: sleeping, type: nil, babyId: "baby-a"),
                       now, "기록 종류를 모르는 창(기저귀)")
    }

    // MARK: - 앱 밖(시리)과 맞추기 — 기억하는 곳이 정본

    func test_sync_adoptsTimerSiriStartedWhileAppWasAway() {
        let siri = running(.sleep, minutes: 5, owner: mine)
        XCTAssertEqual(TimerRules.sync(memory: nil, store: siri), .adopt(siri))
    }

    func test_sync_dropsTimerSiriAlreadySaved() {
        XCTAssertEqual(TimerRules.sync(memory: running(.sleep, minutes: 50, owner: mine), store: nil), .drop)
    }

    func test_sync_keepsTheSameTimer() {
        let sleeping = running(.sleep, minutes: 50, owner: mine)
        XCTAssertEqual(TimerRules.sync(memory: sleeping, store: sleeping), .keep)
        XCTAssertEqual(TimerRules.sync(memory: nil, store: nil), .keep)
    }

    func test_sync_adoptsWhenTheStoredTimerChanged() {
        let mem = running(.feedingBreast, minutes: 20, owner: mine)
        let store = running(.sleep, minutes: 3, owner: mine)
        XCTAssertEqual(TimerRules.sync(memory: mem, store: store), .adopt(store))
    }

    // MARK: - 기억하는 곳 — 앱을 다시 켜도 누구 것인지 남는다

    func test_store_keepsOwnerAcrossRelaunch() {
        let startedAt = Date(timeIntervalSince1970: 1_799_990_000)
        RunningTimerStore.start(type: .sleep, at: startedAt, owner: mine)
        XCTAssertEqual(RunningTimerStore.current(), RunningTimer(type: .sleep, startedAt: startedAt, owner: mine))
    }

    func test_store_startWithoutOwnerLeavesNoStaleOwner() {
        RunningTimerStore.start(type: .sleep, at: now, owner: mine)
        RunningTimerStore.start(type: .bath, at: now)
        XCTAssertEqual(RunningTimerStore.current()?.type, .bath)
        XCTAssertNil(RunningTimerStore.current()?.owner, "앞 타이머의 주인이 새 타이머에 붙으면 남의 아기에게 저장된다")
    }

    func test_store_clearRemovesOwner() {
        RunningTimerStore.start(type: .sleep, at: now, owner: mine)
        RunningTimerStore.clear()
        XCTAssertNil(RunningTimerStore.current())
        RunningTimerStore.start(type: .sleep, at: now)
        XCTAssertNil(RunningTimerStore.current()?.owner)
    }

    func test_store_signOutLeavesNoOwnerOnTheDevice() {
        let leaving = TimerOwner(dataUserId: "signout-owner-7f3", babyId: "signout-baby-7f3")
        RunningTimerStore.start(type: .sleep, at: now, owner: leaving)
        SiriSharedStore.clearAll()   // 로그아웃 — siri_ 로 시작하는 칸을 다 지운다
        XCTAssertNil(RunningTimerStore.current())
        // 다음 타이머에 안 붙는 것만으로는 부족하다 — 나간 사람의 uid·아기 id 가 공유 저장소에 남으면 안 된다.
        let leftovers = WidgetDataStore.defaults.dictionaryRepresentation()
            .filter { [leaving.dataUserId, leaving.babyId].contains($0.value as? String) }
        XCTAssertTrue(leftovers.isEmpty, "로그아웃 뒤에도 남은 칸: \(leftovers.keys.sorted())")
    }

    func test_siriContext_givesTimerOwnerOnlyWhenReady() {
        XCTAssertEqual(SiriRecordContext.ready(ownerUserId: "owner-1", babyId: "baby-a", babyName: "서준").timerOwner, mine)
        XCTAssertNil(SiriRecordContext.notReady(.noBaby).timerOwner)
        XCTAssertNil(SiriRecordContext.notReady(.noAccount).timerOwner)
    }
}
