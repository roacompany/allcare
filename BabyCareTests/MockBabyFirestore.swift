import Foundation
@testable import BabyCare

/// 아기 저장소 대역 — 호출 기록 + 에러 주입.
final class MockBabyFirestore: BabyFirestoreProviding, @unchecked Sendable {
    var babiesResponse: [Baby] = []
    var errorOnCreate: Error?
    var errorOnUpdate: Error?
    var errorOnUpdatePhoto: Error?
    var errorOnDelete: Error?
    /// 목록 · 등록 · 고치기 · 지우기의 답을 붙잡아 둔다.
    var heldAnswer: AnswerGate?

    private(set) var fetchCalls: [String] = []
    private(set) var createCalls: [Baby] = []
    private(set) var updateCalls: [Baby] = []
    private(set) var photoCalls: [(url: String, babyId: String)] = []
    private(set) var deleteCalls: [String] = []

    func fetchBabies(userId: String) async throws -> [Baby] {
        fetchCalls.append(userId)
        await heldAnswer?.wait()
        return babiesResponse
    }
    func fetchBaby(userId: String, babyId: String) async throws -> Baby? { nil }
    func fetchSharedAccess(userId: String) async throws -> [SharedBabyAccess] { [] }
    func removeSharedAccess(accessId: String, userId: String) async throws {}

    func createBaby(_ baby: Baby, userId: String) async throws {
        createCalls.append(baby)
        await heldAnswer?.wait()
        if let errorOnCreate { throw errorOnCreate }
    }

    func updateBaby(_ baby: Baby, userId: String) async throws {
        updateCalls.append(baby)
        await heldAnswer?.wait()
        if let errorOnUpdate { throw errorOnUpdate }
    }

    func updateBabyPhoto(_ url: String, babyId: String, userId: String) async throws {
        photoCalls.append((url, babyId))
        if let errorOnUpdatePhoto { throw errorOnUpdatePhoto }
    }

    func deleteBaby(_ babyId: String, userId: String) async throws {
        deleteCalls.append(babyId)
        await heldAnswer?.wait()
        if let errorOnDelete { throw errorOnDelete }
    }
}
