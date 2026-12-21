import Foundation

@MainActor @Observable
final class HealthViewModel: OptimisticReplaceable, UserScoped {
    var vaccinations: [Vaccination] = []
    var milestones: [Milestone] = []
    var hospitalVisits: [HospitalVisit] = []
    /// 서버에 묻고 있는 일 — 앱 뿌리 · 홈 · 건강 화면이 같은 아기를 부르면 이것을 함께 기다린다.
    private var loadTask: Task<Void, Never>?
    var isLoading: Bool { loadTask != nil }
    var errorMessage: String?
    /// 성장 위젯에서 열었을 때 1회성 — 건강 화면이 소비해 성장기록까지 push 한다(공지 푸시 pendingOpenFromPush 와 같은 꼴).
    var pendingOpenGrowth = false

    /// 들고 있는 목록의 주인 — 알림에 실을 이름도 여기서 나온다.
    private var shownBaby: Baby?
    private var babyName: String { shownBaby?.name ?? "아기" }
    /// 그 아기의 접종 · 발달을 받았나 — 받기 전의 빈 목록은 「일정이 없다」가 아니라 모르는 것이다.
    private var hasLoadedVaccinations = false
    private var hasLoadedMilestones = false
    private let firestoreService: HealthFirestoreProviding
    private let reminders: HospitalReminderScheduling
    private let allergies: AllergyFirestoreProviding
    private let activities: ActivityFirestoreProviding

    init(firestoreService: HealthFirestoreProviding = FirestoreService.shared,
         reminders: HospitalReminderScheduling = NotificationService.shared,
         allergies: AllergyFirestoreProviding = FirestoreService.shared,
         activities: ActivityFirestoreProviding = FirestoreService.shared) {
        self.firestoreService = firestoreService
        self.reminders = reminders
        self.allergies = allergies
        self.activities = activities
    }

    /// 이 아기를 보기 시작한다 — 다른 아기를 보고 있었으면 그 목록을 바로 비운다(답을 기다리지 않는다).
    /// 🩸 점검표 152: 아기를 바꾼 직후 홈에 앞 아기의 「접종 지연 N건」이 남아 있었다.
    func show(_ baby: Baby) {
        if !isShown(baby.id) { clearRecords() }
        shownBaby = baby   // 같은 아기여도 이름이 바뀌었을 수 있다
    }

    func reset() {
        clearRecords()
        shownBaby = nil   // 늦게 온 답도 버린다
        pendingOpenGrowth = false
        errorMessage = nil
    }

    /// 이 아기의 답을 받아도 되나 — 기다리는 사이 다른 아기로 바뀌었거나 로그아웃했으면 버린다.
    private func isShown(_ babyId: String) -> Bool {
        shownBaby?.id == babyId
    }

    private func clearRecords() {
        loadTask?.cancel()
        loadTask = nil
        hasLoadedVaccinations = false
        hasLoadedMilestones = false
        hasLoadedSolidFoods = false
        vaccinations = []
        milestones = []
        hospitalVisits = []
        allergyRecords = []
        solidFoodActivities = []
    }

    // MARK: - Computed: Vaccinations

    var upcomingVaccinations: [Vaccination] {
        let now = Date()
        let in30Days = Calendar.current.date(byAdding: .day, value: 30, to: now) ?? now
        return vaccinations.filter {
            !$0.isCompleted && $0.scheduledDate >= now && $0.scheduledDate <= in30Days
        }
    }

    var overdueVaccinations: [Vaccination] {
        vaccinations.filter { $0.isOverdue }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    /// 앱 사용 전(일정 생성 전)에 예정일이 지난 미기록 접종 — 지연 경고 대신 기록 안내 대상
    var unrecordedPastVaccinations: [Vaccination] {
        vaccinations.filter { $0.isUnrecordedPast }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var completedVaccinations: [Vaccination] {
        vaccinations.filter { $0.isCompleted }
    }

    /// 다음 미완료 접종 (예정일 기준 가장 가까운 것)
    var nextVaccination: Vaccination? {
        vaccinations
            .filter { !$0.isCompleted && $0.scheduledDate >= Calendar.current.startOfDay(for: Date()) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
            .first
    }

    /// 완료율 (0.0 ~ 1.0)
    var vaccinationCompletionRate: Double {
        guard !vaccinations.isEmpty else { return 0 }
        return Double(completedVaccinations.count) / Double(vaccinations.count)
    }

    /// 완료 카운트 텍스트 e.g. "8/14 완료 (57%)"
    var vaccinationCompletionText: String {
        let total = vaccinations.count
        let done = completedVaccinations.count
        let pct = total > 0 ? Int((Double(done) / Double(total)) * 100) : 0
        return String(
            format: NSLocalizedString("vaccination.progress.text", comment: ""),
            done, total, pct
        )
    }

    // MARK: - Computed: Milestones

    var achievedMilestones: [Milestone] {
        milestones.filter { $0.isAchieved }
    }

    var pendingMilestones: [Milestone] {
        milestones.filter { !$0.isAchieved }
    }

    // MARK: - Computed: Hospital Visits

    var upcomingVisits: [HospitalVisit] {
        hospitalVisits.filter { $0.isUpcoming }
            .sorted { $0.visitDate < $1.visitDate }
    }

    var pastVisits: [HospitalVisit] {
        hospitalVisits.filter { $0.isPast }
    }

    var nextVisit: HospitalVisit? {
        upcomingVisits.first
    }

    var recentHospitalNames: [String] {
        Array(Set(hospitalVisits.map(\.hospitalName).filter { !$0.isEmpty })).sorted()
    }

    // MARK: - Load

    /// 그 아기의 접종 · 발달 · 병원 기록을 부른다. 열어 둔 목록이 건강 화면을 덮고 있어도 앱 뿌리가 불러 채운다.
    /// 🩸 2026-12-20: 접종 목록을 연 채 다른 탭에서 아기를 바꾸고 돌아오면 목록이 비어 있었다(건강 화면의 `.task` 가 쉬고 있었다).
    /// - Returns: 끝나기를 기다릴 때 쓴다.
    @discardableResult
    func loadAll(userId: String, baby: Baby) -> Task<Void, Never> {
        show(baby)
        if let loadTask { return loadTask }
        let task = Task {
            var failure: Error?
            do { try await loadLists(userId: userId, babyId: baby.id) } catch { failure = error }
            guard !Task.isCancelled else { return }   // 그사이 다른 아기로 바뀌었다 — 그 아기의 일이 이어서 한다
            loadTask = nil
            guard let failure else { return }
            logSilent("건강 정보를 불러오지 못했습니다", error: failure, logger: AppLogger.firestore)
            errorMessage = "건강 정보를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
        loadTask = task
        return task
    }

    /// 셋을 함께 묻고 **답이 오는 대로** 넣는다.
    /// 🩸 셋이 다 올 때까지 들고 있다가 넣어, 그사이 적은 병원 기록과 「접종 완료」가 먼저 온 답에 덮여 화면에서 사라졌다.
    private func loadLists(userId: String, babyId: String) async throws {
        try await RetryHelper.withRetry {
            async let vax: Void = self.loadVaccinations(userId: userId, babyId: babyId)
            async let ms: Void = self.loadMilestones(userId: userId, babyId: babyId)
            async let hv: Void = self.loadHospitalVisits(userId: userId, babyId: babyId)
            _ = try await (vax, ms, hv)
        }
        try Task.checkCancellation()
        scheduleVaccinationReminders()
    }

    private func loadVaccinations(userId: String, babyId: String) async throws {
        let answer = try await firestoreService.fetchVaccinations(userId: userId, babyId: babyId)
        guard let answer, !Task.isCancelled else { return }
        vaccinations = answer
        hasLoadedVaccinations = true
    }

    private func loadMilestones(userId: String, babyId: String) async throws {
        let answer = try await firestoreService.fetchMilestones(userId: userId, babyId: babyId)
        guard let answer, !Task.isCancelled else { return }
        milestones = answer
        hasLoadedMilestones = true
    }

    private func loadHospitalVisits(userId: String, babyId: String) async throws {
        let answer = try await firestoreService.fetchHospitalVisits(userId: userId, babyId: babyId)
        guard !Task.isCancelled else { return }
        hospitalVisits = answer
    }

    // MARK: - Vaccination Actions

    func markVaccinationComplete(
        _ vaccination: Vaccination,
        administeredDate: Date,
        userId: String
    ) async {
        // 중복 접종 방지: 같은 백신 + 같은 차수가 이미 완료된 경우
        let isDuplicate = vaccinations.contains { v in
            v.vaccine == vaccination.vaccine &&
            v.doseNumber == vaccination.doseNumber &&
            v.id != vaccination.id &&
            v.isCompleted
        }
        guard !isDuplicate else {
            errorMessage = "이미 완료된 접종입니다. (\(vaccination.vaccine.displayName) \(vaccination.doseNumber)차)"
            return
        }

        var updated = vaccination
        updated.isCompleted = true
        updated.administeredDate = administeredDate

        if await optimisticReplace(
            in: \.vaccinations, original: vaccination, with: updated,
            save: { try await self.firestoreService.saveVaccination(updated, userId: userId) }
        ) != nil {
            queueHealthSaveOffline(updated, collection: FirestoreCollections.vaccinations, babyId: updated.babyId, documentId: updated.id, userId: userId)
            reapply(updated, in: \.vaccinations)
        }
    }

    /// 미기록 과거 접종 일괄 완료 (접종일=예정일). 사용자가 확인 다이얼로그를 거친 경우에만 호출.
    func markAllUnrecordedPastComplete(userId: String) async {
        let backfilled = Vaccination.completedBackfill(of: vaccinations)
        guard let babyId = backfilled.first?.babyId else { return }

        let undos = backfilled.compactMap { ListUndo(&vaccinations, id: $0.id, to: $0) }
        guard let rejection = await rejection(of: backfilled, userId: userId) else { return }
        logSilent("지난 접종 일괄 기록에 실패했습니다", error: rejection, logger: AppLogger.firestore)
        errorMessage = "지난 접종 일괄 기록에 실패했습니다. 잠시 후 다시 시도해 주세요."
        guard isShown(babyId) else { return }   // 기다리는 사이 다른 아기로 바꿨다
        for undo in undos { undo.putBack(in: &vaccinations) }
    }

    func undoVaccinationComplete(_ vaccination: Vaccination, userId: String) async {
        var updated = vaccination
        updated.isCompleted = false
        updated.administeredDate = nil

        if await optimisticReplace(
            in: \.vaccinations, original: vaccination, with: updated,
            save: { try await self.firestoreService.saveVaccination(updated, userId: userId) }
        ) != nil {
            queueHealthSaveOffline(updated, collection: FirestoreCollections.vaccinations, babyId: updated.babyId, documentId: updated.id, userId: userId)
            reapply(updated, in: \.vaccinations)
        }
    }

    /// optimisticReplace 실패(rollback 후) 시 낙관 상태 재적용 — 오프라인 큐 적재분을 화면에 유지.
    private func reapply<Item: Identifiable>(_ item: Item, in keyPath: ReferenceWritableKeyPath<HealthViewModel, [Item]>) {
        if let idx = self[keyPath: keyPath].firstIndex(where: { $0.id == item.id }) {
            self[keyPath: keyPath][idx] = item
        }
    }

    /// 오프라인 저장 폴백 — 연결 복구 시 자동 동기화 (Activity 큐 경로와 동일 계약).
    private func queueHealthSaveOffline(
        _ document: some Encodable,
        collection: String,
        babyId: String,
        documentId: String,
        userId: String,
        type: PendingOperation.OperationType = .update
    ) {
        let path = FirestoreCollections.babyChildPath(userId: userId, babyId: babyId, collection: collection)
        if !OfflineQueue.shared.enqueueSave(document, collectionPath: path, documentId: documentId, type: type) {
            AppLogger.firestore.error("오프라인 큐 인코딩 실패 — \(collection)/\(documentId) 큐잉 누락")
        }
        InfoToastCenter.shared.offlineSaved()
    }

    // MARK: - Milestone Actions

    func toggleMilestone(_ milestone: Milestone, userId: String, achievedDate: Date? = nil) async {
        var updated = milestone
        updated.isAchieved = !milestone.isAchieved
        updated.achievedDate = updated.isAchieved ? (achievedDate ?? Date()) : nil

        if await optimisticReplace(
            in: \.milestones, original: milestone, with: updated,
            save: { try await self.firestoreService.saveMilestone(updated, userId: userId) }
        ) != nil {
            queueHealthSaveOffline(updated, collection: FirestoreCollections.milestones, babyId: updated.babyId, documentId: updated.id, userId: userId)
            reapply(updated, in: \.milestones)
        }
    }

    func updateMilestoneDate(_ milestone: Milestone, achievedDate: Date, userId: String) async {
        var updated = milestone
        updated.achievedDate = achievedDate

        if await optimisticReplace(
            in: \.milestones, original: milestone, with: updated,
            save: { try await self.firestoreService.saveMilestone(updated, userId: userId) }
        ) != nil {
            queueHealthSaveOffline(updated, collection: FirestoreCollections.milestones, babyId: updated.babyId, documentId: updated.id, userId: userId)
            reapply(updated, in: \.milestones)
        }
    }

    // MARK: - Schedule Generation

    /// 접종 · 발달 일정이 없는 아기면 한 벌 만든다 — 그 아기의 목록을 **받아 보고** 비었을 때만(모르고 만들면 두 벌이 된다).
    /// 만든 것은 바로 목록에 보인다.
    /// - Returns: 저장이 끝나기를 기다릴 때 쓴다(nil = 만들 것이 없다).
    @discardableResult
    func generateScheduleIfNeeded(for baby: Baby, userId: String) -> Task<Void, Never>? {
        guard isShown(baby.id) else { return nil }
        let schedule = hasLoadedVaccinations && vaccinations.isEmpty
            ? Vaccination.generateSchedule(babyId: baby.id, birthDate: baby.birthDate) : []
        let checklist = hasLoadedMilestones && milestones.isEmpty ? Milestone.generateChecklist(babyId: baby.id) : []
        guard !schedule.isEmpty || !checklist.isEmpty else { return nil }
        vaccinations += schedule
        milestones += checklist
        return Task { await saveSchedule(schedule, checklist, babyId: baby.id, userId: userId) }
    }

    /// 둘을 함께 보낸다 — 하나의 답을 기다린 뒤 보내면, 망이 끊긴 동안 다른 하나는 기기에도 남지 않아 새로 고칠 때 한 벌이 더 생긴다.
    private func saveSchedule(_ schedule: [Vaccination], _ checklist: [Milestone], babyId: String, userId: String) async {
        async let scheduleAnswer = rejection(of: schedule, userId: userId)
        async let checklistAnswer = rejection(of: checklist, userId: userId)
        let (noSchedule, noChecklist) = await (scheduleAnswer, checklistAnswer)
        if let error = noSchedule ?? noChecklist {
            logSilent("스케줄 생성에 실패했습니다", error: error, logger: AppLogger.firestore)
        }
        guard isShown(babyId) else { return }
        if noSchedule != nil { vaccinations.removeAll { vax in schedule.contains { $0.id == vax.id } } }
        if noChecklist != nil { milestones.removeAll { item in checklist.contains { $0.id == item.id } } }
        if noSchedule != nil || noChecklist != nil {
            errorMessage = "스케줄 생성에 실패했습니다. 잠시 후 다시 시도해 주세요."
        }
        scheduleVaccinationReminders()
    }

    private func rejection(of schedule: [Vaccination], userId: String) async -> Error? {
        guard !schedule.isEmpty else { return nil }
        return await serverRejection { try await firestoreService.saveVaccinations(schedule, userId: userId) }
    }

    private func rejection(of checklist: [Milestone], userId: String) async -> Error? {
        guard !checklist.isEmpty else { return nil }
        return await serverRejection { try await firestoreService.saveMilestones(checklist, userId: userId) }
    }

    // MARK: - Hospital Visit Actions

    func saveHospitalVisit(_ visit: HospitalVisit, userId: String) async {
        // Optimistic update
        if let idx = hospitalVisits.firstIndex(where: { $0.id == visit.id }) {
            hospitalVisits[idx] = visit
        } else {
            hospitalVisits.append(visit)
            hospitalVisits.sort { $0.visitDate > $1.visitDate }
        }

        RecentHospitals.add(visit.hospitalName)
        // 기기 알림이라 망과 상관없다. 지난날로 고치면 새로 걸리지 않으므로 옛 날짜의 알림부터 지운다.
        reminders.cancelHospitalReminders(visitId: visit.id)
        reminders.scheduleHospitalReminders(for: visit, babyName: babyName)

        do {
            try await firestoreService.saveHospitalVisit(visit, userId: userId)
        } catch {
            // 오프라인 폴백: 큐 적재 + 낙관 유지.
            queueHealthSaveOffline(visit, collection: FirestoreCollections.hospitalVisits, babyId: visit.babyId, documentId: visit.id, userId: userId, type: .create)
        }
    }

    /// 지우는 순간 목록과 알림에서 함께 빠진다. 서버가 거부하면 둘 다 되돌린다.
    /// 돌려주는 글 = 안 된 까닭(nil = 지워졌다).
    func deleteHospitalVisit(_ visit: HospitalVisit, userId: String) async -> String? {
        let babyName = babyName   // 기다리는 사이 다른 아기로 바뀔 수 있다
        reminders.cancelHospitalReminders(visitId: visit.id)
        let rejection = await optimisticDelete(visit.id, in: \.hospitalVisits, stillShown: { isShown(visit.babyId) }, delete: {
            try await firestoreService.deleteHospitalVisit(visit.id, userId: userId, babyId: visit.babyId)
        })
        guard let rejection else { return nil }
        reminders.scheduleHospitalReminders(for: visit, babyName: babyName)
        return "병원 기록을 지우지 못했습니다. \(rejection.rejectionReason)"
    }

    // MARK: - Vaccination Reminders

    private func scheduleVaccinationReminders() {
        let upcoming = vaccinations.filter { !$0.isCompleted && $0.scheduledDate > Date() }
        NotificationService.shared.scheduleVaccinationReminders(vaccinations: upcoming, babyName: babyName)
        NotificationService.shared.scheduleSteppedVaccinationReminders(vaccinations: upcoming, babyName: babyName)
    }

    // MARK: - Allergy Records

    var allergyRecords: [AllergyRecord] = []

    // MARK: - Solid Food Activities (최근 90일 fetch — FoodSafety 분류용)

    var solidFoodActivities: [Activity] = []
    /// 그 아기의 이유식 기록을 받았나 — 석 달 치라 화면마다 다시 묻지 않는다.
    private(set) var hasLoadedSolidFoods = false

    /// 화면이 다른 목록을 받은 **뒤에** 이어서 부른다 — 그래서 보는 아기를 바꾸지 않는다(기다리는 사이 다른 아기를 골랐으면 그만둔다).
    /// 🩸 첫째의 화면이 뒤늦게 이어지며 첫째로 되돌려, 둘째를 받던 일이 멈추고 접종 · 병원 목록이 빈 채로 남았다.
    func loadRecentSolidFoods(userId: String, baby: Baby) async {
        let babyId = baby.id
        guard isShown(babyId) else { return }
        let ninetyDaysAgo = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        do {
            let recent = try await activities.fetchActivities(userId: userId, babyId: babyId, from: ninetyDaysAgo, to: Date())
            guard isShown(babyId) else { return }
            solidFoodActivities = recent.filter { $0.type == .feedingSolid }
            hasLoadedSolidFoods = true
        } catch {
            logSilent("이유식 기록 로드 실패", error: error, logger: AppLogger.firestore)
            guard isShown(babyId) else { return }
            errorMessage = "이유식 기록 로드 실패. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Food Safety Computed

    /// 이유식 활동 + 알레르기 기록을 결합한 식품 안전 분류 목록
    var foodSafetyEntries: [FoodSafetyEntry] {
        FoodSafetyService.buildEntries(activities: solidFoodActivities, allergyRecords: allergyRecords)
    }

    /// 특정 식품의 시도 히스토리 타임라인
    func foodHistory(for foodName: String) -> [FoodHistoryEvent] {
        FoodSafetyService.buildHistory(
            foodName: foodName,
            activities: solidFoodActivities,
            allergyRecords: allergyRecords
        )
    }

    // MARK: - Auto-Suggest Helper

    /// 이유식 저장 후 알레르기 자동 생성 제안이 필요한지 판단
    func shouldSuggestAllergyFromSolidFood(_ activity: Activity) -> Bool {
        FoodSafetyService.shouldSuggestAllergyRecord(for: activity)
    }

    /// 제안 알레르기 레코드 템플릿 생성 (사용자가 내용을 확인 후 저장)
    func suggestAllergyRecord(from activity: Activity, babyId: String) -> AllergyRecord? {
        guard let foodName = activity.foodName, !foodName.isEmpty else { return nil }
        let severity: AllergySeverity = activity.foodReaction == .allergy ? .mild : .mild
        return AllergyRecord(
            babyId: babyId,
            allergenName: foodName,
            reactionType: .other,
            severity: severity,
            date: activity.startTime,
            symptoms: [],
            note: activity.note
        )
    }

    func loadAllergyRecords(userId: String, baby: Baby) async {
        let babyId = baby.id
        show(baby)
        do {
            let records = try await allergies.fetchAllergyRecords(userId: userId, babyId: babyId)
            guard isShown(babyId) else { return }
            allergyRecords = records
        } catch {
            logSilent("알레르기 기록을 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            guard isShown(babyId) else { return }
            errorMessage = "알레르기 기록을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    func saveAllergyRecord(_ record: AllergyRecord, userId: String, babyId: String) async throws {
        if let index = allergyRecords.firstIndex(where: { $0.id == record.id }) {
            allergyRecords[index] = record
        } else {
            allergyRecords.insert(record, at: 0)
        }
        do {
            try await allergies.saveAllergyRecord(record, userId: userId, babyId: babyId)
        } catch {
            queueHealthSaveOffline(record, collection: FirestoreCollections.allergies, babyId: babyId, documentId: record.id, userId: userId, type: .create)
        }
    }

    /// 돌려주는 글 = 안 된 까닭(nil = 지워졌다).
    func deleteAllergyRecord(userId: String, babyId: String, recordId: String) async -> String? {
        let rejection = await optimisticDelete(recordId, in: \.allergyRecords, stillShown: { isShown(babyId) }, delete: {
            try await allergies.deleteAllergyRecord(recordId, userId: userId, babyId: babyId)
        })
        return rejection.map { "알레르기 기록을 지우지 못했습니다. \($0.rejectionReason)" }
    }
}
