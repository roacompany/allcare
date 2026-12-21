import SwiftUI

/// 여행 공간 홈(시안 Main · Home-Flight · 캔버스 Version 84) — 여행 머리(도시 ⌄ · 수정 · D-day 칩 · 기간) ·
/// 오늘 떠나는 편 · 다음 일정(그날 예약·이동 + 아이 칩) · 출발 전 할 일 · 아이 요약.
/// 모양 = 시안 숫자 그대로(TravelStyle) — 흰 바탕 납작 칸 · 8px 회색 띠 · 16 굵은 머리말.
struct TravelHomeView: View {
    let vm: TripDetailViewModel
    let trips: [Trip]
    /// 여행의 아이 이름 — 메뉴 줄 「5.10(월)–5.14(금) · 첫째」(263).
    var childName: (Trip) -> String? = { _ in nil }
    let onSelect: (Trip) -> Void
    let onCreate: () -> Void
    /// 도시 ⌄ 메뉴 「여행 삭제」(확인 뒤 지운다).
    let onDelete: (Trip) -> Void
    /// 여행 수정 시트의 「여행 삭제」 — 없으면 그 버튼을 안 보인다.
    var onDeleteTrip: (() -> Void)?
    /// 「일정 전체」 — 일정 칸을 그날로 연다.
    let onShowSchedule: (Date) -> Void
    /// 「n개」 — 준비 칸 할 일(전체)로.
    let onShowTasks: () -> Void
    /// 「아이 정보」 — 아이 화면을 밀어 연다.
    let onShowChild: () -> Void
    /// 「아이가 아플 때」 — 여행 중 아이 칸 아래에서 밀어 연다(6 가).
    var onShowSick: () -> Void = {}

    @State private var editingInfo = false
    /// 「+ 일정 추가」 · 「오늘 밤」 숙소 — 일정 칸과 같은 넣는 창(272).
    @State private var entry = TripEntryState()

    var body: some View {
        let summary = TravelHomeSummary.build(tasks: vm.tasks, states: vm.trip.taskStates, today: vm.today, calendar: vm.calendar)
        let days = vm.days
        let focus = TravelHomeSchedule.focusDay(days: days, today: vm.today, calendar: vm.calendar)
        let childNow = vm.childNow
        let traveling = vm.isTravelingNow
        TravelList {
            header
                .travelRow(top: 16, bottom: 18)
            if traveling {
                // 여행 중 — 아이 칸이 맨 위(시안 TB-Home-Trip). 리듬을 못 읽은 날에도 「아이가 아플 때」는 닿아야 한다(🩸 검토 2026-12-22).
                TravelBandRow()
                TravelSectionHeader(title: "아이", trailing: "아이 정보", action: onShowChild)
                    .travelRow()
                if childNow != nil {
                    childNowCard
                        .travelRow(bottom: vm.sickGuide == nil ? 14 : 0)
                } else {
                    childSummary
                        .travelRow(bottom: vm.sickGuide == nil ? 12 : 4)
                }
                if vm.sickGuide != nil {
                    Button(action: onShowSick) {
                        TravelLinkLabel(text: "아이가 아플 때")
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("travel.home.sick")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .travelRow(bottom: 6)
                }
            }
            TripStatusRows(vm: vm)
            if let flight = vm.todayFlight {
                TravelBandRow()
                TravelFlightSections(vm: vm, flight: flight)
            }
            if let focus {
                TravelBandRow()
                scheduleSection(focus, days: days)
            }
            TravelBandRow()
            taskSection(summary, days: days)
            if !traveling {
                TravelBandRow()
                TravelSectionHeader(title: "아이", trailing: "아이 정보", action: onShowChild)
                    .travelRow()
                childSummary
                    .travelRow(bottom: 12)
            }
        }
        .refreshable {
            await vm.refreshFlightStatus()
        }
        .tripEntrySheets(vm: vm, state: $entry)
        .sheet(isPresented: $editingInfo) {
            TripCreateSheet(editing: vm.trip, calendar: vm.calendar, onDelete: onDeleteTrip) { city, startDay, endDay in
                Task { await vm.updateTripInfo(city: city, startDay: startDay, endDay: endDay) }
            }
        }
    }

    // MARK: - 머리(시안 Main) — 도시 22 굵게 ⌄(여행 고르기) · 오른쪽 회색 「수정」 · 칩 「D-21」 + 기간 14

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Menu {
                    ForEach(trips) { trip in
                        // 이름 · 기간을 고친 뒤에도 지금 여행은 최신으로(목록은 열 때 읽은 사본).
                        let shown = trip.id == vm.trip.id ? vm.trip : trip
                        Button {
                            onSelect(trip)
                        } label: {
                            if trip.id == vm.trip.id {
                                Label {
                                    Text(shown.city)
                                    Text(TripHeaderText.menuLine(shown, childName: childName(trip), calendar: vm.calendar))
                                } icon: {
                                    Image(systemName: "checkmark")
                                }
                            } else {
                                Text(shown.city)
                                Text(TripHeaderText.menuLine(shown, childName: childName(trip), calendar: vm.calendar))
                            }
                        }
                    }
                    Divider()
                    Button {
                        onCreate()
                    } label: {
                        Label("새 여행 만들기", systemImage: "plus")
                    }
                    Button(role: .destructive) {
                        onDelete(vm.trip)
                    } label: {
                        Label("여행 삭제", systemImage: "trash")
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text(vm.trip.city)
                            .travelFont(22, .bold, tracking: -0.02)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(TravelStyle.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("여행 바꾸기, 지금 \(vm.trip.city)")
                Spacer(minLength: 8)
                Button {
                    editingInfo = true
                } label: {
                    Text("수정")
                        .travelFont(14)
                        .foregroundStyle(TravelStyle.sub)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("여행 수정")
                .accessibilityIdentifier("travel.editTrip")
            }
            HStack(alignment: .center, spacing: 8) {
                Text(TripHeaderText.badge(vm.trip, today: vm.today, calendar: vm.calendar))
                    .travelFont(13, .bold)
                    .foregroundStyle(TravelStyle.primary)
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .frame(minHeight: 24)
                    .background(RoundedRectangle(cornerRadius: 4).fill(TravelStyle.rangeBand))
                Text(TripHeaderText.homeDates(vm.trip, calendar: vm.calendar))
                    .travelFont(14)
                    .foregroundStyle(TravelStyle.body)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 다음 일정(시안 Main) — 머리 + 「일정 전체 ›」 · 그날 예약·이동 줄

    @ViewBuilder
    private func scheduleSection(_ day: Date, days: [Date]) -> some View {
        let plan = vm.itinerary.days.first { $0.date == day }
        let rows = plan?.homeLines ?? []
        TravelSectionHeader(title: TravelHomeSchedule.title(day: day, days: days, today: vm.today, calendar: vm.calendar),
                            trailing: "일정 전체", action: { onShowSchedule(day) })
            .travelRow()
        ForEach(rows) { row in
            TravelHomeScheduleLine(row: row)
                .travelRow(bottom: row.id == rows.last?.id && plan?.stay == nil ? 6 : 0)
        }
        if let stay = plan?.stay {
            TravelHomeStayLine(stay: stay) {
                entry.booking = vm.trip.bookings.first { $0.id == stay.bookingId }
            }
            .travelRow(bottom: rows.isEmpty ? 0 : 6)
        }
        if rows.isEmpty {
            HStack(spacing: 12) {
                Text(TravelHomeSchedule.emptyText(day: day, today: vm.today, calendar: vm.calendar))
                    .travelFont(14)
                    .foregroundStyle(TravelStyle.sub)
                Spacer(minLength: 0)
                Button {
                    entry.schedule = TripScheduleRequest(day: day)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                        Text("일정 추가")
                    }
                    .travelFont(14, .semibold)
                    .foregroundStyle(TravelStyle.primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 6).fill(TravelStyle.page))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(TravelStyle.primary, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("travel.home.addPlan")
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { TravelHairline() }
            .travelRow(bottom: 12)
        }
    }

    // MARK: - 출발 전 할 일(시안 Main) — 머리 + 「n개 ›」 · 앞 3개

    @ViewBuilder
    private func taskSection(_ summary: TravelHomeSummary, days: [Date]) -> some View {
        let rows = summary.homeRows
        TravelSectionHeader(title: TravelHomeSchedule.taskTitle(days: days, today: vm.today, calendar: vm.calendar),
                            trailing: "\(summary.openCount)개", action: onShowTasks)
            .travelRow()
        if rows.isEmpty, summary.pastCount == 0 {
            Text(vm.tasks.isEmpty ? "예약을 추가하면 할 일과 마감이 생겨요." : "할 일을 모두 끝냈어요.")
                .travelFont(14)
                .foregroundStyle(TravelStyle.sub)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { TravelHairline() }
                .travelRow(bottom: 4)
        } else {
            ForEach(rows) { task in
                TravelHomeTaskRow(task: task, state: vm.state(for: task.id), now: vm.today, calendar: vm.calendar,
                                  onToggle: { Task { await vm.toggleDone(task.id) } },
                                  onAssign: { a in Task { await vm.setAssignee(a, for: task.id) } })
                    .travelRow(bottom: task.id == rows.last?.id && summary.pastCount == 0 ? 4 : 0)
            }
        }
        if summary.pastCount > 0 {
            // 지난 일은 홈에서 빼고 준비로 보낸다(269 · 시안 TB-Home-Trip)
            Button(action: onShowTasks) {
                HStack(spacing: 8) {
                    Text("출발 전에 하지 못한 할 일 \(summary.pastCount)개는 준비에 있어요")
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                }
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .overlay(alignment: .top) { TravelHairline() }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("travel.home.pastTasks")
            .travelRow(bottom: 4)
        }
    }

    // MARK: - 아이 요약(시안: 이름 칸 112 · 14 · 줄 사이 4)

    private var childSummary: some View {
        let start = Trip.date(fromDayKey: vm.trip.startDay, calendar: vm.calendar) ?? vm.today
        return VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 4) {
                childLine("출발일 월령", "\(TravelChildText.months(at: start, birthDate: vm.child.birthDate, calendar: vm.calendar))개월")
                childLine("낮잠", TravelChildText.napStarts(vm.rhythm))
                childLine("밤잠", vm.rhythm?.bedtimeMinute.map(TravelChildText.clock) ?? "기록 없음")
            }
            Text(childFootnote)
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 여행 중 아이 칸 — 다음 낮잠(26 굵게 · 「n분 뒤」 파랑) · 띠 아래 다음 수유 · 밤잠 · 「최근 7일 기록으로 계산했어요」.
    /// 「n분 뒤」가 흘러가도록 1분마다 다시 그린다.
    private var childNowCard: some View {
        TimelineView(.everyMinute) { _ in
            let card = vm.childNow
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    if let nap = card?.nap {
                        HStack(alignment: .firstTextBaseline) {
                            Text("다음 낮잠")
                                .travelFont(13)
                                .foregroundStyle(TravelStyle.sub)
                            Spacer(minLength: 8)
                            Text(nap.wait)
                                .travelFont(13, .semibold)
                                .foregroundStyle(TravelStyle.primary)
                                .monospacedDigit()
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(nap.clock)
                                .travelFont(26, .bold, tracking: -0.02)
                                .foregroundStyle(TravelStyle.ink)
                                .monospacedDigit()
                            Text(nap.length)
                                .travelFont(15)
                                .foregroundStyle(TravelStyle.body)
                        }
                        .padding(.top, 2)
                    }
                    let rows = [("다음 수유", card?.feed), ("밤잠", card?.bedtime)].compactMap { label, value in value.map { (label, $0) } }
                    if !rows.isEmpty {
                        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 6) {
                            ForEach(rows, id: \.0) { label, value in
                                GridRow {
                                    Text(label)
                                        .foregroundStyle(TravelStyle.sub)
                                        .frame(width: 76, alignment: .leading)
                                    Text(value)
                                        .foregroundStyle(TravelStyle.ink)
                                        .monospacedDigit()
                                }
                                .travelFont(14)
                            }
                        }
                        .padding(.top, card?.nap == nil ? 0 : 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .top) {
                            if card?.nap != nil { Rectangle().fill(TravelStyle.cardBorder).frame(height: 1) }
                        }
                        .padding(.top, card?.nap == nil ? 0 : 12)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(TravelStyle.box))
                Text(childFootnote)
                    .travelFont(13)
                    .foregroundStyle(TravelStyle.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func childLine(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .travelFont(14)
                .foregroundStyle(TravelStyle.sub)
                .frame(width: 112, alignment: .leading)
            Text(value)
                .travelFont(14)
                .foregroundStyle(TravelStyle.ink)
                .monospacedDigit()
        }
    }

    private var childFootnote: String {
        if vm.childLoadFailed { return "아기 기록을 불러오지 못했어요." }
        if vm.rhythm?.isRough == true { return "최근 7일 기록으로 계산했어요 · 기록이 적어 대략이에요" }
        return "최근 7일 기록으로 계산했어요"
    }
}

/// 「오늘 밤 {숙소}」 줄(시안 TB-Home-Trip) — 침대 · 회색 「오늘 밤」 + 숙소 이름 굵게 · 아래 「내일 … 옮겨요」.
struct TravelHomeStayLine: View {
    let stay: Itinerary.Stay
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "bed.double")
                    .font(.system(size: 17))
                    .foregroundStyle(TravelStyle.sub)
                    .frame(width: 20, height: 20)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    (Text("오늘 밤 ").foregroundStyle(TravelStyle.sub)
                        + Text(stay.name).fontWeight(.semibold).foregroundStyle(TravelStyle.ink))
                        .travelFont(15)
                        .multilineTextAlignment(.leading)
                    if let next = stay.next {
                        Text(next)
                            .travelFont(13)
                            .foregroundStyle(TravelStyle.sub)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { TravelHairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("travel.home.stay")
    }
}

/// 다음 일정 한 줄(시안 Main) — 위 1px 선 · 시각 46(14 굵게) · 제목 15 굵게(600) · 아래 13 회색 · 아이 칩(12 · #A15C00 · #FFF4E5).
struct TravelHomeScheduleLine: View {
    let row: Itinerary.HomeLine

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.clock)
                    .travelFont(14, .bold)
                    .foregroundStyle(row.isOpen ? TravelStyle.amber : TravelStyle.ink)
                    .monospacedDigit()
                if let note = row.clockNote {
                    Text(note)
                        .travelFont(11)
                        .foregroundStyle(TravelStyle.sub)
                }
            }
            .frame(width: 46, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .travelFont(15, .semibold)
                    .foregroundStyle(TravelStyle.ink)
                if let detail = row.detail {
                    Text(detail)
                        .travelFont(13)
                        .foregroundStyle(TravelStyle.sub)
                        .monospacedDigit()
                }
                if let note = row.childNote {
                    Text(note)
                        .travelFont(12)
                        .foregroundStyle(TravelStyle.amber)
                        .monospacedDigit()
                        .padding(.vertical, 3)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 4).fill(TravelStyle.amberSoft))
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { TravelHairline() }
        .accessibilityElement(children: .combine)
    }
}

/// 할 일 한 줄(시안 Main 「출발 전 할 일」) — 위 1px 선 · 체크 22 · 제목 15 · 담당 칩(19) + 마감 13 · 오른쪽 D-day 14 굵게.
struct TravelHomeTaskRow: View {
    let task: TripTask
    let state: TripTaskState?
    let now: Date
    let calendar: Calendar
    let onToggle: () -> Void
    var onAssign: ((TripAssignee) -> Void)?

    private var isDone: Bool { state?.isDone == true }

    /// 아직 안 지난 첫 마감 — 홈 남은 할 일은 안 지난 마감만 센다(spec 여행 중 홈 · 269).
    private var focusDeadline: TripDeadline? { TripTask.upcoming(task.deadlines, now: now).first }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                TravelCheckCircle(isOn: isDone)
                    .padding(.top, 1)
                    .travelHitPadding(horizontal: 11, vertical: 11)
            }
            .buttonStyle(.borderless)
            .travelHitArea(horizontal: 11, vertical: 11)
            .accessibilityLabel(isDone ? "완료 취소" : "완료로 표시")
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .travelFont(15)
                    .travelLineHeight(1.35, size: 15)
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? TravelStyle.sub : TravelStyle.ink)
                HStack(alignment: .center, spacing: 6) {
                    if let onAssign {
                        TravelAssigneeChipMenu(state: state, small: true, onAssign: onAssign)
                    } else {
                        TravelChip(text: TravelAssigneeChipText.text(state?.assignee),
                                   tone: TravelAssigneeChipText.isMissing(state?.assignee) ? .red : .neutral, small: true)
                    }
                    Group {
                        if let d = focusDeadline {
                            Text(d.line(calendar: calendar))
                        } else if let passed = task.deadlines.last {
                            Text(passed.passedText)
                        } else if let detail = task.detail {
                            Text(detail)
                        } else {
                            Text(TripDateText.recommended(task.recommendedOn, calendar: calendar))
                        }
                    }
                    .travelFont(13)
                    .foregroundStyle(TravelStyle.sub)
                    .monospacedDigit()
                    .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let d = focusDeadline, !isDone {
                Text(TripDateText.dDayText(TripTaskOrdering.dDay(to: d.at, now: now, calendar: calendar)))
                    .travelFont(14, .bold)
                    .monospacedDigit()
                    .foregroundStyle(TripTaskOrdering.isUrgent(d.at, now: now, calendar: calendar) ? TravelStyle.red : TravelStyle.ink)
            }
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { TravelHairline() }
    }
}
