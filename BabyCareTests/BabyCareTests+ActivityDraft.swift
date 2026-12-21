import XCTest
@testable import BabyCare

/// 통합 기록 P0 — ActivityDraft / ActivityDraftBuilder 순수 로직 단위 테스트.
/// 자체 클래스(도메인 분리 파일) — BabyCareTests.swift 첫 클래스 append 트랩 회피.
final class ActivityDraftBuilderTests: XCTestCase {

    // MARK: - Task 1: ActivityDraft

    func test_draft_defaults() {
        let d = ActivityDraft(babyId: "b1", type: .feedingBreast)
        XCTAssertEqual(d.feedingContent, .formula)
        XCTAssertFalse(d.wasManuallyAdjusted)
        XCTAssertEqual(d.amountText, "")
    }

    // MARK: - Task 2: Builder — 타입별 필드 + 검증

    func test_build_bottle_requiresValidAmount() {
        var d = ActivityDraft(babyId: "b", type: .feedingBottle)
        d.amountText = "0"
        XCTAssertEqual(ActivityDraftBuilder.build(d), .failure(.invalidAmount(isPumping: false)))
        d.amountText = "120"
        let ok = try? ActivityDraftBuilder.build(d).get()
        XCTAssertEqual(ok?.amount, 120)
        XCTAssertEqual(ok?.feedingContent, .formula)
    }

    func test_build_breast_appliesSideAndDuration() {
        var d = ActivityDraft(babyId: "b", type: .feedingBreast)
        d.side = .right
        d.duration = 600
        d.startTime = Date(timeIntervalSince1970: 1000)
        let a = try? ActivityDraftBuilder.build(d).get()
        XCTAssertEqual(a?.side, .right)
        XCTAssertEqual(a?.duration, 600)
    }

    func test_build_temperature_boundaries() {
        var d = ActivityDraft(babyId: "b", type: .temperature)
        d.temperatureText = "50"
        XCTAssertEqual(ActivityDraftBuilder.build(d), .failure(.invalidTemperature))
        d.temperatureText = "37.2"
        XCTAssertEqual((try? ActivityDraftBuilder.build(d).get())?.temperature, 37.2)
    }

    func test_build_sleep_rejectsOver24h() {
        var d = ActivityDraft(babyId: "b", type: .sleep)
        d.duration = 90000
        d.wasManuallyAdjusted = false
        XCTAssertEqual(ActivityDraftBuilder.build(d), .failure(.sleepTooLong))
    }

    /// 점검표 6 — 시작과 끝이 같은 잠이 「0분」으로 저장됐다(손으로 고친 시각이면 짧음 검사를 건너뛰었다).
    /// 잠은 깬 시각이 있어야 기록이다: 손으로 넣은 잠이 1분이 안 되거나, 끝이 아예 없으면 막는다.
    func testDraft_rejectsZeroSleep() {
        let nine = Date(timeIntervalSince1970: 1_800_000_000)
        var d = ActivityDraft(babyId: "b", type: .sleep, startTime: nine)
        d.wasManuallyAdjusted = true
        d.endTime = nine
        d.duration = 0
        let now = nine.addingTimeInterval(7200)
        XCTAssertEqual(ActivityDraftBuilder.build(d, now: now), .failure(.needsWakeTime), "21:00~21:00")

        d.endTime = nine.addingTimeInterval(59)
        d.duration = 59
        XCTAssertEqual(ActivityDraftBuilder.build(d, now: now), .failure(.needsWakeTime), "59초")

        d.endTime = nine.addingTimeInterval(1200)
        d.duration = 1200
        XCTAssertEqual((try? ActivityDraftBuilder.build(d, now: now).get())?.duration, 1200, "21:00~21:20 은 저장된다")

        let open = ActivityDraft(babyId: "b", type: .sleep, startTime: nine)
        XCTAssertEqual(ActivityDraftBuilder.build(open, now: now), .failure(.needsWakeTime), "끝이 없는 잠")
    }

    /// 타이머가 잰 잠은 지금처럼 1초만 넘으면 저장된다 — 띠 ■ 가 잰 것을 말없이 버리지 않게.
    func testDraft_timerSleepUnderAMinuteIsKept() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var d = ActivityDraft(babyId: "b", type: .sleep, startTime: start)
        d.endTime = start.addingTimeInterval(30)
        d.duration = 30
        XCTAssertNotNil(try? ActivityDraftBuilder.build(d, now: start.addingTimeInterval(30)).get())
    }

    /// 점검표 177 — 캘린더에서 앞날을 고르면 미래 시각으로 저장됐다. 휴대폰 시계가 조금 어긋난 5분까지는 받는다.
    func testDraft_rejectsFuture() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let tomorrow = ActivityDraft(babyId: "b", type: .diaperWet, startTime: now.addingTimeInterval(86_400))
        let built = ActivityDraftBuilder.build(tomorrow, now: now)
        XCTAssertEqual(built, .failure(.inFuture))
        if case .failure(let error) = built {
            XCTAssertEqual(error.message, "앞날 기록은 저장할 수 없습니다.")
        }
        let soon = ActivityDraft(babyId: "b", type: .diaperWet, startTime: now.addingTimeInterval(120))
        XCTAssertNotNil(try? ActivityDraftBuilder.build(soon, now: now).get(), "2분 뒤는 시계 차이")
    }

    /// 새로 막는 두 까닭은 사람이 고칠 수 있다 — 창 밖에서 멈출 때 버리지 않고 그 창을 연다.
    func testStopDecision_newReasonsOpenTheForm() {
        let start = Date().addingTimeInterval(-3600)
        var zero = ActivityDraft(babyId: "b", type: .sleep, startTime: start)
        zero.wasManuallyAdjusted = true
        zero.endTime = start
        zero.duration = 0
        XCTAssertEqual(TimerRules.stopDecision(for: zero, now: Date()), .openForm)
        let future = ActivityDraft(babyId: "b", type: .bath, startTime: Date().addingTimeInterval(86_400))
        XCTAssertEqual(TimerRules.stopDecision(for: future, now: Date()), .openForm)
    }

    func test_build_pumping_amountAndSide() {
        var d = ActivityDraft(babyId: "b", type: .feedingPumping)
        d.amountText = "80"
        d.side = .both
        let a = try? ActivityDraftBuilder.build(d).get()
        XCTAssertEqual(a?.amount, 80)
        XCTAssertEqual(a?.side, .both)
    }

    func test_build_pumping_invalidAmount_pumpingMessage() {
        var d = ActivityDraft(babyId: "b", type: .feedingPumping)
        d.amountText = ""
        let result = ActivityDraftBuilder.build(d)
        XCTAssertEqual(result, .failure(.invalidAmount(isPumping: true)))
        if case .failure(let err) = result {
            XCTAssertTrue(err.message.contains("유축량"))   // 문구 보존(수유량 아님)
        }
    }

    func test_build_diaperDirty_stoolFields() {
        var d = ActivityDraft(babyId: "b", type: .diaperDirty)
        d.stoolColor = .yellow
        d.hasRash = true
        let a = try? ActivityDraftBuilder.build(d).get()
        XCTAssertEqual(a?.stoolColor, .yellow)
        XCTAssertEqual(a?.hasRash, true)
    }

    func test_build_unknown_fails() {
        let d = ActivityDraft(babyId: "b", type: .unknown)
        XCTAssertEqual(ActivityDraftBuilder.build(d), .failure(.unknownType))
    }

    func test_build_manualTimeAdjustment_setsStartAndEnd() {
        var d = ActivityDraft(babyId: "b", type: .sleep)
        let start = Date(timeIntervalSince1970: 1000)
        let end = Date(timeIntervalSince1970: 4600)
        d.wasManuallyAdjusted = true
        d.startTime = start
        d.endTime = end
        d.duration = 3600
        let a = try? ActivityDraftBuilder.build(d).get()
        XCTAssertEqual(a?.startTime, start)
        XCTAssertEqual(a?.endTime, end)
        XCTAssertEqual(a?.duration, 3600)
    }

    // MARK: - Task 3: commit / persist (유축 타입 = 배지 훅 우회 → Firestore 비결합)

    @MainActor
    func test_commit_pumping_success_insertsAndSaves() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        var d = ActivityDraft(babyId: "b", type: .feedingPumping)
        d.amountText = "80"; d.side = .both
        let saved = await vm.commit(draft: d, userId: "owner", currentUserId: "me")
        XCTAssertEqual(saved?.amount, 80)
        XCTAssertEqual(saved?.createdBy, "me")   // 배지 path와 별개로 createdBy=본인
        XCTAssertEqual(vm.todayActivities.first?.amount, 80)
        XCTAssertEqual(mock.saveActivityCalls.count, 1)
        XCTAssertNil(vm.errorMessage)
    }

    @MainActor
    func test_commit_buildFailure_setsError_noSave() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        var d = ActivityDraft(babyId: "b", type: .feedingPumping)
        d.amountText = "0"   // 검증 실패
        let saved = await vm.commit(draft: d, userId: "u", currentUserId: "u")
        XCTAssertNil(saved)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertEqual(mock.saveActivityCalls.count, 0)
    }

    @MainActor
    func test_commit_offlineFallback_keepsActivity() async {
        let mock = MockActivityFirestore()
        mock.errorOnSave = NSError(domain: "test", code: 1)
        let vm = ActivityViewModel(firestoreService: mock)
        var d = ActivityDraft(babyId: "b", type: .feedingPumping)
        d.amountText = "80"; d.side = .both
        let saved = await vm.commit(draft: d, userId: "u", currentUserId: "u")
        XCTAssertNotNil(saved)                       // 큐잉 = 사용자 관점 성공
        XCTAssertEqual(vm.todayActivities.count, 1)  // 롤백 안 됨(오프라인 큐잉)
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - Task 4: makeDraft

    @MainActor
    func test_makeDraft_capturesFormState() {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore())
        vm.selectedSide = .right
        vm.note = "hi"
        let d = vm.makeDraft(type: .feedingBreast, babyId: "b")
        XCTAssertEqual(d.side, .right)
        XCTAssertEqual(d.type, .feedingBreast)
        XCTAssertEqual(d.note, "hi")
    }

    @MainActor
    func test_makeDraft_manualAdjust_usesManualStart() {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore())
        let t = Date(timeIntervalSince1970: 5000)
        vm.isTimeAdjusted = true
        vm.manualStartTime = t
        let d = vm.makeDraft(type: .diaperWet, babyId: "b")
        XCTAssertEqual(d.startTime, t)
        XCTAssertTrue(d.wasManuallyAdjusted)
    }

    // MARK: - Task 5: 풀폼 saveActivity 위임 (중복 경고 보존 + 저장/리셋)

    @MainActor
    func test_saveActivity_duplicate_asksFirst() async {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore())
        var existing = Activity(babyId: "b", type: .diaperWet)
        existing.startTime = Date()
        vm.todayActivities = [existing]
        vm.isTimeAdjusted = true
        vm.manualStartTime = existing.startTime   // 동일 시각 → 중복
        let outcome = await vm.saveActivity(userId: "u", currentUserId: "u", babyId: "b", type: .diaperWet)
        XCTAssertEqual(outcome, .needsConfirm)
    }

    @MainActor
    func test_saveActivity_fullForm_pumping_savesAndResets() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock)
        vm.amount = "90"
        vm.selectedSide = .both
        _ = await vm.saveActivity(userId: "u", currentUserId: "me", babyId: "b", type: .feedingPumping)
        XCTAssertEqual(mock.saveActivityCalls.first?.amount, 90)
        XCTAssertEqual(vm.amount, "")   // resetForm 호출 확인
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - P1: RecordEntryRule (instant vs detail)

    func test_recordEntryRule_instantTypes() {
        // 입력 불필요 = 원탭 즉시. 모유수유(feedingBreast)는 timer로 분리 → instant 아님(별도 timer 테스트).
        // 이유식 · 간식은 창을 연다(2026-12-21 시안 V3 결정 ② · 창의 「시각만 저장」이 원탭을 대신한다).
        let instant: [Activity.ActivityType] = [.diaperWet, .diaperDirty, .diaperBoth, .bath]
        for t in instant {
            XCTAssertEqual(RecordEntryRule.mode(for: t), .instant, "\(t) should be instant")
        }
    }

    func test_recordEntryRule_detailTypes() {
        // 양·타이머·값 필요한 것만 시트
        let detail: [Activity.ActivityType] = [.feedingBottle, .feedingPumping, .sleep, .temperature, .medication,
                                                .feedingSolid, .feedingSnack]
        for t in detail {
            XCTAssertEqual(RecordEntryRule.mode(for: t), .detail, "\(t) should be detail")
        }
    }
}
