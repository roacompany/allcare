import SwiftUI
import UIKit

struct DashboardView: View {
    @Environment(ActivityViewModel.self) var activityVM
    @Environment(BabyViewModel.self) var babyVM
    @Environment(AuthViewModel.self) var authVM
    @Environment(ProductViewModel.self) var productVM
    @Environment(HealthViewModel.self) var healthVM
    @Environment(AnnouncementViewModel.self) var announcementVM
    @Environment(InsightService.self) var insightService
    @Environment(PregnancyViewModel.self) var pregnancyVM

    @State var showBabySelector = false
    /// 다른 타이머가 도는 중에 홈 「모유」를 눌렀다 — 돌던 것을 어떻게 할지 묻는 중(말없이 덮어쓰지 않는다).
    @State var timerStartPrompt: TimerStartPrompt?
    @State var editingActivity: Activity?
    /// 「오늘 먹은 양」 창 — 섭취량 칸을 누르면 연다.
    @State var showIntakeToday = false
    /// 「삭제」를 눌렀다 — 지울지 묻는 중.
    @State var deletingActivity: Activity?
    /// 지우기 · 고치기 · 되돌리기가 안 된 까닭.
    @State var failureReason: String?
    @State var productCandidates: [BabyProduct] = []
    @State var savedFeedback = SavedFeedback()
    /// 1분 안에 같은 칸을 또 눌렀다 — 한 번 더 적을지 묻는 중.
    @State var repeatQuestionType: Activity.ActivityType?
    // 상세 시트 진입은 타일 단위 — 분유/모유(병) 프리셋 구분 (유축 동선 B안, 2026-08-20. 기존 quickInputType 대체)
    @State var quickInputTile: RecordTile?
    @State var showMoreSection = false
    @State private var showPregnancyNote = false
    @State private var showPumpStock = false
    /// 머리가 위로 밀려났나 — 상태 막대 뒤에 바탕을 깐다(내비게이션 막대를 숨긴 홈만).
    @State private var isScrolledPastHeader = false
    // 위젯 유도 해제 (C2) — 기기 UI 상태 (사용자 데이터 아님, @AppStorage 허용 선례: OptionalModuleToggleCard)
    @AppStorage(WidgetPromoPolicy.dismissedKey) private var widgetPromoDismissed = false
    // 파트너 초대 유도 해제 (C3) — 동일 성격의 기기 UI 상태
    @AppStorage(PartnerInvitePromoPolicy.dismissedKey) private var partnerInvitePromoDismissed = false

    // MARK: - Weekly Highlights v2
    // CR-R02: @State 기반 .task 평가는 bootstrap async와 race 가능.
    // computed property로 전환 — RC는 캐시되므로 매 render O(1), bootstrap 완료 즉시 반영.
    // FeatureFlagService cohort 사용 의도: feature flag rollout 단위로 owner userId
    // (cohort는 data path가 아니므로 babyVM.dataUserId() 불필요).
    var isHighlightV2Active: Bool {
        guard let userId = authVM.currentUserId else { return false }
        return FeatureFlagService.shared.isHighlightV2Enabled(userId: userId)
    }
    @State private var selectedHighlight: InsightCandidate?

    // MARK: - 우리 하루 (②단계)
    // 🔴 VM 을 카드가 아니라 **여기서** 든다 — 카드가 스스로 숨으면 `.task` 가 붙을 자리가
    //    없어(빈 뷰) 영영 안 불러오고, 그러면 「시간표가 없다」와 구분이 안 된다.
    @State private var todayVM = TodayViewModel()

    // MARK: - 여행 준비 — 다가오는(진행 중인) 여행이 있을 때만 카드 한 장. VM 은 여기서 든다(위 우리 하루와 같은 까닭).
    @State private var tripListVM = TripListViewModel()

    let feedingColor = AppColors.feedingColor
    let sleepColor = AppColors.sleepColor
    let diaperColor = AppColors.diaperColor

    /// 빠른 기록 세 칸씩(시안 2판).
    let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    // MARK: - 홈 순서 — 디자인 개선 2판(PO 2026-12-22 확정, 시안 `.superpowers/design-refresh-v2/mockup/home.py`)
    // 급한 것(157: 접종 지연 · 열 · 지난 분유 · 저체온)만 맨 위 한 판, 그 아래 빠른 기록(PO 5번 「가」).
    // 큰 숫자는 다음 수유 하나. 나머지 안내는 관심 항목 아래로 내린다.
    @ViewBuilder
    private var dashboardV2Layout: some View {
        homeHeader
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.frame(in: .scrollView).minY < -6
            } action: { scrolled in
                isScrolledPastHeader = scrolled
            }
        pregnancyPortalCardIfNeeded
        urgentCardIfNeeded
        firstRecordGuideIfNeeded
        quickActionsSection
        tripAndMilkCardIfNeeded
        // 우리 하루 재설계 중 — 스위치가 꺼져 있으면 카드도, 불러오기(아래 .task)도 없다.
        if FeatureFlags.dayPlanEnabled {
            todayBandCardIfNeeded
        }
        predictionSection
        pregnancyHomeCardIfNeeded
        summaryCardsSection
        otherNoticesCardIfNeeded
        anniversaryIfNeeded
        welcomeBackIfNeeded
        highlightTickerOrV1Card
        timelineSection
        highlightGridIfNeeded
        insightCardsSection
        BadgeHomeStrip()
        widgetPromoIfNeeded
        partnerInvitePromoIfNeeded
        reorderSummaryCard
        moreDisclosureGroup
    }

    /// 여행 준비와 유축 재고 — 둘 다 「챙길 것」이라 한 판에 줄로 묶는다(시안). 둘 다 없으면 판도 없다.
    @ViewBuilder
    private var tripAndMilkCardIfNeeded: some View {
        let trip = FeatureFlags.travelEnabled ? tripListVM.nextTrip(today: Date(), calendar: .current) : nil
        let milk = activityVM.pumpInventory
        if trip != nil || PumpedMilkStockRow.isVisible(milk) {
            VStack(spacing: 0) {
                if let trip {
                    TripHomeCard(trip: trip, childName: babyVM.babies.first { $0.id == trip.babyId }?.name)
                }
                if trip != nil && PumpedMilkStockRow.isVisible(milk) {
                    BoardDivider()
                }
                PumpedMilkStockRow(state: milk) { showPumpStock = true }
            }
            .boardCard()
        }
    }

    /// 웰컴백 (C5) — 3~7일 공백 후 복귀 시. 오늘 기록이 생기면 자동 소멸.
    @ViewBuilder
    private var welcomeBackIfNeeded: some View {
        if !activityVM.isLoading,
           let gap = WelcomeBackPolicy.gapDays(
               lastRecordAt: activityVM.recentWeekActivities.map(\.startTime).max(),
               todayCount: activityVM.todayActivities.count,
               now: Date()
           ) {
            WelcomeBackCard(gapDays: gap)
        }
    }

    /// 파트너 초대 유도 (C3) — 공유 미사용 + 기록 7건+ 사용자에게 해제형 1회 안내.
    @ViewBuilder
    private var partnerInvitePromoIfNeeded: some View {
        if PartnerInvitePromoPolicy.isVisible(
            hasSharedBaby: babyVM.babies.contains { $0.ownerUserId != authVM.currentUserId },
            recordCount: activityVM.todayActivities.count + activityVM.recentWeekActivities.count,
            dismissed: partnerInvitePromoDismissed
        ) {
            PartnerInvitePromoCard {
                partnerInvitePromoDismissed = true
                AnalyticsService.shared.trackEvent(AnalyticsEvents.partnerInvitePromoDismissed)
            }
        }
    }

    /// 기념일 카운트다운 (C4) — 50일·백일·200일·300일·돌 임박(D-7) 시에만.
    @ViewBuilder
    private var anniversaryIfNeeded: some View {
        if let baby = babyVM.selectedBaby,
           let anniversary = AnniversaryPolicy.visible(birthDate: baby.birthDate, now: Date()) {
            AnniversaryCountdownCard(anniversary: anniversary, babyName: baby.name)
        }
    }

    /// 위젯 설치 유도 (C2) — 기록 습관이 생긴 사용자(3건+)에게 해제형 1회 안내.
    @ViewBuilder
    private var widgetPromoIfNeeded: some View {
        if WidgetPromoPolicy.isVisible(
            recordCount: activityVM.todayActivities.count + activityVM.recentWeekActivities.count,
            dismissed: widgetPromoDismissed
        ) {
            WidgetPromoCard {
                widgetPromoDismissed = true
                AnalyticsService.shared.trackEvent(AnalyticsEvents.widgetPromoDismissed)
            }
        }
    }

    /// 첫 기록 가이드 (이탈 방지 P0-1) — 아기 있음 + 오늘/최근 1주 기록 0 + 로딩 아님일 때만.
    @ViewBuilder
    private var firstRecordGuideIfNeeded: some View {
        if FirstRecordGuidePolicy.isVisible(
            hasSelectedBaby: babyVM.selectedBaby != nil,
            todayCount: activityVM.todayActivities.count,
            recentWeekCount: activityVM.recentWeekActivities.count,
            isLoading: activityVM.isLoading
        ) {
            FirstRecordGuideCard { type in
                Task { await quickSave(type: type) }
            }
        }
    }

    /// 「더보기」 — 진분홍 글과 꺾쇠, 높이 44(시안). 펼치면 AI 조언과 아기 소리.
    private var moreDisclosureGroup: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { showMoreSection.toggle() }
            } label: {
                HStack {
                    Text("더보기")
                        .font(.subheadline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(showMoreSection ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(DS2.Color.accent)
                .frame(minHeight: 44)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showMoreSection ? "펼침" : "접힘")

            if showMoreSection {
                aiAdviceShortcut
                soundShortcutCard
            }
        }
        .padding(.top, 2)
    }

    var body: some View {
        // 우선순위: AppContext 기반 4-state 분기.
        // .babyOnly / .both → baby 대시보드 우선. 카드는 additive.
        // .pregnancyOnly → 임신 전용 뷰.
        // .empty → ContentView가 처리 (이 분기 미도달).
        switch AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy) {
        case .empty:
            EmptyView()
        case .babyOnly:
            babyDashboard
        case .pregnancyOnly:
            NavigationStack { DashboardPregnancyView() }
        case .both:
            babyDashboard
        }
    }

    private var babyDashboard: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(spacing: 12) {
                        dashboardV2Layout
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    // 여행 화면에서 돌아올 때(스택 안 pop)도 카드가 다시 읽히게 — 스택 바깥의 .task 는 pop 에 안 돈다.
                    .onAppear {
                        Task { await loadTrips() }
                    }
                }
                .scrollContentBackground(.hidden)
                .background { HomeWash() }
                .refreshable {
                    await loadData()
                    // 주: AI 요약 캐시는 babycare-admin Vercel Cron + Mac worker가 처리
                    // (본인 Claude Code Pro 구독). iOS는 Firestore read만 수행.
                }
                // 머리가 위로 밀려나면 상태 막대 뒤에 바탕 — 글이 시계 · 배터리와 겹치지 않게.
                if isScrolledPastHeader {
                    Color.clear
                        .frame(height: 0)
                        .background(.bar, ignoresSafeAreaEdges: .top)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isScrolledPastHeader)
            // 머리(아기 이름)는 판 위에 크게 그린다 — 홈 첫 화면에서만 막대를 숨긴다. 넘어간 화면은 제 막대를 그린다.
            .toolbar(.hidden, for: .navigationBar)
        }
        .task {
            await loadData()
        }
        // 우리 하루 — 로그인이 늦게 풀려도 `id:` 가 다시 태운다(Task 7 deferred minor).
        .task(id: authVM.currentUserId ?? "") {
            guard FeatureFlags.dayPlanEnabled, let current = authVM.currentUserId else { return }
            let owner = babyVM.dataUserId(currentUserId: current) ?? current
            await todayVM.load(userId: owner, day: Date(), activities: activityVM.todayActivities)
        }
        // 여행 준비 — 로그인·아기가 바뀌면 다시 읽는다. 스위치가 꺼져 있으면 읽지도 않는다.
        .task(id: tripLoadKey) {
            await loadTrips()
        }
        // 여행 공간을 닫으면 다시 읽는다(267) — 만들거나 지운 여행이 카드에 바로 보이게.
        .onChange(of: TravelSpaceRouter.shared.closeCount) { _, _ in
            Task { await loadTrips() }
        }
        // 기록이 들어오면 칸이 채워진다 — 저장소를 다시 두드리지 않는다.
        .onChange(of: activityVM.todayActivities) { _, new in
            guard FeatureFlags.dayPlanEnabled else { return }
            todayVM.refreshCells(day: Date(), activities: new)
        }
        // CR-R02: isHighlightV2Active는 computed property로 전환됨 (.task 제거).
        // FeatureFlagService.shared가 @Observable이므로 RC 상태 변경 시 자동 invalidate.
        .sheet(item: $selectedHighlight) { candidate in
            // CR-002: Admin batch가 Firestore에 채워둔 AI summary를 sheet 열릴 때 fetch.
            // 미존재/만료 시 nil → HighlightDetailSheet 내부에서 candidate.detail fallback 표시.
            HighlightDetailSheetContainer(
                candidate: candidate,
                sparkline: insightService.sparklineData(for: candidate.metricKey),
                userId: authVM.currentUserId.flatMap { babyVM.dataUserId(currentUserId: $0) } ?? authVM.currentUserId,
                babyId: babyVM.selectedBaby?.id
            )
        }
        .sheet(item: $editingActivity) { activity in
            if activity.type.category == .solid {
                MealEditSheet(activity: activity, onSave: { update($0) }, onDelete: { delete($0) })
            } else {
                ActivityEditSheet(activity: activity) { update($0) }
                    .presentationDetents([.medium])
            }
        }
        .deleteQuestion($deletingActivity, text: DeleteQuestion.record) { delete($0) }
        .failureAlert($failureReason)
        .overlay(alignment: .top) { savedToast }
        .repeatQuestion($repeatQuestionType) { type in
            Task { await quickSave(type: type, confirmedRepeat: true) }
        }
        .timerStartPrompt($timerStartPrompt) {
            AnalyticsService.shared.trackEvent(AnalyticsEvents.dashboardQuickRecord,
                                               parameters: [AnalyticsParams.category: Activity.ActivityType.feedingBreast.rawValue])
        }
        .sheet(item: $quickInputTile, onDismiss: { activityVM.resetForm() }) { tile in
            // 통합 기록 시트 — 상세 타입(RecordEntryRule .detail)을 단일 시트로. (QuickInputSheet 대체)
            if tile.type.category == .solid {
                MealRecordSheet(kind: tile.type, onSaved: { activity in showSavedFeedback(for: activity) })
            } else {
                UnifiedRecordSheet(type: tile.type, contentPreset: tile.contentPreset, onSaved: { activity in
                    showSavedFeedback(for: activity)
                })
            }
        }
        .sheet(isPresented: $showPumpStock) {
            PumpedMilkStockView()
        }
        .sheet(isPresented: $showIntakeToday) {
            IntakeTodaySheet()
        }
        .sheet(isPresented: Binding(
            get: { !productCandidates.isEmpty },
            set: { if !$0 { productCandidates = [] } }
        )) {
            ProductPickerSheet(products: productCandidates) { selected in
                Task {
                    guard let userId = authVM.currentUserId else { return }
                    await productVM.deductFromProduct(selected, userId: userId)
                }
                productCandidates = []
            }
            .presentationDetents([.medium])
        }
        .fullScreenCover(isPresented: $showPregnancyNote) {
            PregnancyNoteRootView(showsExitChip: true, onExit: { showPregnancyNote = false })
        }
    }

    // MARK: - Weekly Highlights XOR (v1 / v2)

    /// AppContext + isHighlightV2Active 기반 XOR 분기.
    /// - `.babyOnly` / `.both` + isHighlightV2Active=true → HighlightTickerView
    /// - `.babyOnly` / `.both` + isHighlightV2Active=false → weeklyInsightsCard (v1)
    /// - `.empty` / `.pregnancyOnly` → EmptyView (v1 fallback도 숨김)
    @ViewBuilder
    private var highlightTickerOrV1Card: some View {
        // CR-007: AppContext + weights를 view 단위로 1회 캐싱.
        let appCtx = AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy)
        let weights = InsightWeights.fromRC()
        switch appCtx {
        case .empty:
            EmptyView()
        case .pregnancyOnly:
            EmptyView()
        case .babyOnly, .both:
            if isHighlightV2Active {
                HighlightTickerView(
                    candidates: insightService.topHighlights(for: appCtx, weights: weights),
                    onCandidateSelected: { candidate in
                        selectedHighlight = candidate
                    }
                )
            } else {
                weeklyInsightsCard
            }
        }
    }

    /// summaryCardsSection 아래에 배치. V2 활성 + 적합 AppContext 시만 노출.
    @ViewBuilder
    private var highlightGridIfNeeded: some View {
        // CR-007: AppContext + weights를 view 단위로 1회 캐싱.
        let appCtx = AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy)
        let weights = InsightWeights.fromRC()
        switch appCtx {
        case .empty:
            EmptyView()
        case .pregnancyOnly:
            EmptyView()
        case .babyOnly, .both:
            if isHighlightV2Active {
                let categories: [InsightCategory] = [.feeding, .sleep, .diaper, .health]
                let candidates = insightService.topHighlights(for: appCtx, weights: weights)
                let cards: [WeeklyHighlightGrid.CardData] = categories.map { cat in
                    let match = candidates.first { $0.category == cat }
                    return WeeklyHighlightGrid.CardData(
                        category: cat,
                        metricKey: match?.metricKey ?? cat.rawValue,
                        sparkline: insightService.sparklineData(for: match?.metricKey ?? cat.rawValue),
                        changePercent: match?.changePercent ?? 0,
                        previousValue: match?.previousValue,
                        currentValue: match?.currentValue ?? 0
                    )
                }
                WeeklyHighlightGridContainer(cards: cards)
                    .accessibilityIdentifier("weeklyHighlightGrid")
            }
        }
    }

    // MARK: - Pregnancy Portal Card (임신 노트 진입, .both + flag-on)

    /// `.both` + `FeatureFlags.pregnancyModeEnabled` 시에만 홈 최상단에 임신 노트 진입 카드 삽입.
    /// flag-off 또는 .babyOnly 시 EmptyView — 기존 동작과 완전 동일.
    @ViewBuilder
    private var pregnancyPortalCardIfNeeded: some View {
        if FeatureFlags.pregnancyModeEnabled {
            switch AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy) {
            case .both:
                PregnancyPortalCard(onTap: { showPregnancyNote = true })
            case .empty, .babyOnly, .pregnancyOnly:
                EmptyView()
            }
        }
    }

    // MARK: - 여행 준비 — 아직 안 끝난 여행 중 가장 이른 것 하나(줄은 `tripAndMilkCardIfNeeded` 가 그린다).

    /// 여행을 다시 읽는 열쇠(로그인 · 아기) — 수식어 안에 `??` 를 두면 CI(Xcode 26.3)가 body 를 제때 못 푼다(2026-11-08).
    private var tripLoadKey: String { "\(authVM.currentUserId ?? "")|\(babyVM.babies.map(\.id).joined(separator: ","))" }

    /// ⚠️ currentUserId 가 없으면 VM 이 읽지 않는다(로그아웃 뒤에도 dataUserId 가 소유자 uid 를 돌려주는 함정).
    private func loadTrips() async {
        guard FeatureFlags.travelEnabled else { return }
        let current = authVM.currentUserId
        await tripListVM.load(currentUserId: current, babies: TripBabyPath.all(babyVM.babies, currentUserId: current))
    }

    // MARK: - Pregnancy Home Card (Additive)

    /// `.both` 컨텍스트일 때만 임신 요약 카드를 삽입. baby UI는 유지.
    /// 🔴 PO 결정 2026-09-05 — **시간표를 안 짠 사람에겐 카드가 아예 안 뜬다.**
    /// 시간표가 없으면 칸이 채워질 수 없어, 열어도 하루 종일 아무 일도 일어나지 않는다
    /// (「오늘을 열면 짜 둔 시간표가 하루 동안 흐릅니다」가 지킬 수 없는 약속이 된다).
    /// ⛔ 여기서 조건을 다시 쓰지 않는다 — 판정은 `TodayViewModel.presentation` 한 곳이다.
    @ViewBuilder
    private var todayBandCardIfNeeded: some View {
        switch todayVM.presentation {
        case .ready, .failed:
            TodayBandCard(vm: todayVM)
        case .loading, .hidden:
            EmptyView()
        }
    }

    @ViewBuilder
    private var pregnancyHomeCardIfNeeded: some View {
        switch AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy) {
        case .both:
            DashboardPregnancyHomeCard()
        case .empty, .babyOnly, .pregnancyOnly:
            EmptyView()
        }
    }
}
