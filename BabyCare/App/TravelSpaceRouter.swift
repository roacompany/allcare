import Foundation
import Observation
import SwiftUI

/// 여행 공간 열기 — 아래 바 「여행」과 홈의 여행 카드가 같은 곳을 연다(설계 2026-11-05 §1).
@MainActor @Observable
final class TravelSpaceRouter {
    static let shared = TravelSpaceRouter()

    var isPresented = false
    /// 홈 카드에서 연 여행 — 없으면 다가오는 여행.
    private(set) var initialTripId: String?
    /// 닫힌 횟수 — 베이비케어 홈이 여행 카드를 다시 읽는 신호.
    private(set) var closeCount = 0

    func open(tripId: String? = nil) {
        guard FeatureFlags.travelEnabled else { return }
        initialTripId = tripId
        tasksTripId = nil
        withoutSlide { isPresented = true }
    }

    /// 마감 알림이 연 여행 — 여행 공간이 받아 가 준비 칸 할 일을 연다(262). 받으면 비운다.
    private(set) var tasksTripId: String?

    /// 여행 공간이 열려 있어도 그 여행 · 준비 칸으로 바꾼다(닫았다 열지 않는다).
    func openTasks(tripId: String) {
        guard FeatureFlags.travelEnabled else { return }
        initialTripId = tripId
        tasksTripId = tripId
        withoutSlide { isPresented = true }
    }

    /// 여행 공간의 넣는 창 중 적던 것이 있는 창 — 그동안은 마감 알림이 와도 여행을 바꾸지 않는다
    /// (바꾸면 그 여행에 딸린 창이 닫혀 적던 것이 사라진다 · ContentView 「쓰던 창을 그대로 보인다」와 같은 뜻 · 검토 2026-12-22).
    private var typing: Set<String> = []
    var isTyping: Bool { !typing.isEmpty }

    func setTyping(_ window: String, _ dirty: Bool) {
        if dirty { typing.insert(window) } else { typing.remove(window) }
    }

    /// 적는 중이면 nil — 남겨 두었다가 창을 닫으면(isTyping 이 바뀌면) 받아 간다.
    func takeTasksTripId() -> String? {
        guard typing.isEmpty else { return nil }
        defer { tasksTripId = nil }
        return tasksTripId
    }

    /// 베이비케어로 돌아가기(아래 바 「←」 · 딥링크·알림이 오면 먼저 닫는다).
    func close() {
        withoutSlide { isPresented = false }
        closeCount += 1
    }

    /// 아래에서 올라오는 시트 움직임 없이 제자리에서 바꾼다(PO 참고 화면 2026-11-05).
    private func withoutSlide(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}
