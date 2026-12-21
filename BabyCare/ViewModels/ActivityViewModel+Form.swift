import Foundation

// MARK: - 기록 창의 칸
// 칸 하나하나의 이름은 `RecordForm` 한 벌로 이어진다 — 비우기 · 묻기 · 탭 옮기기가 칸마다 따로 놀지 않게.

@MainActor
extension ActivityViewModel {
    var selectedSide: Activity.BreastSide { get { form.input.selectedSide } set { form.enter(\.selectedSide, newValue) } }
    var amount: String { get { form.input.amount } set { form.enter(\.amount, newValue) } }
    var selectedFeedingContent: Activity.FeedingContent {
        get { form.input.selectedFeedingContent } set { form.enter(\.selectedFeedingContent, newValue) }
    }
    var selectedPumpStorage: PumpStorage { get { form.input.selectedPumpStorage } set { form.enter(\.selectedPumpStorage, newValue) } }
    var temperatureInput: String { get { form.input.temperatureInput } set { form.enter(\.temperatureInput, newValue) } }
    var medicationName: String { get { form.input.medicationName } set { form.enter(\.medicationName, newValue) } }
    var medicationDosage: String { get { form.input.medicationDosage } set { form.enter(\.medicationDosage, newValue) } }
    var note: String { get { form.input.note } set { form.enter(\.note, newValue) } }
    var foodName: String { get { form.input.foodName } set { form.enter(\.foodName, newValue) } }
    var foodAmount: String { get { form.input.foodAmount } set { form.enter(\.foodAmount, newValue) } }
    var foodReaction: Activity.FoodReaction? { get { form.input.foodReaction } set { form.enter(\.foodReaction, newValue) } }
    var stoolColor: Activity.StoolColor? { get { form.input.stoolColor } set { form.enter(\.stoolColor, newValue) } }
    var stoolConsistency: Activity.StoolConsistency? {
        get { form.input.stoolConsistency } set { form.enter(\.stoolConsistency, newValue) }
    }
    var hasRash: Bool { get { form.input.hasRash } set { form.enter(\.hasRash, newValue) } }
    var sleepQuality: Activity.SleepQualityType? { get { form.input.sleepQuality } set { form.enter(\.sleepQuality, newValue) } }
    var sleepMethod: Activity.SleepMethodType? { get { form.input.sleepMethod } set { form.enter(\.sleepMethod, newValue) } }

    var manualStartTime: Date { get { form.startTime } set { form.pinStart(newValue) } }
    var manualEndTime: Date? { get { form.endTime } set { form.endTime = newValue } }
    /// 사람이 시각을 직접 바꿨거나 「정지」로 쟀다.
    var isTimeAdjusted: Bool { get { form.isTimeAdjusted } set { form.isTimeAdjusted = newValue } }

    // MARK: - 적는 날

    /// 기록 창이 적는 지난 날 — 오늘이면 nil.
    var recordingDay: Date? { form.day }
    /// 제목 아래 한 줄 — 「12월 18일에 적는 중」.
    var recordingDayText: String? {
        recordingDay.map { "\(DateFormatters.shortDate.string(from: $0))에 적는 중" }
    }

    // MARK: - 열기 · 비우기 · 탭 옮기기

    /// 창을 열거나 닫을 때 — 날까지 모두 처음으로.
    /// - Parameter day: 캘린더에서 고른 날. 오늘이면 nil 과 같다.
    /// - Parameter knownRecords: 그날 이미 있는 기록(중복 질문이 본다).
    func resetForm(day: Date? = nil, knownRecords: [Activity] = []) {
        form = RecordForm(day: day)
        otherTabs = [:]
        currentTab = nil
        self.knownRecords = knownRecords
        errorMessage = nil
    }

    /// 한 건 저장한 뒤 — 지금 탭의 칸과 시각만 비운다. 고른 날은 창을 닫을 때까지 간다.
    func clearInputs(saved type: Activity.ActivityType, babyId: String, now: Date) {
        form.clear(saved: type, now: now)
        errorMessage = nil
        if type == .feedingBreast { prepareBreastSide(babyId: babyId) }   // 이어 적을 모유는 방금 먹인 반대편
    }

    /// 탭을 옮긴다 — 넣던 것은 그 탭에 남고, 다시 오면 그대로 나온다. 고른 날과 도는 타이머는 탭과 상관없다.
    /// 🩸 수유에 100ml 을 넣고 다른 탭에 다녀오면 말없이 지난 양(120)으로 바뀌어 있었다.
    func moveTab(from old: Activity.ActivityCategory, to new: Activity.ActivityCategory) {
        guard old != new else { return }
        otherTabs[old] = form.isTouched ? form : nil
        form = otherTabs.removeValue(forKey: new) ?? RecordForm(day: form.day)
        currentTab = new
        refreshBaseTime()
        errorMessage = nil
    }

    /// 창이 뜰 때 — 시각을 고치지 않았으면 「지금」부터. 앞서 닫은 때의 시각이 남아 몇 시간 전으로 열리지 않게.
    func refreshBaseTime(now: Date = Date()) {
        if !isTimeAdjusted { form.resetTimes(now: now) }
    }

    /// 그 종류의 칸이 열렸다(탭이나 종류를 골랐다) — 넣던 것은 종류마다 따로 남고, 모유면 방향을 준비한다.
    /// 🩸 분유를 저장하고 모유로 돌아오면 방향이 「왼쪽」으로 바뀌어, 오른쪽으로 잰 모유가 왼쪽으로 저장됐다.
    func showKind(_ type: Activity.ActivityType?, babyId: String?) {
        form.show(type, timing: activeTimerType.flatMap { isTimerRunning($0, babyId: babyId) ? $0 : nil })
        if type == .feedingBreast { prepareBreastSide(babyId: babyId) }
    }

    // MARK: - 끝 시각

    /// 끝 시각을 넣기 시작할 때 — 보이던 시작(도는 타이머의 시작)을 입력 칸에 옮겨 둔다.
    /// 고친 뒤엔 저장이 입력 칸 값을 쓰므로, 옮기지 않으면 창을 연 시각이 시작으로 저장된다.
    func pinFormStart(for type: Activity.ActivityType?, babyId: String?) {
        guard let type, isTimerRunning(type, babyId: babyId) else { return }   // 타이머가 없으면 칸에 이미 보이는 값이다
        form.pinStart(formStartTime(for: type, babyId: babyId))
    }

    func setFormEnd(_ date: Date, for type: Activity.ActivityType?, babyId: String?, now: Date = Date()) {
        pinFormStart(for: type, babyId: babyId)
        form.setEnd(date, isSleep: isTypedSleep(type, babyId: babyId), now: now)
    }

    /// 끝으로 고를 수 있는 범위 — 시작을 안 넣었으면 앞으로 얼마든지 간다(시작이 따라간다).
    func formEndRange(for type: Activity.ActivityType?, babyId: String?, now: Date = Date()) -> ClosedRange<Date> {
        let isTiming = type.map { isTimerRunning($0, babyId: babyId) } ?? false
        let start = isTiming || form.isStartGiven ? formStartTime(for: type, babyId: babyId) : .distantPast
        return RecordForm.endRange(from: start, now: now)
    }

    /// 잔 시간이 없는 잠을 저장하려 할 때 — 빠진 쪽을 달라고 한다(다 있으면 nil).
    func missingSleepTime(babyId: String?, now: Date = Date()) -> String? {
        guard needsWakeTime(babyId: babyId, now: now) else { return nil }
        return form.endTime != nil && !form.isStartGiven ? "잠든 시각을 넣어 주세요" : "깬 시각을 넣어 주세요"
    }

    // MARK: - 창 밖에서 끝나는 타이머

    /// 창 밖에서 끝날 때 저장될 초안 — 타이머 값에, 열린 창에서 **그 기록을** 고치던 것(시작 · 메모 · 잠든 곳)까지 담는다.
    /// 🩸 잠의 시작을 고쳐 놓고 수유 탭에서 「저장하고 시작」을 누르면, 고치기 전 시각으로 저장되고 잠 탭에는 같은 잠이 또 남았다.
    /// - Parameter windowBabyId: 창이 적는 아기. 쌍둥이의 다른 아기 창에 넣던 것은 이 타이머의 것이 아니다.
    func outsideDraft(for running: RunningTimer, babyId: String, windowBabyId: String?, now: Date) -> ActivityDraft {
        guard let mine = openForm(for: running, babyId: windowBabyId) else {
            return TimerRules.outsideDraft(for: running, babyId: babyId, now: now)
        }
        var draft = draft(from: mine, type: running.type, babyId: babyId, now: now)
        if let side = running.side { draft.side = side }
        return draft
    }

    /// 도는 타이머의 기록을 열린 창에서 적던 칸 — 없으면 nil.
    private func openForm(for running: RunningTimer, babyId: String?) -> RecordForm? {
        guard running.type != .feedingBottle,   // 분유는 그 창의 「저장」이 끝낸다 — 분유 재고를 거기서 뺀다
              isTimerRunning(running.type, babyId: babyId) else { return nil }
        return ([form] + otherTabs.values).first { $0.holds(running.type) }?.only(running.type)
    }

    /// 창에서 적던 것까지 저장으로 넘겼다 — 그 칸에 남으면 같은 기록을 또 적게 된다.
    func dropOpenForm(of type: Activity.ActivityType, now: Date) {
        if form.holds(type) { form.drop(type, now: now) }
        for tab in otherTabs.keys where otherTabs[tab]?.holds(type) == true {
            otherTabs[tab]?.drop(type, now: now)
            if otherTabs[tab]?.isTouched == false { otherTabs[tab] = nil }
        }
    }

    // MARK: - 닫을 때

    /// 저장하지 않은 것이 있나 — 「닫기」와 쓸어내리기가 같이 본다.
    var hasUnsavedInput: Bool { form.isTouched || !otherTabs.isEmpty }

    /// 기록 창이 떠 있다 — 뒤 화면의 알림 창은 이 창이 닫힌 뒤에 뜬다(`failureAlert` · `medicationQuestion`).
    var isRecordingWindowOpen: Bool { !openWindows.isEmpty }

    /// 떠 있는 기록 창에 넣던 것이 있다(`AppState.isTypingInWindow` 가 일기와 함께 본다).
    var isTypingInWindow: Bool { isRecordingWindowOpen && hasUnsavedInput }

    /// 「저장하지 않고 닫을까요?」 아래 한 줄 — 보이지 않는 곳에 넣던 것이 있으면 어느 탭 · 어느 기록인지 말한다.
    var unsavedInputText: String {
        unsavedPlace.map { "\($0)에 입력한 내용이 저장되지 않습니다." } ?? "입력한 내용이 저장되지 않습니다."
    }

    /// 기록하기에서 하나를 저장했다 — 넣던 것이 더 없으면 창을 닫는다(PO 2026-12-21 「하나 저장하면 레이어 닫히면서」).
    /// 다른 종류 · 다른 탭에 넣던 것이 있으면 닫지 않는다 — 닫으면 그것이 묻지도 않고 사라진다.
    var afterSave: AfterRecordSave {
        guard hasUnsavedInput else { return .close }
        return .stay(left: unsavedPlace.map { "\($0)에 입력한 내용이 남아 있어요" } ?? "입력한 내용이 남아 있어요")
    }

    /// 넣던 것이 있는 곳 — 지금 보이는 칸뿐이면 nil, 같은 탭의 다른 기록이면 「체온, 투약」, 다른 탭이면 「수유, 건강 탭」.
    private var unsavedPlace: String? {
        guard !otherTabs.isEmpty else {
            let kinds = Activity.ActivityType.allCases.filter(form.holds)
            guard kinds.contains(where: { $0 != form.shownType }) else { return nil }
            return kinds.map(\.displayName).joined(separator: ", ")
        }
        let tabs = Activity.ActivityCategory.allCases
            .filter { otherTabs[$0] != nil || ($0 == currentTab && form.isTouched) }
            .map(\.displayName)
        return "\(tabs.joined(separator: ", ")) 탭"
    }

    /// 「정지」로 쟀는데 저장하지 않은 시간 — 타이머 동그라미가 보여 준다.
    func measuredDuration(for type: Activity.ActivityType) -> TimeInterval? { form.measuredDuration(for: type) }

    // MARK: - 저절로 채우기

    /// 수유 칸이 뜰 때 — 모유 방향 · 지난 양 · 지난 내용물. 두 창(기록하기 · 빠른 기록)이 같이 쓴다.
    /// - Parameter content: 타일이 정한 내용물(분유/유축) — 지난 기록보다 앞선다.
    func prefillFeeding(_ type: Activity.ActivityType, babyId: String?, content: Activity.FeedingContent? = nil) {
        if type == .feedingBreast {
            prepareBreastSide(babyId: babyId)   // 도는 모유의 방향, 없으면 반대편 제안
        } else if type == .feedingPumping {
            form.prefill { $0.selectedSide = .both }   // 유축 기본 방향
        }
        if type == .feedingBottle || type == .feedingPumping,
           let last = RecordPrefillPolicy.lastAmount(
               type: type, todayActivities: todayActivities, recentActivities: recentWeekActivities) {
            form.prefill { $0.amount = last }
        }
        if type == .feedingBottle,
           let content = content ?? RecordPrefillPolicy.lastFeedingContent(
               todayActivities: todayActivities, recentActivities: recentWeekActivities) {
            form.prefill { $0.selectedFeedingContent = content }
        }
    }
}

/// 기록하기에서 「저장」이 끝난 뒤 — 창을 닫거나, 넣던 것이 남았으면 그대로 두고 남은 곳을 알린다.
enum AfterRecordSave: Equatable {
    case close
    case stay(left: String)
}
