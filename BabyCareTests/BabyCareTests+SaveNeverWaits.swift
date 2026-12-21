import XCTest
@testable import BabyCare

/// 저장은 배지를 기다리지 않는다 (점검표 87 · 210).
///
/// 🩸 기록은 바로 기기에 남는데, 창은 배지 집계(서버 답을 기다리는 쓰기)까지 끝나야 닫혔다 — 망이 약한 곳에서 「저장」이
///    계속 돌았고, 성장 기록은 누를 때마다 같은 기록이 하나씩 더 남았다.
@MainActor
final class SaveNeverWaitsTests: XCTestCase {
    /// 배지 쪽 서버가 끝내 답하지 않는다(망이 끊긴 때와 같다).
    private let store: MockBadgeFirestore = {
        let store = MockBadgeFirestore()
        store.neverAnswers = true
        return store
    }()

    private var badges: BadgeAwarder {
        let store = store
        return BadgeAwarder(makeEvaluator: { BadgeEvaluator(firestoreService: store) }, celebrate: { _ in })
    }

    /// 1초 안에 끝나야 한다 — 안 끝나면 매달리지 않고 빨강.
    private func finishesQuickly(_ what: String, _ work: @escaping @MainActor () async -> Void) async {
        let done = expectation(description: "\(what) 이(가) 1초 안에 끝난다")
        Task { @MainActor in
            await work()
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 1)
    }

    /// 떼어 낸 일이 시작될 틈을 준다.
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<50 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    func testSave_finishesWhileBadgeWriteHangs() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock, badges: badges)
        vm.amount = "120"
        await finishesQuickly("분유 저장") {
            _ = await vm.saveActivity(userId: "owner-1", currentUserId: "me", babyId: "baby-a", type: .feedingBottle)
        }
        XCTAssertEqual(vm.todayActivities.map(\.amount), [120])
        XCTAssertEqual(mock.saveActivityCalls.count, 1)
        let counting = await eventually { self.store.badgeExistsCalls == ["firstRecord"] }
        XCTAssertTrue(counting, "배지는 뒤에서 센다(빼먹지 않는다)")
    }

    func testGrowthSave_finishesWhileBadgeWriteHangs() async {
        let growth = MockGrowthFirestore()
        let vm = GrowthViewModel(firestoreService: growth, badges: badges)
        let baby = Baby(name: "하나", birthDate: Date().addingTimeInterval(-120 * 86_400), gender: .female)
        let measuredAt = Date(timeIntervalSince1970: 1_800_000_000)
        await finishesQuickly("성장 저장") {
            try? await vm.saveRecord(GrowthRecord(babyId: baby.id, date: measuredAt, weight: 7.2),
                                     userId: "owner-1", currentUserId: "me", baby: baby)
        }
        XCTAssertEqual(vm.records.map(\.weight), [7.2])
        XCTAssertEqual(WidgetDataStore.growthPercentile(of: baby.id)?.measuredAt, measuredAt, "위젯도 배지를 기다리지 않는다")
        XCTAssertFalse(vm.isSaving, "「저장」이 다시 눌린다")
        let counting = await eventually { self.store.badgeExistsCalls == ["firstRecord"] }
        XCTAssertTrue(counting)
    }

    func testGrowthSave_tappedTwice_savesOne() async {
        let growth = MockGrowthFirestore()
        growth.saveTakes = .milliseconds(50)
        let vm = GrowthViewModel(firestoreService: growth, badges: badges)
        // 누를 때마다 새 기록을 만든다(화면과 같다)
        let taps = (0..<2).map { _ in
            Task { try? await vm.saveRecord(GrowthRecord(babyId: "baby-a", weight: 7.2), userId: "owner-1", currentUserId: "me") }
        }
        let tapped = expectation(description: "두 번 다 끝난다")
        Task {
            for tap in taps { await tap.value }
            tapped.fulfill()
        }
        await fulfillment(of: [tapped], timeout: 2)
        XCTAssertEqual(growth.savedRecords.count, 1, "저장하는 중에 또 누른 것은 받지 않는다")
        XCTAssertEqual(vm.records.count, 1)
    }

    /// 하루가 바뀐 루틴 둘 — 앞 루틴의 배지를 기다리느라 뒤 루틴이 어제 표시로 남지 않는다.
    func testRoutineReset_finishesWhileBadgeWriteHangs() async throws {
        let vm = RoutineViewModel(firestoreService: MockRoutineFirestore(), badges: badges)
        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: Date()))
        vm.routines = [
            Routine(name: "아침", items: [.init(title: "세수", order: 0, isCompleted: true)], lastResetDate: yesterday, currentStreak: 2),
            Routine(name: "저녁", items: [.init(title: "목욕", order: 0, isCompleted: true)], lastResetDate: yesterday, currentStreak: 0),
        ]
        await finishesQuickly("루틴 새 날") { await vm.checkAndAutoResetIfNeeded(userId: "me") }
        XCTAssertEqual(vm.routines.map(\.currentStreak), [3, 1])
        XCTAssertEqual(vm.routines.map { $0.items[0].isCompleted }, [false, false])
        let counting = await eventually { self.store.badgeExistsCalls == ["routineStreak3"] }
        XCTAssertTrue(counting)
    }
}
