import Foundation

@MainActor @Observable
final class ActivityViewModel: UserScoped {
    var todayActivities: [Activity] = []
    var errorMessage: String?

    /// 투약 알림 인라인 제안 대기 (B2) — 투약 기록 저장 직후 생애 1회. `medicationQuestion` 이 묻는다.
    var medicationPromptPending = false
    /// 떠 있는 기록 창(기록하기 · 빠른 기록) — `unsavedInputGuard` 가 넣고 뺀다.
    var openWindows: Set<UUID> = []

    /// 지금 보이는 기록(목록 · 「마지막 ○○」 · 다음 수유 예상 · 위젯)이 누구 것인가.
    private(set) var shownBaby: Baby?
    /// 그 아기의 오늘과 지난 7일을 받았나 — 받기 전의 빈 목록은 「0회」가 아니라 모르는 것이다.
    private(set) var hasLoadedRecords = false
    /// 받는 중인 일 — 같은 아기를 또 부르면 여기에 붙고, 다른 아기를 부르면 그만둔다.
    private var loadTask: Task<Void, Never>?
    var isLoading: Bool { loadTask != nil }
    var changesWhileLoading = RecordChanges()
    /// 이 아기의 숫자를 처음 받는 중 — 화면은 0 대신 빈 자리를 그린다.
    var isWaitingForRecords: Bool { isLoading && !hasLoadedRecords }

    // Timer state (forwarded to timerManager)
    var isTimerRunning: Bool { timerManager.isTimerRunning }
    var elapsedTime: TimeInterval { timerManager.elapsedTime }
    var activeTimerType: Activity.ActivityType? { timerManager.activeTimerType }

    // Form state
    var selectedType: Activity.ActivityType = .feedingBreast
    /// 기록 창의 지금 탭 — 날 · 시각 · 넣은 것이 한 벌로 움직인다. 칸 이름(`amount` · `note` …)은 +Form 에서 잇는다.
    var form = RecordForm()
    /// 다른 탭에 넣던 것 — 넣은 것이 있는 탭만 담는다(`moveTab`).
    var otherTabs: [Activity.ActivityCategory: RecordForm] = [:]
    /// 지금 탭 — 탭을 한 번도 안 옮겼으면 nil.
    var currentTab: Activity.ActivityCategory?
    /// 캘린더에서 고른 날에 이미 있는 기록(불러온 것 + 이 창에서 저장한 것) — 오늘 목록에 없는 날에도 같은 기록인지 묻는다.
    var knownRecords: [Activity] = []

    /// 유축 재고(짜기−유축먹이기, FIFO+유통기한). 최근 창(오늘+최근7일) 기준 — room/fridge 정확, freezer 장기분은 fullPumpInventory.
    var pumpInventory: PumpedMilkInventory.State {
        PumpedMilkInventory.fromActivities(todayActivities + recentWeekActivities, now: Date())
    }

    var inventoryActivities: [Activity] = []   // 재고 화면용 6개월 창 (loadPumpInventory)

    /// 재고 화면 정밀 재고 — 6개월 창(freezer 장기 배치 포함). 대시보드 카드(pumpInventory)는 최근7일 근사.
    var fullPumpInventory: PumpedMilkInventory.State {
        PumpedMilkInventory.fromActivities(inventoryActivities, now: Date())
    }

    // Latest activities (최근 기록)
    var lastFeeding: Activity?
    var lastSleep: Activity?
    var lastDiaper: Activity?

    let firestoreService: ActivityFirestoreProviding
    let timerManager = ActivityTimerManager()
    let badges: BadgeAwarder

    init(firestoreService: ActivityFirestoreProviding = FirestoreService.shared, badges: BadgeAwarder = BadgeAwarder()) {
        self.firestoreService = firestoreService
        self.badges = badges
    }

    // MARK: - Reset (로그아웃/계정 전환)

    func reset() {
        // 로그아웃·계정 전환 — 나간 사람의 타이머는 저장할 길이 없다(그 사람 경로). 기억하는 곳은 SiriSharedStore.clearAll 이 비운다.
        if timerManager.isTimerRunning { timerManager.stopTimer() }
        resetForm()
        currentBabyName = "아기"
        medicationPromptPending = false
        shownBaby = nil
        clearRecords()
    }

    /// 보이던 기록과 거기서 나온 것을 모두 비우고, 받는 중이던 답은 버린다 — 아기를 바꿀 때와 로그아웃이 같이 쓴다.
    /// 도는 타이머와 쓰던 입력은 건드리지 않는다.
    private func clearRecords() {
        loadTask?.cancel()
        loadTask = nil
        changesWhileLoading = RecordChanges()
        hasLoadedRecords = false
        for list in Self.recordLists { self[keyPath: list] = [] }
        foodRecordsBabyId = nil
        isFoodHistoryKnown = false
        isLoadingFoodHistory = false
        foodHistoryChanges = RecordChanges()
        deriveLatestActivities()
        weeklyInsights = []
        AppState.shared.insight.reset()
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

    /// 오늘 섭취량 — 분유 ml + 모유(병) ml + 이유식 g. 홈 · 위젯이 같은 숫자를 쓴다(2026-12-21 결정 ④).
    var todayIntake: IntakeTotal { IntakeTotal.of(activitiesStartedToday) }

    /// 오늘 이유식 영양 — 차린 것과 먹은 몫을 아는 끼니만.
    var todayMealNutrients: (meals: Int, total: NutrientTotal) { MealMath.dayNutrients(activitiesStartedToday) }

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
    /// 이유식 · 간식 기록(처음부터 · 새것부터) — 끼니 창이 열릴 때 한 번 받는다(`loadFoodHistory`).
    var foodRecords: [Activity] = []
    /// `foodRecords` 를 받은 아기 · 서버에서 받았나(아니면 「처음」을 적지 않는다).
    var foodRecordsBabyId: String?
    var isFoodHistoryKnown = false
    var isLoadingFoodHistory = false
    /// 받는 사이 이 휴대폰에서 바꾼 끼니 — 옛 답이 덮지 않게.
    var foodHistoryChanges = RecordChanges()
    /// 최근 48시간 체온 데이터 — 자정 경계 야간 발열 감지용
    var recentTemperatureActivities: [Activity] = []
    /// 보이는 아기의 개월 수(아기를 모르면 3) — 수유 간격 · 낮잠 예상의 기본값.
    var babyAgeInMonths: Int { shownBaby?.ageInMonths() ?? Self.assumedAgeInMonths }
    nonisolated private static let assumedAgeInMonths = 3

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

    /// 「약 56분 후」 — 근거(「지난 7일 기준」)는 붙이지 않는다. 홈이 아래 줄에 한 번만 적는다(19).
    var nextFeedingText: String? {
        FeedingPredictionService.predictionText(estimate: nextFeedingEstimate)
    }

    var isFeedingOverdue: Bool {
        FeedingPredictionService.isOverdue(estimate: nextFeedingEstimate)
    }

    /// 다음 수유 예상의 근거 — 한 번만 적는다(19).
    var nextFeedingSubtitle: String {
        averageFeedingIntervalResult.isPersonalized ? "지난 7일 기준" : "월령 기준 평균"
    }

    // MARK: - Data Loading

    /// 그 아기의 기록을 부른다 — 다른 아기를 보고 있었으면 **답을 기다리지 않고 바로** 비운다.
    /// 🩸 점검표 152 · 72: 새 답이 와야 덮어써서, 답이 늦거나 안 오면 앞 아기의 숫자가 새 아기 이름 아래 남았다.
    /// - Returns: 끝나기를 기다릴 때 쓴다. 같은 아기를 받는 중이면 그 일이다(앱 뿌리와 홈이 함께 불러도 한 번만 묻는다).
    @discardableResult
    func loadTodayActivities(userId: String, baby: Baby) -> Task<Void, Never> {
        if shownBaby?.id != baby.id { clearRecords() }
        shownBaby = baby   // 같은 아기여도 이름 · 생일이 바뀌었을 수 있다
        if let loadTask { return loadTask }
        let task = Task {
            var failure: Error?
            do { try await loadRecords(userId: userId, babyId: baby.id) } catch { failure = error }
            guard !Task.isCancelled else { return }   // 그사이 다른 아기로 바뀌었다 — 그 아기의 일이 이어서 한다
            loadTask = nil
            changesWhileLoading = RecordChanges()
            guard let failure else { return }
            logSilent("활동 기록을 불러오지 못했습니다", error: failure, logger: AppLogger.firestore)
            errorMessage = "활동 기록을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
        loadTask = task
        return task
    }

    /// 늦게 온 답은 버린다 — 묻는 사이 다른 아기로 바뀌었으면 여기서 멈춰, 아래가 그 아기의 목록을 덮거나 섞어 쓰지 않는다.
    private func fetch(_ request: (ActivityFirestoreProviding) async throws -> [Activity]) async throws -> [Activity] {
        let records = try await RetryHelper.withRetry { try await request(firestoreService) }
        try Task.checkCancellation()
        return records
    }

    private func loadRecords(userId: String, babyId: String) async throws {
        let today = try await fetch { try await $0.fetchActivities(userId: userId, babyId: babyId, date: Date()) }
        todayActivities = changesWhileLoading.applied(to: today) { ActivityDayAttribution.overlaps($0, day: Date()) }

        // 최근 7일 전체 활동 로드 — 범위 [7일 전 .. 오늘 00:00] (어제 전체 포함, 새벽 시간대 fallback 보장)
        let todayStart = Calendar.current.startOfDay(for: Date())
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: todayStart) ?? todayStart
        let recentWeek = try await fetch {
            try await $0.fetchActivities(userId: userId, babyId: babyId, from: weekAgo, to: todayStart)
        }
        recentWeekActivities = changesWhileLoading.applied(to: recentWeek) { (weekAgo..<todayStart).contains($0.startTime) }
        hasLoadedRecords = true
        recordsDidChange()   // 「마지막 ○○」은 지난 7일까지 있어야 맞다(자정 직후)

        // 주간 인사이트 파이프라인 (비교 리포트·ML history·하이라이트·스냅샷·telemetry)
        try await refreshWeeklyInsights(userId: userId, babyId: babyId, weekAgo: weekAgo, todayStart: todayStart)

        // 야간 발열 감지를 위해 최근 48시간 체온 데이터 로드 (자정 경계 문제 해결)
        let fortyEightHoursAgo = Date().addingTimeInterval(-2 * AppConstants.secondsPerDay)
        let recentDays = try await fetch {
            try await $0.fetchActivities(userId: userId, babyId: babyId, from: fortyEightHoursAgo, to: Date())
        }
        recentTemperatureActivities = changesWhileLoading.applied(to: recentDays) { $0.startTime >= fortyEightHoursAgo }
            .filter { $0.type == .temperature }
    }

    /// 주간 인사이트 파이프라인 — current [7일 전..오늘 00:00) vs previous [14일 전..7일 전)
    /// 두 기간 모두 정확히 7일로 맞춰 평균 비교 공정성 확보. current에는 오늘 제외(부분일 = 불공정 비교).
    private func refreshWeeklyInsights(userId: String, babyId: String, weekAgo: Date, todayStart: Date) async throws {
        let twoWeeksAgo = Calendar.current.date(byAdding: .day, value: -14, to: todayStart) ?? todayStart
        let previousWeekActivities = try await fetch {
            try await $0.fetchActivities(userId: userId, babyId: babyId, from: twoWeeksAgo, to: weekAgo)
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
        try Task.checkCancellation()   // 늦게 온 답이면 아래가 다른 아기의 화면에 쓴다
        // 이번 분석 주차 스냅샷이 이전 오픈에서 저장돼 history 에 섞이면 Z-score 가 자기 자신과
        // 비교돼 이상치 점수가 깎인다 (#11). 기준선에서 현재 주차를 제외한다.
        let currentWeekKey = WeeklyMetricSnapshot.weekKey(for: weekAgo)
        let metricHistory = WeeklyInsightService.metricHistory(from: snapshots.excludingWeek(currentWeekKey))

        let feverDays = feverDaysThisWeek.count   // 오늘 넣은 7일 — 홈 급한 판과 같은 일수(18) · 지난주 7일과 같은 자
        let insights = WeeklyInsightService.generateInsights(
            from: comparisonReport,
            previousActivities: previousWeekActivities,
            previousDays: 7,
            currentDays: 7,
            metricHistory: metricHistory,
            feverDaysThisWeek: feverDays
        )
        weeklyInsights = insights

        // Weekly Highlights v2 (CR-001): InsightService.topHighlights가 동일 입력을
        // 사용하므로 ActivityViewModel이 컨텍스트를 push한다. 미연결 시 티커/그리드 빈 상태.
        let highlightCtx = InsightContext(
            current: currentReport,
            previousActivities: previousWeekActivities,
            previousDays: 7,
            weights: InsightWeights.fromRC(),
            currentDays: 7,
            metricHistory: metricHistory,
            feverDaysThisWeek: feverDays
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
        for (idx, insight) in insights.enumerated() {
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
    /// 지난 날을 적는 창에서는 늘 아니다 — 타이머는 지금을 잰다.
    func isTimerRunning(_ type: Activity.ActivityType, babyId: String?) -> Bool {
        recordingDay == nil && TimerRules.belongs(timerManager.running, type: type, babyId: babyId)
    }

    /// 켜려는 순간 — 판정이 `.start` 일 때만 켠다. 나머지(돌던 것을 저장할지 · 먼저 끝낼지)는 화면이 묻는다(`TimerStartPrompt`).
    /// ⛔ 화면이 타이머를 직접 켜지 않는다 — 돌던 기록을 말없이 덮어쓰던 길(2026-11-16 점검).
    /// - Parameter side: 모유를 기록 창에서 켤 때 고른 방향(홈 「모유」 단추는 nil — 저장이 「왼쪽」으로 둔다).
    @discardableResult
    func requestTimerStart(type: Activity.ActivityType, owner: TimerOwner, side: Activity.BreastSide? = nil,
                           now: Date = Date()) -> TimerRules.StartDecision {
        timerManager.syncWithStore()   // 앱이 앞에 있는 동안 시리가 켰을 수 있다 — 그 잠을 덮어쓰지 않게
        let running = timerManager.running
        let draft = running.map {
            outsideDraft(for: $0, babyId: ($0.owner ?? owner).babyId, windowBabyId: owner.babyId, now: now)
        }
        let decision = TimerRules.startDecision(type: type, owner: owner, running: running, draft: draft, now: now)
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
        form.startTiming(type)
        if let side { form.showSide(heldByTimer: side) }
    }

    /// 기록 창의 「정지」 — 잰 시간은 저장하거나 버리기를 고를 때까지 그 기록의 시각 칸에 남는다.
    /// 🩸 재는 중에 시작을 고친 뒤 「정지」하면 끝이 안 적혀, 걸린 시간 없이 저장됐다.
    @discardableResult
    func stopTimer() -> TimeInterval {
        let running = timerManager.running
        let duration = timerManager.stopTimer()
        if let running, duration > 0 { form.keepMeasured(running.type, from: running.startedAt, to: Date()) }
        return duration
    }

    /// 창 밖에서(배너 ■ · 「저장하고 시작」) 멈추고 저장한다 — **어디서 켰든**(홈 · 기록 창 · 시리 · 앱을 다시 켠 뒤) 같은 길.
    ///
    /// 저장할 곳은 타이머가 들고 있는 주인 — 없으면(주인을 안 남기던 옛 판이 켠 타이머) `fallbackOwner`(지금 고른 아기).
    /// 기록은 타이머 값으로 만든다 — 열린 창에서는 **그 기록을** 고치던 것만 더 담고, 다른 기록에 넣던 것은 섞지 않는다
    /// (`outsideDraft`).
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

    /// 멈춘 타이머의 기록을 저장한다 — 다른 아기(쌍둥이)의 것이면 지금 아기의 목록에는 안 들어간다(`insertIntoLists`).
    @discardableResult
    func savePendingTimer(_ pending: PendingTimerSave, currentUserId: String) async -> Activity? {
        let saved = await commit(draft: pending.draft, userId: pending.owner.dataUserId, currentUserId: currentUserId)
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
        let windowBabyId = fallbackOwner?.babyId
        let draft = outsideDraft(for: running, babyId: owner.babyId, windowBabyId: windowBabyId, now: now)
        switch TimerRules.stopDecision(for: draft, now: now) {
        case .openForm:
            return .needsForm(running)
        case .discard:
            timerManager.stopTimer()
            return .discarded
        case .save:
            if isTimerRunning(running.type, babyId: windowBabyId) { dropOpenForm(of: running.type, now: now) }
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
        guard isTimerRunning(type, babyId: babyId) else { return nil }
        return timerManager.running?.side
    }

    /// 모유 기록 창을 열 때의 방향 — 도는 모유 타이머(이 아기)가 있으면 그 방향, 없으면 지난 수유의 반대편.
    /// 방향 없이 돌던 타이머(홈 「모유」)면 창이 보여 주는 방향을 타이머에도 적는다(보이는 것 = 저장되는 것).
    /// 두 창(기록하기 · 빠른 기록)이 같이 쓴다 — 규칙이 두 벌이 되지 않게.
    func prepareBreastSide(babyId: String?) {
        if let side = runningTimerSide(for: .feedingBreast, babyId: babyId) {
            form.showSide(heldByTimer: side)
            return
        }
        guard form.measuredDuration(for: .feedingBreast) == nil else { return }   // 「정지」로 잰 모유는 잴 때 고른 방향 그대로
        form.prefill {
            switch lastFeeding?.side {
            case .left: $0.selectedSide = .right
            case .right: $0.selectedSide = .left
            case .both, nil: break
            }
        }
        if isTimerRunning(.feedingBreast, babyId: babyId) {
            timerManager.updateSide(selectedSide)
        }
    }

    /// 기록 창에서 모유 방향을 골랐다 — 그 창의 타이머가 돌면 타이머에도 적는다(띠 ■ 로 저장해도 그 방향으로).
    func chooseBreastSide(_ side: Activity.BreastSide, babyId: String?) {
        if isTimerRunning(.feedingBreast, babyId: babyId) {
            timerManager.updateSide(side)
            form.showSide(heldByTimer: side)
        } else {
            selectedSide = side
        }
    }

    /// 앱 시작 시 강제 종료 전에 진행 중이던 타이머 복구
    /// 입력 칸은 건드리지 않는다 — 여기에 타이머의 시작을 적어 두면 쌍둥이의 다른 아기 창이 그 시각을 제 것으로 저장한다.
    func resumeTimerIfNeeded() {
        timerManager.resumeTimerIfNeeded()
    }

    /// 앱이 화면에 다시 올 때 — 그 사이 시리가 켰거나 끄고 저장한 것을 따라간다(기억하는 곳이 정본).
    /// 입력 칸(수동 시각)은 건드리지 않는다 — 열려 있던 창은 다른 기록을 쓰는 중일 수 있다.
    func syncRunningTimerFromStore() {
        timerManager.syncWithStore()
    }

    /// 기록 창 시간 칸의 「시작」 — 이 창 기록의 타이머가 돌고 시각을 안 고쳤으면 타이머가 켜진 때(`TimerRules.formStart`).
    func formStartTime(for type: Activity.ActivityType?, babyId: String?) -> Date {
        TimerRules.formStart(manual: manualStartTime, isAdjusted: isTimeAdjusted,
                             running: recordingDay == nil ? timerManager.running : nil, type: type, babyId: babyId)
    }

    /// 기록 창 시간 칸의 「종료」 — 타이머 없이 적는 잠은 늘 깬 시각이 있다(보이는 깬 시각 = 저장될 깬 시각).
    /// 🩸 점검표 168: 끝을 켜지 않고 저장한 잠은 끝 없이 남아 그날 수면이 0분이었다.
    func formEndTime(for type: Activity.ActivityType?, babyId: String?) -> Date? {
        isTypedSleep(type, babyId: babyId) ? form.wakeTime : manualEndTime
    }

    /// 타이머 없이 손으로 적는 잠인가.
    func isTypedSleep(_ type: Activity.ActivityType?, babyId: String?) -> Bool {
        type == .sleep && !isTimerRunning(.sleep, babyId: babyId)
    }

    /// 잠 칸이 깬 시각을 기다리는가 — 저장하는 곳(`ActivityDraftBuilder`)의 판정을 그대로 쓴다.
    func needsWakeTime(babyId: String?, now: Date = Date()) -> Bool {
        let draft = formDraft(type: .sleep, babyId: babyId ?? "", now: now)
        return ActivityDraftBuilder.build(draft, now: now) == .failure(.needsWakeTime)
    }

    // MARK: - Duplicate Check

    /// 같은 타입 + 시작시간 1분 이내 기록이 있는지 확인 — 오늘, 지난 7일, 캘린더에서 고른 날을 모두 본다.
    func hasDuplicateRecord(type: Activity.ActivityType, startTime: Date) -> Bool {
        (todayActivities + recentWeekActivities + knownRecords).contains { activity in
            activity.type == type &&
            abs(activity.startTime.timeIntervalSince(startTime)) < 60 // 1분 이내
        }
    }

    // MARK: - Validation
    // 저장 검증(수유량 1~500ml / 체온 34~43°C)은 ActivityDraftBuilder로 이관(P0). 여기는 경고 문구만.

    /// 🩸 점검표 71: 홈이 마지막으로 보여 준 아기의 개월 수로 판정해, 첫째를 보다 2개월 둘째로 바꾸면 「즉시 소아과」가 안 나왔다.
    /// - Parameter baby: 지금 체온을 적는 아기(기록 창이 고른 아기).
    func temperatureWarning(for baby: Baby?) -> String? {
        guard let temp = Double(temperatureInput) else { return nil }
        if temp >= 40.0 {
            return "⚠️ 체온이 40.0°C 이상입니다! 응급 상황일 수 있습니다. 즉시 소아과 또는 응급실을 방문하세요."
        }
        if temp >= 38.0 && (baby?.ageInMonths() ?? Self.assumedAgeInMonths) < 3 {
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

    // MARK: - 지금 체온 상태(홈 급한 판 · 160 · 18)

    /// 오늘 · 지난 7일 · 48시간 목록의 체온 — 겹친 기록은 한 번만.
    var temperatureReadings: [TemperatureReading] {
        TemperatureReading.from(todayActivities, recentWeekActivities, recentTemperatureActivities)
    }

    /// 마지막으로 잰 체온으로 정한 상태.
    var temperatureStatus: TemperatureStatus {
        TemperatureStatus.make(readings: temperatureReadings, now: Date())
    }

    /// 이번 주(지난 6일 + 오늘 = 7일) 발열 일수 — 급한 판과 이번 주 하이라이트가 같이 쓴다.
    var feverDaysThisWeek: FeverDays {
        let now = Date()
        return FeverDays.count(readings: temperatureReadings, since: FeverDays.weekStart(now: now), now: now)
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
