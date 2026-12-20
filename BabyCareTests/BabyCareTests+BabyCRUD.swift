import XCTest
@testable import BabyCare

/// 아기 추가/삭제 신뢰성 회귀 테스트 (버그②).
final class BabyCRUDTests: XCTestCase {

    // MARK: - RC1: 삭제/수정 시 대상 아기의 owner 경로 사용 (현재 선택 아기 무관)

    @MainActor
    func test_ownerUserId_usesTargetBabyOwner_notCurrentUser() {
        // 공유받은 아기(owner = 다른 사람)를 삭제 → 그 아기의 owner 경로를 써야 함
        var shared = Baby(name: "공유아기", birthDate: Date(), gender: .female)
        shared.ownerUserId = "owner-uid"
        XCTAssertEqual(
            BabyViewModel.ownerUserId(for: shared, currentUserId: "me-uid"),
            "owner-uid"
        )
    }

    @MainActor
    func test_ownerUserId_fallsBackToCurrentWhenNil() {
        // 내 아기(ownerUserId 미설정) → 현재 사용자 경로로 폴백
        let own = Baby(name: "내아기", birthDate: Date(), gender: .male)
        XCTAssertNil(own.ownerUserId)
        XCTAssertEqual(
            BabyViewModel.ownerUserId(for: own, currentUserId: "me-uid"),
            "me-uid"
        )
    }
}

/// 아기 등록 — 사진이나 망 때문에 막히지 않는다 (점검표 143).
///
/// 🩸 사진을 먼저 올리고 아기를 만들어, 사진을 고르면 사진이 안 올라갈 때 등록이 통째로 실패했다. 망이 끊기면 끝없이 기다렸다.
@MainActor
final class AddBabyTests: XCTestCase {
    private let store = MockBabyFirestore()
    private let storage = MockStorageService()
    private lazy var vm = BabyViewModel(firestoreService: store, storageService: storage)
    private let refused = NSError(domain: "FIRFirestoreErrorDomain", code: 7)
    private var toast: String? { InfoToastCenter.shared.message }

    override func setUp() async throws {
        if let toast { InfoToastCenter.shared.dismiss(ifStillShowing: toast) }
        vm.isLoading = false
        vm.showAddBaby = true
        vm.babyName = "콩이"
    }

    private func pickPhoto() {
        vm.babyPhoto = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
    }

    func testAddBaby_ownerIsMe() async {
        await vm.addBaby(userId: "me")
        XCTAssertEqual(vm.babies.map(\.name), ["콩이"])
        XCTAssertEqual(vm.babies.first?.ownerUserId, "me", "앱을 다시 켜기 전에도 주인이다")
        XCTAssertEqual(vm.selectedBaby?.ownerUserId, "me")
        XCTAssertFalse(vm.showAddBaby)
        XCTAssertNil(toast)
    }

    /// 사진이 올라가는 동안에도 아기는 이미 등록되어 창이 닫힌다. 다 올라가면 사진만 붙인다.
    func testAddBaby_photoGoesUpAfterwards() async {
        pickPhoto()
        let slow = AnswerGate()
        storage.heldBabyPhoto = slow
        let adding = Task { [vm] in await vm.addBaby(userId: "me") }
        let deadline = Date().addingTimeInterval(2)
        while vm.babies.isEmpty, Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(vm.babies.count, 1, "사진을 기다리지 않는다")
        XCTAssertFalse(vm.isLoading)
        XCTAssertFalse(vm.showAddBaby)
        XCTAssertNil(store.createCalls.first?.photoURL)

        slow.open()
        await adding.value?.value
        XCTAssertEqual(store.photoCalls.count, 1)
        XCTAssertNotNil(vm.babies.first?.photoURL)
        XCTAssertEqual(vm.selectedBaby?.photoURL, vm.babies.first?.photoURL)
        XCTAssertTrue(store.updateCalls.isEmpty, "아기 전체를 다시 쓰지 않는다 — 그사이 고친 이름을 덮는다")
        XCTAssertNil(toast)
    }

    func testAddBaby_photoFailureKeepsBaby() async {
        pickPhoto()
        storage.errorOnUploadBabyPhoto = refused
        let upload = await vm.addBaby(userId: "me")
        await upload?.value
        XCTAssertEqual(store.createCalls.count, 1)
        XCTAssertEqual(vm.babies.map(\.name), ["콩이"])
        XCTAssertEqual(vm.selectedBaby?.name, "콩이")
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.showAddBaby)
        XCTAssertEqual(toast, "사진은 아기 정보에서 다시 넣어 주세요")
    }

    /// 사진은 올라갔는데 주소를 적는 답만 늦다 — 연결되면 들어가므로 다시 넣으라고 하지 않는다.
    func testAddBaby_photoAddressTimedOutCountsAsSaved() async {
        pickPhoto()
        store.errorOnUpdatePhoto = ServerConfirmationError.timedOut
        let upload = await vm.addBaby(userId: "me")
        await upload?.value
        XCTAssertNotNil(vm.babies.first?.photoURL)
        XCTAssertNil(toast)
    }

    /// 서버가 사진 주소를 받지 않았다 — 앱에만 보이다가 다시 켜면 사라지는 사진을 두지 않는다.
    func testAddBaby_photoAddressRejected_isNotShown() async {
        pickPhoto()
        store.errorOnUpdatePhoto = refused
        let upload = await vm.addBaby(userId: "me")
        await upload?.value
        XCTAssertEqual(vm.babies.count, 1)
        XCTAssertNil(vm.babies.first?.photoURL)
        XCTAssertNil(vm.selectedBaby?.photoURL)
        XCTAssertEqual(toast, "사진은 아기 정보에서 다시 넣어 주세요")
    }

    /// 실패로 알리면 고객이 다시 눌러 같은 아기가 둘 생긴다 — 기기에 남아 연결되면 들어간다.
    func testAddBaby_timedOutCountsAsSaved() async {
        store.errorOnCreate = ServerConfirmationError.timedOut
        await vm.addBaby(userId: "me")
        XCTAssertEqual(vm.babies.map(\.name), ["콩이"])
        XCTAssertEqual(vm.selectedBaby?.ownerUserId, "me")
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.showAddBaby)
        XCTAssertEqual(toast, "연결되면 저장됩니다")
    }

    func testAddBaby_rejectedShowsReason() async {
        pickPhoto()
        store.errorOnCreate = refused
        let upload = await vm.addBaby(userId: "me")
        XCTAssertNil(upload)
        XCTAssertTrue(vm.babies.isEmpty)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertTrue(vm.showAddBaby)
        XCTAssertEqual(vm.babyName, "콩이", "적은 것은 그대로")
        XCTAssertEqual(storage.babyUploadCount, 0, "등록되지 않은 아기의 사진은 올리지 않는다")
    }

    // MARK: - 기다리는 사이

    private func waitUntil(_ isReady: () -> Bool) async {
        let deadline = Date().addingTimeInterval(2)
        while !isReady(), Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// 「저장」을 누를 때의 사진을 올린다 — 기다리는 사이 칸이 비워져도 빠지지 않는다.
    func testAddBaby_keepsThePhotoPickedWhenSaving() async {
        pickPhoto()
        let slow = AnswerGate()
        store.heldAnswer = slow
        let adding = Task { [vm] in await vm.addBaby(userId: "me") }
        await waitUntil { store.createCalls.count == 1 }
        vm.babyPhoto = nil
        slow.open()
        await adding.value?.value
        XCTAssertEqual(store.photoCalls.count, 1)
    }

    /// 저장을 기다리는 사이 로그아웃했다 — 나간 사람의 아기도 안내도 다음 사람에게 보이지 않는다 (점검표 73).
    func testSignOut_whileAdding_leavesNothing() async {
        pickPhoto()
        let slow = AnswerGate()
        store.heldAnswer = slow
        store.errorOnCreate = ServerConfirmationError.timedOut
        let adding = Task { [vm] in await vm.addBaby(userId: "me") }
        await waitUntil { store.createCalls.count == 1 }
        vm.reset()
        slow.open()
        await adding.value?.value
        XCTAssertTrue(vm.babies.isEmpty)
        XCTAssertNil(vm.selectedBaby)
        XCTAssertEqual(storage.babyUploadCount, 0)
        XCTAssertNil(toast)
    }

    /// 앞사람의 아기 목록이 로그아웃보다 늦게 왔다.
    func testSignOut_lateBabies_areDropped() async {
        store.babiesResponse = [Baby(name: "앞사람 아기", birthDate: Date(), gender: .male)]
        let late = AnswerGate()
        store.heldAnswer = late
        let loading = Task { [vm] in await vm.loadBabies(userId: "former") }
        await waitUntil { store.fetchCalls == ["former"] }
        vm.reset()
        late.open()
        await loading.value
        XCTAssertTrue(vm.babies.isEmpty)
        XCTAssertNil(vm.selectedBaby)
        XCTAssertFalse(vm.hasInitialLoad, "다음 사람의 목록을 받기 전에 「아기 등록」 화면이 나오지 않는다")
    }

    func testSignOut_refusedChanges_comeBackNowhere() async {
        let baby = Baby(id: "baby-a", name: "첫째", birthDate: Date(), gender: .male)
        for change in ["고치기", "지우기"] {
            vm.babies = [baby]
            vm.selectedBaby = baby
            let late = AnswerGate()
            store.heldAnswer = late
            store.errorOnUpdate = refused
            store.errorOnDelete = refused
            let asked = store.updateCalls.count + store.deleteCalls.count
            let working = Task { [vm] in
                if change == "고치기" { await vm.updateBaby(baby, userId: "me") } else { await vm.deleteBaby(baby, currentUserId: "me") }
            }
            await waitUntil { store.updateCalls.count + store.deleteCalls.count > asked }
            vm.reset()
            late.open()
            await working.value
            XCTAssertTrue(vm.babies.isEmpty, change)
            XCTAssertNil(vm.selectedBaby, change)
            XCTAssertNil(vm.errorMessage, change)
        }
    }

    func testDeleteBaby_refused_goesBackToThatBaby() async {
        let first = Baby(id: "a", name: "첫째", birthDate: Date(), gender: .male)
        vm.babies = [first, Baby(id: "b", name: "둘째", birthDate: Date(), gender: .female)]
        vm.selectedBaby = first
        store.errorOnDelete = refused
        await vm.deleteBaby(first, currentUserId: "me")
        XCTAssertEqual(vm.babies.map(\.id), ["a", "b"])
        XCTAssertEqual(vm.selectedBaby?.id, "a")
    }

    /// 지우기가 거부되면 그 아기만 제자리로 돌아온다 — 기다리는 사이 바뀐 것은 그대로 둔다.
    func testDeleteBaby_refused_bringsBackOnlyThatBaby() async {
        func baby(_ id: String) -> Baby { Baby(id: id, name: id, birthDate: Date(), gender: .male) }
        vm.babies = [baby("a"), baby("b")]
        vm.selectedBaby = vm.babies.first
        let late = AnswerGate()
        store.heldAnswer = late
        store.errorOnDelete = refused
        let deleting = Task { [vm] in await vm.deleteBaby(baby("a"), currentUserId: "me") }
        await waitUntil { store.deleteCalls == ["a"] }
        XCTAssertEqual(vm.selectedBaby?.id, "b")
        vm.babies.append(baby("c"))
        vm.selectedBaby = vm.babies.last
        late.open()
        await deleting.value
        XCTAssertEqual(vm.babies.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(vm.selectedBaby?.id, "c", "그사이 고른 아기를 바꾸지 않는다")
        XCTAssertNotNil(vm.errorMessage)
    }
}
