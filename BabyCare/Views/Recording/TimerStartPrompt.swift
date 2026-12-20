import SwiftUI

// MARK: - TimerStartPrompt
// 다른 타이머가 도는 중에 「시작」을 눌렀을 때 묻는 말 — 돌던 기록을 말없이 덮어쓰지 않는다(`TimerRules.StartDecision`).
// 🩸 2026-11-16 점검: 잠 타이머가 도는 중에 다른 「시작」이나 홈 「모유」를 누르면 묻지 않고 덮어써 그 잠이 사라졌다.
// 기록 창의 타이머(TimerView)와 홈 「모유」 단추가 같이 쓴다 — 묻는 말이 두 벌이 되지 않게.

struct TimerStartPrompt: Identifiable, Equatable {
    enum Kind: Equatable {
        /// 돌던 것을 저장하고 새것을 켤지 묻는다.
        case saveFirst
        /// 돌던 것이 창에서 더 넣어야 저장된다 — 먼저 끝내 달라고만 한다.
        case finishFirst
    }

    let id = UUID()
    let kind: Kind
    let running: RunningTimer
    let newType: Activity.ActivityType
    let owner: TimerOwner
    /// 새로 켜는 모유의 방향(기록 창에서 고른 것) — 홈 「모유」 단추는 nil.
    let newSide: Activity.BreastSide?
    /// 돌던 타이머가 **다른 아기** 것일 때만 그 아기 이름(쌍둥이) — 같은 아기면 nil.
    let runningBabyName: String?

    /// 판정이 물어야 하는 것일 때만 만든다(`.start` · `.alreadyRunning` 은 묻지 않는다).
    init?(decision: TimerRules.StartDecision, newType: Activity.ActivityType, owner: TimerOwner,
          newSide: Activity.BreastSide? = nil, babies: [Baby]) {
        let running: RunningTimer
        switch decision {
        case .start, .alreadyRunning:
            return nil
        case .saveRunningFirst(let timer):
            kind = .saveFirst
            running = timer
        case .finishRunningFirst(let timer):
            kind = .finishFirst
            running = timer
        }
        self.running = running
        self.newType = newType
        self.owner = owner
        self.newSide = newSide
        if let runningBaby = running.owner?.babyId, runningBaby != owner.babyId {
            runningBabyName = babies.first { $0.id == runningBaby }?.name
        } else {
            runningBabyName = nil
        }
    }

    private var runningName: String { running.type.displayName }

    var title: String {
        if let runningBabyName { return "\(runningBabyName)의 \(runningName) 타이머가 돌고 있어요" }
        return "\(runningName) 타이머가 돌고 있어요"
    }

    func message(now: Date = Date()) -> String {
        switch kind {
        case .saveFirst:
            return "\(Self.elapsedPhrase(now.timeIntervalSince(running.startedAt))) \(runningName)\(KoreanParticle.object(after: runningName)) "
                + "저장하고 \(newType.displayName)\(KoreanParticle.object(after: newType.displayName)) 시작할까요?"
        case .finishFirst:
            if running.type == .feedingBottle {
                return "\(runningName)는 양을 넣어야 저장돼요. \(runningName) 기록에서 양을 넣어 먼저 저장해 주세요."
            }
            // 남는 까닭은 둘 — 하루를 넘겼거나, 시작을 방금으로 고쳐 잰 것이 1분이 안 됐다
            let isTooLong = now.timeIntervalSince(running.startedAt) > AppConstants.secondsPerDay
            return "\(isTooLong ? "24시간이 넘어" : "1분이 안 돼") 그대로는 저장되지 않아요. "
                + "\(runningName) 기록에서 시간을 고쳐 먼저 저장해 주세요."
        }
    }

    var confirmLabel: String { "\(runningName) 저장하고 \(newType.displayName) 시작" }

    /// "40분 잰" · "1시간 5분 잰" · "방금 켠"
    static func elapsedPhrase(_ elapsed: TimeInterval) -> String {
        let minutes = Int(max(0, elapsed) / 60)
        guard minutes > 0 else { return "방금 켠" }
        return "\(SiriSleepPlanner.spoken(elapsed)) 잰"
    }

    static func == (lhs: TimerStartPrompt, rhs: TimerStartPrompt) -> Bool { lhs.id == rhs.id }
}

extension View {
    /// `prompt` 가 차면 묻는다. 「저장하고 시작」이 새 타이머를 켜면 `onStarted` 를 부른다.
    func timerStartPrompt(_ prompt: Binding<TimerStartPrompt?>, onStarted: @escaping () -> Void = {}) -> some View {
        modifier(TimerStartPromptModifier(prompt: prompt, onStarted: onStarted))
    }
}

private struct TimerStartPromptModifier: ViewModifier {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(AuthViewModel.self) private var authVM

    @Binding var prompt: TimerStartPrompt?
    let onStarted: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                prompt?.title ?? "",
                isPresented: isShowing(.saveFirst),
                titleVisibility: .visible,
                presenting: prompt
            ) { asked in
                Button(asked.confirmLabel) { saveRunningThenStart(asked) }
                Button("취소", role: .cancel) {}
            } message: { asked in
                Text(asked.message())
            }
            .alert(
                prompt?.title ?? "",
                isPresented: isShowing(.finishFirst),
                presenting: prompt
            ) { _ in
                Button("확인", role: .cancel) {}
            } message: { asked in
                Text(asked.message())
            }
    }

    private func isShowing(_ kind: TimerStartPrompt.Kind) -> Binding<Bool> {
        Binding(
            get: { prompt?.kind == kind },
            set: { if !$0 { prompt = nil } }
        )
    }

    /// 새 타이머는 **바로** 켠다 — 돌던 것의 저장은 그 뒤에 기다린다.
    /// (🩸 2026-11-16 검토: 저장을 다 기다린 뒤 켜면 망이 끊긴 때 몇 시간 뒤에야 켜지며 그사이 켠 타이머를 덮어썼다)
    private func saveRunningThenStart(_ asked: TimerStartPrompt) {
        guard let currentUserId = authVM.currentUserId else { return }
        switch activityVM.switchRunningTimer(to: asked.newType, owner: asked.owner, side: asked.newSide) {
        case .needsForm:
            return   // 물은 뒤에 사정이 바뀌었다(드묾) — 아무것도 바꾸지 않았다
        case .started(let pending):
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            onStarted()
            if let pending {
                Task { await activityVM.savePendingTimer(pending, currentUserId: currentUserId) }
            }
        }
    }
}
