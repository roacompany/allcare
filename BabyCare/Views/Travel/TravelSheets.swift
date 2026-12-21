import SwiftUI

/// 여행 칸 줄에서 여는 창 · 묻는 창 — 목록(TravelList)에 한 번 달고, 줄은 이 값만 바꾼다.
/// 줄에 달면 그 줄이 화면에 그려질 때까지 창이 안 뜬다(List 는 보이는 줄만 만든다).
/// 🩸 2026-12-22 「할 일 직접 적기」를 눌러도 아무것도 안 뜨다가, 목록을 내려 창을 단 줄이 그려지자 저절로 떴다.
struct TravelSheets {
    /// 규칙 카드(할 일 · 준비 규칙 · 일정 줄 · 이유식 칩) — 아이 맞춤 한 줄은 그 규칙의 할 일에서 읽는다.
    var ruleCard: TripRuleCard?
    var customTask: TripCustomTaskSheet.Target?
    var insurance = false
    var guide: AirportGuide?
    var deleteBooking: TripBooking?
    var deleteMove: TripMove?
    var deletePlan: TripPlan?
}

private struct TravelSheetsModifier: ViewModifier {
    let vm: TripDetailViewModel
    @Binding var state: TravelSheets

    func body(content: Content) -> some View {
        content
            .sheet(item: $state.ruleCard) { card in
                TripRuleCardSheet(card: card, childNote: vm.tasks.first { $0.key == card.key }?.childNote)
            }
            .sheet(item: $state.customTask) { target in
                TripCustomTaskSheet(target: target, vm: vm)
            }
            .sheet(isPresented: $state.insurance) {
                TripInsuranceContactSheet(contact: vm.trip.insuranceContact) { text in
                    Task { await vm.setInsuranceContact(text) }
                }
            }
            .sheet(item: $state.guide) { guide in
                AirportFacilitySheet(guide: guide)
            }
            .confirmationDialog("이 예약을 삭제할까요?", isPresented: asking(\.deleteBooking), titleVisibility: .visible,
                                presenting: state.deleteBooking) { b in
                Button("삭제", role: .destructive) { Task { await vm.removeBooking(id: b.id) } }
                Button("취소", role: .cancel) {}
            } message: { b in
                Text(TripDeleteText.booking(b, calendar: vm.calendar))
            }
            .confirmationDialog("이 일정을 삭제할까요?", isPresented: asking(\.deleteMove), titleVisibility: .visible,
                                presenting: state.deleteMove) { m in
                Button("삭제", role: .destructive) { Task { await vm.removeMove(id: m.id) } }
                Button("취소", role: .cancel) {}
            } message: { m in
                Text(TripDeleteText.move(m, calendar: vm.calendar))
            }
            .confirmationDialog("이 일정을 삭제할까요?", isPresented: asking(\.deletePlan), titleVisibility: .visible,
                                presenting: state.deletePlan) { p in
                Button("삭제", role: .destructive) { Task { await vm.removePlan(id: p.id) } }
                Button("취소", role: .cancel) {}
            } message: { p in
                Text(TripDeleteText.plan(p, calendar: vm.calendar))
            }
    }

    private func asking<T>(_ key: WritableKeyPath<TravelSheets, T?>) -> Binding<Bool> {
        Binding(get: { state[keyPath: key] != nil }, set: { if !$0 { state[keyPath: key] = nil } })
    }
}

extension View {
    /// 여행 칸 줄이 여는 창 — 목록에 단다(TravelSheets).
    func travelSheets(vm: TripDetailViewModel, state: Binding<TravelSheets>) -> some View {
        modifier(TravelSheetsModifier(vm: vm, state: state))
    }
}
