import SwiftUI

/// 파트너 초대 유도 카드 (UX Clean Sweep C3).
/// 노출 조건은 PartnerInvitePromoPolicy가 판정. 탭 → 가족 공유(초대) 화면 push.
/// ✕는 카드 링크 밖(위에 얹은 44×44)에 둔다 — 빗나가도 가족 공유가 열리지 않게(162).
struct PartnerInvitePromoCard: View {
    let onDismiss: () -> Void

    var body: some View {
        NavigationLink {
            FamilySharingView()
        } label: {
            BoardRowShell {
                BoardDisc.accent("person.2")
            } content: {
                BoardTitle("함께 기록해요")
                BoardSubtitle("가족을 초대하면 기록을 함께 보고 남길 수 있어요. 교대할 때 놓치는 순간이 없어져요.")
                BoardSubtitle("탭해서 초대 코드 만들기", color: DS2.Color.accent)
            } trailing: {
                Color.clear.frame(width: 24, height: 1)   // ✕ 자리
            }
            .boardCard()
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            AnalyticsService.shared.trackEvent(AnalyticsEvents.partnerInvitePromoTapped)
        })
        .overlay(alignment: .topTrailing) {
            PromoDismissButton(label: "초대 안내 닫기", action: onDismiss)
        }
        .onAppear {
            AnalyticsService.shared.trackEvent(AnalyticsEvents.partnerInvitePromoShown)
        }
    }
}

/// 안내 카드의 ✕ — 둘레 44×44 가 다 눌린다(162).
struct PromoDismissButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppColors.ink2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
