import FirebaseFirestore
import UIKit
import XCTest
@testable import BabyCare

/// 적은 것은 서버에 남고, 거부는 거부로 알리고, 망이 없는 것은 실패로 알리지 않는다 —
/// 실제 저장 코드를 레포 규칙이 걸린 에뮬레이터에 태운다(`make emulator-test`). 에뮬레이터가 없으면 건너뛴다.
@MainActor
final class EmulatorRecordTests: XCTestCase {
    private let baby = "b1"

    override func setUp() async throws {
        try await FirebaseEmulator.requireRunning()
        try await FirebaseEmulator.reset()
    }

    override func tearDown() async throws {
        if let shown = InfoToastCenter.shared.message { InfoToastCenter.shared.dismiss(ifStillShowing: shown) }
    }

    private func records(of person: FirebaseEmulator.Person) -> ActivityViewModel {
        ActivityViewModel(firestoreService: person.service, badges: BadgeAwarder(
            makeEvaluator: { BadgeEvaluator(firestoreService: MockBadgeFirestore()) }, celebrate: { _ in }
        ))
    }

    /// 「콩이」를 적어 둔 등록 창.
    private func registration(by person: FirebaseEmulator.Person) -> BabyViewModel {
        let vm = BabyViewModel(firestoreService: person.service, storageService: MockStorageService())
        vm.isLoading = false   // 아기 목록을 다 불러온 뒤
        vm.babyName = "콩이"
        return vm
    }

    private func bottle(_ amount: Double) -> Activity {
        var activity = Activity(babyId: baby, type: .feedingBottle, startTime: Date().addingTimeInterval(-60))
        activity.amount = amount
        return activity
    }

    private func stored(_ activity: Activity, of uid: String) async throws -> [String: Any]? {
        try await FirebaseEmulator.adminGet("users/\(uid)/babies/\(baby)/activities/\(activity.id)")
    }

    /// 이 사람이 부를 수 있는 지우기 전부 — 문서 자리와 그것을 지우는 실제 코드.
    private func deletes(by person: FirebaseEmulator.Person, of uid: String) -> [(path: String, run: () async throws -> Void)] {
        let service = person.service
        let user = "users/\(uid)", child = "\(user)/babies/\(baby)"
        let diary = DiaryEntry(id: "d1", babyId: baby, content: "첫 뒤집기")
        return [
            ("\(child)/activities/d1", { try await service.deleteActivity("d1", userId: uid, babyId: self.baby) }),
            ("\(child)/hospitalVisits/d1", { try await service.deleteHospitalVisit("d1", userId: uid, babyId: self.baby) }),
            ("\(child)/allergies/d1", { try await service.deleteAllergyRecord("d1", userId: uid, babyId: self.baby) }),
            ("\(child)/diary/d1", { try await service.deleteDiaryEntry(diary, userId: uid) }),
            ("\(user)/todos/d1", { try await service.deleteTodo("d1", userId: uid) }),
            ("\(user)/routines/d1", { try await service.deleteRoutine("d1", userId: uid) }),
            ("\(user)/products/d1", { try await service.deleteProduct("d1", userId: uid) })
        ]
    }

    // MARK: - 아기 등록

    func test_addBaby_isOnTheServerWithItsPhotoAddress() async throws {
        let me = try await FirebaseEmulator.signUp("owner")
        let vm = registration(by: me)
        vm.babyPhoto = UIImage()
        await vm.addBaby(userId: me.uid)?.value
        let added = try XCTUnwrap(vm.babies.first, vm.errorMessage ?? "-")
        let onServer = try await FirebaseEmulator.adminGet("users/\(me.uid)/babies/\(added.id)")
        XCTAssertEqual(onServer?["name"] as? String, "콩이")
        XCTAssertNotNil(added.photoURL)
        XCTAssertEqual(onServer?["photoURL"] as? String, added.photoURL)
        let user = try await FirebaseEmulator.adminGet("users/\(me.uid)")
        XCTAssertEqual(user?["babyCount"] as? Int, 1)
    }

    /// 로그인이 풀린 자리 — 서버가 막으면 아기가 생긴 것처럼 보이지 않는다.
    func test_addBaby_refused_isNotShown() async throws {
        let stranger = try await FirebaseEmulator.signUp("joiner")
        let vm = registration(by: stranger)
        await vm.addBaby(userId: "ownerX")
        XCTAssertTrue(vm.babies.isEmpty)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertEqual(vm.babyName, "콩이", "넣던 것은 남는다")
    }

    // MARK: - 기록

    func test_record_savedEditedDeleted() async throws {
        let me = try await FirebaseEmulator.signUp("owner")
        let vm = records(of: me)
        var milk = bottle(120)
        await vm.savePrebuiltActivity(milk, userId: me.uid, currentUserId: me.uid)
        try await me.firestore.waitForPendingWrites()
        let saved = try await stored(milk, of: me.uid)
        XCTAssertEqual(saved?["amount"] as? Double, 120)

        milk.amount = 150.5
        let editFailure = await vm.updateActivity(milk, userId: me.uid)
        XCTAssertNil(editFailure)
        let edited = try await stored(milk, of: me.uid)
        XCTAssertEqual(edited?["amount"] as? Double, 150.5)

        let deleteFailure = await vm.deleteActivity(milk, userId: me.uid)
        XCTAssertNil(deleteFailure)
        let left = try await stored(milk, of: me.uid)
        XCTAssertNil(left)
        XCTAssertTrue(vm.todayActivities.isEmpty)
    }

    /// 이유식 한 끼 — 만든 것 · 통 수 · 먹은 몫이 서버에 남아 그대로 읽히고, 옛 판이 읽는 이름 · 양 · 반응 칸도 같이 적힌다.
    func test_meal_keepsItsBatchOnTheServer_andWritesTheFieldsOlderPhonesRead() async throws {
        let me = try await FirebaseEmulator.signUp("owner")
        let vm = records(of: me)
        let batch = FoodBatch(id: "batch-1", name: "소고기애호박죽",
                              ingredients: [FoodIngredient(name: "쌀", grams: 40), FoodIngredient(name: "소고기", grams: 32),
                                            FoodIngredient(name: "애호박", grams: 24)],
                              portions: 4, unit: .tub, portionGrams: 80, madeAt: Date(timeIntervalSince1970: 1_800_000_000))
        var fields = MealFields()
        fields.servings = [FoodServing(batch: batch, count: 1)]
        fields.share = 1
        fields.appetite = .good
        fields.allergy = true
        fields.allergyIngredients = ["소고기"]
        var meal = Activity(babyId: baby, type: .feedingSolid, startTime: Date().addingTimeInterval(-60))
        fields.write(into: &meal, newFoods: ["애호박"])
        await vm.savePrebuiltActivity(meal, userId: me.uid, currentUserId: me.uid)
        try await me.firestore.waitForPendingWrites()

        let onServer = try await stored(meal, of: me.uid)
        let raw = try XCTUnwrap(onServer)
        XCTAssertEqual(raw["foodName"] as? String, "쌀, 소고기, 애호박", "옛 판은 먹은 것을 여기서 읽는다")
        XCTAssertEqual(raw["foodAmount"] as? String, "80g")
        XCTAssertEqual(raw["foodReaction"] as? String, "allergy", "옛 판도 알레르기로 본다")
        XCTAssertEqual((raw["foodServings"] as? [[String: Any]])?.count, 1)

        let back = try await me.service.fetchActivities(userId: me.uid, babyId: baby, date: Date())
        let read = try XCTUnwrap(back.first { $0.id == meal.id })
        XCTAssertEqual(read.foodServings, meal.foodServings)
        XCTAssertEqual(read.foodEatenShare, 1)
        XCTAssertEqual(read.foodAppetite, .good)
        XCTAssertEqual(read.foodAllergyIngredients, ["소고기"])
        XCTAssertEqual(read.foodNewIngredients, ["애호박"])
        XCTAssertEqual(IntakeTotal.of([read]).solidGrams, 80)
    }

    /// 가족 공유가 끝난 사람이 고치고 지운다 — 화면이 제자리로 돌아오고 까닭을 말한다.
    func test_formerFamily_changesAreTakenBack() async throws {
        let stranger = try await FirebaseEmulator.signUp("joiner")
        let vm = records(of: stranger)
        let milk = bottle(120)
        vm.todayActivities = [milk]
        var edited = milk
        edited.amount = 150
        let editFailure = await vm.updateActivity(edited, userId: "ownerX")
        XCTAssertEqual(editFailure, "기록을 고치지 못했습니다. 이 아기의 기록을 바꿀 권한이 없습니다. 가족 공유가 끝났는지 확인해 주세요.")
        XCTAssertEqual(vm.todayActivities.map(\.amount), [120])
        let deleteFailure = await vm.deleteActivity(milk, userId: "ownerX")
        XCTAssertNotNil(deleteFailure)
        XCTAssertEqual(vm.todayActivities.map(\.id), [milk.id])
    }

    // MARK: - 지우기

    func test_everyDelete_removesItFromTheServer() async throws {
        let me = try await FirebaseEmulator.signUp("owner")
        for delete in deletes(by: me, of: me.uid) {
            try await FirebaseEmulator.adminSet(delete.path, ["x": 1])
            try await delete.run()
            let left = try await FirebaseEmulator.adminGet(delete.path)
            XCTAssertNil(left, delete.path)
        }
    }

    func test_everyDelete_saysWhenTheServerRefuses() async throws {
        let stranger = try await FirebaseEmulator.signUp("joiner")
        for delete in deletes(by: stranger, of: "ownerX") {
            try await FirebaseEmulator.adminSet(delete.path, ["x": 1])
            do {
                try await delete.run()
                XCTFail("거부를 삼켰다: \(delete.path)")
            } catch {
                XCTAssertTrue(FirestoreService.isPermissionDenied(error), "\(delete.path): \(error)")
            }
            let left = try await FirebaseEmulator.adminGet(delete.path)
            XCTAssertNotNil(left, delete.path)
        }
    }

    // MARK: - 망이 없을 때

    /// 15초를 기다려도 답이 없으면 실패가 아니라 「나중에 간다」 — 망이 돌아오면 정말 간다.
    func test_withoutNetwork_nothingFailsAndItArrivesLater() async throws {
        let me = try await FirebaseEmulator.signUp("owner")
        let vm = records(of: me)
        let milk = bottle(120)
        try await me.service.saveActivity(milk, userId: me.uid)
        try await me.firestore.waitForPendingWrites()
        vm.todayActivities = [milk]
        let babies = registration(by: me)

        try await me.firestore.disableNetwork()
        let adding = Task { _ = await babies.addBaby(userId: me.uid) }
        let failure = await vm.deleteActivity(milk, userId: me.uid)
        await adding.value
        XCTAssertNil(failure)
        XCTAssertTrue(vm.todayActivities.isEmpty)
        XCTAssertEqual(babies.babies.map(\.name), ["콩이"])
        XCTAssertNil(babies.errorMessage)
        let before = try await stored(milk, of: me.uid)
        XCTAssertNotNil(before, "망이 정말 끊겨 있었다")

        try await me.firestore.enableNetwork()
        try await me.firestore.waitForPendingWrites()
        let after = try await stored(milk, of: me.uid)
        XCTAssertNil(after)
        let added = try XCTUnwrap(babies.babies.first)
        let onServer = try await FirebaseEmulator.adminGet("users/\(me.uid)/babies/\(added.id)")
        XCTAssertEqual(onServer?["name"] as? String, "콩이")
    }

    /// 망이 없고 이 기기에 받아 둔 것도 없으면 「없다」가 아니라 「모른다」 — 빈 답으로 읽으면 접종 일정이 한 벌 더 생긴다.
    func test_withoutNetwork_scheduleIsUnknownNotEmpty() async throws {
        let me = try await FirebaseEmulator.signUp("owner")
        try await me.firestore.disableNetwork()
        let offline = (try await me.service.fetchVaccinations(userId: me.uid, babyId: baby),
                       try await me.service.fetchMilestones(userId: me.uid, babyId: baby))
        XCTAssertNil(offline.0)
        XCTAssertNil(offline.1)

        try await me.firestore.enableNetwork()
        let online = (try await me.service.fetchVaccinations(userId: me.uid, babyId: baby),
                      try await me.service.fetchMilestones(userId: me.uid, babyId: baby))
        XCTAssertEqual(online.0?.count, 0)
        XCTAssertEqual(online.1?.count, 0)
    }

    // MARK: - 초대받은 가족

    /// 할 일은 각자 자기 것 — 주인의 할 일을 못 읽어도 기록 · 병원 점은 찍힌다(점검표 178).
    func test_invitedFamily_seesTheDots() async throws {
        let owner = try await FirebaseEmulator.signUp("owner")
        let family = try await FirebaseEmulator.signUp("joiner")
        try await FirebaseEmulator.adminSet("users/\(family.uid)/sharedAccess/\(owner.uid)_\(baby)", ["x": 1])
        let noon = Date().startOfDay.addingTimeInterval(12 * 3_600)
        try await owner.service.saveActivity(Activity(babyId: baby, type: .diaperWet, startTime: noon), userId: owner.uid)
        try await owner.service.saveHospitalVisit(
            HospitalVisit(babyId: baby, hospitalName: "하늘소아과", visitDate: noon), userId: owner.uid)
        try await owner.service.saveTodo(TodoItem(title: "주인의 할 일", dueDate: noon), userId: owner.uid)
        try await family.service.saveTodo(TodoItem(title: "내 할 일", dueDate: noon), userId: family.uid)
        try await owner.firestore.waitForPendingWrites()
        try await family.firestore.waitForPendingWrites()

        let calendar = CalendarViewModel(activities: family.service, health: family.service, todos: family.service)
        await calendar.loadWeekActivities(userId: owner.uid, babyId: baby, currentUserId: family.uid)
        XCTAssertEqual(calendar.eventDots[noon.startOfDay], [.activity(.diaper), .hospitalVisit, .todo])
    }
}
