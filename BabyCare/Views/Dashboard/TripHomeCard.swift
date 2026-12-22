import SwiftUI

/// 홈 여행 줄 — 다가오는(진행 중인) 여행 하나. 누르면 그 여행으로 여행 공간을 연다(설계 2026-11-05 §1).
/// 디자인 개선 2판(PO 2026-12-22 확정): 유축 재고 줄과 한 판에 놓는 줄이다 — 판은 홈이 깐다.
struct TripHomeCard: View {
    let trip: Trip
    /// 그 여행의 아이 이름(263) — 아이가 둘이면 어느 아이 여행인지.
    var childName: String?
    private let calendar = Calendar.current

    var body: some View {
        Button {
            TravelSpaceRouter.shared.open(tripId: trip.id)
        } label: {
            BoardRowShell(showsChevron: true) {
                BoardDisc.accent("airplane")
            } content: {
                BoardTitle("여행 준비 · \(trip.city)")
                BoardSubtitle(TripHeaderText.cardLine(trip, childName: childName, today: Date(), calendar: calendar))
                    .monospacedDigit()
                BoardSubtitle("할 일·마감·하루 일정 보기", color: DS2.Color.accent)
            }
        }
        .buttonStyle(.plain)
    }
}
