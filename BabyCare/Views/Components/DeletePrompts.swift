import SwiftUI

extension View {
    /// 줄을 밀면 나오는 「삭제」 — 끝까지 밀어도 지우지 않고 묻기만 한다.
    func swipeToDelete(_ ask: @escaping () -> Void) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // role: .destructive 는 묻기도 전에 줄을 먼저 치운다 — 색만 빨강으로
            Button(action: ask) { Label("삭제", systemImage: "trash") }
                .tint(.red)
        }
    }

    /// 지우기 전에 무엇을 지우는지 보이고 한 번 묻는다 — 여기서 「삭제」를 눌러야 지워진다.
    /// - Parameter text: 묻는 글(`DeleteQuestion`).
    func deleteQuestion<Item>(
        _ item: Binding<Item?>, text: (Item) -> String, onDelete: @escaping (Item) -> Void
    ) -> some View {
        confirmationDialog(
            item.wrappedValue.map(text) ?? "",
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: item.wrappedValue
        ) { asked in
            Button("삭제", role: .destructive) { onDelete(asked) }
            Button("취소", role: .cancel) {}
        }
    }

    /// 불러오거나 지우거나 고친 것이 안 됐다 — 그 자리에서 까닭을 보인다.
    /// 서버 답은 늦게 올 수 있다. 그사이 기록 창을 열었으면 그 창이 닫힌 뒤에 뜬다(기록 창 안에서는 쓰지 않는다).
    func failureAlert(_ reason: Binding<String?>) -> some View {
        modifier(FailureAlert(reason: reason))
    }
}

private struct FailureAlert: ViewModifier {
    @Environment(ActivityViewModel.self) private var activityVM: ActivityViewModel?
    @Binding var reason: String?

    func body(content: Content) -> some View {
        let isBehindWindow = activityVM?.isRecordingWindowOpen == true
        content.alert("오류", isPresented: Binding(
            get: { reason != nil && !isBehindWindow },
            set: { if !$0 { reason = nil } }
        )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(reason ?? "")
        }
    }
}
