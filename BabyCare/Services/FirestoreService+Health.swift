import FirebaseFirestore
import Foundation

/// HealthViewModel 이 의존하는 접종 · 발달 · 병원 기록 R/W narrow protocol (ISP).
protocol HealthFirestoreProviding: Sendable {
    /// nil = 모른다 — 망이 없고 이 기기에 받아 둔 것도 없다. 「하나도 없다」(빈 목록)와 다르다.
    func fetchVaccinations(userId: String, babyId: String) async throws -> [Vaccination]?
    func saveVaccination(_ vaccination: Vaccination, userId: String) async throws
    func saveVaccinations(_ vaccinations: [Vaccination], userId: String) async throws
    /// nil = 모른다(위와 같다).
    func fetchMilestones(userId: String, babyId: String) async throws -> [Milestone]?
    func saveMilestone(_ milestone: Milestone, userId: String) async throws
    func saveMilestones(_ milestones: [Milestone], userId: String) async throws
    func fetchHospitalVisits(userId: String, babyId: String) async throws -> [HospitalVisit]
    func saveHospitalVisit(_ visit: HospitalVisit, userId: String) async throws
    /// 서버 답을 기다린다(거부와 `.timedOut` 을 던진다).
    func deleteHospitalVisit(_ visitId: String, userId: String, babyId: String) async throws
}

extension FirestoreService: HealthFirestoreProviding {}

extension FirestoreService {
        // MARK: - Vaccination

    func saveVaccination(_ vaccination: Vaccination, userId: String) async throws {
        let ref = db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(vaccination.babyId)
            .collection(FirestoreCollections.vaccinations)
            .document(vaccination.id)
        try ref.setData(from: vaccination)
    }

    func saveVaccinations(_ vaccinations: [Vaccination], userId: String) async throws {
        let batch = db.batch()
        for vax in vaccinations {
            let ref = db.collection(FirestoreCollections.users)
                .document(userId)
                .collection(FirestoreCollections.babies)
                .document(vax.babyId)
                .collection(FirestoreCollections.vaccinations)
                .document(vax.id)
            try batch.setData(from: vax, forDocument: ref)
        }
        try await commitConfirmed(batch)
    }

    func fetchVaccinations(userId: String, babyId: String) async throws -> [Vaccination]? {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(babyId)
            .collection(FirestoreCollections.vaccinations)
            .order(by: "scheduledDate", descending: false)
            .getDocuments()
        return known(snapshot, as: Vaccination.self)
    }

    // MARK: - Milestone

    func saveMilestone(_ milestone: Milestone, userId: String) async throws {
        let ref = db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(milestone.babyId)
            .collection(FirestoreCollections.milestones)
            .document(milestone.id)
        try ref.setData(from: milestone)
    }

    func saveMilestones(_ milestones: [Milestone], userId: String) async throws {
        let batch = db.batch()
        for ms in milestones {
            let ref = db.collection(FirestoreCollections.users)
                .document(userId)
                .collection(FirestoreCollections.babies)
                .document(ms.babyId)
                .collection(FirestoreCollections.milestones)
                .document(ms.id)
            try batch.setData(from: ms, forDocument: ref)
        }
        try await commitConfirmed(batch)
    }

    func fetchMilestones(userId: String, babyId: String) async throws -> [Milestone]? {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(babyId)
            .collection(FirestoreCollections.milestones)
            .order(by: "expectedAgeMonths", descending: false)
            .getDocuments()
        return known(snapshot, as: Milestone.self)
    }

    /// 망이 없으면 이 기기에 받아 둔 것만 온다 — 그것마저 없으면 「하나도 없다」가 아니라 모르는 것이다(nil).
    private func known<T: Decodable>(_ snapshot: QuerySnapshot, as type: T.Type) -> [T]? {
        snapshot.isEmpty && snapshot.metadata.isFromCache ? nil : decodeDocuments(snapshot.documents, as: type)
    }

    // MARK: - Hospital Visit

    func saveHospitalVisit(_ visit: HospitalVisit, userId: String) async throws {
        let ref = db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(visit.babyId)
            .collection(FirestoreCollections.hospitalVisits)
            .document(visit.id)
        try ref.setData(from: visit)
    }

    func fetchHospitalVisits(userId: String, babyId: String) async throws -> [HospitalVisit] {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.babies)
            .document(babyId)
            .collection(FirestoreCollections.hospitalVisits)
            .order(by: "visitDate", descending: true)
            .getDocuments()
        return decodeDocuments(snapshot.documents, as: HospitalVisit.self)
    }

    func deleteHospitalVisit(_ visitId: String, userId: String, babyId: String) async throws {
        try await deleteConfirmed(
            db.collection(FirestoreCollections.users)
                .document(userId)
                .collection(FirestoreCollections.babies)
                .document(babyId)
                .collection(FirestoreCollections.hospitalVisits)
                .document(visitId)
        )
    }

    // MARK: - Hospital Visit
}
