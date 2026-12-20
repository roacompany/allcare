import Foundation

@MainActor @Observable
final class GrowthViewModel {
    var records: [GrowthRecord] = []
    var isLoading = false
    var saveError: String?

    private let firestoreService: GrowthFirestoreProviding
    private let badges: BadgeAwarder

    /// 들고 있는 기록의 주인 — 답이 왔을 때 달라져 있으면 그 답은 버린다.
    private var shownBabyId: String?

    /// 저장하는 중 — 두 입력 창의 「저장」을 잠근다. 새 기록은 누를 때마다 새로 만들어지므로, 잠그지 않으면 같은 기록이 또 남는다.
    private(set) var isSaving = false

    init(firestoreService: GrowthFirestoreProviding = FirestoreService.shared, badges: BadgeAwarder = BadgeAwarder()) {
        self.firestoreService = firestoreService
        self.badges = badges
    }

    // MARK: - Load

    func loadRecords(userId: String, babyId: String) async {
        if babyId != shownBabyId { records = [] }   // 앞 아기의 키와 몸무게를 치운다
        shownBabyId = babyId
        isLoading = true
        defer { if shownBabyId == babyId { isLoading = false } }
        do {
            let fetched = try await firestoreService.fetchGrowthRecords(userId: userId, babyId: babyId)
            guard shownBabyId == babyId else { return }
            records = fetched
        } catch {
            logSilent("성장 기록 로드 실패", error: error, logger: AppLogger.firestore)
            guard shownBabyId == babyId else { return }
            records = []
        }
    }

    // MARK: - Save

    /// 성장 기록 저장.
    /// - Parameter userId: 데이터 저장 path (가족 공유 시 owner uid).
    /// - Parameter currentUserId: 배지 부여 본인 uid (H-4 회귀 fix).
    func saveRecord(_ record: GrowthRecord, userId: String, currentUserId: String, baby: Baby? = nil) async throws {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await firestoreService.saveGrowthRecord(record, userId: userId)
        } catch {
            // 오프라인 폴백: 큐 적재 + 낙관 반영 (연결 시 자동 동기화). 배지/위젯은 다음 온라인 기록 때 재계산.
            enqueueOfflineGrowthRecord(record, userId: userId, type: .create)
            records.append(record)
            records.sort { $0.date < $1.date }
            InfoToastCenter.shared.offlineSaved()
            return
        }
        AnalyticsService.shared.trackEvent(AnalyticsEvents.growthDataInput)
        records.append(record)
        records.sort { $0.date < $1.date }
        badges.award(.init(kind: .growthLogged, babyId: record.babyId, at: record.date), userId: currentUserId)

        // 위젯 성장 백분위 동기화
        if let baby {
            syncWidgetGrowthPercentile(record: record, baby: baby)
        }
    }

    /// 오프라인 저장 폴백 — 연결 복구 시 자동 동기화 (Activity 큐 경로와 동일 계약).
    private func enqueueOfflineGrowthRecord(_ record: GrowthRecord, userId: String, type: PendingOperation.OperationType) {
        let path = FirestoreCollections.babyChildPath(userId: userId, babyId: record.babyId, collection: FirestoreCollections.growth)
        if !OfflineQueue.shared.enqueueSave(record, collectionPath: path, documentId: record.id, type: type) {
            AppLogger.firestore.error("오프라인 큐 인코딩 실패 — growth \(record.id) 큐잉 누락")
        }
    }

    // MARK: - Widget Sync

    private func syncWidgetGrowthPercentile(record: GrowthRecord, baby: Baby) {
        let ageMonths = baby.ageInMonths(at: record.date)

        let weightPct: Double?
        if let weight = record.weight {
            weightPct = PercentileCalculator.percentile(value: weight, ageMonths: ageMonths, gender: baby.gender, metric: .weight)
        } else {
            weightPct = nil
        }

        let heightPct: Double?
        if let height = record.height {
            heightPct = PercentileCalculator.percentile(value: height, ageMonths: ageMonths, gender: baby.gender, metric: .height)
        } else {
            heightPct = nil
        }

        let percentile = WidgetGrowthPercentile(
            weightKg: record.weight,
            weightPercentile: weightPct,
            heightCm: record.height,
            heightPercentile: heightPct,
            measuredAt: record.date
        )
        WidgetDataStore.updateGrowthPercentile(percentile, babyId: record.babyId)
    }

    // MARK: - Update

    func updateRecord(_ updated: GrowthRecord, userId: String) async throws {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await firestoreService.updateGrowthRecord(updated, userId: userId)
        } catch {
            enqueueOfflineGrowthRecord(updated, userId: userId, type: .update)
            InfoToastCenter.shared.offlineSaved()
        }
        if let idx = records.firstIndex(where: { $0.id == updated.id }) {
            records[idx] = updated
            records.sort { $0.date < $1.date }
        }
    }

    // MARK: - Delete

    func deleteRecord(_ record: GrowthRecord, userId: String, babyId: String) async throws {
        try await firestoreService.deleteGrowthRecord(record.id, userId: userId, babyId: babyId)
        records.removeAll { $0.id == record.id }
    }

    // MARK: - Growth Velocity Alert

    func scheduleGrowthVelocityAlert(baby: Baby) {
        let babyName = baby.name
        for metric in [GrowthMetric.weight, .height, .headCircumference] {
            if let result = PercentileCalculator.growthVelocity(
                records: records,
                metric: metric,
                gender: baby.gender,
                birthDate: baby.birthDate
            ), result.isSignificant {
                Task { @MainActor in
                    NotificationService.shared.scheduleGrowthVelocityAlert(babyName: babyName)
                }
                break
            }
        }
    }
}
