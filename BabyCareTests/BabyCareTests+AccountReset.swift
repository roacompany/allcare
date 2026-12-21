import XCTest
@testable import BabyCare

/// 계정 전환/로그아웃 시 사용자 스코프 상태 초기화 회귀 테스트 (버그①: 이전 계정 기록 잔존).
final class AccountResetTests: XCTestCase {

    // MARK: - BabyViewModel.reset

    @MainActor
    func test_babyReset_clearsBabiesAndSelection() {
        let vm = BabyViewModel()
        vm.babies = [Baby(name: "A", birthDate: Date(), gender: .male)]
        vm.selectedBaby = vm.babies.first
        vm.errorMessage = "stale"

        vm.reset()

        XCTAssertTrue(vm.babies.isEmpty)
        XCTAssertNil(vm.selectedBaby)
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - resolveSelection (stale selectedBaby 방지)

    @MainActor
    func test_resolveSelection_keepsValidCurrent() {
        let a = Baby(name: "A", birthDate: Date(), gender: .male)
        let b = Baby(name: "B", birthDate: Date(), gender: .female)
        let picked = BabyViewModel.resolveSelection(current: a, in: [a, b])
        XCTAssertEqual(picked?.id, a.id)
    }

    @MainActor
    func test_resolveSelection_replacesStaleWithFirst() {
        // 이전 계정의 selectedBaby(old)가 새 계정 목록에 없음 → 새 목록 첫 아기로 교체
        let old = Baby(name: "이전계정아기", birthDate: Date(), gender: .male)
        let new1 = Baby(name: "새계정아기1", birthDate: Date(), gender: .female)
        let new2 = Baby(name: "새계정아기2", birthDate: Date(), gender: .male)
        let picked = BabyViewModel.resolveSelection(current: old, in: [new1, new2])
        XCTAssertEqual(picked?.id, new1.id)
        XCTAssertNotEqual(picked?.id, old.id)
    }

    @MainActor
    func test_resolveSelection_nilCurrentPicksFirst() {
        let a = Baby(name: "A", birthDate: Date(), gender: .male)
        XCTAssertEqual(BabyViewModel.resolveSelection(current: nil, in: [a])?.id, a.id)
    }

    @MainActor
    func test_resolveSelection_emptyListReturnsNil() {
        let a = Baby(name: "A", birthDate: Date(), gender: .male)
        XCTAssertNil(BabyViewModel.resolveSelection(current: a, in: []))
    }

    // MARK: - PregnancyViewModel.reset

    @MainActor
    func test_pregnancyReset_clearsAllCollections() {
        let vm = PregnancyViewModel()
        vm.activePregnancy = Pregnancy(lmpDate: nil, dueDate: nil, fetusCount: 1, babyNickname: "t")
        vm.kickSessions = [KickSession(pregnancyId: "p1")]
        vm.vitalEntries = [PregnancyVitalEntry(pregnancyId: "p1", glucose: 90)]
        vm.contractionSessions = [ContractionSession(pregnancyId: "p1")]
        vm.errorMessage = "stale"

        vm.reset()

        XCTAssertNil(vm.activePregnancy)
        XCTAssertTrue(vm.kickSessions.isEmpty)
        XCTAssertTrue(vm.vitalEntries.isEmpty)
        XCTAssertTrue(vm.contractionSessions.isEmpty)
        XCTAssertNil(vm.currentKickSession)
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - 전부 비운다 (점검표 73)

    /// AppState 에 있는 것은 모두 스스로 비운다 — 새로 더하고 목록에 안 넣으면 여기서 빨강.
    @MainActor
    func testEveryViewModelIsUserScoped() {
        let emptied = AppState.shared.userScoped.map { ObjectIdentifier($0) }
        for child in Mirror(reflecting: AppState.shared).children {
            XCTAssertTrue(emptied.contains(ObjectIdentifier(child.value as AnyObject)),
                          "\(child.label ?? "?") 를 로그아웃 때 비우지 않는다")
        }
    }

    /// 칸마다 앞사람의 것을 채우고 로그아웃하면 어디에도 그 값이 없다 — 칸 이름이 아니라 값으로 잰다.
    @MainActor
    func testSignOut_leavesNothing() {
        let state = AppState.shared
        fill(state)
        let held = Mirror(reflecting: state).children.map { ($0.label ?? "?", $0.value) }
        for (name, object) in held {
            XCTAssertFalse(places(of: former, in: object).isEmpty, "\(name) 에 채운 것이 없다 — 시험이 재지 못한다")
        }

        state.resetUserScopedState()

        for (name, object) in held {
            XCTAssertEqual(places(of: former, in: object), [], "\(name) 에 앞사람의 것이 남았다")
        }
        XCTAssertFalse(state.health.pendingOpenGrowth)
        XCTAssertFalse(state.announcement.pendingOpenFromPush)
        XCTAssertFalse(state.activity.medicationPromptPending)
    }

    private let former = "앞사람"

    /// 그 값이 남아 있는 칸들 — 안쪽까지 들여다본다.
    private func places(of marker: String, in object: Any) -> [String] {
        Mirror(reflecting: object).children.compactMap { child in
            var contents = ""
            dump(child.value, to: &contents)
            return contents.contains(marker) ? child.label : nil
        }
    }

    @MainActor
    private func fill(_ state: AppState) {
        let baby = Baby(id: former, name: former, birthDate: Date().adding(days: -100), gender: .female)
        let record = Activity(babyId: former, type: .feedingSolid, startTime: Date())
        let visit = HospitalVisit(babyId: former, hospitalName: former)
        let vaccination = Vaccination(babyId: former, vaccine: .bcg, scheduledDate: Date())
        let todo = TodoItem(title: former, dueDate: Date())

        state.auth.email = former
        state.baby.babies = [baby]
        state.baby.selectedBaby = baby
        state.baby.babyName = former

        state.activity.todayActivities = [record]
        state.activity.recentWeekActivities = [record]
        state.activity.recentTemperatureActivities = [record]
        state.activity.inventoryActivities = [record]
        state.activity.note = former
        state.activity.knownRecords = [record]
        state.activity.currentBabyName = former
        state.activity.medicationPromptPending = true

        state.calendar.activitiesForDate = [record]
        state.calendar.hospitalVisitsForDate = [visit]
        state.calendar.vaccinationsForDate = [vaccination]
        state.calendar.todosForDate = [todo]

        state.todo.todos = [todo]
        state.todo.completedTodosCache = [todo]
        state.todo.title = former
        state.todo.editingTodo = todo

        state.stats.weeklyActivities = [record]
        state.stats.spanningActivities = [record]

        state.diary.entries = [DiaryEntry(babyId: former)]
        state.diary.startEditing(DiaryEntry(babyId: former, content: former, photoURLs: [former]))

        state.product.products = [BabyProduct(name: former, category: .diaper)]
        state.product.name = former
        state.product.searchText = former

        state.health.vaccinations = [vaccination]
        state.health.milestones = [Milestone(babyId: former, category: .motor, title: former)]
        state.health.hospitalVisits = [visit]
        state.health.allergyRecords = [AllergyRecord(babyId: former, allergenName: former)]
        state.health.solidFoodActivities = [record]
        state.health.pendingOpenGrowth = true

        state.routine.routines = [Routine(name: former)]
        state.routine.routineName = former
        state.routine.editingRoutine = Routine(name: former)

        state.aiAdvice.messages = [.init(role: .user, content: former)]
        state.aiAdvice.inputText = former
        state.aiAdvice.currentBaby = baby

        state.announcement.announcements = [AnnouncementViewModel.newAnnouncement(
            title: former, content: former, priority: .normal, isActive: true, now: Date()
        )]
        state.announcement.allAnnouncements = state.announcement.announcements
        state.announcement.pendingOpenFromPush = true

        state.patternReport.aiInsight = former
        state.patternReport.feedingPredictionText = former

        let purchase = PurchaseRecord(productId: former, productName: former, category: .diaper, price: 1)
        state.purchase.records = [purchase]
        state.purchase.editingRecord = purchase

        state.hospitalReport.cachedReport = AIReport(summary: former, keyChanges: [], checklistItems: [], generatedAt: Date())
        state.hospitalReport.state = .failed(former)
        state.hospitalReport.growthRecords = [GrowthRecord(babyId: former)]
        state.hospitalReport.vaccinations = [vaccination]
        state.hospitalReport.pdfURL = URL(fileURLWithPath: "/tmp").appendingPathComponent(former)

        let badge = Badge(id: "feeding100", category: .aggregate, earnedByUserId: former, babyId: former,
                          earnedAt: Date(), earnedAtDateUTC: "2027-05-01", conditionVersion: 1)
        state.badgePresenter.enqueue([badge, badge])

        state.insight.refresh(todayActivities: [], recentActivities: [], recentTemperatureActivities: [], baby: baby,
                              pendingMilestones: [Milestone(babyId: former, category: .motor, title: former, expectedAgeMonths: 12)])
        state.pregnancy.activePregnancy = Pregnancy(lmpDate: nil, dueDate: nil, fetusCount: 1, babyNickname: former)
    }

    // MARK: - OfflineQueue.clear (cross-account replay 차단)

    @MainActor
    func test_offlineQueueClear_emptiesQueue() {
        let queue = OfflineQueue()
        queue.clear()  // 선행 상태 제거(테스트 격리)
        queue.enqueue(PendingOperation(
            id: "op1", timestamp: Date(), type: .create,
            collectionPath: "users/old/babies", documentId: "d1", jsonData: nil
        ))
        XCTAssertEqual(queue.pendingCount, 1)

        queue.clear()

        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertTrue(queue.operations.isEmpty)
    }
}
