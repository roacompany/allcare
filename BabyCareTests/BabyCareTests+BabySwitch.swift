import XCTest
@testable import BabyCare

/// 아기를 바꿀 때 — 앞 아기의 숫자 · 이름 · 개월 수가 새 아기 것에 섞이지 않는다 (점검표 71 · 72 · 152).
///
/// 🩸 36개월 첫째를 보다 2개월 둘째로 바꾸면 38.5도에 「즉시 소아과」가 안 나왔고, 위젯은 둘째 이름 아래 첫째의 숫자를 보였다.
@MainActor
final class BabySwitchTests: XCTestCase {
    private let store = MockActivityFirestore()
    private lazy var vm = ActivityViewModel(firestoreService: store)

    private let first = Baby(id: "baby-a", name: "첫째", birthDate: monthsAgo(36), gender: .male)
    private let second = Baby(id: "baby-b", name: "둘째", birthDate: monthsAgo(2), gender: .female)

    private static func monthsAgo(_ months: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: -months, to: Date()) ?? Date()
    }

    private func record(_ type: Activity.ActivityType, of baby: Baby, minutesAgo: Double = 1) -> Activity {
        Activity(babyId: baby.id, type: type, startTime: Date().addingTimeInterval(-minutesAgo * 60))
    }

    private func load(_ baby: Baby) async {
        await vm.loadTodayActivities(userId: "owner-1", baby: baby).value
    }

    override func setUp() async throws {
        store.todayByBaby = [
            first.id: [record(.feedingBottle, of: first), record(.diaperWet, of: first), record(.sleep, of: first)],
            second.id: [record(.diaperWet, of: second)]
        ]
    }

    override func tearDown() async throws {
        vm.reset()
        for key in WidgetDataStore.defaults.dictionaryRepresentation().keys where key.hasPrefix("widget_") {
            WidgetDataStore.defaults.removeObject(forKey: key)
        }
    }

    // MARK: - 홈

    func testLoadToday_clearsOtherBaby() async {
        await load(first)
        XCTAssertEqual(vm.todayActivities.count, 3)
        XCTAssertNotNil(vm.lastFeeding)
        vm.recentWeekActivities = [record(.feedingBottle, of: first, minutesAgo: 3_000)]
        vm.recentTemperatureActivities = [record(.temperature, of: first)]
        vm.inventoryActivities = [record(.feedingPumping, of: first)]
        let insight = AppState.shared.insight
        insight.refresh(todayActivities: vm.todayActivities, recentActivities: vm.recentWeekActivities,
                        recentTemperatureActivities: [], baby: first, pendingMilestones: [])
        XCTAssertFalse(insight.insights.isEmpty, "앞 아기의 카드가 있다")
        XCTAssertEqual(vm.requestTimerStart(type: .sleep, owner: TimerOwner(dataUserId: "owner-1", babyId: first.id)), .start)

        let answer = AnswerGate()
        store.heldAnswers[second.id] = answer
        let loading = vm.loadTodayActivities(userId: "owner-1", baby: second)

        XCTAssertTrue(vm.todayActivities.isEmpty, "답을 기다리지 않고 바로 비운다")
        XCTAssertNil(vm.lastFeeding)
        XCTAssertNil(vm.lastSleep)
        XCTAssertNil(vm.lastDiaper)
        XCTAssertNil(vm.nextFeedingText)
        XCTAssertTrue(vm.recentWeekActivities.isEmpty)
        XCTAssertTrue(vm.recentTemperatureActivities.isEmpty, "형의 열로 동생에게 열 경고를 하지 않는다")
        XCTAssertTrue(vm.inventoryActivities.isEmpty)
        XCTAssertTrue(insight.insights.isEmpty)
        XCTAssertNil(insight.highlightContext)
        XCTAssertTrue(vm.isWaitingForRecords, "숫자 자리를 비워 둔다(0회가 아니다)")
        XCTAssertTrue(vm.isTimerRunning, "도는 타이머는 그대로")

        answer.open()
        await loading.value
        XCTAssertEqual(vm.todayActivities.map(\.babyId), [second.id])
        XCTAssertNil(vm.lastFeeding)
        XCTAssertFalse(vm.isWaitingForRecords)
    }

    /// 같은 아기를 다시 부를 때는 보이던 숫자를 비우지 않는다.
    func testLoadToday_sameBaby_keepsShowing() async {
        await load(first)
        let answer = AnswerGate()
        store.heldAnswers[first.id] = answer
        let loading = vm.loadTodayActivities(userId: "owner-1", baby: first)
        XCTAssertEqual(vm.todayActivities.count, 3)
        XCTAssertFalse(vm.isWaitingForRecords)
        XCTAssertTrue(vm.isLoading)
        answer.open()
        await loading.value
        XCTAssertFalse(vm.isLoading)
    }

    /// 앱 뿌리와 홈이 같은 아기를 함께 불러도 서버에는 한 번만 묻는다.
    func testLoadToday_sameBabyTogether_asksOnce() async {
        await load(first)
        let once = store.fetchCalls.count
        let both = [vm.loadTodayActivities(userId: "owner-1", baby: first), vm.loadTodayActivities(userId: "owner-1", baby: first)]
        for loading in both { await loading.value }
        XCTAssertEqual(store.fetchCalls.count, once * 2)
        XCTAssertFalse(vm.isLoading)
    }

    /// 🩸 앱을 열자마자 적은 기저귀가 잠시 뒤 홈에서 사라졌다 — 저장은 됐는데, 그 전에 물은 답이 목록을 덮었다.
    func testLoadToday_keepsWhatWasDoneWhileAsking() async {
        let yesterday = record(.feedingBottle, of: first, minutesAgo: 60 * 24)
        store.rangeByBaby[first.id] = [yesterday, record(.temperature, of: first, minutesAgo: 60 * 24)]
        await load(first)
        let answer = AnswerGate()
        store.heldAnswers[first.id] = answer
        let loading = vm.loadTodayActivities(userId: "owner-1", baby: first)

        let added = [record(.diaperDirty, of: first), record(.temperature, of: first),
                     record(.sleep, of: first, minutesAgo: 60 * 48)]
        for activity in added { await vm.savePrebuiltActivity(activity, userId: "owner-1", currentUserId: "me") }
        var bottle = vm.todayActivities.first { $0.type == .feedingBottle }!
        bottle.amount = 150
        await vm.updateActivity(bottle, userId: "owner-1")
        let diaper = vm.todayActivities.first { $0.type == .diaperWet }!
        await vm.deleteActivity(diaper, userId: "owner-1")
        await vm.deleteActivity(yesterday, userId: "owner-1")

        answer.open()
        await loading.value
        XCTAssertEqual(Set(vm.todayActivities.map(\.type)), [.sleep, .feedingBottle, .diaperDirty, .temperature])
        XCTAssertEqual(vm.todayActivities.count, 4, "두 번 들어가지 않는다")
        XCTAssertEqual(vm.todayActivities.first { $0.id == bottle.id }?.amount, 150)
        XCTAssertEqual(vm.lastDiaper?.id, added[0].id)
        XCTAssertEqual(Set(vm.recentWeekActivities.map(\.type)), [.temperature, .sleep], "지난 날로 적은 것은 지난 7일에")
        XCTAssertTrue(vm.recentTemperatureActivities.contains { $0.id == added[1].id }, "방금 적은 열도 열 경고에 든다")

        store.heldAnswers = [:]
        store.todayByBaby[first.id] = []
        await load(first)
        XCTAssertTrue(vm.todayActivities.isEmpty, "다음에 물은 답은 그대로 믿는다 — 가족이 지운 것일 수 있다")
    }

    /// 지우기를 서버가 거부했다 — 답이 먼저 오든 나중에 오든 그 기록은 한 번 있다.
    func testLoadToday_refusedDeleteWhileAsking_staysOnce() async {
        await load(first)
        let answer = AnswerGate()
        store.heldAnswers[first.id] = answer
        let loading = vm.loadTodayActivities(userId: "owner-1", baby: first)
        store.errorOnDelete = NSError(domain: "FIRFirestoreErrorDomain", code: 7)
        let diaper = vm.todayActivities.first { $0.type == .diaperWet }!
        let reason = await vm.deleteActivity(diaper, userId: "owner-1")
        XCTAssertNotNil(reason)
        answer.open()
        await loading.value
        XCTAssertEqual(vm.todayActivities.filter { $0.id == diaper.id }.count, 1)
    }

    /// 망이 느려 첫째의 답이 둘째보다 늦게 왔다.
    func testLoadToday_lateAnswerOfTheOtherBaby_isDropped() async {
        let late = AnswerGate()
        store.heldAnswers[first.id] = late
        let old = vm.loadTodayActivities(userId: "owner-1", baby: first)
        await load(second)
        late.open()
        await old.value
        XCTAssertEqual(vm.todayActivities.map(\.babyId), [second.id])
        XCTAssertNil(vm.lastFeeding)
        XCTAssertEqual(store.saveWeeklyMetricSnapshotCalls.count, 1, "섞인 주간 숫자를 저장하지 않는다")
        XCTAssertEqual(WidgetDataStore.babyName, "둘째")
    }

    func testLoadToday_failure_leavesNothingOfTheOtherBaby() async {
        await load(first)
        store.errorOnFetch = URLError(.notConnectedToInternet)
        await load(second)
        XCTAssertTrue(vm.todayActivities.isEmpty)
        XCTAssertNil(vm.lastFeeding)
        XCTAssertFalse(vm.isWaitingForRecords, "못 불러와도 빈 자리로 남지 않는다")
        vm.syncWidgetData()
        XCTAssertEqual(WidgetDataStore.babyName, "첫째", "모르는 숫자를 위젯에 적지 않는다")
        XCTAssertEqual(WidgetDataStore.todayFeedingCount, 1)
    }

    /// 불러오는 사이 로그아웃했다 — 늦게 온 답이 다음 사람의 화면과 위젯에 남지 않는다 (점검표 73).
    func testSignOut_lateAnswer_isDropped() async {
        let late = AnswerGate()
        store.heldAnswers[first.id] = late
        let old = vm.loadTodayActivities(userId: "owner-1", baby: first)
        vm.reset()
        late.open()
        await old.value
        XCTAssertTrue(vm.todayActivities.isEmpty)
        XCTAssertNil(vm.lastFeeding)
        XCTAssertNil(vm.shownBaby)
        XCTAssertFalse(vm.isLoading)
        XCTAssertNotEqual(WidgetDataStore.babyName, "첫째")
    }

    /// 유축 재고 화면을 불러오는 사이에도 같다.
    func testSignOut_lateInventory_isDropped() async {
        await load(first)
        store.activitiesByRange = [record(.feedingPumping, of: first)]
        let late = AnswerGate()
        store.heldAnswers[first.id] = late
        let asked = store.fetchCalls.count
        let loading = Task { [vm] in await vm.loadPumpInventory(userId: "owner-1", babyId: first.id) }
        while store.fetchCalls.count <= asked { await Task.yield() }
        vm.reset()
        late.open()
        await loading.value
        XCTAssertTrue(vm.inventoryActivities.isEmpty)
    }

    /// 어느 길로 저장하든 다른 아기의 기록은 지금 목록에 안 들어간다.
    func testSave_recordOfAnotherBaby_staysOut() async {
        await load(first)
        let draft = ActivityDraft(babyId: second.id, type: .diaperDirty, startTime: Date())
        let saved = await vm.commit(draft: draft, userId: "owner-1", currentUserId: "me")
        XCTAssertEqual(saved?.babyId, second.id)
        XCTAssertEqual(store.saveActivityCalls.count, 1)
        XCTAssertEqual(Set(vm.todayActivities.map(\.babyId)), [first.id])
    }

    // MARK: - 개월 수

    func testAgeInMonths_countsFullMonths() throws {
        func day(_ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: month, day: day, hour: 12)))
        }
        let baby = Baby(name: "하나", birthDate: try day(3, 10), gender: .female)
        XCTAssertEqual(baby.ageInMonths(at: try day(3, 10)), 0)
        XCTAssertEqual(baby.ageInMonths(at: try day(6, 9)), 2)
        XCTAssertEqual(baby.ageInMonths(at: try day(6, 10)), 3)
    }

    func testFeverAdvice_followsSelectedBaby() async {
        await load(first)   // 홈은 36개월 첫째를 보여 준다
        vm.temperatureInput = "38.5"
        XCTAssertEqual(vm.temperatureWarning(for: second),
                       "⚠️ 생후 3개월 미만 아기의 38.0°C 이상 발열은 즉시 소아과 방문이 필요합니다.")
        XCTAssertEqual(vm.temperatureWarning(for: first),
                       "체온이 38.0°C 이상입니다. 발열 상태를 확인하고 소아과 상담을 권장합니다.")
    }

    func testFeedingInterval_followsTheShownBaby() async {
        store.todayByBaby = [:]
        await load(first)
        XCTAssertEqual(vm.averageFeedingInterval, AppConstants.feedingIntervalHours(ageInMonths: 36) * 3_600)
        await load(second)
        XCTAssertEqual(vm.averageFeedingInterval, AppConstants.feedingIntervalHours(ageInMonths: 2) * 3_600)
    }

    // MARK: - 위젯

    func testWidget_neverMixesBabies() async {
        await load(first)
        XCTAssertEqual(WidgetDataStore.babyName, "첫째", "부르고 나면 위젯도 바뀐다")
        XCTAssertEqual(WidgetDataStore.todayFeedingCount, 1)
        XCTAssertNotNil(WidgetDataStore.nextFeedingTime)

        let answer = AnswerGate()
        store.heldAnswers[second.id] = answer
        let loading = vm.loadTodayActivities(userId: "owner-1", baby: second)
        vm.syncWidgetData()   // 기록 창의 저장이 부른다 — 둘째의 오늘을 아직 모른다
        XCTAssertEqual(WidgetDataStore.babyName, "첫째")
        XCTAssertEqual(WidgetDataStore.todayFeedingCount, 1)

        answer.open()
        await loading.value
        XCTAssertEqual(WidgetDataStore.babyName, "둘째")
        XCTAssertEqual(WidgetDataStore.babyAge, second.ageText)
        XCTAssertEqual(WidgetDataStore.todayFeedingCount, 0)
        XCTAssertEqual(WidgetDataStore.todayDiaperCount, 1)
        XCTAssertNil(WidgetDataStore.lastFeedingTime)
        XCTAssertNil(WidgetDataStore.nextFeedingTime, "첫째의 다음 수유 예상이 남지 않는다")
        XCTAssertEqual(WidgetDataStore.recentActivities.map(\.typeRaw), [Activity.ActivityType.diaperWet.rawValue])
    }

    /// 쌍둥이를 같은 날 재도 성장 위젯은 저마다 제 것을 보인다.
    func testWidget_growthBelongsToEachBaby() async {
        func growth(_ kg: Double) -> WidgetGrowthPercentile {
            WidgetGrowthPercentile(weightKg: kg, weightPercentile: 50, heightCm: nil, heightPercentile: nil, measuredAt: nil)
        }
        await load(first)
        WidgetDataStore.updateGrowthPercentile(growth(14.1), babyId: first.id)
        await load(second)
        XCTAssertNil(WidgetDataStore.growthPercentile, "첫째의 키 · 몸무게가 둘째 것으로 보이지 않는다")
        WidgetDataStore.updateGrowthPercentile(growth(5.2), babyId: second.id)
        XCTAssertEqual(WidgetDataStore.growthPercentile?.weightKg, 5.2)
        await load(first)
        XCTAssertEqual(WidgetDataStore.growthPercentile?.weightKg, 14.1)
    }

    /// 옛 판은 성장 값을 누구 것인지 안 적고 하나만 두었다 — 아기를 안 바꾸면 그대로 보이고, 바꾸면 누구 것인지 몰라 버린다.
    func testWidget_growthFromTheOldVersion() async throws {
        let old = WidgetGrowthPercentile(weightKg: 14.1, weightPercentile: 50, heightCm: nil, heightPercentile: nil, measuredAt: nil)
        WidgetDataStore.defaults.set(try JSONEncoder().encode(old), forKey: WidgetDataStore.Keys.growthPercentile)
        await load(first)
        XCTAssertEqual(WidgetDataStore.growthPercentile?.weightKg, 14.1, "새 판을 깔아도 성장 위젯이 비지 않는다")
        await load(second)
        XCTAssertNil(WidgetDataStore.growthPercentile)
        await load(first)
        XCTAssertNil(WidgetDataStore.growthPercentile)
    }
}

/// 접종 · 병원 안내도 아기를 따라 바뀐다 (점검표 152).
@MainActor
final class HealthBabySwitchTests: XCTestCase {
    private let store = MockHealthFirestore()
    private lazy var vm = HealthViewModel(firestoreService: store, reminders: MockHospitalReminders())
    private let refused = NSError(domain: "FIRFirestoreErrorDomain", code: 7)

    // 예정일이 모두 지난 나이 — 알림은 걸리지 않는다
    private let first = Baby(id: "baby-a", name: "첫째", birthDate: Date().adding(days: -4_000), gender: .male)
    private let second = Baby(id: "baby-b", name: "둘째", birthDate: Date().adding(days: -3_650), gender: .female)

    private func visit(_ name: String, babyId: String) -> HospitalVisit {
        HospitalVisit(babyId: babyId, hospitalName: name, visitDate: Date().adding(days: -5))
    }

    private func load(_ baby: Baby) async {
        await vm.loadAll(userId: "owner-1", baby: baby).value
    }

    private func waitUntil(_ isReady: () -> Bool) async {
        let deadline = Date().addingTimeInterval(2)
        while !isReady(), Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    override func setUp() async throws {
        store.visitsByBaby = ["baby-a": [visit("하늘소아과", babyId: "baby-a")], "baby-b": [visit("바다치과", babyId: "baby-b")]]
    }

    func testShow_anotherBaby_clearsAtOnce() async {
        await load(first)
        vm.allergyRecords = [AllergyRecord(babyId: "baby-a", allergenName: "달걀")]
        vm.solidFoodActivities = [Activity(babyId: "baby-a", type: .feedingSolid, startTime: Date())]
        vm.show(first)
        XCTAssertEqual(vm.hospitalVisits.map(\.hospitalName), ["하늘소아과"], "같은 아기면 그대로")
        vm.show(second)
        XCTAssertTrue(vm.hospitalVisits.isEmpty)
        XCTAssertTrue(vm.allergyRecords.isEmpty, "형의 알레르기가 동생 것으로 보이지 않는다")
        XCTAssertTrue(vm.solidFoodActivities.isEmpty)
    }

    /// 첫째의 답이 둘째로 바꾼 뒤에 왔다 — 버리고, 둘째를 받는 중이라는 표시는 남는다.
    func testLoadAll_lateAnswerOfTheOtherBaby_isDropped() async {
        let late = AnswerGate(), slow = AnswerGate()
        store.heldAnswers = ["baby-a": late, "baby-b": slow]
        store.vaccinationsByBaby["baby-a"] = Vaccination.generateSchedule(babyId: "baby-a", birthDate: first.birthDate)
        store.milestonesByBaby["baby-a"] = Milestone.generateChecklist(babyId: "baby-a")
        let old = vm.loadAll(userId: "owner-1", baby: first)
        await waitUntil { store.loadCalls == ["baby-a"] }
        let new = vm.loadAll(userId: "owner-1", baby: second)
        late.open()
        await old.value
        XCTAssertTrue(vm.hospitalVisits.isEmpty)
        XCTAssertTrue(vm.vaccinations.isEmpty)
        XCTAssertTrue(vm.milestones.isEmpty)
        XCTAssertTrue(vm.isLoading, "둘째 것을 받는 중이다 — 「기록 없음」이 아니다")
        XCTAssertNil(vm.generateScheduleIfNeeded(for: second, userId: "owner-1"), "둘째의 답은 아직이다 — 만들면 두 벌이 된다")
        slow.open()
        await new.value
        XCTAssertEqual(vm.hospitalVisits.map(\.hospitalName), ["바다치과"])
        XCTAssertFalse(vm.isLoading)
    }

    /// 첫째의 건강 화면이 답을 기다리는 사이 둘째로 바꿨다 — 뒤늦게 이어진 첫째 화면이 둘째의 불러오기를 멈추지 않는다.
    /// 🩸 둘째의 접종 · 발달 · 병원 목록이 빈 채로 남아, 기록이 있는데 「기록 없음」으로 보였다.
    func testLateScreenOfTheOtherBaby_leavesTheNewOneLoading() async {
        let vm = HealthViewModel(firestoreService: store, reminders: MockHospitalReminders(), activities: MockActivityFirestore())
        let late = AnswerGate(), slow = AnswerGate()
        store.heldAnswers = ["baby-a": late, "baby-b": slow]
        let screen = Task { [first] in
            await vm.loadAll(userId: "owner-1", baby: first).value
            await vm.loadRecentSolidFoods(userId: "owner-1", baby: first)
        }
        await waitUntil { store.loadCalls == ["baby-a"] }
        let new = vm.loadAll(userId: "owner-1", baby: second)
        late.open()
        await screen.value
        XCTAssertTrue(vm.isLoading)
        slow.open()
        await new.value
        XCTAssertEqual(vm.hospitalVisits.map(\.hospitalName), ["바다치과"])
    }

    /// 앱 뿌리 · 홈 · 건강 화면이 같은 아기를 함께 불러도 서버에는 한 번만 묻는다. 다 받은 뒤에 부르면 새로 묻는다.
    func testLoadAll_sameBabyTogether_asksOnce() async {
        let both = [vm.loadAll(userId: "owner-1", baby: first), vm.loadAll(userId: "owner-1", baby: first)]
        for loading in both { await loading.value }
        XCTAssertEqual(store.loadCalls, ["baby-a"])
        XCTAssertFalse(vm.isLoading)
        await load(first)
        XCTAssertEqual(store.loadCalls, ["baby-a", "baby-a"])
    }

    /// 접종의 답을 기다리는 사이 병원 기록을 적었다 — 먼저 온 병원 답이 나중에 덮지 않는다.
    /// 🩸 저장은 됐는데 적은 기록이 목록에서 사라졌다(다시 불러올 때까지).
    func testSaveWhileLoading_staysOnScreen() async {
        let slow = AnswerGate()
        store.heldVaccinations = slow
        let loading = vm.loadAll(userId: "owner-1", baby: first)
        await waitUntil { !vm.hospitalVisits.isEmpty }
        await vm.saveHospitalVisit(visit("바다치과", babyId: "baby-a"), userId: "owner-1")
        slow.open()
        await loading.value
        XCTAssertEqual(Set(vm.hospitalVisits.map(\.hospitalName)), ["하늘소아과", "바다치과"])
    }

    /// 불러오는 사이 로그아웃했다 (점검표 73).
    func testSignOut_lateAnswers_areDropped() async {
        let allergies = MockAllergyFirestore()
        allergies.recordsResponse = [AllergyRecord(babyId: "baby-a", allergenName: "달걀")]
        let late = AnswerGate()
        store.heldAnswers["baby-a"] = late
        let activities = MockActivityFirestore()
        activities.activitiesByRange = [Activity(babyId: "baby-a", type: .feedingSolid, startTime: Date())]
        activities.heldAnswers["baby-a"] = late
        let vm = HealthViewModel(firestoreService: store, reminders: MockHospitalReminders(), allergies: allergies, activities: activities)
        let all = vm.loadAll(userId: "owner-1", baby: first)
        let foods = Task { [first] in await vm.loadRecentSolidFoods(userId: "owner-1", baby: first) }
        await waitUntil { !activities.fetchCalls.isEmpty && !store.loadCalls.isEmpty }
        vm.reset()
        late.open()
        await all.value
        await foods.value
        XCTAssertTrue(vm.hospitalVisits.isEmpty)
        XCTAssertTrue(vm.solidFoodActivities.isEmpty)
        XCTAssertFalse(vm.isLoading)
    }

    // MARK: - 접종 · 이정표 한 벌

    /// 비워 둔 목록을 「일정이 없다」로 읽으면 접종 일정이 한 벌 더 생긴다.
    func testSchedule_isMadeOnlyAfterLoading() async {
        vm.show(first)
        XCTAssertNil(vm.generateScheduleIfNeeded(for: first, userId: "owner-1"))
        XCTAssertTrue(store.savedSchedules.isEmpty, "아직 모르는 아기의 일정을 만들지 않는다")
        await load(first)
        await vm.generateScheduleIfNeeded(for: first, userId: "owner-1")?.value
        XCTAssertEqual(store.savedSchedules.count, 1)
        XCTAssertEqual(store.savedChecklists.count, 1)
        XCTAssertNil(vm.generateScheduleIfNeeded(for: second, userId: "owner-1"), "보고 있는 아기 것이 아니다")
        XCTAssertEqual(store.savedSchedules.count, 1)
    }

    /// 망이 없는 곳에서 이 기기로 처음 연 아기 — 받아 둔 것이 없다고 일정이 없는 것은 아니다.
    /// 🩸 빈 답을 「없다」로 읽어, 이미 일정이 있는 아기에게 접종 · 이정표가 한 벌 더 생겼다(망이 돌아오면 서버에도 올라간다).
    func testSchedule_isNotMadeWhileUnknown() async {
        store.isScheduleUnknown = true
        await load(first)
        XCTAssertNil(vm.generateScheduleIfNeeded(for: first, userId: "owner-1"))
        XCTAssertTrue(store.savedSchedules.isEmpty)
        XCTAssertTrue(store.savedChecklists.isEmpty)

        store.isScheduleUnknown = false
        await load(first)
        await vm.generateScheduleIfNeeded(for: first, userId: "owner-1")?.value
        XCTAssertEqual(store.savedSchedules.count, 1, "서버가 없다고 하면 만든다")
        XCTAssertEqual(store.savedChecklists.count, 1)
    }

    /// 망이 끊겨 접종 저장이 답을 못 받아도 이정표 저장은 함께 나간다.
    /// 🩸 접종의 답을 기다린 뒤 이정표를 보내, 망이 끊긴 채 새로 고치면 이정표가 한 벌 더 만들어졌다.
    func testSchedule_bothAreSentWithoutWaiting() async {
        await load(first)
        let noAnswer = AnswerGate()
        store.heldSaves = noAnswer
        let saving = vm.generateScheduleIfNeeded(for: first, userId: "owner-1")
        XCTAssertFalse(vm.vaccinations.isEmpty, "답을 기다리지 않고 바로 보인다")
        XCTAssertFalse(vm.milestones.isEmpty)
        await waitUntil { store.savedChecklists.count == 1 }
        XCTAssertEqual(store.savedSchedules.count, 1)
        XCTAssertEqual(store.savedChecklists.count, 1)
        noAnswer.open()
        await saving?.value
    }

    func testSchedule_slowAnswer_isKept() async {
        store.errorOnSaveVaccinations = ServerConfirmationError.timedOut
        store.errorOnSaveMilestones = ServerConfirmationError.timedOut
        await load(first)
        await vm.generateScheduleIfNeeded(for: first, userId: "owner-1")?.value
        XCTAssertFalse(vm.vaccinations.isEmpty, "기기에 남아 연결되면 들어간다")
        XCTAssertFalse(vm.milestones.isEmpty)
        XCTAssertNil(vm.errorMessage)
    }

    func testSchedule_refused_dropsOnlyWhatWasRefused() async {
        store.errorOnSaveMilestones = refused
        await load(first)
        await vm.generateScheduleIfNeeded(for: first, userId: "owner-1")?.value
        XCTAssertFalse(vm.vaccinations.isEmpty)
        XCTAssertTrue(vm.milestones.isEmpty)
        XCTAssertEqual(vm.errorMessage, "스케줄 생성에 실패했습니다. 잠시 후 다시 시도해 주세요.")
    }

    // MARK: - 지난 접종 한꺼번에 적기

    private func loadUnrecorded() async {
        store.vaccinationsByBaby = ["baby-a": [
            Vaccination(babyId: "baby-a", vaccine: .bcg, scheduledDate: Date().adding(days: -90)),
            Vaccination(babyId: "baby-a", vaccine: .hepB, scheduledDate: Date().adding(days: -60))
        ]]
        await load(first)
        XCTAssertEqual(vm.unrecordedPastVaccinations.count, 2)
    }

    func testBackfill_slowAnswer_isKept() async {
        await loadUnrecorded()
        store.errorOnSaveVaccinations = ServerConfirmationError.timedOut
        await vm.markAllUnrecordedPastComplete(userId: "owner-1")
        XCTAssertEqual(vm.completedVaccinations.count, 2)
        XCTAssertNil(vm.errorMessage)
    }

    func testBackfill_refused_goesBack() async {
        await loadUnrecorded()
        store.errorOnSaveVaccinations = refused
        await vm.markAllUnrecordedPastComplete(userId: "owner-1")
        XCTAssertEqual(vm.unrecordedPastVaccinations.count, 2)
        XCTAssertNotNil(vm.errorMessage)
    }

    /// 답을 기다리는 사이 둘째로 바꿨다 — 첫째의 접종이 둘째 목록에 나타나지 않는다.
    func testBackfill_refusedAfterSwitching_staysOutOfTheOtherBaby() async {
        await loadUnrecorded()
        let late = AnswerGate()
        store.heldSaves = late
        store.errorOnSaveVaccinations = refused
        let marking = Task { [vm] in await vm.markAllUnrecordedPastComplete(userId: "owner-1") }
        await waitUntil { store.savedSchedules.count == 1 }
        vm.show(second)
        late.open()
        await marking.value
        XCTAssertTrue(vm.vaccinations.isEmpty)
    }
}

/// 일기 · 성장 · 통계 · 패턴 · AI 답도 앞 아기나 앞사람 것이 섞이지 않는다.
@MainActor
final class ScreenBabySwitchTests: XCTestCase {
    private let records = MockActivityFirestore()
    private let diaries = MockDiaryFirestore()
    private let growths = MockGrowthFirestore()

    override func setUp() async throws {
        records.rangeByBaby = ["baby-a": [feeding("baby-a"), feeding("baby-a")], "baby-b": [feeding("baby-b")]]
        diaries.entriesByBaby = ["baby-a": [DiaryEntry(babyId: "baby-a")], "baby-b": [DiaryEntry(babyId: "baby-b")]]
        growths.recordsByBaby = ["baby-a": [GrowthRecord(babyId: "baby-a")], "baby-b": [GrowthRecord(babyId: "baby-b")]]
    }

    private func feeding(_ babyId: String) -> Activity {
        Activity(babyId: babyId, type: .feedingBottle, startTime: Date().adding(days: -2))
    }

    private func waitUntil(_ isReady: () -> Bool) async {
        let deadline = Date().addingTimeInterval(2)
        while !isReady(), Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// 첫째를 보다가 둘째로 바꿨다 — 바로 비우고, 첫째의 늦은 답은 버리고, 둘째 것만 남는다.
    private func checkSwitch(
        load: @escaping @MainActor (String) async -> Void, hold: ([String: AnswerGate]) -> Void, asked: () -> Int,
        shown: () -> Int, isLoading: () -> Bool, counts: (first: Int, second: Int), line: UInt = #line
    ) async {
        await load("baby-a")
        XCTAssertEqual(shown(), counts.first, line: line)
        let late = AnswerGate(), slow = AnswerGate()
        hold(["baby-a": late, "baby-b": slow])
        let before = asked()
        let old = Task { await load("baby-a") }
        await waitUntil { asked() == before + 1 }
        let new = Task { await load("baby-b") }
        await waitUntil { asked() == before + 2 }
        XCTAssertEqual(shown(), 0, "답을 기다리지 않고 비운다", line: line)
        late.open()
        await old.value
        XCTAssertEqual(shown(), 0, "첫째의 늦은 답은 버린다", line: line)
        XCTAssertTrue(isLoading(), "둘째 것을 받는 중이다", line: line)
        slow.open()
        await new.value
        XCTAssertEqual(shown(), counts.second, line: line)
        XCTAssertFalse(isLoading(), line: line)
    }

    func testDiary_switch() async {
        let vm = DiaryViewModel(firestoreService: diaries)
        await checkSwitch(
            load: { await vm.loadEntries(userId: "owner-1", babyId: $0) }, hold: { diaries.heldAnswers = $0 },
            asked: { diaries.fetchCalls.count }, shown: { vm.entries.count }, isLoading: { vm.isLoading }, counts: (1, 1)
        )
        XCTAssertEqual(vm.entries.first?.babyId, "baby-b")
    }

    func testGrowth_switch() async {
        let vm = GrowthViewModel(firestoreService: growths)
        await checkSwitch(
            load: { await vm.loadRecords(userId: "owner-1", babyId: $0) }, hold: { growths.heldAnswers = $0 },
            asked: { growths.fetchCalls.count }, shown: { vm.records.count }, isLoading: { vm.isLoading }, counts: (1, 1)
        )
        XCTAssertEqual(vm.records.first?.babyId, "baby-b")
    }

    func testStats_switch() async {
        let vm = StatsViewModel(activities: records, growth: growths)
        await checkSwitch(
            load: { await vm.loadStats(userId: "owner-1", babyId: $0) }, hold: { records.heldAnswers = $0 },
            asked: { records.fetchCalls.count }, shown: { vm.weeklyActivities.count }, isLoading: { vm.isLoading }, counts: (2, 1)
        )
        XCTAssertEqual(vm.spanningActivities.map(\.babyId), ["baby-b"])
    }

    func testPattern_switch() async {
        let vm = PatternReportViewModel(activities: records)
        await checkSwitch(
            load: { await vm.loadReport(userId: "owner-1", babyId: $0) }, hold: { records.heldAnswers = $0 },
            asked: { records.fetchCalls.count }, shown: { vm.report?.feeding.totalCount ?? 0 }, isLoading: { vm.isLoading }, counts: (2, 1)
        )
    }

    /// 불러오는 사이 로그아웃했다 (점검표 73).
    func testSignOut_lateAnswers_areDropped() async {
        let diary = DiaryViewModel(firestoreService: diaries)
        let stats = StatsViewModel(activities: records, growth: growths)
        let pattern = PatternReportViewModel(activities: records)
        let late = AnswerGate()
        records.heldAnswers["baby-a"] = late
        diaries.heldAnswers["baby-a"] = late
        let asking = [
            Task { await diary.loadEntries(userId: "owner-1", babyId: "baby-a") },
            Task { await stats.loadStats(userId: "owner-1", babyId: "baby-a") },
            Task { await pattern.loadReport(userId: "owner-1", babyId: "baby-a") }
        ]
        await waitUntil { diaries.fetchCalls.count == 1 && records.fetchCalls.count == 2 }
        for vm in [diary, stats, pattern] as [any UserScoped] { vm.reset() }
        late.open()
        for task in asking { await task.value }
        XCTAssertTrue(diary.entries.isEmpty)
        XCTAssertTrue(stats.weeklyActivities.isEmpty)
        XCTAssertNil(pattern.report)
        XCTAssertFalse(diary.isLoading || stats.isLoading || pattern.isLoading)
    }

    /// 병원 리포트는 성장 기록을 들고 있으면 다시 묻지 않는다 — 아기가 바뀌면 비운다.
    /// 🩸 병원 기록을 연 채 아기를 바꾸면 둘째의 리포트와 PDF 에 첫째의 키와 몸무게가 실렸다.
    func testHospitalReport_forgetsTheOtherBabysGrowth() {
        let vm = HospitalReportViewModel()
        let first = Baby(id: "baby-a", name: "첫째", birthDate: Date(), gender: .male)
        vm.prepare(for: first)
        vm.growthRecords = [GrowthRecord(babyId: "baby-a")]
        vm.prepare(for: first)
        XCTAssertEqual(vm.growthRecords.count, 1, "같은 아기면 그대로")
        vm.prepare(for: Baby(id: "baby-b", name: "둘째", birthDate: Date(), gender: .female))
        XCTAssertTrue(vm.growthRecords.isEmpty)
    }

    // MARK: - AI 답

    /// 열쇠는 이 기기의 것을 잠깐 쓰고 지운다.
    private func useTestKey() {
        UserDefaults.standard.set("시험", forKey: "ai_api_key")
        addTeardownBlock { @MainActor in AIAdviceViewModel().apiKey = "" }
    }

    func testAIChat_answerAfterSignOut_isDropped() async {
        useTestKey()
        let late = AnswerGate()
        var isAsked = false
        let vm = AIAdviceViewModel(ask: { _, _, _ in
            await MainActor.run { isAsked = true }
            await late.wait()
            return "앞사람 아기 이야기"
        })
        let asking = Task { await vm.send("잠을 안 자요") }
        await waitUntil { isAsked }
        vm.reset()
        late.open()
        await asking.value
        XCTAssertTrue(vm.messages.isEmpty)
        XCTAssertFalse(vm.isLoading)
    }

    func testPatternInsight_answerAfterSwitching_isDropped() async {
        useTestKey()
        let late = AnswerGate()
        var isAsked = false
        let vm = PatternReportViewModel(activities: records, ask: { _, _, _ in
            await MainActor.run { isAsked = true }
            await late.wait()
            return "첫째 이야기"
        })
        await vm.loadReport(userId: "owner-1", babyId: "baby-a")
        let asking = Task { await vm.requestAIInsight(babyName: "첫째", babyAge: "3세", gender: "남아") }
        await waitUntil { isAsked }
        await vm.loadReport(userId: "owner-1", babyId: "baby-b")
        late.open()
        await asking.value
        XCTAssertNil(vm.aiInsight)
        XCTAssertFalse(vm.isLoadingAI)
    }
}
