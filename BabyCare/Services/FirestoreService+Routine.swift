import FirebaseFirestore
import Foundation

/// RoutineViewModel 이 의존하는 루틴 R/W narrow protocol (ISP).
protocol RoutineFirestoreProviding: Sendable {
    func saveRoutine(_ routine: Routine, userId: String) async throws
    func fetchRoutines(userId: String) async throws -> [Routine]
    /// 서버 답을 기다린다(거부와 `.timedOut` 을 던진다).
    func deleteRoutine(_ routineId: String, userId: String) async throws
}

extension FirestoreService: RoutineFirestoreProviding {}

extension FirestoreService {
        // MARK: - Routine

    func saveRoutine(_ routine: Routine, userId: String) async throws {
        let ref = db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.routines)
            .document(routine.id)
        try ref.setData(from: routine)
    }

    func fetchRoutines(userId: String) async throws -> [Routine] {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.routines)
            .order(by: "createdAt", descending: false)
            .getDocuments()
        return decodeDocuments(snapshot.documents, as: Routine.self)
    }

    func deleteRoutine(_ routineId: String, userId: String) async throws {
        try await deleteConfirmed(
            db.collection(FirestoreCollections.users)
                .document(userId)
                .collection(FirestoreCollections.routines)
                .document(routineId)
        )
    }
}
