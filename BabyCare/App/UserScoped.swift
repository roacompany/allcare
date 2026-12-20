import Foundation

/// 로그인한 사람의 자료를 들고 있는 것 — 로그아웃하면 스스로 비운다.
///
/// 🩸 점검표 73: 비울 것을 `AppState` 에 손으로 적어, 뒤에 생긴 알레르기 · 이유식 · 홈 카드 · 쓰던 일기가 빠진 채 다음 사람에게 보였다.
/// `AppState` 에 더하는 것은 모두 이것을 따르고 `userScoped` 에 든다(`testEveryViewModelIsUserScoped` 가 잰다).
/// 새 칸을 더하면 같은 파일의 `reset()` 에도 더한다.
@MainActor
protocol UserScoped: AnyObject {
    func reset()
}
