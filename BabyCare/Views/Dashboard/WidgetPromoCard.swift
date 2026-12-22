import SwiftUI

/// 위젯 설치 유도 카드 (UX Clean Sweep C2).
/// 노출 조건은 WidgetPromoPolicy가 판정. 닫기는 영구 해제(@AppStorage — 기기 UI 상태, 사용자 데이터 아님).
struct WidgetPromoCard: View {
    let onDismiss: () -> Void

    var body: some View {
        BoardRowShell {
            BoardDisc.accent("square.grid.2x2")
        } content: {
            BoardTitle("위젯으로 더 빠르게")
            BoardSubtitle("홈 화면 위젯을 추가하면 앱을 열지 않아도 다음 수유 시간과 오늘 요약을 바로 볼 수 있어요.")
            BoardSubtitle("홈 화면을 길게 누르고 + 버튼 → 베이비케어를 검색해 보세요.")
        } trailing: {
            Color.clear.frame(width: 24, height: 1)   // ✕ 자리
        }
        .boardCard()
        .overlay(alignment: .topTrailing) {
            PromoDismissButton(label: "위젯 안내 닫기", action: onDismiss)
        }
        .onAppear {
            AnalyticsService.shared.trackEvent(AnalyticsEvents.widgetPromoShown)
        }
    }
}
