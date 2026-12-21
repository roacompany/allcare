import FirebaseFirestore
import Foundation

/// HealthViewModel 이 의존하는 알레르기 기록 R/W narrow protocol (ISP).
protocol AllergyFirestoreProviding: Sendable {
    func saveAllergyRecord(_ record: AllergyRecord, userId: String, babyId: String) async throws
    func fetchAllergyRecords(userId: String, babyId: String) async throws -> [AllergyRecord]
    /// 서버 답을 기다린다(거부와 `.timedOut` 을 던진다).
    func deleteAllergyRecord(_ recordId: String, userId: String, babyId: String) async throws
}

extension FirestoreService: AllergyFirestoreProviding {}

extension FirestoreService {
    // MARK: - Allergy

    func saveAllergyRecord(_ record: AllergyRecord, userId: String, babyId: String) async throws {
        let ref = db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(babyId)
            .collection(FirestoreCollections.allergies)
            .document(record.id)
        try await ref.setData(from: record)
    }

    func fetchAllergyRecords(userId: String, babyId: String) async throws -> [AllergyRecord] {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(babyId)
            .collection(FirestoreCollections.allergies)
            .order(by: "date", descending: true)
            .getDocuments()
        return decodeDocuments(snapshot.documents, as: AllergyRecord.self)
    }

    func deleteAllergyRecord(_ recordId: String, userId: String, babyId: String) async throws {
        try await deleteConfirmed(
            db.collection(FirestoreCollections.users)
                .document(userId)
                .collection(FirestoreCollections.babies)
                .document(babyId)
                .collection(FirestoreCollections.allergies)
                .document(recordId)
        )
    }
}
