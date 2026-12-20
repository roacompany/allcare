import XCTest
@testable import BabyCare

/// 홈 「빠른 기록」 — 잇달아 눌러도 하나만 적히고, 「되돌리기」는 방금 적은 그 기록만 지운다 (점검표 151).
@MainActor
final class QuickSaveTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// 배지 쪽은 답하지 않는 대역 — 기저귀를 저장해도 실제 서버를 부르지 않는다.
    private var badges: BadgeAwarder {
        let store = MockBadgeFirestore()
        store.neverAnswers = true
        return BadgeAwarder(makeEvaluator: { BadgeEvaluator(firestoreService: store) }, celebrate: { _ in })
    }

    private func answer(_ type: Activity.ActivityType = .diaperWet, babyId: String = "baby-a",
                        secondsAfterWet seconds: TimeInterval) -> QuickSaveRule.Answer {
        let wet = Activity(babyId: "baby-a", type: .diaperWet, startTime: now)
        return QuickSaveRule.answer(type: type, babyId: babyId, records: [wet], now: now.addingTimeInterval(seconds))
    }

    /// 🩸 칸을 두 번 누르면 같은 기록이 둘 남았다.
    func testQuickSaveRule() {
        XCTAssertEqual(answer(secondsAfterWet: 0.3), .ignore, "잇달아 눌린 것")
        XCTAssertEqual(answer(secondsAfterWet: 1), .ask)
        XCTAssertEqual(answer(secondsAfterWet: 30), .ask, "1분 안이면 묻는다")
        XCTAssertEqual(answer(secondsAfterWet: 60), .save)
        XCTAssertEqual(answer(secondsAfterWet: 61), .save)
        XCTAssertEqual(answer(.diaperDirty, secondsAfterWet: 0.3), .save, "다른 종류")
        XCTAssertEqual(answer(babyId: "baby-b", secondsAfterWet: 0.3), .save, "다른 아기(쌍둥이)")
    }

    func testQuickSave_twoTapsKeepOneRecord() async {
        let mock = MockActivityFirestore()
        let vm = ActivityViewModel(firestoreService: mock, badges: badges)
        await vm.quickSave(userId: "owner-1", currentUserId: "me", babyId: "baby-a", type: .diaperWet)
        // 저장이 끝나기를 기다리지 않아도 첫 기록이 목록에 있어, 둘째 누름에서 바로 걸린다
        XCTAssertEqual(QuickSaveRule.answer(type: .diaperWet, babyId: "baby-a", records: vm.todayActivities, now: Date()), .ignore)
        XCTAssertEqual(mock.saveActivityCalls.count, 1)
    }

    /// 🩸 되돌릴 대상을 목록의 첫 줄로 집어, 그사이 다른 기록이 앞에 오면 그것을 지웠다.
    func testQuickSave_returnsItsOwnRecord() async {
        let vm = ActivityViewModel(firestoreService: MockActivityFirestore(), badges: badges)
        let bath = Activity(babyId: "baby-a", type: .bath, startTime: now)
        vm.todayActivities = [bath]
        let refused = await vm.quickSave(userId: "owner-1", currentUserId: "me", babyId: "baby-a", type: .unknown)
        XCTAssertNil(refused, "저장되지 않았으면 되돌릴 기록도 없다")
        let saved = await vm.quickSave(userId: "owner-1", currentUserId: "me", babyId: "baby-a", type: .diaperWet)
        XCTAssertEqual(saved?.type, .diaperWet)
        XCTAssertEqual(vm.todayActivities.map(\.id), [saved?.id, bath.id])
    }

    /// 🩸 앞 저장의 3초가 둘째 안내까지 지워 「되돌리기」를 누를 틈이 없었다.
    func testUndo_targetsOwnRecord() async {
        let wet = Activity(babyId: "baby-a", type: .diaperWet, startTime: now)
        let dirty = Activity(babyId: "baby-a", type: .diaperDirty, startTime: now.addingTimeInterval(1))
        let feedback = SavedFeedback()
        feedback.show(wet, for: .milliseconds(100))
        feedback.show(dirty, for: .seconds(30))
        XCTAssertEqual(feedback.saved?.id, dirty.id)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(feedback.saved?.id, dirty.id, "소변의 시간이 지나도 대변 안내는 남는다")

        feedback.show(wet, for: .milliseconds(50))
        for _ in 0..<100 where feedback.saved != nil { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(feedback.saved, "제 시간이 지나면 사라진다")
    }
}
