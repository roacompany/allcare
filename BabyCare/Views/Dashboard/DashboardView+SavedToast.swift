import SwiftUI

extension DashboardView {
    /// 「○○ 저장됨 · 되돌리기 · 이어서 기록」 — 방금 저장한 그 기록을 가리킨다(`SavedFeedback`).
    @ViewBuilder
    var savedToast: some View {
        if let saved = savedFeedback.saved {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.white)
                // displayLabel — 모유(병) 저장이 '분유 저장됨'으로 보이던 표기 통일 (2026-08-20 용어 한 벌)
                Text("\(saved.displayLabel) 저장됨")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)

                toastDivider
                // 되돌리기 — 연속 기록의 안전망(방금 저장분 삭제). 수정은 타임라인 항목 탭으로(토스트 오버플로 방지).
                Button("되돌리기") { undo(saved) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                // B4: 이어서 기록 제안 — 핵심 루프(수유→기저귀→수면) + 유축→모유(병) 문 잇기 (B안 2026-08-20)
                if let next = NextRecordSuggestionPolicy.suggestion(after: saved.type) {
                    toastDivider
                    Button {
                        AnalyticsService.shared.trackEvent(
                            AnalyticsEvents.nextRecordSuggestionTapped,
                            parameters: [AnalyticsParams.category: next.type.rawValue]
                        )
                        savedFeedback.hide()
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
                    .fill(Color(saved.type.color))
                    .shadow(color: Color(saved.type.color).opacity(0.4), radius: 8, y: 4)
            )
            .transition(.move(edge: .top).combined(with: .opacity))
            .padding(.top, 8)
        }
    }

    private var toastDivider: some View {
        Divider()
            .frame(height: 16)
            .overlay(.white.opacity(0.5))
    }

    private func undo(_ saved: Activity) {
        savedFeedback.hide()
        delete(saved)
    }
}

extension View {
    /// 1분 안에 같은 칸을 또 눌렀다 — 적기 전에 묻는다(`QuickSaveRule.ask`).
    func repeatQuestion(_ type: Binding<Activity.ActivityType?>, onSave: @escaping (Activity.ActivityType) -> Void) -> some View {
        confirmationDialog(
            "한 번 더 적을까요?",
            isPresented: Binding(get: { type.wrappedValue != nil }, set: { if !$0 { type.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: type.wrappedValue
        ) { asked in
            Button("한 번 더") { onSave(asked) }
            Button("취소", role: .cancel) {}
        } message: { asked in
            Text("방금 적은 \(asked.displayName) 기록이 있습니다.")
        }
    }
}
