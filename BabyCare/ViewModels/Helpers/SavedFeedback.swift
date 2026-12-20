import SwiftUI

/// 홈 위쪽의 「○○ 저장됨 · 되돌리기」 안내 — 방금 저장한 **그 기록**을 들고 있다가 3초 뒤 사라진다.
/// 새로 저장하면 그때부터 다시 3초다.
/// 🩸 점검표 151: 지우는 일이 저장마다 따로 돌아 앞 저장의 3초가 둘째 안내까지 지웠고, 되돌릴 기록은 목록의 첫 줄로
///    집어 그사이 앞에 온 다른 기록을 지울 수 있었다.
@MainActor
@Observable
final class SavedFeedback {
    private(set) var saved: Activity?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ activity: Activity, for duration: Duration = .seconds(3)) {
        hiding?.cancel()
        withAnimation(.spring(duration: 0.3)) { saved = activity }
        hiding = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hiding?.cancel()
        withAnimation { saved = nil }
    }
}
