import SwiftUI

/// 일정 추가 · 수정 창 맨 위 「종류」 — 이동 · 관광 · 식당(시안 TB-Plan-Ga). 고치는 창에서는 이동이 빠진다.
struct TripScheduleKindSection: View {
    /// nil = 이동.
    let selected: TripPlan.Kind?
    var showsMove = true
    let onPick: (TripPlan.Kind?) -> Void

    var body: some View {
        TripEntrySection(title: "종류") {
            TravelWrapLayout {
                if showsMove {
                    TripChoiceChip(title: "이동", selected: selected == nil) { onPick(nil) }
                }
                ForEach(TripPlan.Kind.selectable, id: \.self) { kind in
                    TripChoiceChip(title: kind.label, selected: selected == kind) { onPick(kind) }
                }
            }
        }
        .accessibilityIdentifier("trip.schedule.kind")
        TripEntryBand()
    }
}

/// 「일정 추가」(8 가) — 종류가 이동이면 지금 이동 창, 관광 · 식당이면 일정 창. 창을 닫지 않고 안에서 바뀐다.
struct TripScheduleAddSheet: View {
    let vm: TripDetailViewModel
    @State private var move: TripMove
    @State private var plan: TripPlan
    @State private var showsPlan = false
    /// 종류를 바꿨다 돌아와도 적던 것 — 바꾸면 창을 새로 그려 적던 것이 사라졌다(🩸 검토 2026-12-22).
    @State private var moveResume: TripMoveEditSheet.Resume?
    @State private var planResume: TripPlan?
    @State private var planDirty = false

    init(day: Date, vm: TripDetailViewModel) {
        self.vm = vm
        _move = State(initialValue: TripEntryDrafts.move(on: day, vm: vm))
        _plan = State(initialValue: TripPlanForm.newPlan(.sightseeing, day: day, calendar: vm.calendar))
    }

    var body: some View {
        if showsPlan {
            TripPlanEditSheet(plan: plan, vm: vm, resume: planResume, otherDirty: moveResume?.isDirty ?? false,
                              onChooseMove: { typed, dirty in
                                  planResume = typed
                                  planDirty = dirty
                                  showsPlan = false
                              }) { saved in
                Task { await vm.upsertPlan(saved) }
            }
        } else {
            TripMoveEditSheet(move: move, vm: vm, resume: moveResume, otherDirty: planDirty, onChoosePlan: { kind, typed in
                moveResume = typed
                plan.kind = kind
                planResume?.kind = kind
                showsPlan = true
            }) { saved in
                Task { await vm.upsertMove(saved) }
            }
        }
    }
}

/// 관광 · 식당 넣기(시안 TB-Plan-Ga) — 종류 · 장소(숙소 칩 · 다른 곳 찾기) · 날짜 · 시각.
/// 시각은 시각 고르기 창에서 「확인」을 눌러야 들어간다 — 안 넣으면 일정표에 「미정」(ADR 0001).
struct TripPlanEditSheet: View {
    let vm: TripDetailViewModel
    /// 새로 넣는 중이면 「이동」 칩 — 누르면 이동 창으로 바뀐다. nil 이면 고치는 창(이동 칩 없음 · 삭제 단추).
    /// 이동으로 바꿀 때 적던 값(시각은 넣었을 때만)과 처음과 달라졌나를 건넨다 — 돌아오면 그대로 이어 적는다.
    var onChooseMove: ((TripPlan, Bool) -> Void)?
    /// 다른 종류(이동)에 적던 것이 있나 — 있으면 이 창에서 닫을 때도 묻는다.
    var otherDirty = false
    let onSave: (TripPlan) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripPlan
    /// 고른 날(+ 넣은 시각).
    @State private var when: Date
    @State private var hasTime: Bool
    @State private var search = PlaceSearchModel()
    private let initial: TripPlan
    private let isNew: Bool

    /// resume = 종류를 바꿨다 돌아왔을 때 적던 값 · plan = 처음 값(닫을 때 묻는 기준).
    init(plan: TripPlan, vm: TripDetailViewModel, resume: TripPlan? = nil, otherDirty: Bool = false,
         onChooseMove: ((TripPlan, Bool) -> Void)? = nil, onSave: @escaping (TripPlan) -> Void) {
        self.vm = vm
        self.otherDirty = otherDirty
        self.onChooseMove = onChooseMove
        self.onSave = onSave
        isNew = !vm.trip.plans.contains { $0.id == plan.id }
        let start = resume ?? plan
        _draft = State(initialValue: start)
        let day = Trip.date(fromDayKey: start.day, calendar: vm.calendar) ?? vm.calendar.startOfDay(for: vm.today)
        _when = State(initialValue: start.time ?? day)
        _hasTime = State(initialValue: start.time != nil)
        initial = plan
    }

    private var cal: Calendar { vm.calendar }

    private var result: TripPlan {
        var p = draft
        p.day = Trip.dayKey(when, calendar: cal)
        p.time = hasTime ? when : nil
        return p
    }

    private var name: Binding<String> {
        Binding(get: { draft.name }, set: { draft = TripPlanForm.typing($0, into: draft) })
    }

    var body: some View {
        let problem = TripPlanForm.problem(draft)
        TripEntryScaffold(title: isNew ? "일정 추가" : "일정 수정", actionTitle: isNew ? "추가" : "저장",
                          canSubmit: problem == nil, problem: problem,
                          isDirty: otherDirty || TripPlanForm.changed(initial, result, countsKind: !isNew)) {
            onSave(result)
            dismiss()
        } content: {
            TripScheduleKindSection(selected: draft.kind, showsMove: onChooseMove != nil) { kind in
                if let kind { draft.kind = kind } else { onChooseMove?(result, TripPlanForm.changed(initial, result, countsKind: !isNew)) }
            }
            TripEntrySection(title: "장소") {
                TripPlaceField(title: "장소", text: name, choices: TripPlanForm.places(in: vm.trip, with: draft, calendar: cal),
                               showsAirports: false, search: search) { pick in
                    draft = TripPlanForm.picking(pick, into: draft)
                }
            }
            TripEntryBand()
            TripEntrySection(title: "날짜") {
                TripDayChips(days: vm.days, selection: $when, calendar: cal)
                TripOptionalTimeRow(title: "시각", hasValue: $hasTime, value: $when, calendar: cal)
            }
            if !isNew, let saved = vm.trip.plans.first(where: { $0.id == draft.id }) {
                TripEntryDeleteButton(title: "일정 삭제", question: "이 일정을 삭제할까요?", confirmTitle: "삭제",
                                      message: TripDeleteText.plan(saved, calendar: cal)) {
                    Task { await vm.removePlan(id: saved.id) }
                }
            }
        }
        .task { await search.bias(toCity: vm.trip.city) }
    }
}
