import Foundation
@testable import BabyCare

/// RoutineViewModel 단위 테스트용 Mock. 호출 기록 + 에러 주입.
final class MockRoutineFirestore: RoutineFirestoreProviding, @unchecked Sendable {
    var errorOnSave: Error?
    var errorOnDelete: Error?
    var routinesResponse: [Routine] = []

    private(set) var savedRoutines: [Routine] = []
    private(set) var deletedRoutineIds: [String] = []

    func saveRoutine(_ routine: Routine, userId: String) async throws {
        savedRoutines.append(routine)
        if let err = errorOnSave { throw err }
    }

    func fetchRoutines(userId: String) async throws -> [Routine] {
        routinesResponse
    }

    func deleteRoutine(_ routineId: String, userId: String) async throws {
        deletedRoutineIds.append(routineId)
        if let errorOnDelete { throw errorOnDelete }
    }
}
