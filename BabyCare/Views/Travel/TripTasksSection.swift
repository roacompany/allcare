import SwiftUI

/// 할 일 칸(시안 「여행: 할 일」) — 담당 거르기 알약 · 주(월요일 시작)로 묶은 목록 · D-day 와 빨강은 마감에만(마감 3일 전부터).
/// TravelList 안에서 줄 여러 개를 낸다.
struct TripTasksSection: View {
    let vm: TripDetailViewModel
    /// 여행 공간에서만 — 담당으로 거르기.
    var filter: Binding<TripAssigneeFilter>?
    /// 줄이 여는 창 — 목록에 단다(TravelSheets · 줄에 달면 그 줄이 그려질 때까지 안 뜬다).
    var sheets: Binding<TravelSheets> = .constant(TravelSheets())
    /// 여행 중 「끝낸 할 일 n개」 — 접어 둔다(269 · 시안 TB-Todo-After).
    @State private var showsDone = false

    var body: some View {
        let all = vm.tasks
        let tasks = filter.map { $0.wrappedValue.apply(all, states: vm.trip.taskStates) } ?? all
        if let filter, !all.isEmpty {
            TripAssigneeChips(selection: filter, counts: chipCounts(all))
                .padding(.vertical, 10)
                .travelRow()
        }
        if vm.childLoadFailed {
            Label("아기 기록을 불러오지 못해 이유식·배시넷 안내가 빠졌을 수 있어요.", systemImage: "exclamationmark.circle")
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
                .padding(.vertical, 8)
                .travelRow()
        }
        TravelBandRow()
        if tasks.isEmpty {
            Text(all.isEmpty ? "예약 칸에서 항공편·숙소·렌터카를 추가하면 규칙에 맞는 할 일과 마감이 생겨요."
                             : "이 담당으로 정한 할 일이 없어요.")
                .travelFont(14)
                .foregroundStyle(TravelStyle.sub)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .travelRow()
            addCustomButton
        } else {
            let list = TripTaskPrepList.build(tasks: tasks, states: vm.trip.taskStates, trip: vm.trip, now: vm.today, calendar: vm.calendar)
            ForEach(Array(list.groups.enumerated()), id: \.element.range) { index, group in
                if index > 0 { TravelBandRow() }
                TravelSectionHeader(title: group.title, trailing: group.range, minHeight: list.done.isEmpty ? 40 : 44)
                    .travelRow()
                ForEach(group.tasks) { task in
                    row(task)
                }
            }
            addCustomButton
            if !list.past.isEmpty {
                if !list.groups.isEmpty { TravelBandRow() }
                TravelSectionHeader(title: "출발 전에 하지 못했어요", trailing: "홈에서는 뺐어요")
                    .travelRow()
                Text("이미 했다면 체크해 두세요.")
                    .travelFont(13)
                    .foregroundStyle(TravelStyle.sub)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .travelRow()
                ForEach(list.past) { task in
                    row(task, isPast: true)
                }
            }
            if !list.done.isEmpty {
                TravelBandRow()
                Button {
                    showsDone.toggle()
                } label: {
                    HStack {
                        Text("끝낸 할 일 \(list.done.count)개")
                            .travelFont(15)
                            .foregroundStyle(TravelStyle.ink)
                        Spacer(minLength: 8)
                        Image(systemName: showsDone ? "chevron.up" : "chevron.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(TravelStyle.sub)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityValue(showsDone ? "펼침" : "접힘")
                .travelRow()
                if showsDone {
                    ForEach(list.done) { task in
                        row(task)
                    }
                }
            }
            Color.clear
                .frame(height: 12)
                .travelRow()
        }
    }

    /// 「+ 할 일 직접 적기」 — 목록 끝(위 1px 선 · 높이 48 · 파랑 15 굵게).
    private var addCustomButton: some View {
        Button {
            sheets.wrappedValue.customTask = .new
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 22)
                Text("할 일 직접 적기")
                    .travelFont(15, .semibold)
            }
            .foregroundStyle(TravelStyle.primary)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .overlay(alignment: .top) { TravelHairline() }
        .accessibilityIdentifier("trip.tasks.addCustom")
        .travelRow()
    }

    private func row(_ task: TripTask, isPast: Bool = false) -> some View {
        TripTaskRow(task: task, state: vm.state(for: task.id), now: vm.today, calendar: vm.calendar, isPast: isPast,
                    onToggle: { Task { await vm.toggleDone(task.id) } },
                    onAssign: { a in Task { await vm.setAssignee(a, for: task.id) } },
                    onOpen: {
                        if task.key == nil {
                            if let custom = vm.trip.customTasks.first(where: { $0.taskId == task.id }) { sheets.wrappedValue.customTask = .edit(custom) }
                        } else if let key = task.key {
                            sheets.wrappedValue.ruleCard = TripRuleCatalog.card(key)
                        }
                    })
            .travelRow()
    }

    /// 알약 옆 숫자 — 「전체 13」 · 「담당 없음 4」(안 끝난 일만).
    private func chipCounts(_ all: [TripTask]) -> [TripAssigneeFilter: Int] {
        let open = all.filter { vm.state(for: $0.id)?.isDone != true }
        return [.all: open.count,
                .unassigned: TripAssigneeFilter.unassigned.apply(open, states: vm.trip.taskStates).count]
    }
}

/// 할 일 한 줄(시안) — 위 1px 선 · 체크 22 · 제목 15 · 담당 칩(19) 옆에 설명·마감 줄(13) · 오른쪽 D-day 14 굵게.
struct TripTaskRow: View {
    let task: TripTask
    let state: TripTaskState?
    let now: Date
    let calendar: Calendar
    /// 지난 일(269) — 흐린 제목 · 「…로 지났어요」 한 줄 · D-day 없음.
    var isPast = false
    let onToggle: () -> Void
    let onAssign: (TripAssignee) -> Void
    let onOpen: () -> Void

    private var isDone: Bool { state?.isDone == true }

    /// 안 지난 마감 먼저 · 지난 마감은 뒤에 「가는 편 마감은 지났어요」(시안 TB-Todo-After).
    private var upcoming: [TripDeadline] { TripTask.upcoming(task.deadlines, now: now) }
    private var passed: [TripDeadline] { task.deadlines.filter { $0.at < now } }

    /// D-day 에 쓸 마감 — 아직 안 지난 첫 마감(다 지났으면 D-day 없음 · 「…은 지났어요」만).
    private var focusDeadline: TripDeadline? { upcoming.first }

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
                    .foregroundStyle(isDone ? TravelStyle.sub : (isPast ? TravelStyle.muted : TravelStyle.ink))
                HStack(alignment: .top, spacing: 6) {
                    TravelAssigneeChipMenu(state: state, small: true, onAssign: onAssign)
                    VStack(alignment: .leading, spacing: 2) {
                        if isPast {
                            Text(task.pastText(calendar: calendar))
                                .foregroundStyle(TravelStyle.sub)
                        } else {
                            lines
                        }
                    }
                    .travelFont(13)
                    .monospacedDigit()
                    .padding(.top, 1)
                }
            }
            Spacer(minLength: 8)
            if let d = focusDeadline, !isDone, !isPast {
                let n = TripTaskOrdering.dDay(to: d.at, now: now, calendar: calendar)
                Text(TripDateText.dDayText(n))
                    .travelFont(14, .bold)
                    .monospacedDigit()
                    .foregroundStyle(TripTaskOrdering.isUrgent(d.at, now: now, calendar: calendar) ? TravelStyle.red : TravelStyle.ink)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { TravelHairline() }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }

    @ViewBuilder
    private var lines: some View {
        if let detail = task.detail {
            Text(detail)
                .foregroundStyle(TravelStyle.sub)
        }
        ForEach(upcoming, id: \.self) { d in
            Text(d.line(calendar: calendar))
                .foregroundStyle(!isDone && TripTaskOrdering.isUrgent(d.at, now: now, calendar: calendar)
                                 ? TravelStyle.red : TravelStyle.sub)
        }
        ForEach(passed, id: \.self) { d in
            Text(d.passedText)
                .foregroundStyle(TravelStyle.sub)
        }
        if task.showsRecommended, upcoming.isEmpty {
            Text(TripDateText.recommended(task.recommendedOn, calendar: calendar))
                .foregroundStyle(TravelStyle.sub)
        }
        ForEach(task.openDeadlines, id: \.self) { leg in
            Text("\(leg) 마감: 출발 시각을 넣으면 나와요")
                .foregroundStyle(TravelStyle.sub)
        }
        if let note = task.childNote {
            Text(note)
                .foregroundStyle(task.childNoteIsAlert ? TravelStyle.red : TravelStyle.sub)
        }
    }
}

/// 규칙 카드(시안 Rule-Card) — 위 막대 「규칙 카드」 · 제목 20 굵게 · 「우리 아이」 빨간 상자 · 띠 · 규칙 내용 표(이름 칸 84 · #F7F8FA).
struct TripRuleCardSheet: View {
    let card: TripRuleCard
    let childNote: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(card.title)
                            .travelFont(20, .bold, tracking: -0.02)
                            .travelLineHeight(1.4, size: 20)
                            .foregroundStyle(TravelStyle.ink)
                        Text(card.summary)
                            .travelFont(15)
                            .travelLineHeight(1.5, size: 15)
                            .foregroundStyle(TravelStyle.body)
                        if let childNote {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("우리 아이")
                                    .travelFont(14, .semibold)
                                    .foregroundStyle(TravelStyle.red)
                                Text(childNote)
                                    .travelFont(14)
                                    .travelLineHeight(1.5, size: 14)
                                    .foregroundStyle(TravelStyle.body)
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(TravelStyle.redSoft))
                            .padding(.top, 8)
                        }
                    }
                    .padding(.horizontal, TravelStyle.gutter)
                    .padding(.top, 16)
                    .padding(.bottom, 20)
                    TravelStyle.band.frame(height: TravelStyle.bandHeight)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("규칙 내용")
                            .travelFont(16, .semibold)
                            .foregroundStyle(TravelStyle.ink)
                        VStack(spacing: 0) {
                            if let exception = card.exception { tableRow("예외") { cellText(exception) } }
                            if let penalty = card.penalty { tableRow("위반 시") { cellText(penalty, weight: .semibold) } }
                            tableRow("근거") {
                                VStack(alignment: .leading, spacing: 0) {
                                    if card.sources.isEmpty {
                                        cellText("규칙이 아니라 챙기면 좋은 일이에요.")
                                    }
                                    ForEach(card.sources, id: \.self) { source in
                                        Link(destination: source.url) {
                                            TravelLinkLabel(text: source.title, systemImage: "arrow.up.right")
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                }
                            }
                            if let checked = card.sources.first?.checkedOn {
                                tableRow("확인일") {
                                    VStack(alignment: .leading, spacing: 2) {
                                        cellText(checked)
                                            .monospacedDigit()
                                        Text("출처가 바뀌면 다시 확인하고 날짜를 고쳐요")
                                            .travelFont(12)
                                            .foregroundStyle(TravelStyle.sub)
                                    }
                                }
                            }
                        }
                        .overlay(alignment: .top) { TravelStyle.tableTop.frame(height: 1) }
                        Text("출발 전에 공식 안내를 한 번 더 확인해 주세요. 규칙은 바뀔 수 있어요.")
                            .travelFont(13)
                            .travelLineHeight(1.5, size: 13)
                            .foregroundStyle(TravelStyle.sub)
                    }
                    .padding(.horizontal, TravelStyle.gutter)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(TravelStyle.page)
            .navigationTitle("규칙 카드")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }

    /// 표 한 줄(시안: 이름 칸 84 · #F7F8FA · 13 회색 / 값 14 · 여백 12 · 아래 1px 선).
    private func tableRow<Value: View>(_ name: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(name)
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
                .padding(12)
                .frame(width: 84, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(TravelStyle.box)
            value()
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { TravelHairline() }
    }

    private func cellText(_ text: String, weight: Font.Weight = .regular) -> some View {
        Text(text)
            .travelFont(14, weight)
            .travelLineHeight(1.5, size: 14)
            .foregroundStyle(TravelStyle.ink)
    }
}

/// 담당으로 거르기(시안 여행: 할 일) — 알약 높이 36 · 모서리 18 · 테두리 #D5D9DF · 13 · 고르면 primary 테두리·글자 굵게.
/// 숫자 = 「전체 13」 · 「담당 없음 4」(빨강).
struct TripAssigneeChips: View {
    @Binding var selection: TripAssigneeFilter
    var counts: [TripAssigneeFilter: Int] = [:]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TripAssigneeFilter.allCases) { item in
                    let selected = item == selection
                    Button {
                        selection = item
                    } label: {
                        HStack(spacing: 3) {
                            Text(item.label)
                            if let n = counts[item], n > 0 {
                                Text("\(n)")
                                    .foregroundStyle(item == .unassigned ? TravelStyle.red : (selected ? TravelStyle.primary : TravelStyle.body))
                            }
                        }
                        .travelFont(13, selected ? .semibold : .regular)
                        .monospacedDigit()
                        .foregroundStyle(selected ? TravelStyle.primary : TravelStyle.body)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(TravelStyle.page))
                        .overlay(Capsule().strokeBorder(selected ? TravelStyle.primary : TravelStyle.pillBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}
