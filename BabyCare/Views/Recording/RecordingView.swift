import SwiftUI

// MARK: - RecordingView
// Main sheet presented when the user taps the "+" recording button.
// Shows category tabs (수유 / 수면 / 기저귀 / 건강) then sub-type options,
// then the relevant record form.

struct RecordingView: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM
    @Environment(PregnancyViewModel.self) private var pregnancyVM

    /// sheet dismiss — NavigationStack 밖에서 바인딩 주입
    @Binding var isPresented: Bool

    /// 외부에서 초기 카테고리 주입 (딥링크용)
    var initialCategory: Activity.ActivityCategory?
    /// 처음 열 기록 종류 — 배너에서 도는 타이머를 열 때(분유 타이머 → 수유 › 분유 칸).
    /// 전엔 수유를 열면 늘 「모유」 칸이라 「분유」를 누르는 순간 도는 분유 타이머가 꺼졌다(2026-11-16 점검).
    var initialType: Activity.ActivityType?

    init(isPresented: Binding<Bool>, initialCategory: Activity.ActivityCategory? = nil,
         initialType: Activity.ActivityType? = nil) {
        _isPresented = isPresented
        self.initialCategory = initialCategory
        self.initialType = initialType
        // 처음 열 칸은 첫 그림부터 정한다 — onAppear 에서 바꾸면 폼이 「모유」로 한 번 떴다가 바뀌어,
        // 그 폼의 첫 채우기(분유 양 등 · onAppear)가 엉뚱한 칸 기준으로 돈다.
        if let initialType, initialType.category == .feeding {
            _selectedFeedingType = State(initialValue: initialType)
        }
        if let initialType, initialType.category == .solid {
            _selectedMealKind = State(initialValue: initialType)
        }
        _selectedHealthType = State(initialValue: .init(opening: initialType))
        if let category = initialType?.category ?? initialCategory, CategoryTabBar.tabs.contains(category) {
            _selectedCategory = State(initialValue: category)
        }
    }

    // Selected tab
    @State private var selectedCategory: Activity.ActivityCategory = .feeding

    // Selected feeding sub-type (defaults to breast)
    @State private var selectedFeedingType: Activity.ActivityType = .feedingBreast
    /// 이유식 칸의 이유식 · 간식.
    @State private var selectedMealKind: Activity.ActivityType = .feedingSolid
    @State private var selectedDiaperType: Activity.ActivityType = .diaperWet
    @State private var selectedHealthType: HealthRecordView.HealthType

    /// 넣은 것이 있는데 닫으려 한다 — 버릴지 묻는 중.
    @State private var isAskingToClose = false
    @State private var savedMessage: String?

    // 임신 모드 sheet 상태
    @State private var showKickRecording = false
    @State private var showPrenatalVisit = false
    @State private var showWeightEntry = false
    @State private var showSymptomMemo = false

    // MARK: - 닫기 · 탭 옮기기

    private func close() {
        activityVM.resetForm()
        isPresented = false
    }

    /// 도는 타이머 · 고른 날 · 넣던 것은 그대로다. 넣던 것이 없는 탭은 다시 올 때 첫 칸부터 —
    /// 대변을 저장하고 다시 왔는데 「대변」이 눌려 있으면 소변을 대변으로 적기 쉽다.
    private func moveTab(from old: Activity.ActivityCategory, to new: Activity.ActivityCategory) {
        activityVM.moveTab(from: old, to: new)
        guard activityVM.otherTabs[old] == nil else { return }
        switch old {
        case .diaper: selectedDiaperType = .diaperWet
        case .health: selectedHealthType = .init(opening: initialType)
        case .solid: selectedMealKind = .feedingSolid
        case .feeding, .sleep, .pumping, .unknown: break
        }
    }

    // MARK: - Save success handler

    private func handleSaved() {
        AnalyticsService.shared.trackEvent(AnalyticsEvents.recordSave, parameters: [AnalyticsParams.category: selectedCategory.rawValue])
        activityVM.syncWidgetData()
        // 하나 저장하면 창을 닫는다(PO 2026-12-21). 다른 칸 · 다른 탭에 넣던 것이 남았으면 닫지 않는다 — 닫으면 그것이 사라진다.
        // 칸은 저장할 때 이미 비웠다 — 여기서 또 비우면 그사이 새로 넣은 것이 지워진다.
        switch activityVM.afterSave {
        case .close:
            close()
            // 망이 끊겨 「오프라인 저장됨」이 떠 있으면 덮지 않는다
            if InfoToastCenter.shared.message == nil { InfoToastCenter.shared.show("저장됐어요") }
        case .stay(let left):
            withAnimation {
                savedMessage = "저장됐어요 · \(left)"
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                withAnimation { savedMessage = nil }
            }
        }
    }

    var body: some View {
        // 우선순위: AppContext 기반 4-state 분기.
        // .babyOnly / .both → baby 기록 UI 우선. 임신 기록은 additive.
        // .pregnancyOnly → 임신 전용 기록 뷰.
        // .empty → ContentView가 처리 (이 분기 미도달).
        switch AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy) {
        case .empty:
            EmptyView()
        case .babyOnly:
            babyRecordingContent
        case .pregnancyOnly:
            pregnancyRecordingContent
        case .both:
            babyRecordingContent
        }
    }

    // MARK: - Pregnancy Recording Content

    private var pregnancyRecordingContent: some View {
        NavigationStack {
            List {
                Section {
                    pregnancyMenuButton(
                        title: "태동 기록",
                        subtitle: "태동 세션 시작/기록",
                        icon: "waveform.path.ecg.rectangle",
                        color: AppColors.primaryAccent
                    ) { showKickRecording = true }

                    pregnancyMenuButton(
                        title: "산전 방문 추가",
                        subtitle: "병원 방문 일정 기록",
                        icon: "stethoscope",
                        color: AppColors.indigoColor
                    ) { showPrenatalVisit = true }

                    pregnancyMenuButton(
                        title: "체중 기록",
                        subtitle: "임신 중 체중 변화 추적",
                        icon: "scalemass",
                        color: AppColors.sageColor
                    ) { showWeightEntry = true }

                    pregnancyMenuButton(
                        title: "증상 메모",
                        subtitle: "입덧, 부종 등 증상 기록",
                        icon: "note.text",
                        color: AppColors.warmOrangeColor
                    ) { showSymptomMemo = true }
                }
            }
            .navigationTitle("임신 기록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { isPresented = false }
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showKickRecording) { KickRecordingSheet() }
            .sheet(isPresented: $showPrenatalVisit) { PrenatalVisitFormSheet() }
            .sheet(isPresented: $showWeightEntry) { PregnancyWeightEntrySheet() }
            .sheet(isPresented: $showSymptomMemo) { PregnancySymptomMemoSheet() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }

    @ViewBuilder
    private func pregnancyMenuButton(
        title: String,
        subtitle: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(color.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Pregnancy Additive Section (`.both` 전용)

    /// `.both` 컨텍스트일 때만 임신 기록 섹션을 baby 기록 UI 하단에 추가(additive).
    /// baby 기록 탭을 대체하지 않음.
    @ViewBuilder
    private var pregnancyRecordingSectionIfNeeded: some View {
        switch AppContext.resolve(babies: babyVM.babies, pregnancy: pregnancyVM.activePregnancy) {
        case .both:
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                    .padding(.horizontal)

                Text("임신 기록")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.top, 4)

                VStack(spacing: 2) {
                    pregnancyMenuButton(
                        title: "태동 기록",
                        subtitle: "태동 세션 시작/기록",
                        icon: "waveform.path.ecg.rectangle",
                        color: AppColors.primaryAccent
                    ) { showKickRecording = true }

                    pregnancyMenuButton(
                        title: "산전 방문 추가",
                        subtitle: "병원 방문 일정 기록",
                        icon: "stethoscope",
                        color: AppColors.indigoColor
                    ) { showPrenatalVisit = true }

                    pregnancyMenuButton(
                        title: "체중 기록",
                        subtitle: "임신 중 체중 변화 추적",
                        icon: "scalemass",
                        color: AppColors.sageColor
                    ) { showWeightEntry = true }

                    pregnancyMenuButton(
                        title: "증상 메모",
                        subtitle: "입덧, 부종 등 증상 기록",
                        icon: "note.text",
                        color: AppColors.warmOrangeColor
                    ) { showSymptomMemo = true }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .sheet(isPresented: $showKickRecording) { KickRecordingSheet() }
            .sheet(isPresented: $showPrenatalVisit) { PrenatalVisitFormSheet() }
            .sheet(isPresented: $showWeightEntry) { PregnancyWeightEntrySheet() }
            .sheet(isPresented: $showSymptomMemo) { PregnancySymptomMemoSheet() }

        case .empty, .babyOnly, .pregnancyOnly:
            EmptyView()
        }
    }

    // MARK: - Baby Recording Content (기존 육아 모드)

    private var babyRecordingContent: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // ── 고른 날 (캘린더에서 지난 날로 열었을 때) ──────────────
                if let dayText = activityVM.recordingDayText {
                    Text(dayText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                        .accessibilityIdentifier("recording.day")
                }

                // ── Category tab bar ───────────────────────────────────────
                CategoryTabBar(selected: $selectedCategory, onChange: moveTab)
                    .padding(.horizontal)
                    .padding(.top, 8)

                // ── Sub-type picker (feeding only) ─────────────────────────
                if selectedCategory == .feeding {
                    FeedingSubPicker(selected: $selectedFeedingType)
                        .padding(.horizontal)
                        .padding(.top, 10)
                }

                Color.clear.frame(height: 8)

                // ── Record form ────────────────────────────────────────────
                Group {
                    switch selectedCategory {
                    case .feeding:
                        FeedingRecordView(
                            type: selectedFeedingType,
                            onSaved: { handleSaved() }
                        )
                    case .solid:
                        MealRecordView(kind: $selectedMealKind, onSaved: { _ in handleSaved() })
                    case .sleep:
                        SleepRecordView(onSaved: { handleSaved() })
                    case .diaper:
                        DiaperRecordView(selectedDiaperType: $selectedDiaperType, onSaved: { handleSaved() })
                    case .health:
                        HealthRecordView(selectedHealthType: $selectedHealthType, onSaved: { handleSaved() })
                    case .pumping:
                        EmptyView()   // 유축은 풀폼 미진입(탭바 4-리터럴), exhaustive 컴파일 만족용
                    case .unknown:
                        EmptyView()   // .unknown(forward-compat 센티넬)은 기록 폼 미진입
                    }
                }
                .id(selectedCategory) // re-render on tab switch

                pregnancyRecordingSectionIfNeeded
            }
            .navigationTitle(babyVM.selectedBaby.map { "\($0.name) 기록" } ?? "기록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") {
                        // 도는 타이머는 닫아도 그대로 — 아래 배너에서 이어지고 ■ 로 저장된다(전엔 「지금 저장」이나 「버리기」를 골라야 했다).
                        if activityVM.hasUnsavedInput { isAskingToClose = true } else { close() }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                }
            }
            .overlay(alignment: .bottom) {
                if let msg = savedMessage {
                    Text(msg)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(msg)
                        .allowsHitTesting(false)   // 「저장」을 덮고 있는 동안에도 눌린다
                }
            }
            .animation(.easeInOut, value: savedMessage)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .unsavedInputGuard(isAsking: $isAskingToClose, close: close)
        .onAppear {
            AnalyticsService.shared.trackScreen(AnalyticsScreens.recording)
            activityVM.refreshBaseTime()
            if let initialCategory {
                selectedCategory = initialCategory
            }
            // Live Activity에 아기 이름 전달
            activityVM.currentBabyName = babyVM.selectedBaby?.name ?? "아기"
        }
        .alert("오류", isPresented: Binding(
            get: { activityVM.errorMessage != nil },
            set: { if !$0 { activityVM.errorMessage = nil } }
        )) {
            Button("확인", role: .cancel) { }
        } message: {
            Text(activityVM.errorMessage ?? "")
        }
    }
}
