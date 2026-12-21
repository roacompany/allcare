import Foundation

/// 여행 하나 — 할 일 · 일정 · 예약 · 규칙 네 칸.
/// 🔴 열린 동안 저장소를 지켜보고(observe) 늘 최신 문서를 그린다 · 고칠 때는 그 칸 하나만 쓴다 — 받은 사본을 통째로 저장하지 않는다
///    (옛 사본이 새 예약을 지우고, 두 보호자 중 늦게 저장한 쪽이 상대 체크를 지우던 것 · 2026-11-04 검토).
@MainActor @Observable
final class TripDetailViewModel {
    private(set) var trip: Trip { didSet { recalculateItinerary() } }
    private(set) var rhythm: BabyRhythm? { didSet { recalculateItinerary() } }
    /// 일정표 — 여행 문서 · 아기 리듬 · 지도 답이 바뀔 때만 다시 계산한다. 화면은 값만 읽는다.
    private(set) var itinerary: Itinerary
    private(set) var child: TripChildContext
    /// 아이 칸 「키 70.5cm, 10.3 측정」 — 키·체중은 따로 잰 날이 다를 수 있다.
    private(set) var latestHeight: TripGrowthReading?
    private(set) var latestWeight: TripGrowthReading?
    /// 이 폰의 알림 켜고 끄기(준비 칸 할 일 아래).
    private(set) var reminderOptions: TripReminderOptions
    /// 휴대폰 알림이 꺼져 있나 — 준비 칸 알림 상자(266). 준비 칸이 보일 때 · 앱으로 돌아올 때 다시 잰다.
    private(set) var notificationsDenied = false
    /// 준비 「짐」 칸 — 최근 7일 기록으로 센 아이 짐(기록을 읽기 전 · 못 읽었으면 nil).
    /// 여행 날짜를 고치면 「4박 5일」 · 「5일이면」이 바로 따라오게 읽을 때마다 센다.
    var pack: TripPackSummary? {
        packSource.map { TripPackSummary.build(activities: $0.activities, window: $0.window, trip: trip, rhythm: rhythm, calendar: calendar) }
    }
    private var packSource: (activities: [Activity], window: DateInterval)?

    /// 여행 중 오늘 마지막 수유(모유 · 병수유) — 홈 아이 칸 「다음 수유」.
    private(set) var lastFeedAt: Date?

    /// 여행 중 홈 맨 위 아이 칸(시안 TB-Home-Trip). 여행 중이 아니거나 기록이 없으면 nil.
    var childNow: TravelChildNow? {
        guard isTraveling(on: today) else { return nil }
        return TravelChildNow.build(rhythm: rhythm, lastFeedAt: lastFeedAt, now: today, calendar: calendar)
    }

    /// 여행 중인가(오늘이 여행 날짜 안) — 홈이 아이 칸을 맨 위에 둘지 정한다.
    var isTravelingNow: Bool { isTraveling(on: today) }

    private func isTraveling(on date: Date) -> Bool {
        guard let start = Trip.date(fromDayKey: trip.startDay, calendar: calendar),
              let end = Trip.date(fromDayKey: trip.endDay, calendar: calendar) else { return false }
        let day = calendar.startOfDay(for: date)
        return day >= start && day <= end
    }

    func refreshNotificationStatus() async {
        notificationsDenied = await reminders.notificationsDenied()
    }
    /// 아기 기록을 못 읽었으면 참 — 「기록이 없다」와 구분해 말한다.
    private(set) var childLoadFailed = false
    /// 다른 보호자가 여행을 지웠으면 참.
    private(set) var isDeleted = false
    var errorMessage: String?
    /// 항공편 예약 id → 인천공항 운항 정보(오늘 편) · 「그날 보여요」(다른 날 편).
    var flightLive: [String: FlightLiveState] = [:]
    /// 이동 시간 — 지도에 넘긴 두 이름 → 답(같은 두 곳은 한 번만 묻는다 · 못 찾은 곳은 다시 묻지 않는다).
    var routes: [TripRouteKey: TripRouteAnswer] = [:] { didSet { recalculateItinerary() } }
    @ObservationIgnored var routeTasks: [TripRouteKey: Task<RouteLookup, Never>] = [:]

    let calendar: Calendar
    private let ownerUserId: String
    private let currentUserId: String
    private let provider: TripFirestoreProviding
    private let childData: TripChildDataProviding
    private let reminders: TripReminderScheduling
    private let reminderPreferences: TripReminderPreferencesStoring
    let flightStatus: FlightStatusProviding
    let routeTime: RouteTimeProviding
    let flightSchedule: FlightScheduleProviding
    /// Babycare AI로 추가(캡처 → 예약) — 글자 읽기 · 예약 뽑기 · 숙소 주소 찾기. 전부 폰 안(설계 §9).
    let captureText: CaptureTextReading
    let captureExtractor: CaptureExtracting
    let placeAddress: PlaceAddressLooking
    private let now: () -> Date
    /// 저장소에서 한 번이라도 받았나 — 받기 전엔 넘겨받은 사본이라 알림을 그걸로 다시 걸지 않는다.
    private var hasFreshTrip = false
    /// 알림 다시 걸기를 한 줄로 세운다(지우기·걸기가 서로 끼어들면 끝낸 일 알림이 남는다).
    private var replanTask: Task<Void, Never>?

    /// ownerUserId = 공유 아기면 소유자 uid, currentUserId = 체크한 사람으로 남길 uid.
    init(trip: Trip, ownerUserId: String, currentUserId: String, babyBirthDate: Date,
         provider: TripFirestoreProviding = TripStore.live,
         childData: TripChildDataProviding = TripStore.childData,
         reminders: TripReminderScheduling = NotificationService.shared,
         reminderPreferences: TripReminderPreferencesStoring? = nil,
         flightStatus: FlightStatusProviding? = nil,
         routeTime: RouteTimeProviding? = nil,
         flightSchedule: FlightScheduleProviding? = nil,
         captureText: CaptureTextReading? = nil,
         captureExtractor: CaptureExtracting? = nil,
         placeAddress: PlaceAddressLooking? = nil,
         now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current) {
        self.trip = trip
        self.ownerUserId = ownerUserId
        self.currentUserId = currentUserId
        self.provider = provider
        self.childData = childData
        self.reminders = reminders
        self.flightStatus = flightStatus ?? IncheonFlightStatusService()
        self.routeTime = routeTime ?? TripStore.routeTime
        self.flightSchedule = flightSchedule ?? TripStore.flightSchedule
        self.captureText = captureText ?? VisionCaptureTextReader()
        self.captureExtractor = captureExtractor ?? BookingCaptureServices.standardExtractor()
        self.placeAddress = placeAddress ?? AppleMapsPlaceAddress()
        let preferences = reminderPreferences ?? TripReminderPreferences.shared
        self.reminderPreferences = preferences
        self.reminderOptions = preferences.options
        self.now = now
        self.calendar = calendar
        self.child = TripChildContext(birthDate: babyBirthDate, heightCm: nil, weightKg: nil, meat: .noSolids, hasSolids: false)
        self.itinerary = Itinerary(trip: trip, rhythm: nil, calendar: calendar)
    }

    /// 입력이 바뀌면 다시 계산한다 — 같으면 화면을 건드리지 않는다.
    private func recalculateItinerary() {
        let next = Itinerary(trip: trip, rhythm: rhythm, routes: routes, calendar: calendar)
        if next != itinerary { itinerary = next }
    }

    // MARK: - 읽기(계산)

    var today: Date { now() }

    /// 아이가 아플 때(6 가) — 여행 중에만 홈에 낸다.
    var sickGuide: TripSickGuide? {
        let now = today
        guard isTraveling(on: now) else { return nil }
        let walker = ItineraryWalker(trip: trip, rhythm: nil, routes: [:], calendar: calendar)
        return TripSickGuide.build(trip: trip, tonight: walker.tonightBooking(Trip.dayKey(now, calendar: calendar)),
                                   staying: walker.stayBeforeCheckOut(now), today: now, calendar: calendar)
    }

    /// 권장일 순 · 끝난 일은 뒤.
    var tasks: [TripTask] {
        TripTaskOrdering.ordered(rawTasks, states: trip.taskStates)
    }

    var days: [Date] { trip.days(calendar: calendar) }

    func state(for taskId: String) -> TripTaskState? {
        trip.taskStates.first { $0.taskId == taskId }
    }

    /// 이 여행에 걸리는 규칙 카드 — 할 일이 있는 규칙 + 일본이면 고기 든 이유식(기록을 안 한 집도 규칙은 보게) + 항공편이 있으면 기내 반입.
    var ruleCards: [TripRuleCard] {
        var keys: [TripRuleKey] = []
        for key in rawTasks.compactMap(\.key) where !keys.contains(key) { keys.append(key) }
        if trip.isJapan && !keys.contains(.solidsQuarantine) {
            keys.append(.solidsQuarantine)
        }
        if trip.bookings.contains(where: { $0.kind == .flight }) && !keys.contains(.liquidsOnboard) {
            keys.append(.liquidsOnboard)
        }
        return keys.map(TripRuleCatalog.card)
    }

    /// 일정 줄 「… 수유실 보기」 — 그 편이 쓰는 터미널(편을 못 찾으면 항공사 없이 고른다).
    func nursing(for stop: Itinerary.AirportStop) -> [AirportTerminalInfo] {
        let flight = trip.bookings.first { $0.id == stop.bookingId && $0.kind == .flight }
        let other = stop.arriving ? flight?.fromAirport : flight?.toAirport
        return AirportFacilityCatalog.terminals(airport: stop.code, other: other, airline: flight?.airline)
    }

    /// 규칙 칸 「공항 시설 안내」 — 공항마다(처음 나온 차례) 편들이 쓰는 터미널을 모두(같은 터미널은 한 번).
    var airportGuides: [AirportGuide] {
        var codes: [String] = []
        var terminals: [String: [AirportTerminalInfo]] = [:]
        for (code, list) in flightTerminals {
            if terminals[code] == nil { codes.append(code) }
            for t in list where !(terminals[code] ?? []).contains(t) { terminals[code, default: []].append(t) }
            if terminals[code] == nil { terminals[code] = [] }
        }
        return codes.map { AirportGuide(code: $0, terminals: terminals[$0] ?? []) }
    }

    /// 그 터미널을 쓸 수 있는 편(규칙 칸 상자의 「… 출발 · … 도착」).
    func flights(at terminal: AirportTerminalInfo) -> [TripBooking] {
        flightBookings.filter { f in
            [(f.fromAirport, f.toAirport), (f.toAirport, f.fromAirport)].contains { code, other in
                guard let code = code?.trimmingCharacters(in: .whitespaces).uppercased(), code == terminal.airportCode else { return false }
                return AirportFacilityCatalog.terminals(airport: code, other: other, airline: f.airline).contains(terminal)
            }
        }
    }

    /// 편마다 출발 · 도착 공항과 그 편이 쓰는 터미널.
    private var flightTerminals: [(code: String, terminals: [AirportTerminalInfo])] {
        flightBookings.flatMap { f in
            [(f.fromAirport, f.toAirport), (f.toAirport, f.fromAirport)].compactMap { code, other in
                guard let code = code?.trimmingCharacters(in: .whitespaces).uppercased(), !code.isEmpty else { return nil }
                return (code, AirportFacilityCatalog.terminals(airport: code, other: other, airline: f.airline))
            }
        }
    }

    private var rawTasks: [TripTask] {
        TripTaskEngine.tasks(trip: trip, child: child, now: now(), calendar: calendar)
    }

    // MARK: - 지켜보기

    /// 화면이 열려 있는 동안 저장소의 최신 문서를 받는다(캐시에서 바로 한 번, 그 뒤 바뀔 때마다 — 다른 보호자 것 포함).
    /// 화면의 `.task` 가 끝나면(닫히면) 스트림도 끝난다.
    func observe() async {
        for await latest in provider.tripUpdates(userId: ownerUserId, babyId: trip.babyId, tripId: trip.id) {
            guard let latest else {
                isDeleted = true
                await replan(cancelOnly: true)
                continue
            }
            isDeleted = false
            trip = latest
            hasFreshTrip = true
            await replan()
        }
    }

    // MARK: - 아기 기록

    /// 성장 기록(키·체중 각각 가장 최근 값)과 리듬 창의 활동을 읽는다. 활동 조회는 시작 시각만 물으므로 하루 앞부터.
    func loadChild() async {
        let current = now()
        let window = BabyRhythmSummary.window(trip: trip, now: current, calendar: calendar)
        let from = calendar.date(byAdding: .day, value: -1, to: window.start) ?? window.start
        // 여행 중이면 오늘 지금까지 읽는다 — 리듬은 창(출발 전 7일)에서만 세고, 오늘 수유는 「다음 수유」에만 쓴다.
        let traveling = isTraveling(on: current)
        let to = traveling ? max(window.end, current) : window.end
        do {
            let growth = try await childData.fetchGrowthRecords(userId: ownerUserId, babyId: trip.babyId)
            let activities = try await childData.fetchActivities(userId: ownerUserId, babyId: trip.babyId, from: from, to: to)
            lastFeedAt = traveling
                ? activities.filter { ($0.type == .feedingBreast || $0.type == .feedingBottle) && $0.startTime <= current }.map(\.startTime).max()
                : nil
            let built = BabyRhythmSummary.build(activities: activities, window: window, calendar: calendar)
            let byDate = growth.sorted { $0.date > $1.date }
            latestHeight = byDate.first { $0.height != nil }.flatMap { r in r.height.map { TripGrowthReading(value: $0, measuredOn: r.date) } }
            latestWeight = byDate.first { $0.weight != nil }.flatMap { r in r.weight.map { TripGrowthReading(value: $0, measuredOn: r.date) } }
            rhythm = built.daysWithRecords > 0 ? built : nil
            packSource = (activities, window)
            child = TripChildContext(birthDate: child.birthDate,
                                     heightCm: byDate.first { $0.height != nil }?.height,
                                     weightKg: byDate.first { $0.weight != nil }?.weight,
                                     meat: built.meat, hasSolids: built.hasSolids)
            childLoadFailed = false
        } catch {
            logSilent("여행 — 아기 기록 읽기 실패(리듬 없이 보여 줌)", error: error, logger: AppLogger.travel)
            childLoadFailed = true
        }
        // 읽기가 지우기·닫기보다 늦게 끝나도 지운 여행의 알림을 다시 걸지 않는다(검토 11/5).
        if hasFreshTrip, !isDeleted, !Task.isCancelled { await replan() }
    }

    // MARK: - 고치기(칸 하나씩)

    /// 알림 켜고 끄기(준비 칸) — 이 폰에 남기고 바로 다시 건다.
    func setReminderOptions(_ options: TripReminderOptions) async {
        let before = reminderOptions
        reminderPreferences.options = options
        reminderOptions = options
        // 「이 폰에만」 설정 — 끈 종류는 열지 않은 다른 여행에서도 빠져야 한다(검토 11/5).
        if before.threeDaysBefore && !options.threeDaysBefore {
            await reminders.cancelTripReminders(kindSuffix: TripReminderPlanner.threeDaysBeforeSuffix)
        }
        if before.dayBefore && !options.dayBefore {
            await reminders.cancelTripReminders(kindSuffix: TripReminderPlanner.dayBeforeSuffix)
        }
        await replan()
    }

    func toggleDone(_ taskId: String) async {
        var state = self.state(for: taskId) ?? TripTaskState(taskId: taskId, isDone: false)
        state.isDone.toggle()
        state.doneAt = state.isDone ? now() : nil
        state.doneBy = state.isDone ? currentUserId : nil
        await write(apply: { $0.setState(state) }) {
            try await $0.provider.saveTaskState(state, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    /// 여행자 보험 연락처(짐 칸 「여행자 보험」) — 앞뒤 빈칸을 떼고, 비우면 칸을 지운다.
    func setInsuranceContact(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let value: String? = trimmed.isEmpty ? nil : trimmed
        guard value != trip.insuranceContact else { return }
        await write(apply: { $0.insuranceContact = value }) {
            try await $0.provider.updateInsuranceContact(value, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    func setAssignee(_ assignee: TripAssignee, for taskId: String) async {
        guard assignee != .unknown else { return }
        var state = self.state(for: taskId) ?? TripTaskState(taskId: taskId, isDone: false)
        state.assignee = assignee
        await write(apply: { $0.setState(state) }) {
            try await $0.provider.saveTaskState(state, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    func upsertBooking(_ booking: TripBooking) async {
        await write(apply: { trip in
            if let i = trip.bookings.firstIndex(where: { $0.id == booking.id }) { trip.bookings[i] = booking } else { trip.bookings.append(booking) }
        }) {
            try await $0.provider.saveBooking(booking, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    /// 직접 적은 할 일 넣기 · 고치기(시안 TB-Todo-Custom) — 이름은 앞뒤 빈칸을 뗀다.
    /// 담당은 그 일의 taskStates 에 — 새 일을 「담당 없음」으로 넣으면 상태를 쓰지 않는다.
    func saveCustomTask(_ task: TripCustomTask, assignee: TripAssignee) async {
        var task = task
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.title.isEmpty, assignee != .unknown else { return }
        let current = state(for: task.taskId)
        var changedState: TripTaskState?
        if current != nil || assignee != .unassigned {
            var next = current ?? TripTaskState(taskId: task.taskId, isDone: false)
            next.assignee = assignee
            changedState = next == current ? nil : next
        }
        await write(apply: { trip in
            if let i = trip.customTasks.firstIndex(where: { $0.id == task.id }) { trip.customTasks[i] = task } else { trip.customTasks.append(task) }
            if let changedState { trip.setState(changedState) }
        }) {
            try await $0.provider.saveCustomTask(task, state: changedState, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    /// 직접 적은 할 일 지우기 — 체크 · 담당도 같이.
    func removeCustomTask(id: String) async {
        await write(apply: { trip in
            trip.customTasks.removeAll { $0.id == id }
            trip.taskStates.removeAll { $0.taskId == "custom-\(id)" }
        }) {
            try await $0.provider.deleteCustomTask(id, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    func removeBooking(id: String) async {
        await write(apply: { $0.bookings.removeAll { $0.id == id } }) {
            try await $0.provider.deleteBooking(id, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    func upsertMove(_ move: TripMove) async {
        await write(apply: { trip in
            if let i = trip.moves.firstIndex(where: { $0.id == move.id }) { trip.moves[i] = move } else { trip.moves.append(move) }
            trip.moves.sort { $0.startAt < $1.startAt }
        }) {
            try await $0.provider.saveMove(move, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    func removeMove(id: String) async {
        await write(apply: { $0.moves.removeAll { $0.id == id } }) {
            try await $0.provider.deleteMove(id, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    /// 넣은 일정(관광 · 식당) 추가·고치기 — 같은 id 면 고친다.
    func upsertPlan(_ plan: TripPlan) async {
        var plan = plan
        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plan.name.isEmpty, plan.kind != .unknown, Trip.isDayKey(plan.day) else { return }
        let saved = plan
        await write(apply: { trip in
            if let i = trip.plans.firstIndex(where: { $0.id == saved.id }) { trip.plans[i] = saved } else { trip.plans.append(saved) }
            trip.plans.sort(by: TripPlan.inOrder)
        }) {
            try await $0.provider.savePlan(saved, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    func removePlan(id: String) async {
        await write(apply: { $0.plans.removeAll { $0.id == id } }) {
            try await $0.provider.deletePlan(id, tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    /// 도시·날짜 고치기 — 예약·체크는 그대로.
    func updateTripInfo(city: String, startDay: String, endDay: String) async {
        let name = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, startDay <= endDay else { return }
        await write(apply: { trip in
            trip.city = name
            trip.startDay = startDay
            trip.endDay = endDay
        }) {
            try await $0.provider.updateTripInfo(city: name, startDay: startDay, endDay: endDay,
                                                 tripId: $0.trip.id, babyId: $0.trip.babyId, userId: $0.ownerUserId)
        }
    }

    /// 화면에 먼저 반영 → 그 칸만 저장 → 실패하면 되돌리고 알림 · 성공하면 알림을 다시 건다.
    private func write(apply: (inout Trip) -> Void, save: (TripDetailViewModel) async throws -> Void) async {
        let before = trip
        var next = trip
        apply(&next)
        next.updatedAt = now()
        trip = next
        do {
            try await save(self)
            errorMessage = nil
        } catch {
            AppLogger.travel.error("여행 저장 실패: \(error.localizedDescription, privacy: .public)")
            trip = before
            errorMessage = "저장하지 못했어요. 다시 해 주세요."
            return
        }
        await replan()
    }

    /// 앞의 다시 걸기가 끝난 뒤 지금 상태로 건다(줄 세우기).
    private func replan(cancelOnly: Bool = false) async {
        let previous = replanTask
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            if cancelOnly || self.isDeleted {
                await self.reminders.cancelTripReminders(tripId: self.trip.id)
                return
            }
            let list = TripReminderPlanner.reminders(trip: self.trip, tasks: self.rawTasks, states: self.trip.taskStates,
                                                     now: self.now(), calendar: self.calendar, options: self.reminderOptions)
            await self.reminders.replaceTripReminders(tripId: self.trip.id, with: list)
        }
        replanTask = task
        await task.value
    }
}

private extension Trip {
    mutating func setState(_ state: TripTaskState) {
        if let i = taskStates.firstIndex(where: { $0.taskId == state.taskId }) {
            taskStates[i] = state
        } else {
            taskStates.append(state)
        }
    }
}
