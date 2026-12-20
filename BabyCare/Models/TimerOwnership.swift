import Foundation

/// 이 타이머가 **누구의 기록인가** — 저장할 경로(가족 공유면 아기 주인 uid)와 아기.
///
/// 타이머가 스스로 들고 다닌다: 켤 때 정하고, 앱을 다시 켜도 · 아기를 바꿔도 · 시리가 켰어도 같은 곳에 저장된다.
/// 🩸 2026-11-16 점검: 저장할 곳을 홈 「모유」 단추만 메모리에 들고 있어, 기록 창 · 시리 · 앱을 다시 켠 뒤의
///    타이머는 배너 ■ 에서 **저장 없이** 꺼졌다(낮잠·밤잠이 말없이 사라짐).
struct TimerOwner: Equatable, Sendable {
    let dataUserId: String
    let babyId: String
}

extension SiriRecordContext {
    /// 시리 스냅숏과 같은 해석으로 정한 타이머 주인 — 로그인·아기가 준비 안 됐으면 nil(깨진 경로를 만들지 않는다).
    var timerOwner: TimerOwner? {
        guard case .ready(let ownerUserId, let babyId, _) = self else { return nil }
        return TimerOwner(dataUserId: ownerUserId, babyId: babyId)
    }
}

/// 창 밖에서(배너 ■ · 「저장하고 시작」) 멈춘 결과.
enum RunningTimerStopOutcome: Equatable {
    case saved(Activity)
    /// 창에서 더 넣어야 저장된다(분유 양 등) — 타이머는 그대로 두고 그 기록 창을 연다.
    case needsForm(RunningTimer)
    /// 1초도 안 됐다 — 잰 것이 없어 버렸다.
    case discarded
    case nothingRunning
}

/// 창 밖 저장을 기다리는 기록 — 타이머는 이미 멈췄다.
struct PendingTimerSave {
    let draft: ActivityDraft
    let owner: TimerOwner
    let timer: RunningTimer
}

/// 「저장하고 시작」의 앞 단계 결과 — 새 타이머는 기다림 없이 켜졌고, 돌던 것의 저장이 남았을 수 있다.
enum TimerSwitch {
    case started(pendingSave: PendingTimerSave?)
    /// 돌던 것이 창에서 더 넣어야 저장된다(분유 양) — 아무것도 바꾸지 않았다.
    case needsForm(RunningTimer)
}

/// 타이머 하나를 두고 내리는 판정 — 부수효과 없음.
///
/// **타이머는 저장되거나, 사람이 버리기를 고를 때만 끝난다.** 탭·칸을 옮기거나, 창을 닫거나, 다른 타이머를 켜거나,
/// 아기를 바꾸거나, 앱을 다시 켜는 것으로는 끝나지 않는다. 기록 창 · 홈 · 배너 · 시리가 이 답을 같이 쓴다.
enum TimerRules {

    /// 창 밖에서 멈출 때의 답.
    enum StopDecision: Equatable {
        /// 이대로 저장된다.
        case save
        /// 창에서 더 넣어야 저장된다(분유 양 · 24시간 넘은 잠) — 타이머는 그대로 두고 그 기록 창을 연다.
        case openForm
        /// 1초도 안 됐다 — 잰 것이 없다.
        case discard
    }

    /// 켜려는 순간의 답 — 돌던 것을 말없이 덮어쓰지 않는다(시리가 「남의 타이머를 끄지 않는다」는 것과 같은 뜻).
    enum StartDecision: Equatable {
        /// 도는 것이 없다(또는 1초도 안 된 것뿐이다).
        case start
        /// 같은 아기의 같은 기록이 이미 돈다 — 그대로 둔다(다시 0부터 재지 않는다).
        case alreadyRunning
        /// 다른 기록이 돈다 — 「그것을 저장하고 시작」을 묻는다.
        case saveRunningFirst(RunningTimer)
        /// 다른 기록이 도는데 창에서 더 넣어야 저장된다(분유 양) — 먼저 끝내 달라고 한다.
        case finishRunningFirst(RunningTimer)
    }

    /// 앱이 들고 있는 타이머(memory)와 기억하는 곳(store)을 맞출 때의 답 — 기억하는 곳이 정본이다.
    /// 시리는 앱 화면 없이 타이머를 켜고(「잠들었어」) 끄고 저장한다(「깼어」).
    enum Sync: Equatable {
        case keep
        /// 앱 밖에서 켰거나 바뀌었다 — 그것을 띄운다.
        case adopt(RunningTimer)
        /// 앱 밖에서 끝내고 이미 저장했다 — 앱은 들고 있던 것만 내려놓는다(또 저장하지 않는다).
        case drop
    }

    /// 이 기록(종류 · 아기)의 타이머가 지금 도는가. 주인 없는 옛 타이머 · 아기를 모르는 자리는 지금 아기 것으로 본다.
    nonisolated static func belongs(_ running: RunningTimer?, type: Activity.ActivityType, babyId: String?) -> Bool {
        guard let running, running.type == type else { return false }
        guard let owner = running.owner, let babyId else { return true }
        return owner.babyId == babyId
    }

    /// 기록 창 저장의 시각 — 타이머 값과 사람이 고친 값을 합친다(`ActivityViewModel.makeDraft`).
    /// - 타이머만: 시작 = 지금 − 걸린 시간 · 수면만 끝 = 지금(옛 저장과 같은 모양)
    /// - 사람이 고친 시각이 이긴다. 시작만 고쳤으면 걸린 시간도 고친 시작부터 지금까지로 잰다
    ///   (🩸 2026-11-16 검토: 22:00 에 켠 잠의 시작을 21:45 로 고치면 21:45~06:00 · 「8시간」으로 저장됐다).
    nonisolated static func formTimes(timerDuration: TimeInterval?, manualStart: Date, manualEnd: Date?,
                                      wasManuallyAdjusted: Bool, isSleep: Bool, now: Date)
        -> (start: Date, end: Date?, duration: TimeInterval?) {
        var start = now
        var end: Date?
        var duration = timerDuration
        if let timerDuration {
            start = now.addingTimeInterval(-timerDuration)
            if isSleep { end = now }
        }
        if wasManuallyAdjusted {
            start = manualStart
            if let manualEnd {
                end = manualEnd
                duration = manualEnd.timeIntervalSince(manualStart)
            } else if timerDuration != nil {
                duration = max(0, now.timeIntervalSince(manualStart))
            }
        }
        return (start, end, duration)
    }

    /// 창 밖 저장 기록을 오늘 목록에 넣을지 — 목록이 그 아기 것일 때만(쌍둥이). 목록을 아직 안 불렀으면 넣는다(다음 불러오기가 바로잡는다).
    nonisolated static func showsInToday(savedBabyId: String, todayBabyId: String?) -> Bool {
        todayBabyId.map { $0 == savedBabyId } ?? true
    }

    /// 기록 창 시간 칸이 보여 줄 「시작」 — 이 창 기록의 타이머가 돌고 사람이 시각을 안 고쳤으면 **타이머가 켜진 때**.
    /// 탭을 옮겼다 오거나 배너로 창을 다시 열면 입력 칸이 비워져 「지금」이 되는데, 저장은 타이머 시작으로 된다 — 보이는 것과 같게.
    nonisolated static func formStart(manual: Date, isAdjusted: Bool, running: RunningTimer?,
                                      type: Activity.ActivityType?, babyId: String?) -> Date {
        guard !isAdjusted, let type, let running, belongs(running, type: type, babyId: babyId) else { return manual }
        return running.startedAt
    }

    /// 창 밖에서(배너 ■ · 「저장하고 시작」) 멈출 때 만들어질 기록 — **타이머 값만** 담는다.
    /// 열린 창에서 그 기록을 고치던 것까지 담는 일은 `ActivityViewModel.outsideDraft` 가 한다.
    /// 모양은 기록 창의 타이머 저장(`ActivityViewModel.makeDraft`)과 같다: 시작 · 걸린 시간 · 수면만 끝 시각.
    nonisolated static func outsideDraft(for running: RunningTimer, babyId: String, now: Date) -> ActivityDraft {
        var draft = ActivityDraft(babyId: babyId, type: running.type, startTime: running.startedAt)
        draft.duration = max(0, now.timeIntervalSince(running.startedAt))
        if running.type == .sleep { draft.endTime = now }
        draft.side = running.side   // 기록 창에서 고른 모유 방향(없으면 저장이 「왼쪽」으로 둔다 — 홈 「모유」 단추)
        return draft
    }

    /// 저장 판정은 저장하는 곳(`ActivityDraftBuilder`)이 한다 — 여기서 규칙을 다시 쓰지 않는다.
    nonisolated static func stopDecision(for draft: ActivityDraft, now: Date) -> StopDecision {
        switch ActivityDraftBuilder.build(draft, now: now) {
        case .success:
            return .save
        case .failure(.tooShort):
            return .discard
        case .failure(.invalidAmount), .failure(.sleepTooLong), .failure(.invalidTemperature), .failure(.unknownType),
             .failure(.needsWakeTime), .failure(.inFuture):
            return .openForm
        }
    }

    /// - Parameter draft: 돌던 것이 저장될 모습(창에서 고치던 것까지) — 없으면 타이머 값만으로 만든다.
    ///   묻는 말의 「40분 잰」도 이것의 시작부터 센다.
    nonisolated static func startDecision(type: Activity.ActivityType, owner: TimerOwner, running: RunningTimer?,
                                          draft: ActivityDraft? = nil, now: Date) -> StartDecision {
        guard let running else { return .start }
        if belongs(running, type: type, babyId: owner.babyId) { return .alreadyRunning }
        let runningBabyId = running.owner?.babyId ?? owner.babyId
        let draft = draft ?? outsideDraft(for: running, babyId: runningBabyId, now: now)
        let asked = RunningTimer(type: running.type, startedAt: draft.startTime, owner: running.owner, side: running.side)
        switch stopDecision(for: draft, now: now) {
        case .save: return .saveRunningFirst(asked)
        case .openForm: return .finishRunningFirst(asked)
        case .discard: return .start
        }
    }

    nonisolated static func sync(memory: RunningTimer?, store: RunningTimer?) -> Sync {
        switch (memory, store) {
        case (nil, nil):
            return .keep
        case (nil, let stored?):
            return .adopt(stored)
        case (_?, nil):
            return .drop
        case (let held?, let stored?):
            // 저장소는 초 단위 실수로 적는다 — 왕복 오차는 같은 타이머로 본다.
            let sameMoment = abs(held.startedAt.timeIntervalSince(stored.startedAt)) < 1
            return held.type == stored.type && sameMoment && held.owner == stored.owner ? .keep : .adopt(stored)
        }
    }
}
