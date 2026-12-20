import Foundation

/// 기록을 저장한 뒤의 배지 — 세고, 새로 받은 것이 있으면 축하 창에 넘긴다. 기록 · 성장 · 루틴이 같이 쓴다.
@MainActor
struct BadgeAwarder {
    /// 쓸 때 만든다 — 뷰모델을 만드는 것만으로 서버에 붙지 않게(단위 시험).
    var makeEvaluator: @MainActor () -> BadgeEvaluator = { BadgeEvaluator() }
    var celebrate: @MainActor ([Badge]) -> Void = { AppState.shared.badgePresenter.enqueue($0) }

    /// **기다리지 않고** 바로 돌아온다 — 세는 일은 서버 답을 기다리는 쓰기라 망이 약하면 끝나지 않는다.
    /// 축하는 다 센 뒤에 뜬다.
    /// 🩸 점검표 87 · 210: 이걸 다 기다린 뒤 저장을 끝내, 기록은 남았는데 「저장」이 계속 돌고 창이 안 닫혔다.
    func award(_ event: BadgeEvaluator.Event, userId: String,
               then followUp: @escaping @MainActor () async -> Void = {}) {
        Task { @MainActor in
            celebrate(await makeEvaluator().evaluate(event: event, userId: userId))
            await followUp()
        }
    }
}
