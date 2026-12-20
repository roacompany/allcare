import SwiftUI

// MARK: - CategoryTabBar (라이브 v2.8.6 폼 복원)

struct CategoryTabBar: View {
    @Binding var selected: Activity.ActivityCategory
    /// 탭을 옮겼다 — (떠난 탭, 새 탭). 새 탭의 폼이 뜨기 전에 부른다.
    var onChange: ((Activity.ActivityCategory, Activity.ActivityCategory) -> Void)? = nil

    // 유축(.pumping)은 빠른기록 그리드 미니시트 전용 — 풀폼 탭바엔 미노출.
    static let tabs: [Activity.ActivityCategory] = [.feeding, .sleep, .diaper, .health]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.tabs, id: \.self) { category in
                Button {
                    guard selected != category else { return }
                    let old = selected
                    withAnimation(.spring(duration: 0.3)) {
                        selected = category
                    }
                    onChange?(old, category)
                } label: {
                    // 색은 '선택된 것'만 낸다 — 미선택은 중립 + 카테고리색 아이콘 (기록 UX 재작업 2026-08-20).
                    // 선택 색은 Activity 단일 소스(emphasisColor) — 폼별 색 하드코딩 금지.
                    let isSelected = selected == category
                    let emphasis = Color(category.emphasisColor)
                    VStack(spacing: 5) {
                        Image(systemName: categoryIcon(category))
                            .font(.system(size: 20))
                            .foregroundStyle(isSelected ? Color.white : emphasis)
                            .accessibilityHidden(true)
                        Text(category.displayName)
                            .font(.caption.bold())
                            .foregroundStyle(isSelected ? Color.white : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(isSelected ? emphasis : Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(category.displayName)
                .accessibilityAddTraits(selected == category ? [.isSelected] : [])
            }
        }
    }

    func categoryIcon(_ cat: Activity.ActivityCategory) -> String {
        switch cat {
        case .feeding: "fork.knife"
        case .sleep:   "moon.zzz.fill"
        case .diaper:  "humidity.fill"
        case .health:  "heart.fill"
        case .pumping: "drop.fill"
        case .unknown: "questionmark.circle"
        }
    }
}

// MARK: - FeedingSubPicker (라이브 v2.8.6 폼 복원 · feedingPumping="유축" 유지)

struct FeedingSubPicker: View {
    @Environment(ActivityViewModel.self) var activityVM
    @Binding var selected: Activity.ActivityType

    let feedingTypes: [(Activity.ActivityType, String, String)] = [
        (.feedingBreast, "모유",    "figure.and.child.holdinghands"),
        (.feedingBottle, "분유",    "waterbottle.fill"),
        (.feedingSolid,  "이유식",  "fork.knife"),
        (.feedingSnack,  "간식",    "carrot.fill"),
        (.feedingPumping, "유축",    "drop.fill"),
    ]

    // 칩 색 = Activity 단일 소스(emphasisColor) — 모유/분유=수유 계열, 이유식/간식=민트 계열, 유축=보라(생산).

    var body: some View {
        // 평소엔 한 줄 5칸, 큰 Dynamic Type에서 잘리면 3+2 두 줄로 reflow (a11y)
        ViewThatFits(in: .horizontal) {
            chipRow(feedingTypes)
            VStack(spacing: 8) {
                chipRow(Array(feedingTypes.prefix(3)))
                chipRow(Array(feedingTypes.suffix(from: 3)))
            }
        }
    }

    @ViewBuilder
    private func chipRow(_ types: [(Activity.ActivityType, String, String)]) -> some View {
        HStack(spacing: 8) {
            ForEach(types, id: \.0) { (type, label, icon) in
                chip(type: type, label: label, icon: icon)
            }
        }
    }

    @ViewBuilder
    private func chip(type: Activity.ActivityType, label: String, icon: String) -> some View {
        let isSelected = selected == type
        let emphasis = Color(type.emphasisColor)
        Button {
            guard selected != type else { return }
            // 칸을 옮겨도 도는 타이머는 그대로 — 그 기록 칸으로 돌아오면 이어서 보인다(전엔 잰 시간을 버렸다 · 2026-11-16)
            withAnimation(.spring(duration: 0.25)) { selected = type }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(isSelected ? Color.white : emphasis)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isSelected ? emphasis : Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected == type ? [.isSelected] : [])
    }
}

// MARK: - Shared helper views used across record forms

/// Multi-line note text editor with a consistent style.
struct NoteField: View {
    @Binding var note: String
    var accentColor: Color = .pink

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("메모 (선택)", systemImage: "note.text")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.systemGray6))

                if note.isEmpty {
                    Text("추가 내용을 입력하세요")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(12)
                }

                TextEditor(text: $note)
                    .font(.body)
                    .frame(minHeight: 72, maxHeight: 120)
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(.clear)
            }
            .frame(minHeight: 72)
        }
    }
}

/// Primary save button shared across record forms.
struct SaveButton: View {
    let isSaving: Bool
    var isEnabled: Bool = true
    var title: String = "저장"
    var icon: String = "checkmark.circle.fill"
    var color: Color = .pink
    let action: () -> Void

    private var effectiveColor: Color {
        isEnabled ? color : Color(.systemGray3)
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        } label: {
            HStack(spacing: 10) {
                if isSaving {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: icon)
                        .font(.title3)
                    Text(title)
                        .font(.headline)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(effectiveColor)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: effectiveColor.opacity(0.35), radius: 8, y: 4)
        }
        .disabled(isSaving || !isEnabled)
    }
}

extension View {
    /// 비슷한 시간에 같은 기록이 있을 때 저장하기 전에 묻는다 — 기록 화면들이 함께 쓴다.
    /// 「저장」이면 `onSave`(같은 저장을 묻지 않고 다시), 「취소」면 넣은 것과 타이머가 그대로 남는다.
    func duplicateQuestion<Saved>(flow: Binding<RecordSaveFlow<Saved>>, onSave: @escaping () -> Void) -> some View {
        confirmationDialog(
            "중복 기록",
            isPresented: Binding(
                get: { flow.wrappedValue.isAskingDuplicate },
                set: { if !$0 { flow.wrappedValue.dismissDuplicateQuestion() } }
            ),
            titleVisibility: .visible
        ) {
            Button("저장", action: onSave)
            Button("취소", role: .cancel) {}
        } message: {
            Text("비슷한 시간에 같은 기록이 있습니다. 저장할까요?")
        }
    }
}

/// 폼 하단 고정 저장 바 — 저장 버튼이 스크롤 맨 아래에 묻히지 않게 `safeAreaInset(edge: .bottom)`으로 상주.
/// (기록 UX 재작업 2026-08-20 — 모든 기록 폼 공용)
struct SaveBar: View {
    let isSaving: Bool
    var isEnabled: Bool = true
    var title: String = "저장"
    var icon: String = "checkmark.circle.fill"
    var color: Color = .pink
    let action: () -> Void

    var body: some View {
        SaveButton(isSaving: isSaving, isEnabled: isEnabled, title: title, icon: icon, color: color, action: action)
            .padding(.horizontal)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .background(.thinMaterial)
            .overlay(alignment: .top) { Divider() }
    }
}

/// 잠을 적는 창의 저장 막대 — 잔 시간이 없으면 「저장」 대신 「깬 시각을 넣어 주세요」가 나오고, 누르면 시각 칸을 펴서 보여 준다.
/// 기록하기와 홈의 빠른 기록이 같이 쓴다(점검표 168).
private struct SleepSaveBar: ViewModifier {
    let isSaving: Bool
    var isEnabled: Bool = true
    /// 빠진 시각을 달라는 말(`ActivityViewModel.missingSleepTime`) — 다 있으면 nil.
    let missingTime: String?
    @Binding var isTimeExpanded: Bool
    let color: Color
    let save: () -> Void

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.safeAreaInset(edge: .bottom) {
                if let missingTime {
                    SaveBar(isSaving: isSaving, title: missingTime, icon: "clock.fill", color: color) {
                        withAnimation(.spring(duration: 0.3)) {
                            isTimeExpanded = true
                            proxy.scrollTo(TimeAdjustmentSection.scrollID, anchor: .top)
                        }
                    }
                } else {
                    SaveBar(isSaving: isSaving, isEnabled: isEnabled, color: color, action: save)
                }
            }
        }
    }
}

extension View {
    func sleepSaveBar(isSaving: Bool, isEnabled: Bool = true, missingTime: String?, isTimeExpanded: Binding<Bool>,
                      color: Color, save: @escaping () -> Void) -> some View {
        modifier(SleepSaveBar(isSaving: isSaving, isEnabled: isEnabled, missingTime: missingTime,
                              isTimeExpanded: isTimeExpanded, color: color, save: save))
    }
}

/// 넣은 것이 있으면 묻고 닫는다 — 쓸어 내려도 닫히지 않고, 「닫기」가 묻는다.
/// 떠 있는 동안 뒤 화면의 알림 창은 기다린다 — 뒤에서 알림 창이 뜨면 이 창이 닫히고 넣던 것이 묻지도 않고 사라진다.
/// 기록하기와 홈의 빠른 기록이 같이 쓴다(점검표 167).
private struct UnsavedInputGuard: ViewModifier {
    @Environment(ActivityViewModel.self) private var activityVM
    @State private var window = UUID()
    @Binding var isAsking: Bool
    let close: () -> Void

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(activityVM.hasUnsavedInput)
            .onAppear { activityVM.openWindows.insert(window) }
            .onDisappear { activityVM.openWindows.remove(window) }
            .confirmationDialog("저장하지 않고 닫을까요?", isPresented: $isAsking, titleVisibility: .visible) {
                Button("닫기", role: .destructive, action: close)
                Button("취소", role: .cancel) {}
            } message: {
                Text(activityVM.unsavedInputText)
            }
    }
}

extension View {
    func unsavedInputGuard(isAsking: Binding<Bool>, close: @escaping () -> Void) -> some View {
        modifier(UnsavedInputGuard(isAsking: isAsking, close: close))
    }

    /// 「다음 투약 알림」을 켤지 생애 한 번 묻는다 — 앱 뿌리와 기록하기의 투약 칸에 달고, 위에 떠 있는 쪽이 묻는다.
    func medicationQuestion(_ activityVM: ActivityViewModel, babyName: String?, isOnTop: Bool) -> some View {
        alert("다음 투약 알림", isPresented: Binding(
            get: { activityVM.medicationPromptPending && isOnTop },
            set: { if !$0 { activityVM.dismissMedicationPrompt() } }
        )) {
            Button("알림 켜기") { activityVM.enableMedicationReminder(babyName: babyName ?? "아기") }
            Button("나중에", role: .cancel) {}
        } message: {
            Text("다음 투약 시간에 알림을 받을까요? 설정 > 알림에서 언제든 바꿀 수 있어요.")
        }
    }
}
