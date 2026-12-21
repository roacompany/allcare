import Foundation

/// 캘린더에 표시되는 이벤트 유형
enum CalendarEventType: Hashable {
    case activity(Activity.ActivityCategory)
    case hospitalVisit
    case vaccination
    case todo
}

@MainActor @Observable
final class CalendarViewModel: UserScoped {
    var selectedDate = Date()
    var currentMonth = Date()
    /// 마지막으로 본 오늘.
    private var today = Date().startOfDay
    var activitiesForDate: [Activity] = []
    /// 들고 있는 점과 목록이 어느 아기 것인가(쌍둥이).
    private(set) var shownBabyId: String?
    var hospitalVisitsForDate: [HospitalVisit] = []
    var vaccinationsForDate: [Vaccination] = []
    var todosForDate: [TodoItem] = []
    var eventDots: [Date: Set<CalendarEventType>] = [:]
    var isLoading = false
    var isLoadingDate = false
    var errorMessage: String?

    private let activities: ActivityFirestoreProviding
    private let health: HealthFirestoreProviding
    private let todos: TodoFirestoreProviding
    private var allHospitalVisits: [HospitalVisit] = []
    private var allVaccinations: [Vaccination] = []
    private var allTodos: [TodoItem] = []

    init(
        activities: ActivityFirestoreProviding = FirestoreService.shared,
        health: HealthFirestoreProviding = FirestoreService.shared,
        todos: TodoFirestoreProviding = FirestoreService.shared
    ) {
        self.activities = activities
        self.health = health
        self.todos = todos
    }

    /// 이 아기의 캘린더를 보기 시작한다 — 다른 아기를 보고 있었으면 그 점과 목록을 바로 비운다(답을 기다리지 않는다).
    func show(babyId: String) {
        guard babyId != shownBabyId else { return }
        if shownBabyId != nil {
            clearRecords()
            isLoadingDate = true   // 비워 둔 하루는 「기록 없음」이 아니라 모르는 것이다 — 이어서 불러온다
        }
        shownBabyId = babyId
    }

    func reset() {
        shownBabyId = nil   // 늦게 온 답도 버린다
        clearRecords()
        goToToday()
        isLoading = false
        isLoadingDate = false
        errorMessage = nil
    }

    private func clearRecords() {
        eventDots = [:]
        activitiesForDate = []
        hospitalVisitsForDate = []
        vaccinationsForDate = []
        todosForDate = []
        allHospitalVisits = []
        allVaccinations = []
        allTodos = []
    }

    // MARK: - Daily Summary (선택 날짜 기준)

    /// 횟수·양은 시작한 날 하루에만 — 하루 조회가 「그날 끝난」 기록도 실어 오기 때문 (ActivityDayAttribution)
    private var activitiesStartedOnSelectedDate: [Activity] {
        ActivityDayAttribution.startedOn(activitiesForDate, day: selectedDate)
    }

    var feedingCount: Int {
        activitiesStartedOnSelectedDate.filter { $0.type.category == .feeding }.count
    }

    var sleepHours: Double {
        // 자정 클립 — 하루 조회가 「그날 끝난」 밤잠도 실어 오므로, 전체 duration 을 더하면
        // 같은 잠이 어제·오늘 양쪽에서 통째로 세어진다 (ActivityDayAttribution)
        ActivityDayAttribution.totalClippedDuration(
            activitiesForDate.filter { $0.type == .sleep }, on: selectedDate
        ) / 3600
    }

    var diaperCount: Int {
        activitiesStartedOnSelectedDate.filter { $0.type.category == .diaper }.count
    }

    /// 그날 섭취량 — 홈과 같은 셈(분유 · 모유(병) ml + 이유식 g · 2026-12-21 결정 ④).
    var intake: IntakeTotal { IntakeTotal.of(activitiesStartedOnSelectedDate) }

    var totalMl: Double { intake.milkMl }

    var hasDailySummary: Bool {
        !activitiesForDate.isEmpty
    }

    // MARK: - Computed Calendar Properties

    var daysInMonth: [Date] {
        let calendar = Calendar.current
        guard let range = calendar.range(of: .day, in: .month, for: currentMonth),
              let firstDay = calendar.date(from: calendar.dateComponents([.year, .month], from: currentMonth))
        else { return [] }

        return range.compactMap { day in
            calendar.date(byAdding: .day, value: day - 1, to: firstDay)
        }
    }

    var firstWeekdayOfMonth: Int {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month], from: currentMonth)
        guard let firstDay = calendar.date(from: components) else { return 0 }
        return calendar.component(.weekday, from: firstDay) - 1 // Sun = 0(62 나)
    }

    var monthTitle: String {
        DateFormatters.yearMonth.string(from: currentMonth)
    }

    var isCurrentMonth: Bool {
        Calendar.current.isDate(currentMonth, equalTo: Date(), toGranularity: .month)
    }

    // MARK: - Week Computed (주 단위 표시용)

    /// 요일 줄 — 한 주는 일요일부터(62 나 · 여행 달력과 같다).
    nonisolated static let weekdayTitles = ["일", "월", "화", "수", "목", "금", "토"]

    /// currentMonth 기준 주의 시작일 (일요일 · 62 나)
    var currentWeekStart: Date { Self.sundayStart(of: currentMonth) }

    /// 그 날이 든 주의 일요일 — 기기 설정(첫 요일)과 상관없이.
    private static func sundayStart(of date: Date) -> Date {
        let calendar = Calendar.current
        let daysFromSunday = calendar.component(.weekday, from: date) - 1 // 1=일 → 0
        return calendar.date(byAdding: .day, value: -daysFromSunday, to: calendar.startOfDay(for: date)) ?? date
    }

    /// 현재 주 7일 (일~토)
    var daysInWeek: [Date] {
        let calendar = Calendar.current
        let start = currentWeekStart
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// 주 타이틀 e.g. "4월 14일 ~ 4월 20일" (연 변경 시 연도 포함)
    var weekTitle: String {
        guard let last = daysInWeek.last else { return "" }
        let start = currentWeekStart
        let calendar = Calendar.current
        let sameYear = calendar.isDate(start, equalTo: Date(), toGranularity: .year)
            && calendar.isDate(last, equalTo: Date(), toGranularity: .year)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = sameYear ? "M월 d일" : "yyyy년 M월 d일"
        return "\(formatter.string(from: start)) ~ \(formatter.string(from: last))"
    }

    var isCurrentWeek: Bool {
        currentWeekStart == Self.sundayStart(of: Date())
    }

    func previousWeek() {
        currentMonth = Calendar.current.date(byAdding: .day, value: -7, to: currentMonth) ?? currentMonth
    }

    func nextWeek() {
        currentMonth = Calendar.current.date(byAdding: .day, value: 7, to: currentMonth) ?? currentMonth
    }

    // MARK: - Navigation (Month — 레거시 유지)

    func previousMonth() {
        currentMonth = Calendar.current.date(byAdding: .month, value: -1, to: currentMonth) ?? currentMonth
    }

    func nextMonth() {
        currentMonth = Calendar.current.date(byAdding: .month, value: 1, to: currentMonth) ?? currentMonth
    }

    func goToToday(now: Date = Date()) {
        today = now.startOfDay
        currentMonth = now
        selectedDate = now
    }

    /// 날짜가 바뀌었으면 「오늘」을 따라간다 — 사람이 고른 다른 날은 그대로 둔다.
    /// 🩸 앱을 켠 채 자정을 넘기면 고른 날이 어제에 머물러, + 로 적은 기록이 어제로 들어갔다.
    func followToday(now: Date = Date()) {
        guard now.startOfDay != today else { return }
        if selectedDate.startOfDay == today { goToToday(now: now) } else { today = now.startOfDay }
    }

    // MARK: - Event Dots Builder

    /// 활동 → 캘린더 dot Set. 유축(.pumping)은 dot도, eventDots orphan Set 멤버도 만들지 않는다 (spec §5.3/§6).
    /// .unknown(forward-compat 센티넬)도 dot 생성 금지 — 없는 기록인 양 점이 찍히는 오해 방지.
    static func eventDots(forActivities activities: [Activity]) -> [Date: Set<CalendarEventType>] {
        var dots: [Date: Set<CalendarEventType>] = [:]
        for activity in activities where activity.type.category != .pumping && activity.type.category != .unknown {
            // 자정 넘김 기록(밤잠)은 걸친 날짜 전부에 dot — 시작일에만 귀속시키지 않는다
            // 이유식 · 간식은 수유와 같은 점 — 먹은 날(2026-12-21 결정 ④는 횟수만 가른다 · 지금 앱과 같은 모양)
            let category: Activity.ActivityCategory = activity.type.category == .solid ? .feeding : activity.type.category
            for day in ActivityDayAttribution.spannedDays(activity) {
                dots[day, default: []].insert(.activity(category))
            }
        }
        return dots
    }

    /// 그 주의 점 — 기록은 걸친 날마다, 병원 · 접종 · 할 일은 그 날짜에.
    static func weekDots(
        activities: [Activity], visits: [HospitalVisit], vaccinations: [Vaccination], todos: [TodoItem],
        from start: Date, to end: Date
    ) -> [Date: Set<CalendarEventType>] {
        var dots = eventDots(forActivities: activities)
        func mark(_ date: Date?, _ event: CalendarEventType) {
            guard let date, date >= start, date <= end else { return }
            dots[date.startOfDay, default: []].insert(event)
        }
        visits.forEach { mark($0.visitDate, .hospitalVisit) }
        vaccinations.forEach { mark($0.scheduledDate, .vaccination) }
        todos.forEach { mark($0.dueDate, .todo) }
        return dots
    }

    // MARK: - Week Data Loading

    /// 한 주의 점을 불러온다 — 넷 가운데 하나를 못 불러와도 나머지는 찍힌다.
    /// 🩸 점검표 178: 할 일은 본인만 읽는데 아기 주인의 자리에 묻고, 넷을 한 묶음으로 기다려 초대받은 가족의 캘린더에 점이 하나도 없었다.
    /// - Parameters:
    ///   - userId: 그 아기의 기록이 있는 자리(가족 공유면 아기 주인).
    ///   - currentUserId: 로그인한 사람 — 할 일은 저마다 자기 것이다.
    func loadWeekActivities(userId: String, babyId: String, currentUserId: String) async {
        show(babyId: babyId)
        let start = currentWeekStart
        let end = start.adding(days: 6).endOfDay
        isLoading = true

        async let fetchActs = answer("기록") { [activities] in
            // -1d: 전날 밤 시작한 자정 넘김 기록의 첫날 dot 포함
            try await activities.fetchActivities(userId: userId, babyId: babyId, from: start.adding(days: -1), to: end)
        }
        async let fetchVisits = answer("병원") { [health] in try await health.fetchHospitalVisits(userId: userId, babyId: babyId) }
        async let fetchVax = answer("접종") { [health] in try await health.fetchVaccinations(userId: userId, babyId: babyId) }
        async let fetchTodos = answer("할 일") { [todos] in try await todos.fetchTodos(userId: currentUserId) }
        let (records, visits, vaccinations, todoItems) = await (fetchActs, fetchVisits, fetchVax, fetchTodos)

        guard shownBabyId == babyId, currentWeekStart == start else { return }   // 그사이 다른 아기 · 다른 주를 부르고 있다
        isLoading = false
        if let visits { allHospitalVisits = visits }
        if let vaccinations { allVaccinations = vaccinations }
        if let todoItems { allTodos = todoItems }
        eventDots = Self.weekDots(activities: records ?? [], visits: allHospitalVisits, vaccinations: allVaccinations,
                                  todos: allTodos, from: start, to: end)
        if records == nil { errorMessage = "주간 데이터 로드 실패. 잠시 후 다시 시도해 주세요." }
    }

    /// 하나를 못 불러와도 나머지는 보인다 — 못 불러온 것은 nil.
    private func answer<T: Sendable>(_ what: String, _ fetch: @Sendable () async throws -> T?) async -> T? {
        do {
            return try await fetch()
        } catch {
            logSilent("캘린더 \(what) 불러오기 실패", error: error, logger: AppLogger.firestore)
            return nil
        }
    }

    // MARK: - 고치기 · 지우기

    /// 이 날 목록을 먼저 바꾸고(nil = 뺀다 · 다른 날로 고치면 여기서는 빠진다) 저장을 기다린다. 안 되면 그 기록만 제자리로 돌린다.
    /// - Returns: 안 된 까닭(nil = 됐다).
    func change(_ activity: Activity, to updated: Activity?, save: () async -> String?) async -> String? {
        let day = selectedDate.startOfDay
        let babyId = shownBabyId
        let shown = updated.flatMap { ActivityDayAttribution.overlaps($0, day: day) ? $0 : nil }
        let undo = ListUndo(&activitiesForDate, id: activity.id, to: shown)
        let failure = await save()
        // 기다리는 사이 다른 날 · 다른 아기로 옮겼거나 로그아웃했으면 그 목록에 넣지 않는다
        if failure != nil, selectedDate.startOfDay == day, shownBabyId == babyId {
            undo?.putBack(in: &activitiesForDate)
        }
        return failure
    }

    func selectDate(_ date: Date, now: Date = Date()) {
        selectedDate = date
        today = now.startOfDay   // 자정 뒤에 고른 어제는 「오늘이던 날」이 아니라 사람이 고른 날이다
    }

    // MARK: - Data Loading

    func loadActivitiesForDate(userId: String, babyId: String) async {
        show(babyId: babyId)
        let selectedDay = selectedDate.startOfDay
        isLoadingDate = true
        let records = await answer("하루 기록") { [activities] in
            try await activities.fetchActivities(userId: userId, babyId: babyId, date: selectedDay)
        }

        guard shownBabyId == babyId, selectedDate.startOfDay == selectedDay else { return }   // 그사이 다른 아기 · 다른 날을 부르고 있다
        isLoadingDate = false
        activitiesForDate = records ?? []
        if records == nil { errorMessage = "해당 날짜의 기록을 불러오지 못했습니다." }

        hospitalVisitsForDate = allHospitalVisits.filter {
            $0.visitDate.startOfDay == selectedDay ||
            ($0.nextVisitDate?.startOfDay == selectedDay)
        }.sorted { $0.visitDate < $1.visitDate }

        vaccinationsForDate = allVaccinations.filter {
            $0.scheduledDate.startOfDay == selectedDay ||
            ($0.administeredDate?.startOfDay == selectedDay)
        }.sorted { $0.scheduledDate < $1.scheduledDate }

        todosForDate = allTodos.filter {
            $0.dueDate?.startOfDay == selectedDay
        }.sorted { ($0.isCompleted ? 1 : 0) < ($1.isCompleted ? 1 : 0) }
    }
}
