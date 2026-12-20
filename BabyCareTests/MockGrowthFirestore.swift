import Foundation
@testable import BabyCare

/// GrowthViewModel 단위 테스트용 Mock. 호출 기록 + 에러 주입 + 느린 저장.
final class MockGrowthFirestore: GrowthFirestoreProviding, @unchecked Sendable {
    var errorOnSave: Error?
    /// 저장이 이만큼 걸린다 — 그사이 「저장」을 또 누르는 시험.
    var saveTakes: Duration = .zero
    var recordsResponse: [GrowthRecord] = []
    /// 아기마다 다른 기록 — 안 적은 아기는 `recordsResponse`.
    var recordsByBaby: [String: [GrowthRecord]] = [:]
    /// 이 아기의 답을 붙잡아 둔다.
    var heldAnswers: [String: AnswerGate] = [:]

    private(set) var fetchCalls: [String] = []
    private(set) var savedRecords: [GrowthRecord] = []
    private(set) var deletedRecordIds: [String] = []

    func saveGrowthRecord(_ record: GrowthRecord, userId: String) async throws {
        savedRecords.append(record)
        if saveTakes > .zero { try await Task.sleep(for: saveTakes) }
        if let err = errorOnSave { throw err }
    }

    func fetchGrowthRecords(userId: String, babyId: String) async throws -> [GrowthRecord] {
        let held = heldAnswers[babyId]
        fetchCalls.append(babyId)
        await held?.wait()
        return recordsByBaby[babyId] ?? recordsResponse
    }

    func updateGrowthRecord(_ record: GrowthRecord, userId: String) async throws {
        savedRecords.append(record)
        if saveTakes > .zero { try await Task.sleep(for: saveTakes) }
        if let err = errorOnSave { throw err }
    }

    func deleteGrowthRecord(_ recordId: String, userId: String, babyId: String) async throws {
        deletedRecordIds.append(recordId)
    }
}
