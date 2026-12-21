import SwiftUI

// MARK: - HealthRecordView
// Handles temperature input, medication input, and bath timer in one view
// with a segmented-style type picker.

struct HealthRecordView: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM
    @Environment(ProductViewModel.self) private var productVM

    /// 고른 칸 — 기록 창이 들고 있다(탭을 옮겼다 와도 넣던 칸이 그대로).
    @Binding var selectedHealthType: HealthType
    var onSaved: (() -> Void)? = nil

    @State private var saveFlow = RecordSaveFlow<Void>()

    // MARK: - Health sub-types
    enum HealthType: String, CaseIterable, Identifiable {
        case temperature = "체온"
        case medication  = "투약"
        case bath        = "목욕"
        var id: String { rawValue }

        /// 처음 열 칸 — 도는 목욕 타이머를 배너에서 열면 목욕, 그 밖에는 체온.
        init(opening type: Activity.ActivityType?) {
            self = Self.allCases.first { $0.activityType == type } ?? .temperature
        }

        var icon: String {
            switch self {
            case .temperature: "thermometer.medium"
            case .medication:  "pills.fill"
            case .bath:        "bathtub.fill"
            }
        }

        var activityType: Activity.ActivityType {
            switch self {
            case .temperature: .temperature
            case .medication:  .medication
            case .bath:        .bath
            }
        }

        // 액센트 = Activity 단일 소스(emphasisColor) — 폼 자체 색(코랄/소프트퍼플/스카이) 하드코딩 제거 (2026-08-20 재작업).
        var accentColor: Color {
            Color(activityType.emphasisColor)
        }
    }

    private var accent: Color { selectedHealthType.accentColor }

    var body: some View {
        @Bindable var vm = activityVM

        ScrollView {
            VStack(spacing: 20) {

                // ── Sub-type picker ────────────────────────────────────────
                HStack(spacing: 0) {
                    ForEach(HealthType.allCases) { hType in
                        Button {
                            // 칸을 옮겨도 도는 타이머는 그대로(목욕 타이머가 체온 칸으로 옮기면 꺼지던 길 · 2026-11-16)
                            withAnimation(.spring(duration: 0.3)) {
                                selectedHealthType = hType
                            }
                        } label: {
                            // 색은 '선택된 것'만 — 미선택은 중립 + 타입색 아이콘 (탭바와 동일 규칙, 2026-08-20 재작업)
                            let isSelected = selectedHealthType == hType
                            VStack(spacing: 4) {
                                Image(systemName: hType.icon)
                                    .font(.body)
                                    .foregroundStyle(isSelected ? Color.white : hType.accentColor)
                                Text(hType.rawValue)
                                    .font(.caption.bold())
                                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(isSelected ? hType.accentColor : Color(.systemGray6))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 0))

                        if hType != HealthType.allCases.last {
                            Divider()
                                .frame(height: 48)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(accent.opacity(0.2), lineWidth: 1.5)
                )
                .padding(.horizontal)
                .animation(.spring(duration: 0.3), value: selectedHealthType)

                // ── Time adjustment ───────────────────────────────────────
                TimeAdjustmentSection(
                    accentColor: accent,
                    showEndTime: selectedHealthType == .bath,
                    recordType: selectedHealthType.activityType
                )

                // ── Content area ───────────────────────────────────────────
                Group {
                    switch selectedHealthType {
                    case .temperature:
                        TemperatureSection(accentColor: accent)
                    case .medication:
                        MedicationSection(accentColor: accent)
                    case .bath:
                        BathSection(accentColor: accent)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))

                // ── Note ───────────────────────────────────────────────────
                NoteField(note: $vm.note, accentColor: accent)
                    .padding(.horizontal)
                    .padding(.bottom, 12)
            }
            .padding(.top, 8)
        }
        .safeAreaInset(edge: .bottom) {
            SaveBar(isSaving: saveFlow.isSaving, color: accent, action: { save() })
        }
        .duplicateQuestion(flow: $saveFlow, onSave: { save(confirmedDuplicate: true) })
        .productPicker(flow: $saveFlow, onSelect: { selected in
            Task {
                guard let userId = authVM.currentUserId else { return }
                await productVM.deductFromProduct(selected, userId: userId)
            }
        }, onFinished: { onSaved?() })
        // 저장이 다 끝난 뒤에 묻는다 — 용품 고르기 창 뒤에서 물으면 그 창이 닫혀 재고가 줄지 않는다.
        // 창이 남을 때만 여기서 묻는다(넣던 것이 남았다 · `afterSave`) — 닫힐 창에서 물으면 닫히며 물음이 사라진다. 닫히면 앱 뿌리가 묻는다.
        .medicationQuestion(activityVM, babyName: babyVM.selectedBaby?.name,
                            isOnTop: !saveFlow.isSaving && activityVM.afterSave != .close)
    }

    // MARK: - Actions

    private func save(confirmedDuplicate: Bool = false) {
        guard let currentUserId = authVM.currentUserId,
              let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        saveFlow.begin()
        Task {
            switch await activityVM.saveActivity(
                userId: dataUserId,
                currentUserId: currentUserId,
                babyId: baby.id,
                type: selectedHealthType.activityType,
                confirmedDuplicate: confirmedDuplicate
            ) {
            case .needsConfirm:
                saveFlow.askDuplicate()
            case .blocked:
                saveFlow.failed()
            case .saved(let saved):
                let candidates = await productVM.deductStockForActivity(saved.type, userId: currentUserId)
                if saveFlow.saved((), candidates: candidates) != nil { onSaved?() }
            }
        }
    }
}
