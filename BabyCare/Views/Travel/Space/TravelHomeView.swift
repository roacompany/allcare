import SwiftUI

/// 여행 공간 홈(디자인 개선 2판 시안 여행 홈 · 캔버스 Version 19) — 머리(도시 ⌄ · 수정 · 큰 D-day · 날짜와 「4박 5일」) ·
/// 오늘 떠나는 편 · 다음 일정(시각 · 동그라미 그림 · 세로 선 · 주황 알림) · 출발 전 할 일 · 아이.
/// 모양 = 회색 바탕 위 흰 판(TravelCardList) · 판 머리 17 굵게 + 오른쪽 「›」.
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
        let traveling = vm.isTravelingNow
        TravelCardList {
            Section {
                header
                    .padding(.bottom, 8)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if traveling {
                // 여행 중 — 아이 판이 맨 위(시안 TB-Home-Trip). 리듬을 못 읽은 날에도 「아이가 아플 때」는 닿아야 한다(🩸 검토 2026-12-22).
                Section { childCard }
            }
            if vm.isDeleted || vm.errorMessage != nil {
                Section { TripStatusRows(vm: vm) }
            }
            if let flight = vm.todayFlight {
                Section { TravelFlightSections(vm: vm, flight: flight) }
            }
            if let focus {
                Section { scheduleSection(focus, days: days) }
            }
            Section { taskSection(summary, days: days) }
            if !traveling {
                Section { childCard }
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

    // MARK: - 머리(디자인 개선 2판) — 도시 28 굵게 ⌄(여행 고르기) · 오른쪽 진분홍 「수정」 · 큰 D-day 44 + 날짜 17 · 「4박 5일」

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
                    HStack(spacing: 6) {
                        Text(vm.trip.city)
                            .travelFont(28, .bold, tracking: -0.02)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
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
                        .travelFont(17)
                        .foregroundStyle(TravelStyle.primary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("여행 수정")
                .accessibilityIdentifier("travel.editTrip")
            }
            HStack(alignment: .center, spacing: 14) {
                Text(TripHeaderText.badge(vm.trip, today: vm.today, calendar: vm.calendar))
                    .font(.system(size: 44, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(TravelStyle.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TripHeaderText.dates(vm.trip, calendar: vm.calendar))
                        .travelFont(17, .semibold)
                        .foregroundStyle(TravelStyle.ink)
                        .monospacedDigit()
                    Text(TripHeaderText.nights(vm.trip, calendar: vm.calendar))
                        .travelFont(15)
                        .foregroundStyle(TravelStyle.sub)
                }
                .layoutPriority(1)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 다음 일정(디자인 개선 2판) — 판 머리 + 진분홍 「일정 전체 ›」 · 그날 예약·이동 줄을 세로 선으로 잇는다

    @ViewBuilder
    private func scheduleSection(_ day: Date, days: [Date]) -> some View {
        let plan = vm.itinerary.days.first { $0.date == day }
        let rows = plan?.homeLines ?? []
        TravelHomeCardHeader(title: TravelHomeSchedule.title(day: day, days: days, today: vm.today, calendar: vm.calendar),
                             trailing: "일정 전체", accent: true, action: { onShowSchedule(day) })
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            let isLast = index == rows.count - 1 && plan?.stay == nil
            TravelHomeScheduleLine(row: row, joinsAbove: index > 0, joinsBelow: !isLast)
                .travelRow(bottom: isLast ? 4 : 0, horizontal: 14)
        }
        if let stay = plan?.stay {
            TravelHomeStayLine(stay: stay, joinsAbove: !rows.isEmpty) {
                entry.booking = vm.trip.bookings.first { $0.id == stay.bookingId }
            }
            .travelRow(bottom: rows.isEmpty ? 0 : 4, horizontal: 14)
        }
        if rows.isEmpty {
            HStack(spacing: 12) {
                Text(TravelHomeSchedule.emptyText(day: day, today: vm.today, calendar: vm.calendar))
                    .travelFont(15)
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
                    .travelFont(15, .semibold)
                    .foregroundStyle(TravelStyle.primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(AppColors.accentSoft))
                    .contentShape(Capsule())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("travel.home.addPlan")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .travelRow(top: 12, bottom: 12)
        }
    }

    // MARK: - 출발 전 할 일(디자인 개선 2판) — 판 머리 + 「n개 ›」 · 앞 3개 · 회색 「담당 없음」 · 빨간 D-n

    @ViewBuilder
    private func taskSection(_ summary: TravelHomeSummary, days: [Date]) -> some View {
        let rows = summary.homeRows
        TravelHomeCardHeader(title: TravelHomeSchedule.taskTitle(days: days, today: vm.today, calendar: vm.calendar),
                             trailing: "\(summary.openCount)개", action: onShowTasks)
        if rows.isEmpty, summary.pastCount == 0 {
            Text(vm.tasks.isEmpty ? "예약을 추가하면 할 일과 마감이 생겨요." : "할 일을 모두 끝냈어요.")
                .travelFont(15)
                .foregroundStyle(TravelStyle.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .travelRow(top: 12, bottom: 14)
        } else {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, task in
                let isLast = index == rows.count - 1 && summary.pastCount == 0
                TravelHomeTaskRow(task: task, state: vm.state(for: task.id), now: vm.today, calendar: vm.calendar,
                                  showsDivider: index > 0,
                                  onToggle: { Task { await vm.toggleDone(task.id) } },
                                  onAssign: { a in Task { await vm.setAssignee(a, for: task.id) } })
                    .travelRow(bottom: isLast ? 4 : 0, horizontal: 14)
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
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(.tertiaryLabel))
                }
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .overlay(alignment: .top) {
                    if !rows.isEmpty { TravelHairline().padding(.leading, 36) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("travel.home.pastTasks")
            .travelRow(bottom: 4, horizontal: 14)
        }
    }

    // MARK: - 아이(디자인 개선 2판) — 판 머리 + 「아이 정보 ›」 · 이름 칸 96 · 15 · 줄 사이 8

    @ViewBuilder
    private var childCard: some View {
        TravelHomeCardHeader(title: "아이", trailing: "아이 정보", action: onShowChild)
        if vm.isTravelingNow, vm.childNow != nil {
            childNowCard
                .travelRow(top: 12, bottom: vm.sickGuide == nil ? 14 : 0)
        } else {
            childSummary
                .travelRow(top: 12, bottom: vm.sickGuide != nil && vm.isTravelingNow ? 4 : 14)
        }
        if vm.isTravelingNow, vm.sickGuide != nil {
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

    private var childSummary: some View {
        let start = Trip.date(fromDayKey: vm.trip.startDay, calendar: vm.calendar) ?? vm.today
        return VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 8) {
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
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BoardSegmentStyle.track))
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
                .travelFont(15)
                .foregroundStyle(TravelStyle.sub)
                .frame(width: 96, alignment: .leading)
            Text(value)
                .travelFont(15)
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

/// 판 머리(디자인 개선 2판) — 17 굵게 · 오른쪽 15 「…›」(일정 전체만 진분홍) · 아래 1px 선 · 판 폭 끝까지.
struct TravelHomeCardHeader: View {
    let title: String
    var trailing: String?
    var accent = false
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .travelFont(17, .semibold)
                .foregroundStyle(TravelStyle.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing, let action {
                Button(action: action) {
                    HStack(spacing: 4) {
                        Text(trailing)
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(accent ? TravelStyle.primary : Color(.tertiaryLabel))
                    }
                    .travelFont(15)
                    .foregroundStyle(accent ? TravelStyle.primary : AppColors.ink2)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
        .frame(minHeight: 48)
        .padding(.horizontal, TravelStyle.gutter)
        .overlay(alignment: .bottom) { TravelHairline() }
        .travelRow(horizontal: 0)
    }
}

/// 다음 일정 줄 앞 동그라미(시안 30 · 회색 바탕 · 그림 14).
struct TravelTimelineDisc: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(AppColors.ink2)
            .frame(width: 30, height: 30)
            .background(Circle().fill(BoardSegmentStyle.track))
            .accessibilityHidden(true)
    }

    static func symbol(_ mark: Itinerary.HomeLine.Mark) -> String {
        switch mark {
        case .flight: "airplane"
        case .car: "car.fill"
        case .stay: "bed.double.fill"
        case .move: "arrow.triangle.turn.up.right.diamond.fill"
        case .plan: "mappin"
        case .checkOut: "door.left.hand.open"
        }
    }
}

/// 동그라미끼리 잇는 세로 선(시안 2px #E5E5EA) — 위 줄 동그라미 아래에서 이 줄 동그라미 위까지.
struct TravelTimelineRail: View {
    let joinsAbove: Bool
    let joinsBelow: Bool
    /// 시각 칸 46 + 사이 10 + 동그라미 반 15 − 선 반 1.
    static let leading: CGFloat = 70

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(joinsAbove ? Color(.systemGray5) : .clear).frame(height: 12)
            Color.clear.frame(height: 32)
            Rectangle().fill(joinsBelow ? Color(.systemGray5) : .clear)
        }
        .frame(width: 2)
        .padding(.leading, Self.leading)
        .accessibilityHidden(true)
    }
}

/// 아이 알림 알약(시안 주황 · 13 굵게 · 세모 느낌표) — 「낮잠 14:10과 탑승이 겹쳐요」.
struct TravelWatchPill: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
            Text(text)
                .monospacedDigit()
                .multilineTextAlignment(.leading)
        }
        .travelFont(13, .semibold)
        .foregroundStyle(AppColors.watch)
        .padding(.vertical, 4)
        .padding(.leading, 7)
        .padding(.trailing, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AppColors.watchSoft))
    }
}

/// 「오늘 밤 {숙소}」 줄(시안 TB-Home-Trip) — 다음 일정 줄과 같은 꼴: 시각 칸 「오늘 밤」 · 침대 동그라미 · 숙소 이름 굵게 · 아래 「내일 … 옮겨요」.
struct TravelHomeStayLine: View {
    let stay: Itinerary.Stay
    var joinsAbove = false
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 10) {
                Text("오늘 밤")
                    .travelFont(13)
                    .foregroundStyle(TravelStyle.sub)
                    .frame(width: 46, alignment: .leading)
                    .padding(.top, 7)
                TravelTimelineDisc(symbol: "bed.double.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(stay.name)
                        .travelFont(15, .semibold)
                        .foregroundStyle(TravelStyle.ink)
                        .multilineTextAlignment(.leading)
                    if let next = stay.next {
                        Text(next)
                            .travelFont(13)
                            .foregroundStyle(TravelStyle.sub)
                            .monospacedDigit()
                    }
                }
                .padding(.top, 5)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) { TravelTimelineRail(joinsAbove: joinsAbove, joinsBelow: false) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("travel.home.stay")
    }
}

/// 다음 일정 한 줄(디자인 개선 2판) — 시각 46(15 굵게 · 아래 12 회색) · 동그라미 30 · 제목 15 굵게 · 아래 13 회색 · 주황 알약.
struct TravelHomeScheduleLine: View {
    let row: Itinerary.HomeLine
    var joinsAbove = false
    var joinsBelow = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.clock)
                    .travelFont(15, .semibold)
                    .foregroundStyle(row.isOpen ? AppColors.watch : TravelStyle.ink)
                    .monospacedDigit()
                if let note = row.clockNote {
                    Text(note)
                        .travelFont(12)
                        .foregroundStyle(TravelStyle.sub)
                }
            }
            .frame(width: 46, alignment: .leading)
            .padding(.top, 6)
            TravelTimelineDisc(symbol: TravelTimelineDisc.symbol(row.mark))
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
                    TravelWatchPill(text: note)
                        .padding(.top, 4)
                }
            }
            .padding(.top, 5)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) { TravelTimelineRail(joinsAbove: joinsAbove, joinsBelow: joinsBelow) }
        .accessibilityElement(children: .combine)
    }
}

/// 할 일 한 줄(디자인 개선 2판 「출발 전 할 일」) — 체크 24 · 제목 15 굵게 · 회색 담당 칩 + 마감 13 · 오른쪽 D-day 15 굵게(빨강은 마감 3일 전부터).
struct TravelHomeTaskRow: View {
    let task: TripTask
    let state: TripTaskState?
    let now: Date
    let calendar: Calendar
    var showsDivider = false
    let onToggle: () -> Void
    var onAssign: ((TripAssignee) -> Void)?

    private var isDone: Bool { state?.isDone == true }

    /// 아직 안 지난 첫 마감 — 홈 남은 할 일은 안 지난 마감만 센다(spec 여행 중 홈 · 269).
    private var focusDeadline: TripDeadline? { TripTask.upcoming(task.deadlines, now: now).first }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                TravelCheckCircle(isOn: isDone, size: 24)
                    .padding(.top, 1)
                    .travelHitPadding(horizontal: 10, vertical: 10)
            }
            .buttonStyle(.borderless)
            .travelHitArea(horizontal: 10, vertical: 10)
            .accessibilityLabel(isDone ? "완료 취소" : "완료로 표시")
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .travelFont(15, .semibold)
                    .travelLineHeight(1.35, size: 15)
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? TravelStyle.sub : TravelStyle.ink)
                HStack(alignment: .center, spacing: 6) {
                    if let onAssign {
                        TravelAssigneeChipMenu(state: state, small: true, missingTone: .neutral, onAssign: onAssign)
                    } else {
                        TravelChip(text: TravelAssigneeChipText.text(state?.assignee), tone: .neutral, small: true)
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
                    .travelFont(15, .semibold)
                    .monospacedDigit()
                    .foregroundStyle(TripTaskOrdering.isUrgent(d.at, now: now, calendar: calendar) ? AppColors.urgent : TravelStyle.ink)
                    .padding(.top, 1)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            if showsDivider { TravelHairline().padding(.leading, 36) }
        }
    }
}
