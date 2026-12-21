import Foundation
@testable import BabyCare

/// 알레르기 기록 저장소 대역 — 호출 기록 + 에러 주입.
final class MockAllergyFirestore: AllergyFirestoreProviding, @unchecked Sendable {
    var recordsResponse: [AllergyRecord] = []
    var errorOnSave: Error?
    var errorOnDelete: Error?
    /// 지우기의 서버 답을 기다리는 사이 벌어지는 일.
    var whileWaiting: (@MainActor () -> Void)?

    private(set) var saveCalls: [AllergyRecord] = []
    private(set) var deleteCalls: [String] = []

    func saveAllergyRecord(_ record: AllergyRecord, userId: String, babyId: String) async throws {
        saveCalls.append(record)
        if let errorOnSave { throw errorOnSave }
    }

    func fetchAllergyRecords(userId: String, babyId: String) async throws -> [AllergyRecord] { recordsResponse }

    func deleteAllergyRecord(_ recordId: String, userId: String, babyId: String) async throws {
        deleteCalls.append(recordId)
        await whileWaiting?()
        if let errorOnDelete { throw errorOnDelete }
    }
}
