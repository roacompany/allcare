import Foundation

/// 타이머 상태 및 로직을 전담하는 매니저
/// ActivityViewModel에서 분리된 타이머 관련 코드 (App Group 영속화, Live Activity 연동 포함)
///
/// 판정(켜도 되나 · 창 밖에서 멈추면 저장되나 · 시리와 맞추기)은 `TimerRules` 가 한다 — 여기는 들고 있기만 한다.
@MainActor @Observable
final class ActivityTimerManager {

    // MARK: - Timer State

    var isTimerRunning = false
    var timerStartTime: Date?
    var elapsedTime: TimeInterval = 0
    var activeTimerType: Activity.ActivityType?
    /// 누구의 기록인가 — 켤 때 정해 저장할 때까지 들고 있는다(앱을 다시 켜면 기억하는 곳에서 되찾는다).
    var timerOwner: TimerOwner?
    /// 모유 방향 — 기록 창에서 고른 것(창 밖 저장까지 간다).
    var timerSide: Activity.BreastSide?

    /// Live Activity 연동용 아기 이름 (ActivityViewModel에서 주입)
    var currentBabyName: String = "아기"

    private var timerTask: Task<Void, Never>?

    /// 지금 도는 타이머 한 덩어리 — 판정(`TimerRules`)에 넘기는 모양.
    var running: RunningTimer? {
        guard isTimerRunning, let type = activeTimerType, let start = timerStartTime else { return nil }
        return RunningTimer(type: type, startedAt: start, owner: timerOwner, side: timerSide)
    }

    // MARK: - Timer Persistence
    // 상태는 App Group(`RunningTimerStore`)에 둔다 — 시리(별도 진입점)가 같은 것을 봐야
    // 「잠들었어」와 앱 배너가 갈라지지 않는다.

    // MARK: - Timer Control

    /// 켠다 — 돌던 것이 있는지는 부르는 쪽이 `TimerRules.startDecision` 으로 먼저 묻는다(말없이 덮어쓰지 않는다).
    func startTimer(type: Activity.ActivityType, owner: TimerOwner?, side: Activity.BreastSide? = nil) {
        // .unknown(forward-compat 센티넬)은 타이머 대상 아님 (needsTimer=false) — 진입 차단
        guard type != .unknown else { return }
        let timer = RunningTimer(type: type, startedAt: Date(), owner: owner, side: side)

        // App Group 에 시작 시간 + 타입 + 주인(+방향) 저장 (앱 강제 종료 후 복구용 + 시리 공유)
        RunningTimerStore.start(type: timer.type, at: timer.startedAt, owner: timer.owner, side: timer.side)
        hold(timer)

        // Live Activity 시작 (수유/수면 타이머만)
        if type.category == .feeding || type == .sleep {
            LiveActivityManager.shared.startFeedingTimer(
                babyName: currentBabyName,
                feedingType: type
            )
        }
    }

    /// 타이머를 중지하고 경과 시간을 반환한다.
    /// - Returns: 경과 시간 (초). 호출자(ActivityViewModel)가 form 상태를 업데이트하는 데 사용.
    @discardableResult
    func stopTimer() -> TimeInterval {
        let duration = elapsedTime
        timerTask?.cancel()
        timerTask = nil
        isTimerRunning = false
        timerStartTime = nil
        activeTimerType = nil
        timerOwner = nil
        timerSide = nil
        elapsedTime = 0

        RunningTimerStore.clear()

        // Live Activity 종료
        LiveActivityManager.shared.stopFeedingTimer()

        return duration
    }

    /// 저장하지 못한 타이머를 되살린다 — 멈춘 뒤 저장이 안 됐으면 잰 시간을 버리지 않는다.
    func restore(_ timer: RunningTimer) {
        RunningTimerStore.start(type: timer.type, at: timer.startedAt, owner: timer.owner, side: timer.side)
        hold(timer)
    }

    /// 도는 타이머의 모유 방향을 바꾼다(기록 창에서 방향을 누를 때).
    func updateSide(_ side: Activity.BreastSide) {
        guard isTimerRunning else { return }
        timerSide = side
        RunningTimerStore.updateSide(side)
    }

    /// 앱 시작 시 강제 종료 전에 진행 중이던 타이머 복구
    /// - Returns: 복구된 타이머(주인 포함); 복구되지 않은 경우 nil
    @discardableResult
    func resumeTimerIfNeeded() -> RunningTimer? {
        RunningTimerStore.migrateFromStandardDefaultsIfNeeded()

        guard let stored = RunningTimerStore.current() else {
            // 복구할 타이머 없음 — 시스템에 leftover Live Activity가 있으면 정리
            LiveActivityManager.shared.reconcileWithRunningTimer(isTimerRunning: false)
            return nil
        }

        // 24시간 이상 지난 타이머는 복구하지 않음 (비정상 상태)
        guard Date().timeIntervalSince(stored.startedAt) < AppConstants.secondsPerDay else {
            RunningTimerStore.clear()
            LiveActivityManager.shared.reconcileWithRunningTimer(isTimerRunning: false)
            return nil
        }

        hold(stored)

        // 진행 중인 타이머 — 시스템의 Live Activity와 재연결
        LiveActivityManager.shared.reconcileWithRunningTimer(isTimerRunning: true)
        return stored
    }

    /// 앱이 화면에 다시 올 때 — 그 사이 시리가 켰거나(「잠들었어」) 끄고 저장했을 수 있다. 기억하는 곳이 정본.
    /// - Returns: 새로 띄운 타이머(띄운 경우만)
    @discardableResult
    func syncWithStore() -> RunningTimer? {
        switch TimerRules.sync(memory: running, store: RunningTimerStore.current()) {
        case .keep:
            return nil
        case .adopt:
            return resumeTimerIfNeeded()   // 앱을 다시 켤 때와 같은 길(24시간 넘은 것은 거기서 거른다)
        case .drop:
            stopTimer()                    // 시리가 이미 저장했다 — 들고 있던 것만 내려놓는다(또 저장하지 않는다)
            return nil
        }
    }

    // MARK: - Private

    /// 들고 있기 시작한다 — 켤 때 · 되찾을 때 · 되살릴 때 같은 길.
    private func hold(_ timer: RunningTimer) {
        isTimerRunning = true
        timerStartTime = timer.startedAt
        activeTimerType = timer.type
        timerOwner = timer.owner
        timerSide = timer.side
        elapsedTime = max(0, Date().timeIntervalSince(timer.startedAt))

        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                guard let self, let start = self.timerStartTime else { break }
                self.elapsedTime = Date().timeIntervalSince(start)
            }
        }
    }
}
