import StoreKit
import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(AuthViewModel.self) private var authVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(ProductViewModel.self) private var productVM
    @Environment(AnnouncementViewModel.self) private var announcementVM
    @Environment(PregnancyViewModel.self) private var pregnancyVM
    @Environment(HealthViewModel.self) private var healthVM
    @Environment(CalendarViewModel.self) private var calendarVM
    @State private var selectedTab: Int = {
        if let tabArg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("UI_TESTING_TAB=") }),
           let tab = Int(tabArg.replacingOccurrences(of: "UI_TESTING_TAB=", with: "")) {
            return tab
        }
        return 0
    }()
    @State private var reorderProduct: BabyProduct?
    @State private var showRecording = false
    @State private var initialRecordingCategory: Activity.ActivityCategory?
    /// 처음 열 기록 종류 — 배너에서 도는 타이머의 창을 열 때(그 칸까지).
    @State private var initialRecordingType: Activity.ActivityType?
    /// 도는 타이머가 지금 고르지 않은 아기 것일 때 알리는 말(쌍둥이) — 몰래 아기를 바꾸지 않는다.
    @State private var otherBabyTimerNotice: OtherBabyTimerNotice?
    /// 「더 보기」에서 연 화면(여행 칸이 켜졌을 때 건강·설정이 여기로 들어간다).
    @State private var moreSelection: MoreItem?
    @State private var travelRouter = TravelSpaceRouter.shared
    /// 위젯·주소로 받은 목적지 — 앱이 준비될 때까지 들고 있는다(`openPendingDeepLink`).
    @State private var deepLinkGate = DeepLinkGate()

    @Binding var deepLinkDestination: DeepLinkRouter.Destination?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    private let reviewService = AppReviewPromptService.shared

    private let networkMonitor = NetworkMonitor.shared
    private let offlineQueue = OfflineQueue.shared

    @State private var showPregnancyOnboarding = false
    @State private var showPendingRecoveryModal = false
    @State private var showPregnancyNote = false

    var body: some View {
        VStack(spacing: 0) {
            if !networkMonitor.isConnected {
                HStack(spacing: 6) {
                    Image(systemName: "wifi.slash")
                        .font(.caption2)
                    Text("오프라인 모드 — 저장된 데이터를 표시합니다")
                        .font(.caption2)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.orange)
            }

            if offlineQueue.pendingCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                    Text("\(offlineQueue.pendingCount)개 기록 동기화 대기 중")
                        .font(.caption2)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.blue.opacity(0.8))
            }

            Group {
                if authVM.isAuthenticated {
                    if !babyVM.hasInitialLoad {
                        // 런치스크린과 동일한 빈 화면 — 사용자가 전환을 눈치채지 못함
                        Color(.systemBackground)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        let context = AppContext.resolve(
                            babies: babyVM.babies,
                            pregnancy: pregnancyVM.activePregnancy
                        )
                        switch context {
                        case .empty:
                            onboardingView
                        case .babyOnly:
                            mainTabView
                        case .pregnancyOnly:
                            if FeatureFlags.pregnancyModeEnabled {
                                PregnancyNoteRootView(showsExitChip: false, onExit: {})
                            } else {
                                mainTabView
                            }
                        case .both:
                            mainTabView
                        }
                    }
                } else {
                    LoginView()
                }
            }
            .animation(.easeIn(duration: 0.25), value: babyVM.hasInitialLoad)
        }
        .task {
            // 강제 종료 전 진행 중이던 타이머 복구
            activityVM.resumeTimerIfNeeded()
            if let userId = authVM.currentUserId {
                // UI 테스트 모드: Firestore 의존 마이그레이션 skip (렌더 차단 방지 — 하네스가 mock 아기로 렌더되도록)
                if !CommandLine.arguments.contains("UI_TESTING") {
                    await authVM.migrateFamilySharingIfNeeded(userId: userId)
                }
                await babyVM.loadBabies(userId: userId)
                // 임신 모드 데이터 로드 + 위젯 동기화
                if FeatureFlags.pregnancyModeEnabled {
                    await pregnancyVM.loadActivePregnancy(userId: userId)
                }
                // Analytics: User Properties 초기 설정
                AnalyticsService.shared.updateUserProperties(
                    babyCount: babyVM.babies.count,
                    familySharingEnabled: babyVM.babies.contains { $0.ownerUserId != userId },
                    theme: ThemeManager.shared.currentMode.rawValue
                )
                await runBadgeBackfillIfNeeded(userId: userId)
                await FirestoreService.shared.updateLastAccessedAt(userId: userId)
            }
        }
        .onChange(of: babyVM.selectedBaby) { _, _ in followSelectedBaby() }
        .onChange(of: pregnancyVM.pendingOrphan) { _, orphan in
            // DP-4: pending 1개 orphan 감지 시 모달 표시.
            // babyVM.hasInitialLoad guard: 로딩 경쟁 방지.
            if orphan != nil && babyVM.hasInitialLoad {
                showPendingRecoveryModal = true
            }
        }
        .sheet(isPresented: $showPendingRecoveryModal) {
            PregnancyRecoveryModal()
        }
        .onChange(of: authVM.isAuthenticated) { _, isAuth in
            if isAuth, let userId = authVM.currentUserId {
                Task {
                    await authVM.migrateFamilySharingIfNeeded(userId: userId)
                    await babyVM.loadBabies(userId: userId)
                    if FeatureFlags.pregnancyModeEnabled {
                        await pregnancyVM.loadActivePregnancy(userId: userId)
                    }
                    await runBadgeBackfillIfNeeded(userId: userId)
                    await FirestoreService.shared.updateLastAccessedAt(userId: userId)
                }
            } else {
                // 로그아웃/계정 전환: 이전 계정의 사용자 스코프 상태 전부 초기화(데이터 잔존 차단).
                AppState.shared.resetUserScopedState()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                // 앱 밖에서(시리 「잠들었어」·「깼어」) 켜고 끈 타이머를 따라간다 — 기억하는 곳이 정본
                activityVM.syncRunningTimerFromStore()
                calendarVM.followToday()
                presentAutoReviewIfClean()
                scheduleWeeklyInsightIfNeeded()
                // 백그라운드에서 돌아올 때 pending orphan 재체크 (PLAN P2-2)
                if babyVM.hasInitialLoad {
                    pregnancyVM.detectPendingOrphan()
                }
                if let userId = authVM.currentUserId {
                    Task { await FirestoreService.shared.updateLastAccessedAt(userId: userId) }
                }
            }
        }
        .onChange(of: reviewService.pendingTrigger) { _, _ in
            presentAutoReviewIfClean()
        }
        .onChange(of: AppState.shared.badgePresenter.current == nil) { _, _ in
            presentAutoReviewIfClean()
        }
        .onChange(of: deepLinkDestination, initial: true) { _, destination in
            // 받은 주소는 앱이 준비될 때까지 들고 있는다 — 앱이 꺼진 채 위젯을 누르면 주소가 아기 목록보다 먼저 와,
            // 전엔 「아기 없음」으로 버려져 늘 홈만 열렸다(2026-11-14 검토). initial = 화면이 뜨기 전에 온 주소도 받는다.
            guard let destination else { return }
            deepLinkGate.receive(destination)
            deepLinkDestination = nil
            openPendingDeepLink()
        }
        .onChange(of: babyVM.hasInitialLoad) { _, _ in openPendingDeepLink() }
        .onChange(of: authVM.isAuthenticated) { _, signedIn in
            // 로그아웃하면 들고 있던 위젯 주소를 버린다 — 다음에 로그인한 사람에게 열리지 않게
            if signedIn { openPendingDeepLink() } else { deepLinkGate.clear() }
        }
        .onReceive(NotificationRouter.shared.$pendingDestination) { destination in
            guard let destination else { return }
            if case .tripTasks(let tripId) = destination {
                // 여행 마감 알림 — 여행 공간을 닫지 않고 그 여행의 준비 칸으로(262). 기록 창에 적던 것이 있으면 그 창을 그대로 둔다.
                if authVM.isAuthenticated, !AppState.shared.isTypingInWindow { travelRouter.openTasks(tripId: tripId) }
            } else {
                closeTravelSpace { handleNotificationDestination(destination) }
            }
            NotificationRouter.shared.pendingDestination = nil
        }
        .sheet(item: $reorderProduct) { product in
            NavigationStack {
                ProductDetailView(product: product)
            }
        }
        .medicationQuestion(activityVM, babyName: babyVM.selectedBaby?.name, isOnTop: !activityVM.isRecordingWindowOpen)
    }

    // MARK: - 고른 아기

    /// 고른 아기가 정해지거나 바뀌었다(이름 · 생일을 고친 때도) — 어느 화면에서 바꿨든 여기서 한 번에 따라간다.
    private func followSelectedBaby() {
        // 시리는 앱 화면 없이 도는 별도 진입점 — 어디에 기록할지를 App Group 에 남긴다.
        babyVM.publishSiriContext(currentUserId: authVM.currentUserId)
        guard let baby = babyVM.selectedBaby, let userId = babyVM.resolvedUserId(auth: authVM) else { return }
        healthVM.loadAll(userId: userId, baby: baby)
        calendarVM.show(babyId: baby.id)
        activityVM.loadTodayActivities(userId: userId, baby: baby)
    }

    // MARK: - App Review Prompt (초크포인트)

    /// 대기 트리거가 있고 scene 활성 + 배지 스낵바 없음일 때만, 정착 지연 후 시스템 평가 시트 1회.
    /// scene 비활성/스낵바 표시 중에는 소진하지 않고 대기(그 1샷을 허공에 날리지 않음).
    private func presentAutoReviewIfClean() {
        guard reviewService.pendingTrigger != nil else { return }
        guard scenePhase == .active else { return }
        let presenter = AppState.shared.badgePresenter
        guard presenter.current == nil, presenter.pending.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700)) // 스낵바 트랜지션 정착
            // 정착 지연 동안 앱이 백그라운드로 가면 그 1샷을 소진하지 않고 대기.
            // (scenePhase 캡처값은 stale → 라이브 UIApplication.applicationState 사용)
            guard UIApplication.shared.applicationState == .active else { return }
            guard presenter.current == nil, presenter.pending.isEmpty else { return }
            guard let trigger = reviewService.consumePending() else { return }
            requestReview()
            AnalyticsService.shared.trackEvent(
                AnalyticsEvents.reviewPromptRequested,
                parameters: [AnalyticsParams.trigger: trigger.rawValue, AnalyticsParams.source: "auto"]
            )
        }
    }

    // MARK: - Badge Backfill (1회 idempotent)

    private func runBadgeBackfillIfNeeded(userId: String) async {
        // 본인 소유 아기만 백필 대상 (공유 아기는 오너 측 stats에 포함되므로 오너가 백필)
        let ownedBabyIds = babyVM.babies
            .filter { $0.ownerUserId == userId }
            .map(\.id)
        guard !ownedBabyIds.isEmpty else { return }

        // 현재 루틴 최대 streak — 백필된 연속 루틴 배지 판정용
        let routines: [Routine]
        do {
            routines = try await FirestoreService.shared.fetchRoutines(userId: userId)
        } catch {
            logSilent("배지 백필용 routine 로드 실패", error: error, logger: AppLogger.firestore)
            routines = []
        }
        let maxStreak = routines.compactMap { $0.currentStreak }.max() ?? 0

        let earned = await BadgeEvaluator().backfillIfNeeded(
            userId: userId,
            ownedBabyIds: ownedBabyIds,
            currentRoutineMaxStreak: maxStreak
        )
        AppState.shared.badgePresenter.enqueue(earned)
    }

    // MARK: - Weekly Insight

    private func scheduleWeeklyInsightIfNeeded() {
        let calendar = Calendar.current
        guard calendar.component(.weekday, from: Date()) == 2 else { return }
        let today = calendar.startOfDay(for: Date())
        guard ActivityReminderSettings.lastWeeklyInsightDate != today else { return }
        // C6: 지난 7일 실제 기록 요약. 데이터 없으면 generic 폴백.
        let body = WeeklySummaryPolicy.summaryLine(
            babyName: babyVM.selectedBaby?.name ?? "우리 아기",
            weekActivities: activityVM.recentWeekActivities
        ) ?? "지난주 육아 패턴 변화를 확인해보세요"
        NotificationService.shared.scheduleWeeklyInsight(topInsightTitle: body)
        ActivityReminderSettings.lastWeeklyInsightDate = today
    }

    // MARK: - Notification Routing

    /// 여행 공간이 떠 있으면 먼저 닫고 나서 보낸다 — 위젯·알림이 뒤에서만 바뀌거나 시트가 묻히지 않게(검토 11/5).
    private func closeTravelSpace(then action: @escaping @MainActor () -> Void) {
        guard travelRouter.isPresented else {
            action()
            return
        }
        travelRouter.close()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000) // 여행 공간이 사라진 뒤에 시트를 띄운다
            action()
        }
    }

    private func handleNotificationDestination(_ destination: NotificationRouter.Destination) {
        guard authVM.isAuthenticated else { return }

        switch destination {
        case .dashboard:
            selectedTab = 0

        case .announcements:
            openSettingsTab() // 설정 → SettingsView가 플래그를 소비해 공지 목록까지 push
            announcementVM.pendingOpenFromPush = true

        case .tripTasks(let tripId):
            travelRouter.openTasks(tripId: tripId)

        case .reorderProduct(let productId, let coupangURLString):
            if let urlString = coupangURLString, let url = URL(string: urlString) {
                // 쿠팡 URL이 있으면 Safari 직접 열기 (가장 빠른 구매 경로)
                UIApplication.shared.open(url)
            } else {
                // 쿠팡 URL 없으면 용품 상세 화면으로 이동
                if let product = productVM.products.first(where: { $0.id == productId }) {
                    reorderProduct = product
                }
            }
        }
    }

    // MARK: - Deep Link Handling

    /// 들고 있던 위젯 주소를 앱이 준비됐을 때(로그인 + 아기 목록 첫 불러오기) 한 번 연다.
    private func openPendingDeepLink() {
        guard let destination = deepLinkGate.take(isReady: authVM.isAuthenticated && babyVM.hasInitialLoad) else { return }
        closeTravelSpace { handleDeepLink(destination) }
    }

    private func handleDeepLink(_ destination: DeepLinkRouter.Destination) {
        guard authVM.isAuthenticated, !babyVM.babies.isEmpty else { return }

        switch destination {
        case .record, .recordCategory:
            guard !AppState.shared.isTypingInWindow else { return }   // 쓰던 창을 그대로 보인다
            // 위젯의 수유·수면·기저귀 단추는 그 칸으로 연다(칸 없는 「기록」은 기본 칸)
            initialRecordingCategory = destination.recordingCategory
            showRecording = true

        case .home:
            selectedTab = 0

        case .growth:
            openHealthTab()
            healthVM.pendingOpenGrowth = true // 건강 화면이 플래그를 소비해 성장기록까지 push

        case .quickSave(let quickType):
            guard let currentUserId = authVM.currentUserId,
                  let baby = babyVM.selectedBaby else { return }
            let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
            let activityType: Activity.ActivityType = switch quickType {
            case .feedingBreast: .feedingBreast
            case .diaperWet: .diaperWet
            }
            Task {
                await activityVM.quickSave(userId: dataUserId, currentUserId: currentUserId, babyId: baby.id, type: activityType)
                activityVM.syncWidgetData()
            }
        }
    }

    // MARK: - Onboarding

    private var onboardingView: some View {
        onboardingViewV2
    }

    /// DS2 V2: 위계 명확 (primary CTA + secondary) + brand wordmark + 8pt grid spacing.
    private var onboardingViewV2: some View {
        NavigationStack {
            VStack(spacing: DS2.Spacing.xl) {
                Spacer()

                // Brand
                VStack(spacing: DS2.Spacing.md) {
                    ZStack {
                        Circle()
                            .fill(DS2.Color.accent.opacity(0.12))
                            .frame(width: 120, height: 120)
                        Image(systemName: "heart.circle.fill")
                            .font(.system(size: DS2.IconSize.hero))
                            .foregroundStyle(DS2.Color.accent)
                    }
                    VStack(spacing: DS2.Spacing.xs) {
                        Text("BabyCare")
                            .font(DS2.Font.largeTitle)
                        Text("우리 아이의 소중한 순간을 기록하세요")
                            .font(DS2.Font.body)
                            .foregroundStyle(DS2.Color.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }

                Spacer()

                // CTA (primary + secondary 위계)
                VStack(spacing: DS2.Spacing.md) {
                    DS2Button("아기 등록하기", icon: "plus.circle.fill", style: .primary) {
                        babyVM.showAddBaby = true
                    }
                    if FeatureFlags.pregnancyModeEnabled {
                        DS2Button("임신 중이에요", icon: "figure.and.child.holdinghands", style: .secondary) {
                            showPregnancyOnboarding = true
                        }
                    }
                }
                .padding(.horizontal, DS2.Spacing.xl)
                .padding(.bottom, DS2.Spacing.xxl)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DS2.Color.surfacePrimary.ignoresSafeArea())
            .sheet(isPresented: Bindable(babyVM).showAddBaby) {
                AddBabyView()
            }
            .sheet(isPresented: $showPregnancyOnboarding) {
                PregnancyRegistrationView()
            }
        }
    }

    // MARK: - Main Tab View (홈 | 캘린더 | + | 건강 | 설정) · 여행 칸이 켜지면 (홈 | 캘린더 | + | 여행 | 더 보기)

    /// 건강 화면으로 — 여행 칸이 켜져 있으면 「더 보기 > 건강」.
    private func openHealthTab() {
        if FeatureFlags.travelEnabled {
            moreSelection = .health
            selectedTab = 6
        } else {
            selectedTab = 3
        }
    }

    /// 배너에서 도는 타이머의 기록 창을 연다 — 그 종류의 칸까지. 다른 아기 것이면 알리기만 한다(아기를 몰래 바꾸지 않는다).
    private func openRunningTimerForm(_ running: RunningTimer) {
        if let babyId = running.owner?.babyId, let selected = babyVM.selectedBaby?.id, babyId != selected {
            let name = babyVM.babies.first { $0.id == babyId }?.name ?? "다른 아기"
            otherBabyTimerNotice = OtherBabyTimerNotice(running: running, babyName: name)
            return
        }
        initialRecordingCategory = running.type.category
        initialRecordingType = running.type
        showRecording = true
    }

    /// 설정 화면으로 — 여행 칸이 켜져 있으면 「더 보기 > 설정」.
    private func openSettingsTab() {
        if FeatureFlags.travelEnabled {
            moreSelection = .settings
            selectedTab = 6
        } else {
            selectedTab = 4
        }
    }

    private var mainTabView: some View {
        TabView(selection: $selectedTab) {
            DashboardView()
                .onAppear {
                    // screen_view는 탭 루트 onAppear로 일원화 — 앱 시작 첫 노출(기본 탭)도 계측됨
                    AnalyticsService.shared.trackScreen(AnalyticsScreens.dashboard)
                }
                .tabItem {
                    Label("홈", systemImage: "house.fill")
                }
                .tag(0)

            CalendarView()
                .onAppear {
                    AnalyticsService.shared.trackScreen(AnalyticsScreens.calendar)
                }
                .tabItem {
                    Label("캘린더", systemImage: "calendar")
                }
                .tag(1)

            // 기록하기 = 중앙 + 버튼 — 탭 선택 시 RecordingView 시트, 이전 탭 유지 (라이브 v2.8.6 폼 복원)
            Color.clear
                .tabItem {
                    Label("기록하기", systemImage: "plus.circle.fill")
                }
                .tag(2)

            if FeatureFlags.travelEnabled {
                // 여행 = 넷째 칸 — 누르면 여행 공간을 전체 화면으로 열고 이전 칸을 되돌린다(기록하기와 같은 방식 · 설계 2026-11-05 §1)
                Color.clear
                    .tabItem {
                        Label("여행", systemImage: "suitcase.fill")
                    }
                    .tag(5)

                MoreTabView(selection: $moreSelection)
                    .tabItem {
                        Label("더 보기", systemImage: "ellipsis")
                    }
                    .tag(6)
            } else {
                HealthView()
                    .onAppear {
                        AnalyticsService.shared.trackScreen(AnalyticsScreens.health)
                    }
                    .tabItem {
                        Label("건강", systemImage: SFSymbolFallback.prefer("heart.text.clipboard.fill", else: "heart.text.square.fill"))
                    }
                    .tag(3)

                SettingsView()
                    .onAppear {
                        AnalyticsService.shared.trackScreen(AnalyticsScreens.settings)
                    }
                    .tabItem {
                        Label("설정", systemImage: "gearshape.fill")
                    }
                    .tag(4)
            }
        }
        // 앱 진분홍 한 색 — 고른 탭 · 링크 · 고른 칸(디자인 개선 2판, PO 2026-12-22 확정)
        .tint(DS2.Color.accent)
        .onAppear {
            // UI 테스트가 옛 칸 번호(3 건강 · 4 설정)로 열면 「더 보기」 안으로 옮긴다.
            if FeatureFlags.travelEnabled, selectedTab == 3 || selectedTab == 4 {
                moreSelection = selectedTab == 3 ? .health : .settings
                selectedTab = 6
            }
        }
        .onChange(of: selectedTab) { oldValue, newValue in
            if newValue == 5 {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectedTab = oldValue
                travelRouter.open()
                return
            }
            if newValue == 2 {
                // + 탭 선택 → RecordingView 시트 열고 이전 탭 복원 (라이브 v2.8.6 폼)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectedTab = oldValue
                initialRecordingCategory = nil
                showRecording = true
            }
        }
        .sheet(isPresented: $showRecording, onDismiss: {
            activityVM.resetForm()
            initialRecordingCategory = nil
            initialRecordingType = nil
        }) {
            RecordingView(isPresented: $showRecording, initialCategory: initialRecordingCategory,
                          initialType: initialRecordingType)
        }
        .alert(otherBabyTimerNotice?.title ?? "", isPresented: Binding(
            get: { otherBabyTimerNotice != nil },
            set: { if !$0 { otherBabyTimerNotice = nil } }
        ), presenting: otherBabyTimerNotice) { _ in
            Button("확인", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
        // 여행 공간 — 전체 화면이지만 아래에서 올라오지 않고 제자리에서 바뀐다(열고 닫기 모두 애니메이션 없음 · 설계 §7).
        // 겹치기(ZStack)는 아래 베이비케어 바가 화면 읽기에 남아 「여행」이 둘로 읽혔다(UI 테스트로 확인) → 전체 화면 유지.
        .fullScreenCover(isPresented: Bindable(travelRouter).isPresented) {
            TravelSpaceView(initialTripId: travelRouter.initialTripId) { travelRouter.close() }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                // 안내(저장됐어요 · 오프라인 저장됨 …)는 탭 막대 위에 뜨고 누름을 막지 않는다 — 전엔 배지 안내 자리(화면 높이 전체)에
                // 밀려 탭 막대 한가운데(＋ 기록하기) 위에 떠 있었다. 기록하기가 저장하면 닫히고 이 안내를 띄운다(PO 2026-12-21).
                if let toast = InfoToastCenter.shared.message {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
                FloatingTimerBanner { running in
                    openRunningTimerForm(running)
                }
                FloatingMiniPlayer()
            }
            .padding(.bottom, 52) // TabBar 위
            .animation(.easeInOut, value: InfoToastCenter.shared.message)
        }
        .overlay(alignment: .top) {
            BadgeSnackbarView(presenter: AppState.shared.badgePresenter) {
                // 설정으로 이동 → 사용자가 "내 배지" row 탭하여 갤러리 진입
                openSettingsTab()
                NotificationCenter.default.post(name: .showBadgeGallery, object: nil)
            }
        }
        // 첫 아기를 등록하면 이 화면은 안내가 뜬 채로 처음 나온다 — 그때도 2.5초를 센다(initial).
        .onChange(of: InfoToastCenter.shared.message, initial: true) { _, newValue in
            // 2.5초 후 자동 소거 — 대기 중 새 토스트가 떴으면 유지 (dismiss가 문구 비교로 가드)
            guard let shown = newValue else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                InfoToastCenter.shared.dismiss(ifStillShowing: shown)
            }
        }
    }
}

extension Notification.Name {
    static let showBadgeGallery = Notification.Name("showBadgeGallery")
}
