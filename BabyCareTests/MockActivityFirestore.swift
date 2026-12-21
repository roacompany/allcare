import Foundation
@testable import BabyCare

/// ActivityViewModel 통합 테스트용 Mock. 호출 기록 + 에러 주입 + in-memory fetch 스텁.
final class MockActivityFirestore: ActivityFirestoreProviding, @unchecked Sendable {
    var errorOnSave: Error?
    var errorOnUpdate: Error?
    var errorOnDelete: Error?
    /// 고치기 · 지우기의 서버 답을 기다리는 사이 벌어지는 일.
    var whileWaiting: (@MainActor () -> Void)?

    private(set) var saveActivityCalls: [Activity] = []
    /// 저장한 경로의 사용자(가족 공유면 아기 주인) — 「누구 경로에 저장했나」를 잰다.
    private(set) var saveActivityUserIds: [String] = []
    private(set) var updateActivityCalls: [Activity] = []
    private(set) var deleteActivityCalls: [String] = []
    private(set) var saveWeeklyMetricSnapshotCalls: [WeeklyMetricSnapshot] = []

    var activitiesByDate: [Activity] = []
    var activitiesByRange: [Activity] = []
    /// 아기마다 다른 기간 기록 — 안 적은 아기는 `activitiesByRange`.
    var rangeByBaby: [String: [Activity]] = [:]
    /// 아기마다 다른 오늘 기록 — 안 적은 아기는 `activitiesByDate`.
    var todayByBaby: [String: [Activity]] = [:]
    /// 날마다 다른 기록(그날 0시) — 적은 날은 이것이 먼저다.
    var recordsByDay: [Date: [Activity]] = [:]
    var errorOnFetch: Error?
    /// 이 아기의 답을 붙잡아 둔다(놓을 때까지 안 온다).
    var heldAnswers: [String: AnswerGate] = [:]
    /// 기록을 물은 아기들 — 같은 것을 두 번 묻지 않나 잰다.
    private(set) var fetchCalls: [String] = []
    var weeklyMetricSnapshotsResponse: [WeeklyMetricSnapshot] = []
    var statsResponse: UserStats?

    func saveActivity(_ activity: Activity, userId: String) async throws {
        saveActivityCalls.append(activity)
        saveActivityUserIds.append(userId)
        if let err = errorOnSave { throw err }
    }

    func updateActivity(_ activity: Activity, userId: String) async throws {
        updateActivityCalls.append(activity)
        await whileWaiting?()
        if let errorOnUpdate { throw errorOnUpdate }
    }

    func deleteActivity(_ activityId: String, userId: String, babyId: String) async throws {
        deleteActivityCalls.append(activityId)
        await whileWaiting?()
        if let errorOnDelete { throw errorOnDelete }
    }

    func fetchActivities(userId: String, babyId: String, date: Date) async throws -> [Activity] {
        try await answer(babyId)
        return recordsByDay[date.startOfDay] ?? todayByBaby[babyId] ?? activitiesByDate
    }

    func fetchActivities(userId: String, babyId: String, from startDate: Date, to endDate: Date) async throws -> [Activity] {
        try await answer(babyId)
        return rangeByBaby[babyId] ?? activitiesByRange
    }

    /// 이유식 · 간식 기록 — nil 이면 「모른다」(망이 없고 받아 둔 것도 없다).
    var foodRecordsByBaby: [String: [Activity]?] = [:]
    /// 망이 없어 이 휴대폰에 받아 둔 것만 오는 아기 — 빠진 옛 끼니가 있을 수 있다.
    var foodRecordsFromCache: Set<String> = []
    private(set) var foodFetchCalls: [String] = []

    func fetchFoodRecords(userId: String, babyId: String, limit: Int) async throws -> FoodRecordsAnswer {
        try await answer(babyId)
        foodFetchCalls.append(babyId)
        let isComplete = !foodRecordsFromCache.contains(babyId)
        if let known = foodRecordsByBaby[babyId] {
            return known.map { FoodRecordsAnswer(records: $0, isComplete: isComplete) } ?? FoodRecordsAnswer(records: [], isComplete: false)
        }
        let records = (rangeByBaby[babyId] ?? activitiesByRange).filter { $0.type == .feedingSolid || $0.type == .feedingSnack }
        return FoodRecordsAnswer(records: records, isComplete: isComplete)
    }

    private func answer(_ babyId: String) async throws {
        let held = heldAnswers[babyId]   // 물은 순간에 정한다 — 물은 뒤에 풀어도 이 답은 붙잡혀 있다
        fetchCalls.append(babyId)
        await held?.wait()
        if let errorOnFetch { throw errorOnFetch }
    }

    func fetchWeeklyMetricSnapshots(userId: String, babyId: String, limit: Int) async throws -> [WeeklyMetricSnapshot] {
        weeklyMetricSnapshotsResponse
    }

    func saveWeeklyMetricSnapshot(_ snapshot: WeeklyMetricSnapshot, userId: String, babyId: String) async throws {
        saveWeeklyMetricSnapshotCalls.append(snapshot)
    }

    func fetchStats(userId: String) async throws -> UserStats? {
        statsResponse
    }
}

/// 서버 답을 붙잡아 두었다가 놓는다 — 「답이 늦게 왔다」를 만든다.
@MainActor
final class AnswerGate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    nonisolated init() {}

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
