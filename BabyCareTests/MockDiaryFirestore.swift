import FirebaseFirestore
import Foundation
@testable import BabyCare

/// 일기 저장소 대역 — 호출 기록 + 에러 주입.
final class MockDiaryFirestore: DiaryFirestoreProviding, @unchecked Sendable {
    var entriesResponse: [DiaryEntry] = []
    /// 아기마다 다른 일기 — 안 적은 아기는 `entriesResponse`.
    var entriesByBaby: [String: [DiaryEntry]] = [:]
    /// 이 아기의 답을 붙잡아 둔다.
    var heldAnswers: [String: AnswerGate] = [:]
    var errorOnDelete: Error?
    /// 지우기의 서버 답을 기다리는 사이 벌어지는 일.
    var whileWaiting: (@MainActor () -> Void)?

    private(set) var fetchCalls: [String] = []
    private(set) var saveCalls: [DiaryEntry] = []
    private(set) var deleteCalls: [String] = []

    func saveDiaryEntry(_ entry: DiaryEntry, userId: String) async throws { saveCalls.append(entry) }

    func fetchDiaryEntries(
        userId: String, babyId: String, limit: Int, after cursor: DocumentSnapshot?
    ) async throws -> (entries: [DiaryEntry], lastDocument: DocumentSnapshot?) {
        let held = heldAnswers[babyId]
        fetchCalls.append(babyId)
        await held?.wait()
        return (entriesByBaby[babyId] ?? entriesResponse, nil)
    }

    func deleteDiaryEntry(_ entry: DiaryEntry, userId: String) async throws {
        deleteCalls.append(entry.id)
        await whileWaiting?()
        if let errorOnDelete { throw errorOnDelete }
    }
}
