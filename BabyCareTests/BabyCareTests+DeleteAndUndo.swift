import FirebaseFirestore
import XCTest
@testable import BabyCare

/// 지우기 · 고치기 — 화면은 바로 바뀌고, 서버가 거부하면 그 기록만 제자리로 돌아오며 까닭을 말한다 (점검표 126 · 127 · 189).
///
/// 🩸 캘린더에서 지우다 거부돼도 지워진 것처럼 보였고, 까닭은 나중에 연 기록 창에서 엉뚱하게 떴다.
@MainActor
final class DeleteAndUndoTests: XCTestCase {
    private let denied = NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue)
    private let store = MockActivityFirestore()
    private lazy var vm = ActivityViewModel(firestoreService: store)

    private lazy var milk = record(.feedingBottle, hoursAgo: 1)
    private lazy var wet = record(.diaperWet, hoursAgo: 2)
    private lazy var bath = record(.bath, hoursAgo: 3)

    private func record(_ type: Activity.ActivityType, hoursAgo: Double) -> Activity {
        Activity(babyId: "baby-a", type: type, startTime: Date().addingTimeInterval(-hoursAgo * 3_600))
    }

    private func baby(_ id: String, _ name: String) -> Baby {
        Baby(id: id, name: name, birthDate: Date().adding(days: -100), gender: .female)
    }

    // MARK: - 지우기

    func testDelete_rejected_putsOnlyThatRecordBack() async {
        vm.todayActivities = [milk, wet, bath]
        vm.deriveLatestActivities()
        let dirty = record(.diaperDirty, hoursAgo: 0)
        store.errorOnDelete = denied
        store.whileWaiting = { [self] in
            XCTAssertEqual(vm.todayActivities.map(\.id), [milk.id, bath.id], "누르자마자 사라진다")
            XCTAssertNil(vm.lastDiaper, "마지막 기저귀도 서버를 기다리지 않는다")
            vm.todayActivities.insert(dirty, at: 0)   // 기다리는 사이 하나 더 적었다
        }
        let reason = await vm.deleteActivity(wet, userId: "owner-1")
        XCTAssertEqual(reason, "기록을 지우지 못했습니다. 이 아기의 기록을 바꿀 권한이 없습니다. 가족 공유가 끝났는지 확인해 주세요.")
        XCTAssertEqual(vm.todayActivities.map(\.id), [dirty.id, milk.id, wet.id, bath.id], "그사이 적은 것은 남고 제자리로")
        XCTAssertEqual(vm.lastDiaper?.id, dirty.id)
        XCTAssertNil(vm.errorMessage, "나중에 연 기록 창에서 뜨지 않는다")
    }

    /// 망이 약한 것은 실패가 아니다 — 기기에서는 지워졌고 연결되면 서버에서도 지워진다.
    func testDelete_slowAnswer_isDone() async {
        vm.todayActivities = [milk, wet]
        store.errorOnDelete = ServerConfirmationError.timedOut
        let reason = await vm.deleteActivity(wet, userId: "owner-1")
        XCTAssertNil(reason)
        XCTAssertEqual(vm.todayActivities.map(\.id), [milk.id])
    }

    /// 지난 날 기록도 들고 있는 목록 모두에서 빠진다 — 안 빼면 「마지막 수유」와 열 경고가 지운 기록을 본다.
    func testDelete_leavesEveryList() async {
        let fever = record(.temperature, hoursAgo: 1), pumped = record(.feedingPumping, hoursAgo: 30)
        let last = record(.feedingBottle, hoursAgo: 26), before = record(.feedingBottle, hoursAgo: 30)
        vm.todayActivities = [fever]
        vm.recentTemperatureActivities = [fever]
        vm.recentWeekActivities = [last, before, pumped]
        vm.inventoryActivities = [pumped]
        vm.deriveLatestActivities()
        XCTAssertEqual(vm.lastFeeding?.id, last.id)
        for gone in [fever, last, pumped] { _ = await vm.deleteActivity(gone, userId: "owner-1") }
        XCTAssertTrue(vm.todayActivities.isEmpty)
        XCTAssertTrue(vm.recentTemperatureActivities.isEmpty)
        XCTAssertEqual(vm.recentWeekActivities.map(\.id), [before.id])
        XCTAssertTrue(vm.inventoryActivities.isEmpty)
        XCTAssertEqual(vm.lastFeeding?.id, before.id)
    }

    /// 🩸 지우면 위젯의 나이가 빈칸이 되고, 기록 창을 연 적이 없으면 이름이 「아기」로 바뀌었다.
    func testDelete_keepsTheNameAndAgeOnTheWidget() async {
        let baby = baby("baby-a", "하나")
        store.activitiesByDate = [wet]
        await vm.loadTodayActivities(userId: "owner-1", baby: baby).value
        XCTAssertNotNil(WidgetDataStore.lastDiaperTime)
        await vm.deleteActivity(wet, userId: "owner-1")
        XCTAssertEqual(WidgetDataStore.babyName, "하나")
        XCTAssertEqual(WidgetDataStore.babyAge, baby.ageText)
        XCTAssertNil(WidgetDataStore.lastDiaperTime)
    }

    /// 기다리는 사이 쌍둥이를 골랐다 — 형의 기록이 동생 목록에 끼지 않는다.
    func testDelete_rejectedAfterChoosingAnotherBaby_staysOut() async {
        store.todayByBaby = ["baby-a": [wet]]
        await vm.loadTodayActivities(userId: "owner-1", baby: baby("baby-a", "하나")).value
        store.errorOnDelete = denied
        store.whileWaiting = { [self] in vm.loadTodayActivities(userId: "owner-1", baby: baby("baby-b", "두리")) }
        let reason = await vm.deleteActivity(wet, userId: "owner-1")
        XCTAssertNotNil(reason)
        XCTAssertTrue(vm.todayActivities.isEmpty)
    }

    /// 기다리는 사이 로그아웃했다 — 앞사람의 기록이 비운 목록에 되살아나지 않는다.
    func testDelete_rejectedAfterSignOut_staysOut() async {
        store.todayByBaby = ["baby-a": [wet]]
        await vm.loadTodayActivities(userId: "owner-1", baby: baby("baby-a", "하나")).value
        store.errorOnDelete = denied
        store.whileWaiting = { [self] in vm.reset() }
        await vm.deleteActivity(wet, userId: "owner-1")
        XCTAssertTrue(vm.todayActivities.isEmpty)
    }

    // MARK: - 고치기

    func testUpdate_rejected_putsTheOriginalBack() async {
        vm.todayActivities = [milk, wet]
        vm.recentWeekActivities = [milk]
        var edited = milk
        edited.amount = 150
        store.errorOnUpdate = denied
        store.whileWaiting = { [self] in
            XCTAssertEqual(vm.todayActivities.map(\.amount), [150, nil])
            XCTAssertEqual(vm.recentWeekActivities.map(\.amount), [150], "지난 7일 목록도 함께")
            vm.todayActivities.insert(bath, at: 0)   // 자리가 밀렸다
        }
        let reason = await vm.updateActivity(edited, userId: "owner-1")
        XCTAssertEqual(reason, "기록을 고치지 못했습니다. 이 아기의 기록을 바꿀 권한이 없습니다. 가족 공유가 끝났는지 확인해 주세요.")
        XCTAssertEqual(vm.todayActivities.map(\.id), [bath.id, milk.id, wet.id])
        XCTAssertEqual(vm.todayActivities.map(\.amount), [nil, nil, nil])
        XCTAssertEqual(vm.recentWeekActivities.map(\.amount), [nil])
        XCTAssertNil(vm.errorMessage)
    }

    func testUpdate_slowAnswer_isDone() async {
        vm.todayActivities = [milk]
        var edited = milk
        edited.amount = 150
        store.errorOnUpdate = ServerConfirmationError.timedOut
        let reason = await vm.updateActivity(edited, userId: "owner-1")
        XCTAssertNil(reason)
        XCTAssertEqual(vm.todayActivities.map(\.amount), [150])
    }

    // MARK: - 캘린더

    func testCalendar_rejected_comesBackOnlyToItsDay() async {
        let calendar = CalendarViewModel()
        calendar.activitiesForDate = [milk, wet]
        let reason = await calendar.change(wet, to: nil) {
            XCTAssertEqual(calendar.activitiesForDate.map(\.id), [self.milk.id], "누르자마자 사라진다")
            return "까닭"
        }
        XCTAssertEqual(reason, "까닭")
        XCTAssertEqual(calendar.activitiesForDate.map(\.id), [milk.id, wet.id])

        _ = await calendar.change(wet, to: nil) {
            calendar.selectedDate = calendar.selectedDate.adding(days: -1)   // 기다리는 사이 다른 날로 옮겼다
            calendar.activitiesForDate = []
            return "까닭"
        }
        XCTAssertTrue(calendar.activitiesForDate.isEmpty, "다른 날 목록에 끼지 않는다")
    }

    /// 그 날 정오에 적은 것 — 「한 시간 전」은 자정 직후에 어제가 된다.
    private func atNoon(_ activity: Activity, on day: Date) -> Activity {
        var noon = activity
        noon.startTime = day.startOfDay.addingTimeInterval(12 * 3_600)
        return noon
    }

    func testCalendar_accepted_staysChanged() async {
        let calendar = CalendarViewModel()
        let noon = atNoon(milk, on: calendar.selectedDate)
        calendar.activitiesForDate = [noon, wet]
        var edited = noon
        edited.amount = 150
        let edit = await calendar.change(noon, to: edited) { nil }
        XCTAssertNil(edit)
        XCTAssertEqual(calendar.activitiesForDate.map(\.amount), [150, nil])
        let delete = await calendar.change(wet, to: nil) { nil }
        XCTAssertNil(delete)
        XCTAssertEqual(calendar.activitiesForDate.map(\.id), [noon.id])
    }

    func testCalendar_rejectedAfterSignOut_staysOut() async {
        let calendar = CalendarViewModel()
        calendar.show(babyId: milk.babyId)
        calendar.activitiesForDate = [milk, wet]
        let failure = await calendar.change(milk, to: nil) { calendar.reset(); return "안 됐다" }
        XCTAssertNotNil(failure)
        XCTAssertTrue(calendar.activitiesForDate.isEmpty)
    }

    /// 다른 날로 고치면 이 날에서는 빠진다.
    func testCalendar_editedToAnotherDay_leavesThisDay() async {
        let calendar = CalendarViewModel()
        let noon = atNoon(milk, on: calendar.selectedDate)
        calendar.activitiesForDate = [noon, wet]
        var moved = noon
        moved.startTime = noon.startTime.adding(days: -1)
        _ = await calendar.change(noon, to: moved) { nil }
        XCTAssertEqual(calendar.activitiesForDate.map(\.id), [wet.id])
    }

    // MARK: - 묻는 글

    func testDeleteQuestion_saysWhichRecord() {
        let at = Calendar.current.date(bySettingHour: 15, minute: 20, second: 0, of: Date()) ?? Date()
        func question(_ type: Activity.ActivityType, _ fill: (inout Activity) -> Void = { _ in }) -> String {
            var activity = Activity(babyId: "baby-a", type: type, startTime: at)
            fill(&activity)
            return DeleteQuestion.record(activity)
        }
        XCTAssertEqual(question(.feedingBottle) { $0.amount = 120 }, "오후 3:20 분유 120ml를 지울까요?")
        XCTAssertEqual(question(.feedingBreast) { $0.duration = 900 }, "오후 3:20 모유 15분을 지울까요?")
        XCTAssertEqual(question(.diaperWet), "오후 3:20 소변을 지울까요?")
        XCTAssertEqual(question(.temperature) { $0.temperature = 38.5 }, "오후 3:20 체온 38.5도를 지울까요?")
        XCTAssertEqual(question(.medication) { $0.medicationName = "해열제"; $0.medicationDosage = "5ml" },
                       "오후 3:20 투약 해열제 5ml를 지울까요?")
        XCTAssertEqual(question(.feedingSolid) { $0.foodName = "소고기미음" }, "오후 3:20 이유식 소고기미음을 지울까요?")
        XCTAssertEqual(question(.unknown), "오후 3:20 기록을 지울까요?")
    }
}

/// 병원 기록 지우기 — 지우는 순간 알림도 함께 사라지고, 안 되면 둘 다 돌아온다 (점검표 205).
///
/// 🩸 밀어서 지우면 저장 창이 건 다음 방문 알림이 남았고, 망이 끊기면 두 알림이 다 남았다.
@MainActor
final class HospitalVisitDeleteTests: XCTestCase {
    private let store = MockHealthFirestore()
    private let reminders = MockHospitalReminders()
    private lazy var vm = HealthViewModel(firestoreService: store, reminders: reminders)
    private let first = Baby(id: "baby-a", name: "첫째", birthDate: Date().adding(days: -1_100), gender: .male)
    private let second = Baby(id: "baby-b", name: "둘째", birthDate: Date().adding(days: -60), gender: .female)

    override func setUp() async throws { vm.show(first) }

    private lazy var checkup = visit("하늘소아과", daysAhead: 5)
    private lazy var dental = visit("바다치과", daysAhead: 9)

    private func visit(_ name: String, daysAhead: Int) -> HospitalVisit {
        HospitalVisit(babyId: "baby-a", hospitalName: name, visitDate: Date().adding(days: daysAhead))
    }

    private func save(_ visits: HospitalVisit...) async {
        for visit in visits { await vm.saveHospitalVisit(visit, userId: "owner-1") }
    }

    func testSave_setsItsReminders() async {
        await save(checkup)
        XCTAssertEqual(reminders.pending, [checkup.id])
    }

    func testDelete_dropsTheRemindersRightAway() async {
        await save(checkup, dental)
        store.whileWaiting = { [self] in
            XCTAssertEqual(vm.hospitalVisits.map(\.id), [dental.id])
            XCTAssertEqual(reminders.pending, [dental.id], "서버 답을 기다리지 않는다")
        }
        let reason = await vm.deleteHospitalVisit(checkup, userId: "owner-1")
        XCTAssertEqual(store.deleteCalls, [checkup.id])
        XCTAssertEqual(reminders.pending, [dental.id])
        XCTAssertNil(reason)
    }

    func testDelete_rejected_bringsBackVisitAndReminders() async {
        await save(checkup, dental)
        let before = vm.hospitalVisits.map(\.id)
        store.errorOnDelete = NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue)
        let reason = await vm.deleteHospitalVisit(checkup, userId: "owner-1")
        XCTAssertEqual(vm.hospitalVisits.map(\.id), before)
        XCTAssertEqual(reminders.pending, [checkup.id, dental.id])
        XCTAssertEqual(reason,
                       "병원 기록을 지우지 못했습니다. 이 아기의 기록을 바꿀 권한이 없습니다. 가족 공유가 끝났는지 확인해 주세요.")
        XCTAssertNil(vm.errorMessage, "남겨 두면 다른 화면에서 뜬다")
    }

    /// 지우기를 기다리는 사이 둘째로 바꿨다 — 첫째의 기록이 둘째 목록에 끼지 않고, 알림에는 첫째 이름이 그대로 실린다.
    func testDelete_rejectedAfterSwitching_staysOutOfTheOtherBaby() async {
        await save(checkup)
        store.errorOnDelete = NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue)
        store.whileWaiting = { [self] in vm.show(second) }
        let reason = await vm.deleteHospitalVisit(checkup, userId: "owner-1")
        XCTAssertNotNil(reason)
        XCTAssertTrue(vm.hospitalVisits.isEmpty)
        XCTAssertEqual(reminders.babyNames, [checkup.id: "첫째"])
    }

    /// 방문일을 지난날로 고치면 걸려 있던 알림도 사라진다.
    func testEdit_toAPastDay_dropsTheOldReminder() async {
        await save(checkup)
        var moved = checkup
        moved.visitDate = Date().adding(days: -1)
        await save(moved)
        XCTAssertTrue(reminders.pending.isEmpty)
    }

    /// 캘린더에서 둘째로 바꾸고 예약을 넣었다 — 알림은 둘째 이름으로 온다.
    func testSave_reminderCarriesTheShownBabysName() async {
        vm.show(second)
        var visit = checkup
        visit.babyId = second.id
        await vm.saveHospitalVisit(visit, userId: "owner-1")
        XCTAssertEqual(reminders.babyNames, [visit.id: "둘째"])
    }

    func testDelete_slowAnswer_isDone() async {
        await save(checkup)
        store.errorOnDelete = ServerConfirmationError.timedOut
        let reason = await vm.deleteHospitalVisit(checkup, userId: "owner-1")
        XCTAssertTrue(vm.hospitalVisits.isEmpty)
        XCTAssertTrue(reminders.pending.isEmpty)
        XCTAssertNil(reason)
    }

    func testDeleteQuestion_saysWhichVisit() {
        var visit = checkup
        visit.visitDate = Calendar.current.date(from: DateComponents(year: 2027, month: 4, day: 15, hour: 10)) ?? Date()
        XCTAssertEqual(DeleteQuestion.hospitalVisit(visit), "하늘소아과 4월 15일 기록을 지울까요?")
    }
}

/// 일기 · 알레르기 · 루틴 · 할 일 지우기 — 고른 것만 바로 빠지고, 안 되면 그것만 제자리로 (점검표 218 · 236).
@MainActor
final class ListDeleteTests: XCTestCase {
    private let rejection = NSError(
        domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue
    )
    private let noPermission = "이 아기의 기록을 바꿀 권한이 없습니다. 가족 공유가 끝났는지 확인해 주세요."

    private func allergy(_ name: String) -> AllergyRecord { AllergyRecord(babyId: "baby-a", allergenName: name) }

    // MARK: - 알레르기

    func testDeleteAllergy_rejected_restoresRow() async {
        let store = MockAllergyFirestore()
        let vm = HealthViewModel(allergies: store)
        vm.show(Baby(id: "baby-a", name: "첫째", birthDate: Date(), gender: .male))
        let milk = allergy("우유"), egg = allergy("계란")
        vm.allergyRecords = [milk, egg]
        store.errorOnDelete = rejection
        store.whileWaiting = { XCTAssertEqual(vm.allergyRecords.map(\.id), [egg.id], "서버 답을 기다리지 않는다") }

        let reason = await vm.deleteAllergyRecord(userId: "owner-1", babyId: "baby-a", recordId: milk.id)
        XCTAssertEqual(vm.allergyRecords.map(\.id), [milk.id, egg.id])
        XCTAssertEqual(reason, "알레르기 기록을 지우지 못했습니다. \(noPermission)")
        XCTAssertNil(vm.errorMessage, "남겨 두면 다른 화면에서 뜬다")
    }

    /// 화면과 「식품 안전」이 같은 목록을 본다(점검표 224).
    func testSaveAllergy_updatesFoodSafety() async throws {
        let vm = HealthViewModel(allergies: MockAllergyFirestore())
        vm.solidFoodActivities = (1...3).map { daysAgo in
            Activity(babyId: "baby-a", type: .feedingSolid, startTime: Date().adding(days: -daysAgo),
                     foodName: "두부", foodReaction: .good)
        }
        XCTAssertEqual(vm.foodSafetyEntries.first { $0.foodName == "두부" }?.status, .safe)

        var tofu = allergy("두부")
        try await vm.saveAllergyRecord(tofu, userId: "owner-1", babyId: "baby-a")
        XCTAssertEqual(vm.foodSafetyEntries.first { $0.foodName == "두부" }?.status, .forbidden)

        tofu.severity = .severe
        try await vm.saveAllergyRecord(tofu, userId: "owner-1", babyId: "baby-a")
        XCTAssertEqual(vm.allergyRecords.map(\.severity), [.severe], "고친 것은 하나 더 생기지 않는다")
    }

    // MARK: - 일기 · 루틴

    func testDeleteDiary_rejected_restoresRow() async {
        let store = MockDiaryFirestore()
        let vm = DiaryViewModel(firestoreService: store)
        let first = DiaryEntry(babyId: "baby-a", content: "첫 뒤집기")
        let second = DiaryEntry(babyId: "baby-a", content: "소풍")
        store.entriesByBaby = ["baby-a": [first, second]]
        await vm.loadEntries(userId: "owner-1", babyId: "baby-a")
        store.errorOnDelete = rejection

        let reason = await vm.deleteEntry(first, userId: "owner-1")
        XCTAssertEqual(vm.entries.map(\.id), [first.id, second.id])
        XCTAssertEqual(reason, "일기를 지우지 못했습니다. \(noPermission)")
        XCTAssertNil(vm.errorMessage, "남겨 두면 쓰기 창이 저장하고도 닫히지 않는다")
    }

    /// 지우기를 기다리는 사이 둘째의 일기를 열었다 — 첫째의 일기가 거기 끼지 않는다.
    func testDeleteDiary_rejectedAfterSwitching_staysOutOfTheOtherBaby() async {
        let store = MockDiaryFirestore()
        let vm = DiaryViewModel(firestoreService: store)
        let entry = DiaryEntry(babyId: "baby-a", content: "첫 뒤집기")
        store.entriesByBaby = ["baby-a": [entry]]
        await vm.loadEntries(userId: "owner-1", babyId: "baby-a")
        store.errorOnDelete = rejection
        store.whileWaiting = { vm.show(babyId: "baby-b") }

        let reason = await vm.deleteEntry(entry, userId: "owner-1")
        XCTAssertNotNil(reason)
        XCTAssertTrue(vm.entries.isEmpty)
    }

    func testDeleteRoutine_rejected_restoresRow() async {
        let store = MockRoutineFirestore()
        let vm = RoutineViewModel(firestoreService: store)
        let morning = Routine(name: "아침 루틴", items: [], babyId: nil)
        vm.routines = [morning]
        store.errorOnDelete = URLError(.badServerResponse)

        let reason = await vm.deleteRoutine(morning, userId: "owner-1")
        XCTAssertEqual(vm.routines.map(\.id), [morning.id])
        XCTAssertEqual(reason, "루틴을 지우지 못했습니다. 잠시 후 다시 시도해 주세요.")
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - 할 일

    func testDeleteTodos_onlyTheAskedOnes() async {
        let store = MockTodoFirestore()
        let vm = TodoViewModel(firestoreService: store)
        let asked = ["기저귀 사기", "젖병 소독", "예약 확인"].map { TodoItem(title: $0, isCompleted: true) }
        let later = TodoItem(title: "묻는 사이 끝낸 일", isCompleted: true)
        vm.showCompleted = true
        vm.completedTodosCache = [later] + asked
        store.errorOnDelete = [asked[1].id: rejection]
        store.whileWaiting = {
            XCTAssertTrue(vm.completedTodos.contains { $0.id == later.id })
        }

        let reason = await vm.deleteTodos(asked, userId: "owner-1")
        XCTAssertEqual(Set(store.deleteCalls), Set(asked.map(\.id)))
        XCTAssertEqual(vm.completedTodos.map(\.id), [later.id, asked[1].id], "안 지워진 것만 돌아온다")
        XCTAssertEqual(reason, "할 일을 지우지 못했습니다. 잠시 후 다시 시도해 주세요.")
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - 묻는 글

    func testDeleteQuestion_lists() {
        let december = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 3)) ?? Date()
        XCTAssertEqual(DeleteQuestion.diary(DiaryEntry(babyId: "baby-a", date: december)),
                       "12월 3일 일기를 지울까요?")
        XCTAssertEqual(DeleteQuestion.allergy(allergy("우유")), "우유 알레르기 기록을 지울까요?")

        var routine = Routine(name: "아침 루틴", items: [], babyId: nil)
        routine.currentStreak = 1
        XCTAssertEqual(DeleteQuestion.routine(routine), "아침 루틴을 지울까요?")
        routine.name = "목욕"
        routine.currentStreak = 5
        XCTAssertEqual(DeleteQuestion.routine(routine), "목욕 루틴을 지울까요? 5일 연속 기록도 함께 사라집니다.")

        let done = (1...12).map { TodoItem(title: "할 일 \($0)", isCompleted: true) }
        XCTAssertEqual(DeleteQuestion.completedTodos(done), "끝낸 할 일 12개를 지울까요?")
        XCTAssertEqual(DeleteQuestion.product(BabyProduct(name: "손수건", category: .other)), "손수건을 지울까요?")
    }
}

/// 「+」는 늘 빈 일기 (점검표 214).
///
/// 🩸 일기를 읽고 쓸어내려 닫으면 그 일기를 고치는 중으로 남아, 「+」로 쓴 새 글이 옛 일기를 덮어썼다.
@MainActor
final class DiaryFormTests: XCTestCase {
    private let store = MockDiaryFirestore()
    private lazy var vm = DiaryViewModel(firestoreService: store)
    private let old = DiaryEntry(
        babyId: "baby-a", date: Date().adding(days: -30), content: "첫 뒤집기", photoURLs: ["https://example.com/1.jpg"], mood: .happy
    )

    func testDiary_newEntryAfterReading_isBlank() async {
        vm.entries = [old]
        vm.startEditing(old)
        vm.showAddEntry = false   // 저장도 취소도 않고 쓸어내려 닫는다

        vm.startNewEntry()
        XCTAssertTrue(vm.showAddEntry)
        XCTAssertNil(vm.editingEntry)
        XCTAssertEqual(vm.content, "")
        XCTAssertNil(vm.selectedMood)
        XCTAssertEqual(vm.existingPhotoURLs, [])
        XCTAssertTrue(Calendar.current.isDateInToday(vm.entryDate))

        vm.content = "첫 걸음"
        await vm.addEntry(userId: "owner-1", babyId: "baby-a")
        XCTAssertEqual(store.saveCalls.map(\.content), ["첫 걸음"])
        XCTAssertFalse(store.saveCalls.contains { $0.id == old.id }, "옛 일기를 덮어쓰지 않는다")
        XCTAssertEqual(vm.entries.map(\.content), ["첫 걸음", "첫 뒤집기"])
    }

    func testDiary_hasUnsavedChanges() {
        let changes: [(String, (DiaryViewModel) -> Void)] = [
            ("글", { $0.content += "!" }),
            ("기분", { $0.selectedMood = .tired }),
            ("날짜", { $0.entryDate = $0.entryDate.adding(days: -1) }),
            ("사진 더하기", { $0.selectedPhotos = [UIImage()] })
        ]
        for (what, change) in changes {
            vm.startNewEntry()
            XCTAssertFalse(vm.hasUnsavedChanges, "열기만 했다")
            change(vm)
            XCTAssertTrue(vm.hasUnsavedChanges, "새 일기 — \(what)")

            vm.startEditing(old)
            XCTAssertFalse(vm.hasUnsavedChanges, "읽기만 했다")
            change(vm)
            XCTAssertTrue(vm.hasUnsavedChanges, "옛 일기 — \(what)")
        }
        vm.startEditing(old)
        vm.existingPhotoURLs = []
        XCTAssertTrue(vm.hasUnsavedChanges, "넣어 둔 사진을 뺐다")
    }
}

/// 밀어 여는 화면의 뼈대 — 안쪽에 길(NavigationStack)이 또 있으면 앱이 꺼진다(2026-05, 여덟 화면 · 점검표 233).
final class PushedScreenStructureTests: XCTestCase {
    func test_pushedScreensHaveNoNavigationStackAtRoot() throws {
        let sources = try screenSources()
        let pushed = Set(sources.flatMap { names(in: $0, matching: #"NavigationLink\s*\{\s*([A-Z]\w*)\("#) }
            + sources.flatMap { names(in: $0, matching: #"NavigationLink\(destination:\s*([A-Z]\w*)\("#) }
            + sources.flatMap { names(in: $0, matching: #"navigationDestination\([^{]*\{\s*([A-Z]\w*)\("#) })
        XCTAssertGreaterThan(pushed.count, 30, "밀어 여는 화면을 거의 못 찾았다 — 0건을 「없다」로 읽지 말 것")

        let stacked = Set(sources.flatMap {
            names(in: $0, matching: #"struct (\w+): View \{(?:(?!struct \w+).)*?var body: some View \{(?:\s*(?://|let |@Bindable )[^\n]*\n)*\s*NavigationStack"#)
        })
        XCTAssertTrue(stacked.contains("AddDiaryView"), "창으로 여는 화면의 길도 못 찾았다 — 찾는 식이 틀렸다")
        XCTAssertEqual(pushed.intersection(stacked).sorted(), [])
    }

    private func names(in source: String, matching pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        return regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap {
            Range($0.range(at: 1), in: source).map { String(source[$0]) }
        }
    }

    private func screenSources() throws -> [String] {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        return try ["BabyCare/Views", "BabyCare/App"].flatMap { folder -> [String] in
            let dir = repoRoot.appendingPathComponent(folder)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
            return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
                .map { try String(contentsOf: $0, encoding: .utf8) }
        }
    }
}
