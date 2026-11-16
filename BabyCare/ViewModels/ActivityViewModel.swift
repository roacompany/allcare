import Foundation

@MainActor @Observable
final class ActivityViewModel: OptimisticReplaceable {
    var todayActivities: [Activity] = []
    var isLoading = false
    var errorMessage: String?

    /// 투약 알림 인라인 제안 대기 (B2) — 투약 기록 저장 직후 생애 1회. ContentView가 alert로 표시.
    var medicationPromptPending = false

    /// 오늘 목록(`todayActivities`)이 어느 아기 것인가 — 창 밖 저장이 다른 아기 기록을 이 목록에 넣지 않게(쌍둥이).
    var todayBabyId: String?

    // Timer state (forwarded to timerManager)
    var isTimerRunning: Bool { timerManager.isTimerRunning }
    var elapsedTime: TimeInterval { timerManager.elapsedTime }
    var activeTimerType: Activity.ActivityType? { timerManager.activeTimerType }

    // Form state
    var selectedType: Activity.ActivityType = .feedingBreast
    var selectedSide: Activity.BreastSide = .left
    var amount: String = ""
    var selectedFeedingContent: Activity.FeedingContent = .formula   // 병수유 내용물(분유 기본)
    var selectedPumpStorage: PumpStorage = .fridge                   // 짜기 배치 보관(냉장 기본)

    /// 유축 재고(짜기−유축먹이기, FIFO+유통기한). 최근 창(오늘+최근7일) 기준 — room/fridge 정확, freezer 장기분은 fullPumpInventory.
    var pumpInventory: PumpedMilkInventory.State {
        PumpedMilkInventory.fromActivities(todayActivities + recentWeekActivities, now: Date())
    }

    var inventoryActivities: [Activity] = []   // 재고 화면용 6개월 창 (loadPumpInventory)

    /// 재고 화면 정밀 재고 — 6개월 창(freezer 장기 배치 포함). 대시보드 카드(pumpInventory)는 최근7일 근사.
    var fullPumpInventory: PumpedMilkInventory.State {
        PumpedMilkInventory.fromActivities(inventoryActivities, now: Date())
    }
    var temperatureInput: String = ""
    var medicationName: String = ""
    var note: String = ""

    // 시간 조정 (베이비타임 스타일)
    var manualStartTime: Date = Date()
    var manualEndTime: Date?
    var isTimeAdjusted = false   // 사용자가 시간을 직접 변경했는지

    // 기록 UX 강화 form state
    var foodName: String = ""
    var foodAmount: String = ""
    var foodReaction: Activity.FoodReaction?
    var stoolColor: Activity.StoolColor?
    var stoolConsistency: Activity.StoolConsistency?
    var hasRash: Bool = false
    var sleepQuality: Activity.SleepQualityType?
    var sleepMethod: Activity.SleepMethodType?
    var medicationDosage: String = ""

    // Latest activities (최근 기록)
    var lastFeeding: Activity?
    var lastSleep: Activity?
    var lastDiaper: Activity?

    // 중복 기록 경고 상태
    var showDuplicateWarning = false
    var pendingDuplicateSave: (() async -> Void)?

    let firestoreService: ActivityFirestoreProviding
    let timerManager = ActivityTimerManager()

    init(firestoreService: ActivityFirestoreProviding = FirestoreService.shared) {
        self.firestoreService = firestoreService
    }

    // MARK: - Reset (로그아웃/계정 전환)

    /// 사용자 스코프 캐시 초기화 — AppState.resetUserScopedState 에서 호출.
    /// 🔑 목록을 AppState 가 아니라 **속성 옆인 여기** 둔다. 새 캐시를 더할 때 같은 파일에서 눈에 띈다
    /// (이 레포에서 「지울 것을 딴 파일에 나열」하다 조용히 빠뜨린 적이 있다).
    func reset() {
        // 로그아웃·계정 전환 — 나간 사람의 타이머는 저장할 길이 없다(그 사람 경로). 기억하는 곳은 SiriSharedStore.clearAll 이 비운다.
        if timerManager.isTimerRunning { timerManager.stopTimer() }
        todayBabyId = nil
        todayActivities = []
        recentWeekActivities = []   // recentFeedingActivities 는 여기서 파생 — 따로 지울 것 없다
        recentTemperatureActivities = []
        inventoryActivities = []
        weeklyInsights = []
        lastFeeding = nil
        lastSleep = nil
        lastDiaper = nil
    }

    // MARK: - Computed Summaries (중복 상태 제거)

    /// 횟수·양은 오늘 시작한 것만 — 하루 조회가 「오늘 끝난」 어젯밤 기록도 실어 온다 (ActivityDayAttribution)
    private var activitiesStartedToday: [Activity] {
        ActivityDayAttribution.startedOn(todayActivities, day: Date())
    }

    var todayFeedingCount: Int {
        activitiesStartedToday.filter { $0.type.category == .feeding }.count
    }

    var todaySleepDuration: TimeInterval {
        // 자정 클립 — 전날 밤 시작해 오늘 아침 끝난 수면은 오늘 구간만 합산 (ActivityDayAttribution)
        ActivityDayAttribution.totalClippedDuration(
            todayActivities.filter { $0.type == .sleep }, on: Date()
        )
    }

    var todayDiaperCount: Int {
        activitiesStartedToday.filter { $0.type.category == .diaper }.count
    }

    var todayTotalMl: Double {
        activitiesStartedToday.filter { $0.type.category == .feeding }.compactMap(\.amount).reduce(0, +)
    }

    // MARK: - Weekly Insights

    /// 주간 인사이트 (loadTodayActivities에서 함께 로드)
    var weeklyInsights: [WeeklyInsightService.Insight] = []

    // MARK: - Predictions

    /// 최근 7일 수유 데이터 — `recentWeekActivities` 에서 **파생**한다.
    /// 🔑 따로 담아 두면 둘이 갈라진다(한쪽만 채운 채 「마지막 수유」를 물으면 빈칸이 된다).
    var recentFeedingActivities: [Activity] {
        recentWeekActivities.filter { $0.type.category == .feeding }
    }
    /// 최근 7일 전체 활동 (주간 인사이트/컨텍스트 계산용)
    var recentWeekActivities: [Activity] = []
    /// 최근 48시간 체온 데이터 — 자정 경계 야간 발열 감지용
    var recentTemperatureActivities: [Activity] = []
    /// 아기 월령 (외부에서 주입)
    var babyAgeInMonths: Int = 3

    var averageFeedingIntervalResult: (interval: TimeInterval, isPersonalized: Bool) {
        FeedingPredictionService.averageInterval(
            todayActivities: todayActivities,
            recentActivities: recentFeedingActivities,
            babyAgeInMonths: babyAgeInMonths
        )
    }

    var averageFeedingInterval: TimeInterval {
        averageFeedingIntervalResult.interval
    }

    var nextFeedingEstimate: Date? {
        FeedingPredictionService.nextEstimate(
            lastFeeding: lastFeeding,
            averageInterval: averageFeedingInterval
        )
    }

    var nextFeedingText: String? {
        FeedingPredictionService.predictionText(
            estimate: nextFeedingEstimate,
            isPersonalized: averageFeedingIntervalResult.isPersonalized
        )
    }

    var isFeedingOverdue: Bool {
        FeedingPredictionService.isOverdue(estimate: nextFeedingEstimate)
    }

    var nextFeedingSubtitle: String {
        averageFeedingIntervalResult.isPersonalized ? "지난 7일 패턴 기준" : "월령 기준 평균"
    }

    // MARK: - Data Loading

    func loadTodayActivities(userId: String, babyId: String) async {
        todayBabyId = babyId
        isLoading = true
        defer { isLoading = false }

        do {
            todayActivities = try await RetryHelper.withRetry {
                try await self.firestoreService.fetchActivities(
                    userId: userId, babyId: babyId, date: Date()
                )
            }

            // 최근 7일 전체 활동 로드 — 범위 [7일 전 .. 오늘 00:00] (어제 전체 포함, 새벽 시간대 fallback 보장)
            let todayStart = Calendar.current.startOfDay(for: Date())
            let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: todayStart) ?? todayStart
            if weekAgo < todayStart {
                recentWeekActivities = try await RetryHelper.withRetry {
                    try await self.firestoreService.fetchActivities(
                        userId: userId, babyId: babyId, from: weekAgo, to: todayStart
                    )
                }
            }
            // recentFeedingActivities 로드 완료 후 derive — 자정 경계 fallback 가능
            deriveLatestActivities()

            // 주간 인사이트 파이프라인 (비교 리포트·ML history·하이라이트·스냅샷·telemetry)
            try await refreshWeeklyInsights(userId: userId, babyId: babyId, weekAgo: weekAgo, todayStart: todayStart)

            // 야간 발열 감지를 위해 최근 48시간 체온 데이터 로드 (자정 경계 문제 해결)
            let fortyEightHoursAgo = Date().addingTimeInterval(-2 * AppConstants.secondsPerDay)
            recentTemperatureActivities = try await RetryHelper.withRetry {
                try await self.firestoreService.fetchActivities(
                    userId: userId, babyId: babyId, from: fortyEightHoursAgo, to: Date()
                )
            }.filter { $0.type == .temperature }
        } catch {
            logSilent("활동 기록을 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            errorMessage = "활동 기록을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 주간 인사이트 파이프라인 — current [7일 전..오늘 00:00) vs previous [14일 전..7일 전)
    /// 두 기간 모두 정확히 7일로 맞춰 평균 비교 공정성 확보. current에는 오늘 제외(부분일 = 불공정 비교).
    private func refreshWeeklyInsights(userId: String, babyId: String, weekAgo: Date, todayStart: Date) async throws {
        let twoWeeksAgo = Calendar.current.date(byAdding: .day, value: -14, to: todayStart) ?? todayStart
        let previousWeekActivities: [Activity]
        if twoWeeksAgo < weekAgo {
            previousWeekActivities = try await RetryHelper.withRetry {
                try await self.firestoreService.fetchActivities(
                    userId: userId, babyId: babyId, from: twoWeeksAgo, to: weekAgo
                )
            }
        } else {
            previousWeekActivities = []
        }
        let currentReport = PatternAnalysisService.analyze(
            activities: recentWeekActivities,
            period: "지난 7일",
            startDate: weekAgo,
            endDate: todayStart
        )
        let comparisonReport = PatternAnalysisService.analyzeComparison(
            currentReport: currentReport,
            previousActivities: previousWeekActivities,
            previousPeriod: (start: twoWeeksAgo, end: weekAgo)
        )
        // metric history 로드 (Phase 1 ML — per-baby Z-score scorer 입력)
        let historyWeeks = InsightWeights.fromRC().historyWeeks
        let snapshots: [WeeklyMetricSnapshot]
        do {
            snapshots = try await firestoreService.fetchWeeklyMetricSnapshots(
                userId: userId, babyId: babyId, limit: historyWeeks
            )
        } catch {
            logSilent("weekly metric snapshot 로드 실패", error: error, logger: AppLogger.ml)
            snapshots = []
        }
        // 이번 분석 주차 스냅샷이 이전 오픈에서 저장돼 history 에 섞이면 Z-score 가 자기 자신과
        // 비교돼 이상치 점수가 깎인다 (#11). 기준선에서 현재 주차를 제외한다.
        let currentWeekKey = WeeklyMetricSnapshot.weekKey(for: weekAgo)
        let metricHistory = WeeklyInsightService.metricHistory(from: snapshots.excludingWeek(currentWeekKey))

        weeklyInsights = WeeklyInsightService.generateInsights(
            from: comparisonReport,
            previousActivities: previousWeekActivities,
            previousDays: 7,
            currentDays: 7,
            metricHistory: metricHistory
        )

        // Weekly Highlights v2 (CR-001): InsightService.topHighlights가 동일 입력을
        // 사용하므로 ActivityViewModel이 컨텍스트를 push한다. 미연결 시 티커/그리드 빈 상태.
        let highlightCtx = InsightContext(
            current: currentReport,
            previousActivities: previousWeekActivities,
            previousDays: 7,
            weights: InsightWeights.fromRC(),
            currentDays: 7,
            metricHistory: metricHistory
        )
        AppState.shared.insight.refreshHighlightContext(highlightCtx, snapshots: snapshots)

        // 이번 주 metric 스냅샷 저장 (idempotent overwrite 가능)
        let metrics = WeeklyInsightService.snapshotMetrics(
            from: comparisonReport,
            previousActivities: previousWeekActivities,
            previousDays: 7,
            currentDays: 7
        )
        let snapshot = WeeklyMetricSnapshot(weekKey: currentWeekKey, weekStartDate: weekAgo, metrics: metrics)
        do {
            try await firestoreService.saveWeeklyMetricSnapshot(snapshot, userId: userId, babyId: babyId)
        } catch {
            // Phase 2 ML 학습 입력 손실 — non-fatal, 다음 주차 누적으로 회복 가능하나 진단 필수
            logSilent("WeeklyMetricSnapshot 저장 실패 (weekKey=\(currentWeekKey))", error: error, logger: AppLogger.ml)
        }

        // Analytics — Phase 2 ML 학습용 telemetry
        for (idx, insight) in weeklyInsights.enumerated() {
            AnalyticsService.shared.logInsightGenerated(
                metricKey: insight.metricKey,
                category: insight.category.rawValue,
                position: idx,
                scorerMode: InsightWeights.fromRC().scorerMode.rawValue,
                historyWeeks: snapshots.count
            )
        }
    }

    /// todayActivities에서 최근 수유/수면/기저귀를 추출 (Firestore 추가 쿼리 없음)
    /// 🔑 자정 경계 fallback — 오늘 기록이 아직 없으면 최근 7일에서 가장 최근 것을 보여준다.
    /// 새벽 0시 10분에 1시간 전 기저귀가 「오늘 기록 없음」이 되던 결함(수유에만 fallback 이 있었다).
    /// 셋이 같은 규칙을 쓰도록 한 자리에 모은다 — 여기 하나만 빠지면 그 칸만 조용히 빈다.
    func deriveLatestActivities() {
        func latest(_ isMatch: (Activity) -> Bool) -> Activity? {
            todayActivities.filter(isMatch).max(by: { $0.startTime < $1.startTime })
                ?? recentWeekActivities.filter(isMatch).max(by: { $0.startTime < $1.startTime })
        }

        lastFeeding = latest { $0.type.category == .feeding }
        lastSleep = latest { $0.type == .sleep }
        lastDiaper = latest { $0.type.category == .diaper }
    }

    // MARK: - Timer (ActivityTimerManager에 위임)

    /// Live Activity 연동 위한 아기 이름 (외부에서 주입, timerManager에 전달)
    var currentBabyName: String {
        get { timerManager.currentBabyName }
        set { timerManager.currentBabyName = newValue }
    }

    /// 지금 도는 타이머(주인 포함) — 배너·판정이 본다.
    var runningTimer: RunningTimer? { timerManager.running }

    /// 이 기록(종류 · 아기)의 타이머가 도는가 — 기록 창의 타이머가 남의 아기 · 다른 종류의 것을 제 것으로 보지 않게.
    func isTimerRunning(_ type: Activity.ActivityType, babyId: String?) -> Bool {
        TimerRules.belongs(timerManager.running, type: type, babyId: babyId)
    }

    /// 켜려는 순간 — 판정이 `.start` 일 때만 켠다. 나머지(돌던 것을 저장할지 · 먼저 끝낼지)는 화면이 묻는다(`TimerStartPrompt`).
    /// ⛔ 화면이 타이머를 직접 켜지 않는다 — 돌던 기록을 말없이 덮어쓰던 길(2026-11-16 점검).
    /// - Parameter side: 모유를 기록 창에서 켤 때 고른 방향(홈 「모유」 단추는 nil — 저장이 「왼쪽」으로 둔다).
    @discardableResult
    func requestTimerStart(type: Activity.ActivityType, owner: TimerOwner, side: Activity.BreastSide? = nil,
                           now: Date = Date()) -> TimerRules.StartDecision {
        timerManager.syncWithStore()   // 앱이 앞에 있는 동안 시리가 켰을 수 있다 — 그 잠을 덮어쓰지 않게
        let decision = TimerRules.startDecision(type: type, owner: owner, running: timerManager.running, now: now)
        if decision == .start { startTimer(type: type, owner: owner, side: side) }
        return decision
    }

    /// 「저장하고 시작」 — **기다림 없이** 돌던 것을 멈춰 넘기고 새것을 바로 켠다. 남은 저장은 돌려준다(부르는 쪽이 기다린다).
    /// 돌던 것이 창에서 더 넣어야 저장되면(분유 양) 아무것도 바꾸지 않는다.
    /// 🩸 2026-11-16 검토: 저장을 다 기다린 뒤 켜면, 망이 끊긴 때 배지 쓰기(서버 답을 기다림)가 안 끝나 몇 시간 뒤에야 켜지며
    ///    그사이 켠 다른 타이머를 덮어썼다.
    func switchRunningTimer(to type: Activity.ActivityType, owner: TimerOwner, side: Activity.BreastSide? = nil,
                            now: Date = Date()) -> TimerSwitch {
        switch stopForOutsideSave(fallbackOwner: owner, now: now) {
        case .needsForm(let running):
            return .needsForm(running)
        case .nothingRunning, .discarded:
            startTimer(type: type, owner: owner, side: side)
            return .started(pendingSave: nil)
        case .save(let pending):
            startTimer(type: type, owner: owner, side: side)
            return .started(pendingSave: pending)
        }
    }

    /// 바꿔 켠 뒤 남은 저장까지 기다린다(한 번에 쓰는 자리 · 시험).
    @discardableResult
    func saveRunningTimerThenStart(type: Activity.ActivityType, owner: TimerOwner, side: Activity.BreastSide? = nil,
                                   currentUserId: String, now: Date = Date()) async -> RunningTimerStopOutcome {
        switch switchRunningTimer(to: type, owner: owner, side: side, now: now) {
        case .needsForm(let running):
            return .needsForm(running)
        case .started(pendingSave: nil):
            return .nothingRunning
        case .started(pendingSave: let pending?):
            guard let saved = await savePendingTimer(pending, currentUserId: currentUserId) else {
                return .needsForm(pending.timer)
            }
            return .saved(saved)
        }
    }

    private func startTimer(type: Activity.ActivityType, owner: TimerOwner, side: Activity.BreastSide?) {
        timerManager.startTimer(type: type, owner: owner, side: side)
        // form 상태 초기화 (타이머 측정값 리셋)
        manualStartTime = timerManager.timerStartTime ?? Date()
        manualEndTime = nil
        isTimeAdjusted = false
    }

    @discardableResult
    func stopTimer() -> TimeInterval {
        let endTime = Date()
        let duration = timerManager.stopTimer()
        // 타이머 측정값을 TimeAdjustmentSection에 반영 (사용자가 직접 수정하지 않은 경우)
        if !isTimeAdjusted && duration > 0 {
            manualStartTime = endTime.addingTimeInterval(-duration)
            manualEndTime = endTime
            isTimeAdjusted = true
        }
        return duration
    }

    /// 창 밖에서(배너 ■ · 「저장하고 시작」) 멈추고 저장한다 — **어디서 켰든**(홈 · 기록 창 · 시리 · 앱을 다시 켠 뒤) 같은 길.
    ///
    /// 저장할 곳은 타이머가 들고 있는 주인 — 없으면(주인을 안 남기던 옛 판이 켠 타이머) `fallbackOwner`(지금 고른 아기).
    /// 기록은 타이머 값만으로 만든다(`TimerRules.outsideDraft`) — 열려 있는 창의 입력은 그 창 기록 것이라 섞지 않는다.
    /// 🩸 2026-11-16 점검: 전엔 홈 「모유」 단추로 켠 것만 저장하고 나머지는 **저장 없이** 껐다.
    func stopAndSaveRunningTimer(currentUserId: String, fallbackOwner: TimerOwner?,
                                 now: Date = Date()) async -> RunningTimerStopOutcome {
        switch stopForOutsideSave(fallbackOwner: fallbackOwner, now: now) {
        case .nothingRunning:
            return .nothingRunning
        case .needsForm(let running):
            return .needsForm(running)                 // 분유 양처럼 창에서 넣어야 하는 것 — 타이머는 그대로
        case .discarded:
            return .discarded                          // 1초도 안 됐다 — 잰 것이 없다
        case .save(let pending):
            guard let saved = await savePendingTimer(pending, currentUserId: currentUserId) else {
                timerManager.restore(pending.timer)    // 저장이 안 됐으면 타이머를 되살린다(잰 시간을 버리지 않는다)
                return .needsForm(pending.timer)
            }
            return .saved(saved)
        }
    }

    /// 멈춘 타이머의 기록을 저장한다. 오늘 목록에는 **그 아기 목록일 때만** 넣는다 —
    /// 쌍둥이에서 다른 아기의 잠이 지금 아기 홈(오늘의 기록 · 합계 · 「마지막 수면」)에 끼지 않게(2026-11-16 검토).
    @discardableResult
    func savePendingTimer(_ pending: PendingTimerSave, currentUserId: String) async -> Activity? {
        let saved = await commit(draft: pending.draft, userId: pending.owner.dataUserId, currentUserId: currentUserId,
                                 showInToday: TimerRules.showsInToday(savedBabyId: pending.owner.babyId, todayBabyId: todayBabyId))
        if saved == nil {
            logSilent("멈춘 타이머 기록을 저장하지 못했다(판정과 저장이 갈렸다)", logger: AppLogger.firestore)
        }
        return saved
    }

    /// 창 밖에서 멈추는 앞 단계(기다림 없음) — 판정하고, 저장할 것이면 타이머를 **먼저** 멈춰 기록을 넘긴다
    /// (저장을 기다리는 동안 두 번 눌러 두 번 저장되지 않게).
    private func stopForOutsideSave(fallbackOwner: TimerOwner?, now: Date) -> OutsideStop {
        timerManager.syncWithStore()   // 앱이 앞에 있는 동안 시리 「깼어」가 이미 저장했을 수 있다 — 또 저장하지 않게
        guard let running = timerManager.running else { return .nothingRunning }
        guard let owner = running.owner ?? fallbackOwner else { return .needsForm(running) }
        let draft = TimerRules.outsideDraft(for: running, babyId: owner.babyId, now: now)
        switch TimerRules.stopDecision(for: draft) {
        case .openForm:
            return .needsForm(running)
        case .discard:
            timerManager.stopTimer()
            return .discarded
        case .save:
            timerManager.stopTimer()
            return .save(PendingTimerSave(draft: draft, owner: owner, timer: running))
        }
    }

    private enum OutsideStop {
        case save(PendingTimerSave)
        case needsForm(RunningTimer)
        case discarded
        case nothingRunning
    }

    /// 그 아기를 지웠다(지우기가 끝난 뒤) — 그 아기의 도는 타이머는 저장할 곳이 없어 끄기만 한다.
    /// 지운 경로에 쓰면 계정을 지워도 못 지우는 찌꺼기가 된다(2026-11-16 검토). 「모든 기록이 삭제됩니다」에 이것도 든다.
    func discardRunningTimer(ofBaby babyId: String) {
        guard timerManager.running?.owner?.babyId == babyId else { return }
        timerManager.stopTimer()
    }

    /// 도는 모유 타이머의 방향(이 아기 것일 때) — 창을 다시 열면 반대편 제안 대신 고른 방향을 보여 준다.
    func runningTimerSide(for type: Activity.ActivityType, babyId: String?) -> Activity.BreastSide? {
        guard TimerRules.belongs(timerManager.running, type: type, babyId: babyId) else { return nil }
        return timerManager.running?.side
    }

    /// 모유 기록 창을 열 때의 방향 — 도는 모유 타이머(이 아기)가 있으면 그 방향, 없으면 지난 수유의 반대편.
    /// 방향 없이 돌던 타이머(홈 「모유」)면 창이 보여 주는 방향을 타이머에도 적는다(보이는 것 = 저장되는 것).
    /// 두 창(기록하기 · 빠른 기록)이 같이 쓴다 — 규칙이 두 벌이 되지 않게.
    func prepareBreastSide(babyId: String?) {
        if let side = runningTimerSide(for: .feedingBreast, babyId: babyId) {
            selectedSide = side
            return
        }
        if let lastSide = lastFeeding?.side {
            switch lastSide {
            case .left: selectedSide = .right
            case .right: selectedSide = .left
            case .both: break
            }
        }
        if TimerRules.belongs(timerManager.running, type: .feedingBreast, babyId: babyId) {
            timerManager.updateSide(selectedSide)
        }
    }

    /// 기록 창에서 모유 방향을 골랐다 — 그 창의 타이머가 돌면 타이머에도 적는다(띠 ■ 로 저장해도 그 방향으로).
    func chooseBreastSide(_ side: Activity.BreastSide, babyId: String?) {
        selectedSide = side
        if TimerRules.belongs(timerManager.running, type: .feedingBreast, babyId: babyId) {
            timerManager.updateSide(side)
        }
    }

    /// 앱 시작 시 강제 종료 전에 진행 중이던 타이머 복구
    func resumeTimerIfNeeded() {
        guard let resumed = timerManager.resumeTimerIfNeeded() else { return }
        alignFormTimes(with: resumed)
    }

    /// 앱이 화면에 다시 올 때 — 그 사이 시리가 켰거나 끄고 저장한 것을 따라간다(기억하는 곳이 정본).
    /// 입력 칸(수동 시각)은 건드리지 않는다 — 열려 있던 창은 다른 기록을 쓰는 중일 수 있다.
    func syncRunningTimerFromStore() {
        timerManager.syncWithStore()
    }

    /// 기록 창 시간 칸의 「시작」 — 이 창 기록의 타이머가 돌고 시각을 안 고쳤으면 타이머가 켜진 때(`TimerRules.formStart`).
    func formStartTime(for type: Activity.ActivityType?, babyId: String?) -> Date {
        TimerRules.formStart(manual: manualStartTime, isAdjusted: isTimeAdjusted, running: timerManager.running,
                             type: type, babyId: babyId)
    }

    /// 사람이 끝 시각을 넣기 시작할 때 — 보이던 시작(도는 타이머의 시작)을 입력 칸에 옮겨 둔다.
    /// 고친 뒤엔 저장이 입력 칸 값을 쓰므로, 옮기지 않으면 창을 연 시각이 시작으로 저장된다.
    func pinFormStart(for type: Activity.ActivityType?, babyId: String?) {
        manualStartTime = formStartTime(for: type, babyId: babyId)
    }

    private func alignFormTimes(with timer: RunningTimer) {
        manualStartTime = timer.startedAt
        manualEndTime = nil
        isTimeAdjusted = false
    }

    // MARK: - Duplicate Check

    /// 같은 타입 + 시작시간 1분 이내 기록이 있는지 확인
    func hasDuplicateRecord(type: Activity.ActivityType, startTime: Date) -> Bool {
        todayActivities.contains { activity in
            activity.type == type &&
            abs(activity.startTime.timeIntervalSince(startTime)) < 60 // 1분 이내
        }
    }

    // MARK: - Validation
    // 저장 검증(수유량 1~500ml / 체온 34~43°C)은 ActivityDraftBuilder로 이관(P0). 여기는 경고 문구만.

    var temperatureWarning: String? {
        guard let temp = Double(temperatureInput) else { return nil }
        if temp >= 40.0 {
            return "⚠️ 체온이 40.0°C 이상입니다! 응급 상황일 수 있습니다. 즉시 소아과 또는 응급실을 방문하세요."
        }
        if temp >= 38.0 && babyAgeInMonths < 3 {
            return "⚠️ 생후 3개월 미만 아기의 38.0°C 이상 발열은 즉시 소아과 방문이 필요합니다."
        }
        if temp >= 38.0 {
            return "체온이 38.0°C 이상입니다. 발열 상태를 확인하고 소아과 상담을 권장합니다."
        }
        if temp <= 35.5 {
            return "체온이 35.5°C 이하입니다. 저체온 상태일 수 있으니 즉시 확인하세요."
        }
        return nil
    }

    // MARK: - Temperature Trend Detection

    /// 24시간 롤링 윈도우 내 38.0°C 이상 체온 기록 횟수
    /// recentTemperatureActivities(48h 범위)에서 최근 24시간만 필터링 — 야간 발열 페어 감지 가능
    var recentHighTemperatureCount: Int {
        return recentTemperatureActivities.filter {
            ($0.temperature ?? 0) >= AppConstants.feverThresholdCelsius &&
            $0.startTime > Date().addingTimeInterval(-AppConstants.secondsPerDay)
        }.count
    }

    /// 24시간 내 38.0°C 이상 체온이 2회 이상 기록된 경우 true
    var isFeverTrendDetected: Bool {
        recentHighTemperatureCount >= 2
    }

    /// 방금 저장한 체온을 48h 발열 추세 윈도우에 반영하고 추세 여부 반환 (#18).
    /// performSaveActivity 의 발열 알림 판정이 방금 저장한 기록을 빠뜨리지 않도록 — stale window 방지.
    @discardableResult
    func registerTemperature(_ activity: Activity) -> Bool {
        recentTemperatureActivities.append(activity)
        return isFeverTrendDetected
    }
}
