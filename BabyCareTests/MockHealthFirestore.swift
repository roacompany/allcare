import Foundation
@testable import BabyCare

/// 접종 · 발달 · 병원 기록 저장소 대역 — 호출 기록 + 에러 주입.
final class MockHealthFirestore: HealthFirestoreProviding, @unchecked Sendable {
    /// 아기마다 다른 답.
    var vaccinationsByBaby: [String: [Vaccination]] = [:]
    var milestonesByBaby: [String: [Milestone]] = [:]
    var visitsByBaby: [String: [HospitalVisit]] = [:]
    /// 이 아기의 답(셋 다)을 붙잡아 둔다.
    var heldAnswers: [String: AnswerGate] = [:]
    /// 접종의 답만 붙잡아 둔다 — 이정표와 병원은 먼저 온다.
    var heldVaccinations: AnswerGate?
    /// 접종 · 이정표 묶음 저장의 답을 붙잡아 둔다(망이 끊겼다).
    var heldSaves: AnswerGate?
    /// 망이 없고 이 기기에 받아 둔 일정도 없다.
    var isScheduleUnknown = false
    var errorOnFetchVaccinations: Error?
    var errorOnFetchVisits: Error?
    var errorOnSave: Error?
    var errorOnSaveVaccinations: Error?
    var errorOnSaveMilestones: Error?
    var errorOnDelete: Error?
    /// 지우기의 서버 답을 기다리는 사이 벌어지는 일.
    var whileWaiting: (@MainActor () -> Void)?

    /// 목록을 물은 아기 — 한 번 부를 때 하나(접종을 물을 때 센다).
    private(set) var loadCalls: [String] = []
    private(set) var savedSchedules: [[Vaccination]] = []
    private(set) var savedChecklists: [[Milestone]] = []
    private(set) var saveCalls: [HospitalVisit] = []
    private(set) var deleteCalls: [String] = []

    func fetchVaccinations(userId: String, babyId: String) async throws -> [Vaccination]? {
        loadCalls.append(babyId)
        await heldAnswers[babyId]?.wait()
        await heldVaccinations?.wait()
        if let errorOnFetchVaccinations { throw errorOnFetchVaccinations }
        return isScheduleUnknown ? nil : vaccinationsByBaby[babyId] ?? []
    }
    func saveVaccination(_ vaccination: Vaccination, userId: String) async throws {}
    func saveVaccinations(_ vaccinations: [Vaccination], userId: String) async throws {
        savedSchedules.append(vaccinations)
        await heldSaves?.wait()
        if let errorOnSaveVaccinations { throw errorOnSaveVaccinations }
    }

    func fetchMilestones(userId: String, babyId: String) async throws -> [Milestone]? {
        await heldAnswers[babyId]?.wait()
        return isScheduleUnknown ? nil : milestonesByBaby[babyId] ?? []
    }
    func saveMilestone(_ milestone: Milestone, userId: String) async throws {}
    func saveMilestones(_ milestones: [Milestone], userId: String) async throws {
        savedChecklists.append(milestones)
        await heldSaves?.wait()
        if let errorOnSaveMilestones { throw errorOnSaveMilestones }
    }

    func fetchHospitalVisits(userId: String, babyId: String) async throws -> [HospitalVisit] {
        await heldAnswers[babyId]?.wait()
        if let errorOnFetchVisits { throw errorOnFetchVisits }
        return visitsByBaby[babyId] ?? []
    }

    func saveHospitalVisit(_ visit: HospitalVisit, userId: String) async throws {
        saveCalls.append(visit)
        if let errorOnSave { throw errorOnSave }
    }

    func deleteHospitalVisit(_ visitId: String, userId: String, babyId: String) async throws {
        deleteCalls.append(visitId)
        await whileWaiting?()
        if let errorOnDelete { throw errorOnDelete }
    }
}

/// 방문 알림 대역 — 지금 걸려 있는 방문과 거기 실린 아기 이름. 진짜처럼 지난 방문은 걸지 않고, 걸려 있던 것을 지우지도 않는다.
@MainActor
final class MockHospitalReminders: HospitalReminderScheduling {
    private(set) var babyNames: [String: String] = [:]
    var pending: Set<String> { Set(babyNames.keys) }

    func scheduleHospitalReminders(for visit: HospitalVisit, babyName: String) {
        guard (visit.scheduledDate ?? visit.visitDate) > Date() else { return }
        babyNames[visit.id] = babyName
    }
    func cancelHospitalReminders(visitId: String) { babyNames[visitId] = nil }
}
