import SwiftUI

/// 「할 일 적기」 창(시안 TB-Todo-Custom) — 이름 · 담당 칩 · 날짜 칩(날짜 없음 · 출발 전날 · 다른 날) · 「추가」.
/// 이미 적은 일을 누르면 같은 창이 「할 일 수정」으로 열리고 아래에 삭제가 있다.
struct TripCustomTaskSheet: View {
    enum Target: Identifiable {
        case new
        case edit(TripCustomTask)

        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let task): return task.id
            }
        }
    }

    private enum DayChoice: Hashable { case none, beforeStart, other }

    let vm: TripDetailViewModel
    private let existing: TripCustomTask?
    private let initialTitle: String
    private let initialAssignee: TripAssignee
    private let initialDay: String?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var assignee: TripAssignee
    @State private var dayChoice: DayChoice
    @State private var otherDay: Date
    @FocusState private var titleFocused: Bool
    /// 새 할 일 id — 창을 열 때 정한다. 「추가」를 두 번 눌러도 하나(🩸 검토 2026-12-22: 누를 때마다 새 id 라 둘이 생겼다).
    @State private var newId = UUID().uuidString

    init(target: Target, vm: TripDetailViewModel) {
        self.vm = vm
        let cal = vm.calendar
        let beforeStart = TripCustomTaskForm.dayBeforeStart(vm.trip, calendar: cal)
        switch target {
        case .new:
            existing = nil
        case .edit(let task):
            existing = task
        }
        let task = existing
        initialTitle = task?.title ?? ""
        initialAssignee = task.flatMap { vm.state(for: $0.taskId)?.assignee }.flatMap { $0 == .unknown ? nil : $0 } ?? .unassigned
        initialDay = task?.day
        _title = State(initialValue: initialTitle)
        _assignee = State(initialValue: initialAssignee)
        let choice: DayChoice = task?.day == nil ? .none : (task?.day == beforeStart ? .beforeStart : .other)
        _dayChoice = State(initialValue: choice)
        let picked = task?.day.flatMap { Trip.date(fromDayKey: $0, calendar: cal) }
        _otherDay = State(initialValue: picked ?? cal.startOfDay(for: vm.today))
    }

    private var cal: Calendar { vm.calendar }

    /// 고른 날 — "yyyy-MM-dd" · 날짜 없음이면 nil.
    private var day: String? {
        switch dayChoice {
        case .none: return nil
        case .beforeStart: return TripCustomTaskForm.dayBeforeStart(vm.trip, calendar: cal)
        case .other: return Trip.dayKey(otherDay, calendar: cal)
        }
    }

    private var problem: String? { TripCustomTaskForm.problem(title: title) }

    private var isDirty: Bool {
        title != initialTitle || assignee != initialAssignee || day != initialDay
    }

    /// 다른 날 고르기 — 오늘(이미 고른 날이 더 앞이면 그날)부터 여행 마지막 날까지.
    private var dayRange: ClosedRange<Date>? {
        guard let end = Trip.date(fromDayKey: vm.trip.endDay, calendar: cal) else { return nil }
        let low = min(cal.startOfDay(for: vm.today), otherDay)
        return low <= end ? low...end : nil
    }

    var body: some View {
        TripEntryScaffold(title: existing == nil ? "할 일 적기" : "할 일 수정", actionTitle: existing == nil ? "추가" : "저장",
                          canSubmit: problem == nil, problem: title.isEmpty ? nil : problem, isDirty: isDirty) {
            let task = TripCustomTask(id: existing?.id ?? newId, title: title, day: day,
                                      createdAt: existing?.createdAt ?? vm.today)
            let chosen = assignee
            Task { await vm.saveCustomTask(task, assignee: chosen) }
            dismiss()
        } content: {
            TripEntrySection(title: "이름") {
                // 적는 중엔 흰 바탕 + 파란 테두리 1.5(시안) · 아니면 다른 넣는 창과 같은 회색 칸.
                TextField("할 일 이름", text: $title)
                    .focused($titleFocused)
                    .submitLabel(.done)
                    .travelFont(16)
                    .foregroundStyle(TravelStyle.ink)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(titleFocused ? TravelStyle.page : TravelStyle.chip))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(TravelStyle.primary, lineWidth: titleFocused ? 1.5 : 0))
                    .accessibilityIdentifier("trip.customTask.title")
            }
            TripEntrySection(title: "담당", top: 0) {
                TravelWrapLayout(spacing: 8) {
                    ForEach(TripAssignee.selectable, id: \.self) { a in
                        TripChoiceChip(title: a.label, selected: assignee == a) { assignee = a }
                    }
                }
            }
            TripEntrySection(title: "날짜", top: 0) {
                TravelWrapLayout(spacing: 8) {
                    TripChoiceChip(title: "날짜 없음", selected: dayChoice == .none) { dayChoice = .none }
                    if let before = TripCustomTaskForm.dayBeforeStartTitle(vm.trip, calendar: cal) {
                        TripChoiceChip(title: before, selected: dayChoice == .beforeStart) { dayChoice = .beforeStart }
                    }
                    TripChoiceChip(title: dayChoice == .other ? TripDateText.day(otherDay, calendar: cal) : "다른 날",
                                   selected: dayChoice == .other) { dayChoice = .other }
                }
                if dayChoice == .other {
                    Group {
                        if let dayRange {
                            DatePicker("날짜", selection: $otherDay, in: dayRange, displayedComponents: .date)
                        } else {
                            DatePicker("날짜", selection: $otherDay, displayedComponents: .date)
                        }
                    }
                    .datePickerStyle(.graphical)
                    .environment(\.calendar, cal)
                    .environment(\.timeZone, cal.timeZone)
                    .tint(TravelStyle.primary)
                }
            }
            if let existing {
                TripEntryDeleteButton(title: "할 일 삭제", question: "이 할 일을 삭제할까요?", confirmTitle: "삭제",
                                      message: "\(existing.title)\n체크와 담당도 함께 삭제돼요. \(TripDeleteText.undoable)") {
                    Task { await vm.removeCustomTask(id: existing.id) }
                }
            }
        }
        .onAppear { if existing == nil { titleFocused = true } }
    }
}
