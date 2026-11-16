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
    @State var productCandidates: [BabyProduct] = []
    @State var savedActivityType: Activity.ActivityType?
    @State var lastSavedActivity: Activity?
    // 상세 시트 진입은 타일 단위 — 분유/모유(병) 프리셋 구분 (유축 동선 B안, 2026-08-20. 기존 quickInputType 대체)
    @State var quickInputTile: RecordTile?
    @State var showMoreSection = false
    @State private var showPregnancyNote = false
    @State private var showPumpStock = false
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

    let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    // MARK: - V2 Dashboard Layout
    // V2.1 정보 위계: highlightTicker 상단 (매일 새 정보) — alertBanners 직후
    // highlightGrid는 summary 후 (weekly 단위, 한 번 보면 충분)
    // spacing 14 (V1 20 대비 -30%) + summary 카드 padding 컴팩트
    @ViewBuilder
    private var dashboardV2Layout: some View {
        pregnancyPortalCardIfNeeded
        alertBannersSection
        anniversaryIfNeeded
        welcomeBackIfNeeded
        firstRecordGuideIfNeeded
        highlightTickerOrV1Card
        quickActionsSection
        tripHomeCardIfNeeded
        // 우리 하루 재설계 중 — 스위치가 꺼져 있으면 카드도, 불러오기(아래 .task)도 없다.
        if FeatureFlags.dayPlanEnabled {
            todayBandCardIfNeeded
        }
        PumpedMilkStockCard(state: activityVM.pumpInventory) { showPumpStock = true }
        predictionSection
        pregnancyHomeCardIfNeeded
        summaryCardsSection
        timelineSection
        highlightGridIfNeeded
        insightCardsSection
        BadgeHomeStrip()
        widgetPromoIfNeeded
        partnerInvitePromoIfNeeded
        reorderSummaryCard
        moreDisclosureGroup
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

    private var moreDisclosureGroup: some View {
        DisclosureGroup(isExpanded: $showMoreSection) {
            VStack(spacing: 12) {
                aiAdviceShortcut
                soundShortcutCard
            }
        } label: {
            Text("더보기")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
        }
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
            ScrollView {
                VStack(spacing: 14) {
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
            .background(Color(.systemGroupedBackground))
            .refreshable {
                await loadData()
                // 주: AI 요약 캐시는 babycare-admin Vercel Cron + Mac worker가 처리
                // (본인 Claude Code Pro 구독). iOS는 Firestore read만 수행.
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    headerView
                }
            }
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
            ActivityEditSheet(activity: activity) { updated in
                Task {
                    guard let currentUserId = authVM.currentUserId else { return }
                    let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
                    await activityVM.updateActivity(updated, userId: dataUserId)
                }
            }
            .presentationDetents([.medium])
        }
        .overlay(alignment: .top) {
            if let type = savedActivityType {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white)
                    // displayLabel — 모유(병) 저장이 '분유 저장됨'으로 보이던 표기 통일 (2026-08-20 용어 한 벌)
                    Text("\(lastSavedActivity?.displayLabel ?? type.displayName) 저장됨")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)

                    if let saved = lastSavedActivity {
                        Divider()
                            .frame(height: 16)
                            .overlay(.white.opacity(0.5))
                        // 되돌리기 — 연속 기록의 안전망(방금 저장분 삭제). 수정은 타임라인 항목 탭으로(토스트 오버플로 방지).
                        Button("되돌리기") {
                            if let currentUserId = authVM.currentUserId {
                                let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
                                Task { await activityVM.deleteActivity(saved, userId: dataUserId) }
                            }
                            savedActivityType = nil
                            lastSavedActivity = nil
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    }

                    // B4: 이어서 기록 제안 — 핵심 루프(수유→기저귀→수면) + 유축→모유(병) 문 잇기 (B안 2026-08-20)
                    if let next = NextRecordSuggestionPolicy.suggestion(after: type) {
                        Divider()
                            .frame(height: 16)
                            .overlay(.white.opacity(0.5))
                        Button {
                            AnalyticsService.shared.trackEvent(
                                AnalyticsEvents.nextRecordSuggestionTapped,
                                parameters: [AnalyticsParams.category: next.type.rawValue]
                            )
                            savedActivityType = nil
                            lastSavedActivity = nil
                            Task { await quickSave(tile: next) }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: next.icon)
                                Text("\(next.label)?")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(Color(type.color))
                        .shadow(color: Color(type.color).opacity(0.4), radius: 8, y: 4)
                )
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding(.top, 8)
            }
        }
        .timerStartPrompt($timerStartPrompt) {
            AnalyticsService.shared.trackEvent(AnalyticsEvents.dashboardQuickRecord,
                                               parameters: [AnalyticsParams.category: Activity.ActivityType.feedingBreast.rawValue])
        }
        .sheet(item: $quickInputTile) { tile in
            // 통합 기록 시트 — 상세 타입(RecordEntryRule .detail)을 단일 시트로. (QuickInputSheet 대체)
            UnifiedRecordSheet(type: tile.type, contentPreset: tile.contentPreset, onSaved: { activity in
                showSavedFeedback(for: activity.type)
            })
        }
        .sheet(isPresented: $showPumpStock) {
            PumpedMilkStockView()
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
                        changePercent: match?.changePercent ?? 0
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

    // MARK: - 여행 준비 카드

    /// 아직 안 끝난 여행 중 가장 이른 것 하나 — 없으면 카드가 없다(빈 상태에서 PO 가 설정에서 만든다).
    @ViewBuilder
    private var tripHomeCardIfNeeded: some View {
        if FeatureFlags.travelEnabled, let trip = tripListVM.nextTrip(today: Date(), calendar: .current) {
            TripHomeCard(trip: trip)
        }
    }

    /// 여행을 다시 읽는 열쇠(로그인 · 아기) — 수식어 안에 `??` 를 두면 CI(Xcode 26.3)가 body 를 제때 못 푼다(2026-11-08).
    private var tripLoadKey: String { "\(authVM.currentUserId ?? "")|\(babyVM.selectedBaby?.id ?? "")" }

    /// ⚠️ currentUserId 가 없으면 VM 이 읽지 않는다(로그아웃 뒤에도 dataUserId 가 소유자 uid 를 돌려주는 함정).
    private func loadTrips() async {
        guard FeatureFlags.travelEnabled else { return }
        let current = authVM.currentUserId
        let owner = current.flatMap { babyVM.dataUserId(currentUserId: $0) }
        await tripListVM.load(currentUserId: current, ownerUserId: owner, babyId: babyVM.selectedBaby?.id)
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
