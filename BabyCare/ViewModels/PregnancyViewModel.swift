import Foundation

/// 임신 모드 ViewModel.
/// Baby와 독립된 생명주기. FeatureFlag=false일 때도 VM은 항상 로드 가능 (테스트 용이성).
/// View에서 진입 지점 1곳에서만 FeatureFlag 분기 강제.
@MainActor @Observable
final class PregnancyViewModel: UserScoped {
    var activePregnancy: Pregnancy?
    var archivedPregnancies: [Pregnancy] = []
    var kickSessions: [KickSession] = []
    var prenatalVisits: [PrenatalVisit] = []
    var checklistItems: [PregnancyChecklistItem] = []
    var weightEntries: [PregnancyWeightEntry] = []
    var symptoms: [PregnancySymptom] = []
    var vitalEntries: [PregnancyVitalEntry] = []
    var contractionSessions: [ContractionSession] = []
    var moods: [PregnancyMood] = []

    /// 진행 중인 태동 세션 (UI가 실시간 갱신).
    var currentKickSession: KickSession?

    var isLoading = false
    var errorMessage: String?

    // MARK: - Pending Recovery (P2-2)

    /// stale pending 전환 감지 시 단일 orphan. nil = 모달 숨김.
    /// DP-4: pending 1개만 모달, 2개+ 는 Settings 배너 (별도 구현).
    var pendingOrphan: Pregnancy?

    /// pending 감지 임계값: 30초 초과 시 stale로 판단 (PLAN T1-5).
    /// nonisolated: 테스트 및 non-MainActor context에서도 접근 가능.
    nonisolated static let pendingStaleThreshold: TimeInterval = 30

    private let firestoreService: PregnancyFirestoreProviding

    init(firestoreService: PregnancyFirestoreProviding = FirestoreService.shared) {
        self.firestoreService = firestoreService
    }

    // MARK: - Data User Resolution

    /// 공유 임신 데이터 경로 분기. Baby 패턴과 동일.
    func dataUserId(currentUserId: String?) -> String? {
        activePregnancy?.ownerUserId ?? currentUserId
    }

    // MARK: - Load

    func loadActivePregnancy(userId: String) async {
        // UI 테스트 모드: UI_TESTING_WITH_PREGNANCY 플래그 시 mock 활성 임신 주입
        if CommandLine.arguments.contains("UI_TESTING") {
            if CommandLine.arguments.contains("UI_TESTING_WITH_PREGNANCY") {
                var mock = Pregnancy(
                    lmpDate: Calendar.current.date(byAdding: .day, value: -84, to: Date()),
                    dueDate: Calendar.current.date(byAdding: .day, value: 196, to: Date()),
                    fetusCount: 1,
                    babyNickname: "테스트아기"
                )
                mock.ownerUserId = userId
                self.activePregnancy = mock
            } else {
                self.activePregnancy = nil
            }
            isLoading = false
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            var p = try await firestoreService.fetchActivePregnancy(userId: userId)
            if p == nil {
                // 자신의 진행 중 임신이 없으면 파트너가 공유한 임신을 fallback으로 확인.
                p = try await firestoreService.fetchSharedPregnancy(currentUserId: userId)
            }
            if p?.ownerUserId == nil { p?.ownerUserId = userId }
            self.activePregnancy = p
            PregnancyWidgetSyncService.update(pregnancy: p)
            if let pid = p?.id, let dataOwner = p?.ownerUserId {
                await loadPregnancySubcollections(pregnancyId: pid, dataOwner: dataOwner)
            }
            // pending orphan 감지 (30초 임계값)
            detectPendingOrphan()
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    func loadArchivedPregnancies(userId: String) async {
        do {
            archivedPregnancies = try await firestoreService.fetchArchivedPregnancies(userId: userId)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Create / Update

    func createPregnancy(lmpDate: Date?, dueDate: Date?, fetusCount: Int = 1,
                         babyNickname: String? = nil, userId: String) async {
        // 입력 validation — UI DatePicker로 1차 차단되지만 service-level 방어.
        if let validationError = Self.validateInputs(lmpDate: lmpDate, dueDate: dueDate, fetusCount: fetusCount) {
            errorMessage = validationError
            return
        }
        // 중복 활성 임신 방지
        if activePregnancy != nil {
            errorMessage = "이미 진행 중인 임신이 있습니다. 먼저 종료해주세요."
            return
        }
        // LMP 또는 dueDate 중 하나 필수. LMP만 있으면 dueDate = LMP + 280일.
        let computed = Self.computeEddIfNeeded(lmpDate: lmpDate, dueDate: dueDate)
        var pregnancy = Pregnancy(
            lmpDate: lmpDate,
            dueDate: computed.dueDate,
            eddHistory: computed.dueDate.map { [$0] },
            fetusCount: fetusCount,
            babyNickname: babyNickname
        )
        pregnancy.ownerUserId = userId   // 영속화: 생성자가 소유자 (비대칭 공유 owner-write 기준)
        errorMessage = nil
        do {
            try await firestoreService.savePregnancy(pregnancy, userId: userId)
            await loadActivePregnancy(userId: userId)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 입력 검증 — 비정상 케이스 차단 (음수 임신 주차, 비현실 기간 등).
    /// 통과 시 nil, 실패 시 사용자 표시용 메시지 반환.
    static func validateInputs(lmpDate: Date?, dueDate: Date?, fetusCount: Int) -> String? {
        guard fetusCount >= 1 && fetusCount <= 5 else {
            return "태아 수는 1~5명 사이여야 합니다."
        }
        let now = Date()
        if let lmp = lmpDate, lmp > now {
            return "마지막 월경일은 오늘 이전이어야 합니다."
        }
        if let edd = dueDate {
            // EDD가 너무 과거 (출산 예정일이 이미 한참 지남)면 거부
            let cal = Calendar.current
            if let lower = cal.date(byAdding: .day, value: -90, to: now), edd < lower {
                return "예정일이 과거입니다. 출산이 완료되었다면 출산 전환을 사용하세요."
            }
            // EDD가 너무 미래
            if let upper = cal.date(byAdding: .day, value: 310, to: now), edd > upper {
                return "예정일이 너무 미래입니다."
            }
        }
        if let lmp = lmpDate, let edd = dueDate, edd <= lmp {
            return "예정일은 마지막 월경일 이후여야 합니다."
        }
        if lmpDate == nil && dueDate == nil {
            return "마지막 월경일 또는 예정일 중 하나는 필수입니다."
        }
        return nil
    }

    /// 긴급 복구용 — 활성 임신 데이터 완전 삭제 (하위 컬렉션 cascade).
    /// 실수로 생성된 pregnancy가 baby dashboard를 덮어쓰는 상황 등 escape hatch.
    /// 사용 후 PregnancyWidget clear + activePregnancy nil 반영.
    func deleteActivePregnancy(userId: String) async {
        guard let p = activePregnancy else { return }
        do {
            try await firestoreService.deletePregnancy(p.id, userId: userId)
            activePregnancy = nil
            kickSessions = []
            prenatalVisits = []
            checklistItems = []
            weightEntries = []
            vitalEntries = []
            contractionSessions = []
            PregnancyWidgetSyncService.update(pregnancy: nil)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    /// EDD 변경 시 이력 보존 (append-only).
    func updateEDD(newDueDate: Date, userId: String) async {
        guard var p = activePregnancy else { return }
        var history = p.eddHistory ?? []
        if let existing = p.dueDate, !history.contains(existing) {
            history.append(existing)
        }
        p.dueDate = newDueDate
        p.eddHistory = history
        p.updatedAt = Date()
        do {
            try await firestoreService.savePregnancy(p, userId: userId)
            self.activePregnancy = p
            PregnancyWidgetSyncService.update(pregnancy: p)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 국민행복카드 수동 사용액 갱신(원·음수 방지). userId = 소유자 path(#41).
    func updateVoucherUsed(_ amount: Int, userId: String) async {
        guard var p = activePregnancy else { return }
        p.voucherUsedAmount = max(0, amount)
        p.updatedAt = Date()
        do {
            try await firestoreService.savePregnancy(p, userId: userId)
            self.activePregnancy = p
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 임신 전 키·체중 기준 정보 갱신(BMI 권장 증가밴드 기준점). nil 전달 시 해당 값 제거.
    /// 공유 임신 데이터는 소유자 path로 저장(#41).
    func setPrePregnancyBaseline(heightCm: Double?, weightKg: Double?, userId: String) async {
        guard var p = activePregnancy else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        p.prePregnancyHeight = heightCm
        p.prePregnancyWeight = weightKg
        p.updatedAt = Date()
        do {
            try await firestoreService.savePregnancy(p, userId: owner)
            self.activePregnancy = p
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Week / D-day

    var currentWeekAndDay: (weeks: Int, days: Int)? {
        activePregnancy?.currentWeekAndDay
    }

    var dDay: Int? {
        activePregnancy?.dDay
    }

    // MARK: - Kick Session

    func startKickSession(userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#19)
        let session = KickSession(pregnancyId: pid)
        currentKickSession = session
        do {
            try await firestoreService.saveKickSession(session, userId: owner, pregnancyId: pid)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    func recordKick(userId: String) async {
        guard var session = currentKickSession, let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId
        session.kicks.append(KickEvent())
        // ACOG 2시간 초과 시 자동 종료.
        let didAutoEnd = session.exceededTwoHours
        if didAutoEnd {
            session.endedAt = session.startedAt.addingTimeInterval(AppConstants.kickSessionMaxSeconds)
            currentKickSession = nil
        } else {
            currentKickSession = session
        }
        do {
            try await firestoreService.saveKickSession(session, userId: owner, pregnancyId: pid)
            // 자동 종료된 세션도 히스토리에 즉시 반영 (수동 endKickSession 과 동일 — 누락 시 완료 세션이 UI 에서 사라짐 #16)
            if didAutoEnd {
                kickSessions = try await firestoreService.fetchKickSessions(userId: owner, pregnancyId: pid)
            }
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    func endKickSession(userId: String) async {
        guard var session = currentKickSession, let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId
        session.endedAt = Date()
        currentKickSession = nil
        do {
            try await firestoreService.saveKickSession(session, userId: owner, pregnancyId: pid)
            kickSessions = try await firestoreService.fetchKickSessions(userId: owner, pregnancyId: pid)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Checklist

    func toggleChecklistItem(_ item: PregnancyChecklistItem, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        var updated = item
        updated.isCompleted.toggle()
        updated.completedAt = updated.isCompleted ? Date() : nil
        do {
            try await firestoreService.saveChecklistItem(updated, userId: owner, pregnancyId: pid)
            if let idx = checklistItems.firstIndex(where: { $0.id == updated.id }) {
                checklistItems[idx] = updated
            }
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 사용자 추가 체크리스트 항목 (source=user).
    func addChecklistItem(title: String, category: String = "custom", userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        let newItem = PregnancyChecklistItem(
            pregnancyId: pid,
            title: title,
            category: category,
            source: "user",
            order: checklistItems.count
        )
        do {
            try await firestoreService.saveChecklistItem(newItem, userId: owner, pregnancyId: pid)
            checklistItems.append(newItem)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 번들 템플릿 로드 후 Firestore에 저장 (최초 1회).
    func loadBundleChecklistIfNeeded(userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        // 이미 bundle 항목이 있으면 스킵.
        let hasBundleItems = checklistItems.contains { $0.source == "bundle" }
        guard !hasBundleItems else { return }

        guard let url = Bundle.main.url(forResource: "prenatal-checklist", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return }

        struct BundleItem: Codable {
            let id: String
            let title: String
            let category: String
            let targetWeek: Int?
            let source: String
            let order: Int?
        }

        guard let bundleItems = try? JSONDecoder().decode([BundleItem].self, from: data) else { return }
        for b in bundleItems {
            let item = PregnancyChecklistItem(
                id: b.id,
                pregnancyId: pid,
                title: b.title,
                category: b.category,
                targetWeek: b.targetWeek,
                source: b.source,
                order: b.order
            )
            do {
                try await firestoreService.saveChecklistItem(item, userId: userId, pregnancyId: pid)
                checklistItems.append(item)
            } catch {
                // 부분 실패 허용 — 다음 항목 계속 진행
            }
        }
    }

    // MARK: - Prenatal Visit

    func savePrenatalVisit(_ visit: PrenatalVisit, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        do {
            try await firestoreService.savePrenatalVisit(visit, userId: owner, pregnancyId: pid)
            if let idx = prenatalVisits.firstIndex(where: { $0.id == visit.id }) {
                prenatalVisits[idx] = visit
            } else {
                prenatalVisits.append(visit)
            }
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    func togglePrenatalVisit(_ visit: PrenatalVisit, userId: String) async {
        var updated = visit
        updated.isCompleted.toggle()
        updated.visitedAt = updated.isCompleted ? Date() : nil
        updated.updatedAt = Date()
        await savePrenatalVisit(updated, userId: userId)
    }

    // MARK: - Weight Entry

    func addWeightEntry(_ entry: PregnancyWeightEntry, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        do {
            try await firestoreService.saveWeightEntry(entry, userId: owner, pregnancyId: pid)
            weightEntries.append(entry)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Symptom

    func addSymptom(_ symptom: PregnancySymptom, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        do {
            try await firestoreService.saveSymptom(symptom, userId: owner, pregnancyId: pid)
            symptoms.insert(symptom, at: 0)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Mood (정서기록)

    func addMood(_ mood: PregnancyMood, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (#41)
        do {
            try await firestoreService.saveMood(mood, userId: owner, pregnancyId: pid)
            moods.insert(mood, at: 0)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Vitals (혈압/혈당)

    func addVitalEntry(_ entry: PregnancyVitalEntry, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (M2/#19)
        do {
            try await firestoreService.saveVitalEntry(entry, userId: owner, pregnancyId: pid)
            vitalEntries.insert(entry, at: 0)
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Contractions (진통 타이머)

    /// 진통 세션 upsert (id 기준 교체, 없으면 prepend). 타이머가 진행/종료 시 호출.
    func saveContractionSession(_ session: ContractionSession, userId: String) async {
        guard let pid = activePregnancy?.id else { return }
        let owner = dataUserId(currentUserId: userId) ?? userId  // 공유 임신 데이터는 소유자 path (M2/#19)
        do {
            try await firestoreService.saveContractionSession(session, userId: owner, pregnancyId: pid)
            if let idx = contractionSessions.firstIndex(where: { $0.id == session.id }) {
                contractionSessions[idx] = session
            } else {
                contractionSessions.insert(session, at: 0)
            }
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Account Switch Reset

    /// 로그아웃/계정 전환 시 임신 데이터 초기화 (계정 간 잔존 방지).
    func reset() {
        activePregnancy = nil
        archivedPregnancies = []
        kickSessions = []
        prenatalVisits = []
        checklistItems = []
        weightEntries = []
        symptoms = []
        vitalEntries = []
        contractionSessions = []
        moods = []
        currentKickSession = nil
        pendingOrphan = nil
        errorMessage = nil
    }

    // MARK: - Pending Recovery (P2-2)

    /// activePregnancy가 stale pending 상태인지 검사하고 pendingOrphan을 설정.
    /// 30초 임계값 미만이면 정상 전환 중으로 간주하여 모달 숨김.
    /// DP-4: pending 1개(activePregnancy만)만 모달 표시.
    func detectPendingOrphan() {
        guard let p = activePregnancy,
              p.transitionState == "pending" else {
            pendingOrphan = nil
            return
        }
        // 30초 이내는 정상 전환 중 — 모달 숨김
        let staleCutoff = Date().addingTimeInterval(-Self.pendingStaleThreshold)
        if p.updatedAt < staleCutoff {
            pendingOrphan = p
        } else {
            pendingOrphan = nil
        }
    }

    /// "이어서 완료" — 기존 transitionToBaby 재호출. 반드시 사용자 명시적 탭 후 호출.
    /// 자동 retry 금지 (PLAN P2-2).
    func resumePendingTransition(babyName: String, gender: Baby.Gender, birthDate: Date,
                                 userId: String) async throws -> Baby {
        // pendingOrphan이 없으면 안전하게 bail
        guard pendingOrphan != nil else {
            throw PregnancyError.noActivePregnancy
        }
        // dismiss 모달 먼저
        pendingOrphan = nil
        // transitionToBaby 재실행 (markTransitionPending은 내부에서 다시 호출됨)
        return try await transitionToBaby(babyName: babyName, gender: gender,
                                          birthDate: birthDate, userId: userId)
    }

    /// "취소" — transitionState 필드만 제거하여 ongoing 복원. 문서 보존 필수.
    /// deleteActivePregnancy 사용 금지.
    func rollbackPendingTransition(userId: String) async {
        guard let p = pendingOrphan else { return }
        pendingOrphan = nil
        do {
            try await firestoreService.rollbackTransitionPending(p.id, userId: userId)
            // 로컬 상태 업데이트
            var restored = p
            restored.transitionState = nil
            restored.updatedAt = Date()
            activePregnancy = restored
        } catch {
            logSilent("임신 데이터 작업 실패", error: error, logger: AppLogger.pregnancy)
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - Transition

    /// Pregnancy → Baby 전환. WriteBatch 원자성 보장.
    func transitionToBaby(babyName: String, gender: Baby.Gender, birthDate: Date,
                          userId: String) async throws -> Baby {
        guard let p = activePregnancy else {
            throw PregnancyError.noActivePregnancy
        }
        // 전환 중 마커 (실패 복구용).
        try await firestoreService.markTransitionPending(p.id, userId: userId)

        let newBaby = Baby(
            id: "baby_\(p.id)",
            name: babyName.isEmpty ? (p.babyNickname ?? "우리 아기") : babyName,
            birthDate: birthDate,
            gender: gender
        )
        try await firestoreService.transitionPregnancyToBaby(
            pregnancy: p,
            newBaby: newBaby,
            userId: userId
        )
        // 로컬 상태 업데이트 + 위젯 clear
        activePregnancy = nil
        PregnancyWidgetSyncService.clear()
        return newBaby
    }

    /// 임신 종료 (유산/사산/임신중지). P0-3 Scenario c: markTransitionPending → WriteBatch.
    /// 단일 write 금지 — WriteBatch + transitionState 필수 (safety.md).
    func terminatePregnancy(outcome: PregnancyOutcome, userId: String) async throws {
        precondition(
            outcome == .miscarriage || outcome == .stillbirth || outcome == .terminated,
            "terminatePregnancy는 종료 outcome만 허용"
        )
        guard let p = activePregnancy else {
            throw PregnancyError.noActivePregnancy
        }
        // (1) 전환 중 마커 (실패 복구용, WriteBatch 시작 전 단일 write)
        try await firestoreService.markTransitionPending(p.id, userId: userId)
        // (2) WriteBatch: outcome + archivedAt + transitionState=completed 원자적 write
        try await firestoreService.terminatePregnancy(pregnancy: p, outcome: outcome, userId: userId)
        // (3) 로컬 상태 업데이트 + 위젯 clear
        activePregnancy = nil
        PregnancyWidgetSyncService.clear()
    }

    // MARK: - Partner Sharing

    func addPartner(email: String, userId: String) async throws {
        guard let pid = activePregnancy?.id else {
            throw PregnancyError.noActivePregnancy
        }
        try await firestoreService.addPregnancyPartner(email: email, userId: userId, pregnancyId: pid)
        await loadActivePregnancy(userId: userId)
    }

    func removePartner(uid: String, userId: String) async throws {
        guard let pid = activePregnancy?.id else {
            throw PregnancyError.noActivePregnancy
        }
        try await firestoreService.removePregnancyPartner(partnerUid: uid, userId: userId, pregnancyId: pid)
        await loadActivePregnancy(userId: userId)
    }

    // MARK: - Helpers

    private static func computeEddIfNeeded(lmpDate: Date?, dueDate: Date?) -> (dueDate: Date?, lmp: Date?) {
        if let due = dueDate { return (due, lmpDate) }
        if let lmp = lmpDate {
            let computed = Calendar.current.date(byAdding: .day, value: 280, to: lmp)
            return (computed, lmp)
        }
        return (nil, nil)
    }

    enum PregnancyError: LocalizedError {
        case noActivePregnancy

        var errorDescription: String? {
            switch self {
            case .noActivePregnancy: return "활성 임신 기록이 없습니다."
            }
        }
    }
}

// MARK: - Subcollection Load (8 fetch — 부분 실패 silent fallback)

extension PregnancyViewModel {
    /// 활성 임신의 8개 하위 컬렉션 병렬 로드. 부분 실패는 errorMessage 노출 없이
    /// 컬렉션별 진단 로깅 후 빈 배열 fallback.
    func loadPregnancySubcollections(pregnancyId pid: String, dataOwner: String) async {
        async let kicks = firestoreService.fetchKickSessions(userId: dataOwner, pregnancyId: pid)
        async let visits = firestoreService.fetchPrenatalVisits(userId: dataOwner, pregnancyId: pid)
        async let items = firestoreService.fetchChecklistItems(userId: dataOwner, pregnancyId: pid)
        async let weights = firestoreService.fetchWeightEntries(userId: dataOwner, pregnancyId: pid)
        async let symptomList = firestoreService.fetchSymptoms(userId: dataOwner, pregnancyId: pid)
        async let vitals = firestoreService.fetchVitalEntries(userId: dataOwner, pregnancyId: pid)
        async let contractions = firestoreService.fetchContractionSessions(userId: dataOwner, pregnancyId: pid)
        async let moodList = firestoreService.fetchMoods(userId: dataOwner, pregnancyId: pid)
        do {
            self.kickSessions = try await kicks
        } catch {
            logSilent("fetchKickSessions 실패", error: error, logger: AppLogger.pregnancy)
            self.kickSessions = []
        }
        do {
            self.prenatalVisits = try await visits
        } catch {
            logSilent("fetchPrenatalVisits 실패", error: error, logger: AppLogger.pregnancy)
            self.prenatalVisits = []
        }
        do {
            self.checklistItems = try await items
        } catch {
            logSilent("fetchChecklistItems 실패", error: error, logger: AppLogger.pregnancy)
            self.checklistItems = []
        }
        do {
            self.weightEntries = try await weights
        } catch {
            logSilent("fetchWeightEntries 실패", error: error, logger: AppLogger.pregnancy)
            self.weightEntries = []
        }
        do {
            self.symptoms = try await symptomList
        } catch {
            logSilent("fetchSymptoms 실패", error: error, logger: AppLogger.pregnancy)
            self.symptoms = []
        }
        do {
            self.vitalEntries = try await vitals
        } catch {
            logSilent("fetchVitalEntries 실패", error: error, logger: AppLogger.pregnancy)
            self.vitalEntries = []
        }
        do {
            self.contractionSessions = try await contractions
        } catch {
            logSilent("fetchContractionSessions 실패", error: error, logger: AppLogger.pregnancy)
            self.contractionSessions = []
        }
        do {
            self.moods = try await moodList
        } catch {
            logSilent("fetchMoods 실패", error: error, logger: AppLogger.pregnancy)
            self.moods = []
        }
    }
}
