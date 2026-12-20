import Foundation

/// 기록 창의 탭 하나 — 적는 날 · 시각 · 넣은 것. 탭마다 한 벌씩 있고(`ActivityViewModel.moveTab`), 창을 닫으면 모두 버린다.
/// 🩸 점검표 165 · 177: 캘린더에서 고른 날을 시각 칸에만 넣어 두어, 탭을 옮기거나 한 건을 저장하면 시각이 「지금」이 되고
///    그 뒤 기록이 오늘로 들어갔다.
struct RecordForm {
    /// 캘린더에서 고른 지난 날(그날 0시). 오늘이면 nil.
    let day: Date?
    /// 시각 칸의 처음 값 — 지난 날은 그날 정오, 오늘은 창을 연 때.
    private(set) var baseTime: Date
    var startTime: Date
    var endTime: Date?
    /// 사람이 시각을 직접 바꿨거나 「정지」로 쟀다. 지난 날로 연 것만으로는 켜지 않는다(닫을 때 묻지 않게).
    var isTimeAdjusted = false { didSet { if isTimeAdjusted { enteredIn = shownType } } }

    /// 칸에 적힌 것 — 사람이 넣는 길은 `enter` 하나다.
    private(set) var input = RecordFormInput()
    /// 칸의 처음 값 — 저절로 채운 것까지. `input` 이 이것과 다르면 사람이 넣은 것이 있다.
    private(set) var prefilled = RecordFormInput()

    /// 지금 보는 종류.
    private(set) var shownType: Activity.ActivityType?
    /// 칸에 나와 있는 것을 넣은 종류 — 시각이나 메모만 넣고 종류를 바꿔 고르면 따라오므로 지금 보는 종류와 다를 수 있다.
    private var enteredIn: Activity.ActivityType?

    private enum StartSource {
        /// 처음 값(지금 · 정오)이 나와 있을 뿐이다.
        case initial
        /// 끝부터 넣었다 — 시작을 넣을 때까지 끝을 따라간다.
        case followingEnd
        /// 사람이나 타이머가 정했다.
        case given
    }
    private var startSource = StartSource.initial
    var isStartGiven: Bool { startSource == .given }
    /// 나와 있는 시각이 「정지」로 잰 것인가.
    private var isMeasured = false

    /// 적던 것 한 벌 — 값과 시각. 같은 탭에서도 종류마다 따로 남는다.
    private struct Entry {
        var input: RecordFormInput
        let prefilled: RecordFormInput
        let startTime: Date
        let endTime: Date?
        let isTimeAdjusted: Bool
        let startSource: StartSource
        let isMeasured: Bool
    }
    /// 같은 탭의 다른 종류를 보는 동안 내려놓은 것.
    private var setAside: [Activity.ActivityType: Entry] = [:]
    /// 칸에 나와 있는 것.
    private var shown: Entry {
        get {
            Entry(input: input, prefilled: prefilled, startTime: startTime, endTime: endTime,
                  isTimeAdjusted: isTimeAdjusted, startSource: startSource, isMeasured: isMeasured)
        }
        set {
            input = newValue.input
            prefilled = newValue.prefilled
            startTime = newValue.startTime
            endTime = newValue.endTime
            isTimeAdjusted = newValue.isTimeAdjusted
            startSource = newValue.startSource
            isMeasured = newValue.isMeasured
        }
    }
    /// 방금 저장한 것 — 잇달아 눌린 「저장」을 가린다.
    private var lastSave: (type: Activity.ActivityType, at: Date)?

    init(day: Date? = nil, now: Date = Date(), calendar: Calendar = .current) {
        if let day, !calendar.isDate(day, inSameDayAs: now) {
            self.day = calendar.startOfDay(for: day)
        } else {
            self.day = nil
        }
        baseTime = Self.firstTime(on: self.day, now: now, calendar: calendar)
        startTime = baseTime
    }

    private static func firstTime(on day: Date?, now: Date, calendar: Calendar) -> Date {
        guard let day else { return now }
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    // MARK: - 넣은 것

    /// 사람이 넣었는데 저장하지 않은 것이 있나 — 내려놓은 것까지.
    var isTouched: Bool { isEntered || !setAside.isEmpty }

    /// 지금 보는 칸에 사람이 넣은 것이 있나.
    private var isEntered: Bool { input != prefilled || isTimeAdjusted }

    /// 값을 넣었나(양 · 음식 · 체온 · 약) — 메모와 고르기만 한 것(방향 · 내용물 · 보관)은 아직 어느 종류의 기록이 아니다.
    private var hasValues: Bool {
        var rest = input
        rest.note = prefilled.note
        rest.selectedSide = prefilled.selectedSide
        rest.selectedFeedingContent = prefilled.selectedFeedingContent
        rest.selectedPumpStorage = prefilled.selectedPumpStorage
        return rest != prefilled
    }

    /// 사람이 칸에 넣는다.
    mutating func enter<Value: Equatable>(_ field: WritableKeyPath<RecordFormInput, Value>, _ value: Value) {
        guard input[keyPath: field] != value else { return }   // 칸이 다시 그려지며 같은 값을 또 넣기도 한다
        input[keyPath: field] = value
        enteredIn = shownType
    }

    /// 저절로 채운다(지난 분유 양 · 반대쪽 방향 · 지난번 잠든 곳) — 넣은 것으로 세지 않는다.
    /// 이미 넣은 것이 있으면 건드리지 않는다(다른 탭에 다녀오면 칸이 다시 떠 또 채우려 한다).
    mutating func prefill(_ fill: (inout RecordFormInput) -> Void) {
        guard input == prefilled else { return }
        fill(&input)
        prefilled = input
    }

    /// 타이머가 들고 있는 방향을 보여 준다 — 창을 닫아도 남으니 넣은 것으로 세지 않는다.
    mutating func showSide(heldByTimer side: Activity.BreastSide) {
        input.selectedSide = side
        prefilled.selectedSide = side
    }

    /// 한 건 저장했다 — 칸과 시각을 처음으로. 다른 종류에 내려놓은 것은 남는다.
    /// 🩸 체온 38.5 를 넣고 투약을 저장하면, 저장 안 된 체온이 말없이 지워지고 닫을 때도 묻지 않았다.
    mutating func clear(saved type: Activity.ActivityType, now: Date = Date()) {
        input = RecordFormInput()
        prefilled = input
        resetTimes(now: now)
        lastSave = (type, now)
    }

    /// 잇달아 눌린 「저장」인가 — 첫 번째가 저장돼 비워진 칸 그대로다.
    /// 🩸 시작을 고쳐 적은 이유식 뒤에 빈 이유식이 한 건 더 남았다(같은 시각이 아니라 「중복 기록」도 안 물었다).
    func isDoubleTap(_ type: Activity.ActivityType, now: Date) -> Bool {
        guard let lastSave, lastSave.type == type, input == prefilled, !isTimeAdjusted else { return false }
        return abs(now.timeIntervalSince(lastSave.at)) < QuickSaveRule.doubleTapSeconds
    }

    // MARK: - 「정지」로 잰 시간

    /// 그 종류를 재기 시작했다 — 앞서 그 종류에 있던 시각은 비운다(도는 동안의 「시작」은 타이머가 말한다).
    /// 다른 종류에서 따라온 시각과 방향은 넣은 종류에 돌려놓는다. 보이던 값과 메모는 여기 남는다.
    /// 🩸 유축 시작을 맞춰 두고 모유를 켠 뒤 돌아오면, 유축 시작이 「지금」이 되어 있었다.
    mutating func startTiming(_ type: Activity.ActivityType, now: Date = Date()) {
        if isTimeAdjusted, let enteredIn, enteredIn != type {
            var times = shown
            times.input = prefilled
            times.input.selectedSide = input.selectedSide
            setAside[enteredIn] = times
        }
        enteredIn = type
        resetTimes(now: now)
    }

    /// 「정지」 — 잰 시간을 시각 칸에 남긴다. 사람이 고친 시작 · 끝이 있으면 그것이 이긴다.
    mutating func keepMeasured(_ type: Activity.ActivityType, from startedAt: Date, to now: Date) {
        shownType = type
        if !isTimeAdjusted { startTime = startedAt }
        endTime = max(endTime ?? now, startTime)
        isTimeAdjusted = true
        startSource = .given
        isMeasured = true
    }

    /// 시각 칸에 나와 있는 잰 시간 — 이 기록을 잰 것이 아니면 nil.
    func measuredDuration(for type: Activity.ActivityType) -> TimeInterval? {
        guard isMeasured, shownType == type, let endTime else { return nil }
        return endTime.timeIntervalSince(startTime)
    }

    // MARK: - 종류 바꾸기

    /// 그 종류의 칸이 열렸다 — 앞 종류에 넣던 것은 거기 내려놓고, 이 종류에 내려놓은 것이 있으면 다시 보여 준다.
    /// 시각이나 메모만 넣었으면 따라간다(시각부터 맞추고 분유를 고르는 사람도 있다).
    /// - Parameter timing: 지금 재는 종류.
    mutating func show(_ type: Activity.ActivityType?, timing: Activity.ActivityType? = nil, now: Date = Date()) {
        guard let type, type != shownType else { return }
        let mine = setAside.removeValue(forKey: type)
        if isEntered, let owner = enteredIn ?? shownType, owner != type,
           mine != nil || timing == owner || timing == type || stays(in: owner, whenShowing: type) {
            setAside[owner] = shown
            input = prefilled
            resetTimes(now: now)
        }
        shownType = type
        guard let mine else { return }
        shown = mine
        enteredIn = type
    }

    /// 다른 종류를 봐도 넣은 종류에 남는가 — 그 종류의 기록인 것(잰 시간 · 값)과, 끝이 없는 종류로 옮길 때의 끝.
    /// 🩸 모유를 「정지」하고 분유 칸으로 옮기면 모유를 잰 시각이 분유 기록에 들어가고 모유는 사라졌다.
    private func stays(in owner: Activity.ActivityType, whenShowing type: Activity.ActivityType) -> Bool {
        if isMeasured || (endTime != nil && !type.supportsEndTime) { return true }
        // 이유식과 간식은 음식 이름만 같은 칸이다 — 양은 고르는 말이 다르고, 반응은 이유식에만 있다.
        // 🩸 따라가면 간식 화면에 안 보이는 「50g」이 저장되고, 고른 「알레르기」는 말없이 빠졌다.
        if input.foodAmount != prefilled.foodAmount || input.foodReaction != prefilled.foodReaction { return true }
        return hasValues && !Self.sameFields.contains { $0.contains(owner) && $0.contains(type) }
    }

    /// 같은 칸을 쓰는 종류 — 바꿔 고른 것이니 넣은 값이 따라간다.
    private static let sameFields: [Set<Activity.ActivityType>] = [
        [.feedingBottle, .feedingPumping], [.feedingSolid, .feedingSnack]
    ]

    /// 그 종류를 적던 것이 있나 — 지금 보는 칸이거나 내려놓은 것.
    func holds(_ type: Activity.ActivityType) -> Bool {
        shownType == type ? isEntered : setAside[type] != nil
    }

    /// 그 종류의 것만 담은 칸(`holds` 일 때) — 다른 종류에 넣던 것은 섞지 않는다.
    func only(_ type: Activity.ActivityType) -> RecordForm {
        var mine = self
        mine.show(type)
        return mine
    }

    /// 그 종류의 것이 저장됐다 — 그것만 비운다.
    mutating func drop(_ type: Activity.ActivityType, now: Date) {
        if shownType == type { clear(saved: type, now: now) } else { setAside[type] = nil }
    }

    // MARK: - 시각

    /// 시각을 처음 값으로 — 고른 날은 그대로 둔다.
    mutating func resetTimes(now: Date = Date()) {
        baseTime = Self.firstTime(on: day, now: now, calendar: .current)
        startTime = baseTime
        endTime = nil
        isTimeAdjusted = false
        startSource = .initial
        isMeasured = false
    }

    /// 보이던 시작(도는 타이머의 시작)을 칸에 옮겨 둔다 — 고친 것으로 세지 않는다.
    mutating func pinStart(_ date: Date) {
        startTime = date
        startSource = .given
    }

    /// 시작을 고친다 — 앞날로는 못 가고, 끝이 새 시작보다 앞서면 함께 옮긴다(뒤집힌 기록이 저장되지 않게).
    mutating func setStart(_ date: Date, now: Date = Date()) {
        pinStart(min(date, now))
        if let endTime, endTime < startTime { self.endTime = startTime }
        isTimeAdjusted = true
    }

    /// 끝을 고친다 — 앞날로도, 넣은 시작보다 앞으로도 못 간다. 시작을 안 넣었으면 시작이 끝을 따라가며 넣어 주기를 기다린다.
    /// 🩸 「깬 시각을 넣어 주세요」를 따라 깬 시각부터 넣으면, 보이던 잠든 시각(지금)에 막혀 넣은 시각이 버려졌다.
    /// - Parameter isSleep: 잠과 지난 날은 처음 값을 시작으로 삼지 않는다(정오부터 잔 것이 된다). 그 밖에는 보이던 시작에
    ///   시작한 것으로 보고, 끝을 그보다 앞으로 옮길 때부터 따라간다.
    mutating func setEnd(_ date: Date, isSleep: Bool = false, now: Date = Date()) {
        let end = min(date, max(now, startTime))
        if startSource == .initial, isSleep || day != nil || end < startTime { startSource = .followingEnd }
        if startSource == .followingEnd { startTime = end }
        endTime = max(end, startTime)
        isTimeAdjusted = true
    }

    /// 끝을 껐다 — 시작만 있는, 손으로 맞춘 시각이 된다.
    mutating func removeEnd() {
        endTime = nil
        isMeasured = false
        pinStart(startTime)
    }

    /// 타이머 없이 적는 잠의 깬 시각 — 안 고쳤으면 창을 연 때라, 잠든 시각만 앞당기면 그만큼 잔 것이 된다.
    /// 지난 날은 지어내지 않는다(잠든 시각과 같게 두고 넣어 달라고 한다).
    var wakeTime: Date {
        endTime ?? (day == nil ? max(startTime, baseTime) : startTime)
    }

    /// 끝 시각을 켰을 때의 첫 값. 지난 날은 시작과 같게 둔다 — 「지금」으로 채우면 며칠짜리 기록이 된다.
    func defaultEnd(now: Date) -> Date {
        guard day == nil else { return startTime }
        return now > startTime ? now : startTime.addingTimeInterval(60)
    }

    /// 「N분 전」 단추의 시각 — 초는 버린다(보이는 두 시각의 차이 = 저장되는 시간).
    static func quickTime(minutesAgo: Int, now: Date = Date()) -> Date {
        let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        return minute.addingTimeInterval(TimeInterval(-60 * minutesAgo))
    }

    /// 끝 시각을 고를 수 있는 범위.
    /// 🩸 점검표 177: 앞날로 적힌 기록은 시작이 지금보다 뒤라 범위가 뒤집혀 앱이 꺼졌다.
    static func endRange(from start: Date, now: Date) -> ClosedRange<Date> {
        start...max(now, start)
    }
}
