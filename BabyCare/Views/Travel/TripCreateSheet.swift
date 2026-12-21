import SwiftUI

/// 여행 만들기 · 수정 — 여행 일정 앱처럼(PO 2026-11-06 「여행일정 앱처럼... 제발....」 · 캔버스 시안 Trip-Edit).
/// 여행지 = 도시 칩(✕ 로 빼기 · 「+ 도시 추가」) · 여행 기간 = 달력에서 시작·끝 누르기 · 아래 고정 버튼(만들기 / 저장).
/// 저장 모양은 그대로 — city 는 「·」로 이은 글자(예: 「오사카·교토」) · startDay/endDay.
struct TripCreateSheet: View {
    let onCreate: (_ city: String, _ startDay: String, _ endDay: String) -> Void
    private let isEditing: Bool
    /// 고치는 여행 — 지우기 물음에 이름 · 기간을 적는다(55 · 264).
    private let editingTrip: Trip?
    /// 수정일 때만 — 내용 끝 빨간 「여행 삭제」(확인 뒤).
    private let onDelete: (() -> Void)?
    private let calendar: Calendar
    /// 연 때의 여행지 · 기간 — 다르면 닫기 전에 묻는다(255).
    private let initialCities: [String]
    private let initialSelection: TripDateRangeSelection

    @Environment(\.dismiss) private var dismiss
    @State private var cities: [String]
    @State private var selection: TripDateRangeSelection
    @State private var month: Date
    @State private var addingCity = false
    /// 도시마다 나라 — 일본 밖 새 도시면 만들기를 막는다(254 가).
    @State private var checker = TripCountryChecker()
    /// 기간을 바꿔 밖으로 나가는 예약 — 저장 전에 묻는다(270).
    @State private var asking: TripOutsideBookings?
    /// 물음 창이 닫힌 뒤에 할 저장 — 물음 위에서 바로 이 창까지 닫지 않는다.
    @State private var afterAsk: (() -> Void)?
    @State private var cityDraft = ""
    /// 「만들기」를 누른 뒤 나라 답을 기다리는 중 — 두 번 눌러도 한 번만 만든다(🩸 검토 2026-12-22).
    @State private var submitting = false
    @FocusState private var cityFocused: Bool

    /// 새 여행 — 여행지·기간은 비워 두고 이번 달 달력부터.
    init(calendar: Calendar = .current, onCreate: @escaping (_ city: String, _ startDay: String, _ endDay: String) -> Void) {
        self.onCreate = onCreate
        self.isEditing = false
        self.editingTrip = nil
        self.onDelete = nil
        self.calendar = calendar
        _cities = State(initialValue: [])
        _selection = State(initialValue: TripDateRangeSelection())
        initialCities = []
        initialSelection = TripDateRangeSelection()
        _month = State(initialValue: TripMonthGrid.monthStart(Date(), calendar: calendar))
    }

    /// 있는 여행 수정(예약·체크는 그대로).
    init(editing trip: Trip, calendar: Calendar = .current, onDelete: (() -> Void)? = nil,
         onSave: @escaping (_ city: String, _ startDay: String, _ endDay: String) -> Void) {
        self.onCreate = onSave
        self.isEditing = true
        self.editingTrip = trip
        self.onDelete = onDelete
        self.calendar = calendar
        let start = Trip.date(fromDayKey: trip.startDay, calendar: calendar)
        let end = Trip.date(fromDayKey: trip.endDay, calendar: calendar)
        _cities = State(initialValue: TripCityList.split(trip.city))
        _selection = State(initialValue: TripDateRangeSelection(start: start, end: end))
        initialCities = TripCityList.split(trip.city)
        initialSelection = TripDateRangeSelection(start: start, end: end)
        _month = State(initialValue: TripMonthGrid.monthStart(start ?? Date(), calendar: calendar))
    }

    /// 입력칸에 적고 아직 안 넣은 도시도 같이 친다(바로 「저장」을 눌러도 빠지지 않게).
    private var finalCities: [String] { TripCityList.adding(cityDraft, to: cities) }

    /// 고치기 전부터 있던 도시 — 나라를 묻지도 막지도 않는다(이미 만든 여행은 그대로 · PO 2026-12-21 「7:가」).
    private var kept: [String] { isEditing ? initialCities : [] }

    var body: some View {
        TripEntryScaffold(title: isEditing ? "여행 수정" : "여행 만들기", actionTitle: isEditing ? "저장" : "만들기",
                          canSubmit: TripEditForm.canSave(cities: finalCities, selection: selection, countries: checker.countries, kept: kept),
                          problem: TripEditForm.problem(cities: finalCities, selection: selection, countries: checker.countries, kept: kept),
                          isDirty: finalCities != initialCities || selection != initialSelection, onSubmit: submit) {
            destinations
            TripEntryBand()
            period
            if let trip = editingTrip, let onDelete {
                TripEntryDeleteButton(title: "여행 삭제", question: "이 여행을 삭제할까요?", confirmTitle: "여행 삭제",
                                      message: TripDeleteText.trip(trip, calendar: calendar), onDelete: onDelete)
            }
        }
        .onChange(of: cities, initial: true) { _, chosen in
            checker.check(chosen.filter { !kept.contains($0) })
        }
        .sheet(item: $asking, onDismiss: {
            afterAsk?()
            afterAsk = nil
        }) { ask in
            TripOutsideAskSheet(ask: ask) {
                afterAsk = { save(cities, start: ask.widenStart, end: ask.widenEnd) }
                asking = nil
            } onKeep: {
                if let start = selection.start, let end = selection.end {
                    afterAsk = { save(cities, start: start, end: end) }
                }
                asking = nil
            } onCancel: {
                asking = nil
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: - 여행지

    private var destinations: some View {
        TripEntrySection(title: "여행지") {
            TravelWrapLayout {
                ForEach(cities, id: \.self) { name in
                    TripCityChip(name: name) { cities.removeAll { $0 == name } }
                }
                TravelAddChip(title: "도시 추가") {
                    addingCity = true
                    cityFocused = true
                }
            }
            ForEach(TripEditForm.countryLines(cities: cities, countries: checker.countries, kept: kept), id: \.self) { line in
                Text(line)
                    .travelFont(13)
                    .foregroundStyle(TravelStyle.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if addingCity {
                TextField("도시 이름", text: $cityDraft)
                    .focused($cityFocused)
                    .submitLabel(.done)
                    .onSubmit(addDraft)
                    .tripEntryField()
                let suggestions = TripCityList.suggestions(excluding: cities)
                if !suggestions.isEmpty {
                    TravelWrapLayout {
                        ForEach(suggestions, id: \.self) { name in
                            TripChoiceChip(title: name, selected: false) {
                                cities = TripCityList.adding(name, to: cities)
                            }
                        }
                    }
                }
            }
        }
    }

    private func addDraft() {
        cities = TripCityList.adding(cityDraft, to: cities)
        cityDraft = ""
    }

    // MARK: - 여행 기간

    private var period: some View {
        TripEntrySection(title: "여행 기간") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                spanText
                    .travelFont(20, .bold, tracking: -0.02)
                    .monospacedDigit()
                if let start = selection.start, let end = selection.end {
                    Text(TripDateRangeText.nightsDays(start: start, end: end, calendar: calendar))
                        .travelFont(15)
                        .foregroundStyle(TravelStyle.sub)
                }
            }
            TripRangeCalendar(month: $month, selection: $selection, calendar: calendar)
        }
    }

    /// 「5.10(월) – 5.14(금)」 · 끝만 비면 「5.10(월) – 귀국일」 · 다 비면 「출발일 – 귀국일」(빈 자리는 흐린 글자).
    private var spanText: Text {
        switch (selection.start, selection.end) {
        case let (start?, end?):
            return Text(TripDateRangeText.span(start: start, end: end, calendar: calendar)).foregroundStyle(TravelStyle.ink)
        case let (start?, nil):
            return Text("\(TripDateText.day(start, calendar: calendar)) – ").foregroundStyle(TravelStyle.ink)
                + Text("귀국일").foregroundStyle(TravelStyle.faint)
        default:
            return Text("출발일 – 귀국일").foregroundStyle(TravelStyle.faint)
        }
    }

    /// 적던 도시도 칩으로 넣고, 묻는 중인 나라의 답을 기다린 뒤에 만든다 — 일본 밖이면 그 자리에서 막는다.
    private func submit() {
        guard !submitting else { return }
        submitting = true
        if !cityDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { addDraft() }
        let chosen = cities
        checker.check(chosen.filter { !kept.contains($0) })
        Task {
            await checker.settle(chosen)
            guard TripEditForm.canSave(cities: chosen, selection: selection, countries: checker.countries, kept: kept),
                  let start = selection.start, let end = selection.end else {
                submitting = false
                return
            }
            if let trip = editingTrip, let ask = TripEditForm.outsideBookings(trip: trip, start: start, end: end, calendar: calendar) {
                asking = ask
                submitting = false
                return
            }
            save(chosen, start: start, end: end)
        }
    }

    private func save(_ chosen: [String], start: Date, end: Date) {
        onCreate(TripCityList.join(chosen), Trip.dayKey(start, calendar: calendar), Trip.dayKey(max(end, start), calendar: calendar))
        dismiss()
    }
}

/// 도시 칩 — 회색 36 · 둥근 18 · 15 굵게 · ✕ 로 빼기(시안 Trip-Edit 여행지).
struct TripCityChip: View {
    let name: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(name)
                .travelFont(15, .semibold)
                .foregroundStyle(TravelStyle.ink)
                .lineLimit(1)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(TravelStyle.faint)
                    .frame(width: 24, height: 24)
                    .travelHitPadding(horizontal: 10, vertical: 10)
            }
            .buttonStyle(.plain)
            .travelHitArea(horizontal: 10, vertical: 10)
            .accessibilityLabel("\(name) 빼기")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 36)
        .background(Capsule().fill(TravelStyle.chip))
    }
}

/// 여행 기간 달력 — 일요일 시작 · 요일 일~토(일요일 빨강) · ‹ 2026년 11월 › · 칸 44 ·
/// 시작·끝 = primary 동그라미 흰 글씨 · 사이 = 연한 파랑 띠(시안 Trip-Edit).
struct TripRangeCalendar: View {
    @Binding var month: Date
    @Binding var selection: TripDateRangeSelection
    let calendar: Calendar

    private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]

    private var weeks: [[Date?]] {
        let cells = TripMonthGrid.cells(month: month, calendar: calendar)
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                monthButton(-1, systemImage: "chevron.left", label: "이전 달")
                Spacer()
                Text(TripMonthGrid.title(month, calendar: calendar))
                    .travelFont(16, .semibold)
                    .foregroundStyle(TravelStyle.ink)
                    .monospacedDigit()
                Spacer()
                monthButton(1, systemImage: "chevron.right", label: "다음 달")
            }
            .frame(height: 40)
            // 지연 그리기(LazyVGrid) 금지 — 달력이 화면 밖으로 밀리면 높이를 짐작해 위 칸으로 올라탄다(2026-11-06 실측).
            Grid(horizontalSpacing: 0, verticalSpacing: 4) {
                GridRow {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { index, name in
                        Text(name)
                            .travelFont(12)
                            .foregroundStyle(index == 0 ? TravelStyle.red : TravelStyle.sub)
                            .frame(maxWidth: .infinity, minHeight: 20)
                    }
                }
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    GridRow {
                        ForEach(Array(week.enumerated()), id: \.offset) { column, day in
                            if let day {
                                dayCell(day, column: column)
                            } else {
                                Color.clear.frame(height: 44)
                            }
                        }
                    }
                }
            }
        }
    }

    private func monthButton(_ step: Int, systemImage: String, label: String) -> some View {
        Button {
            month = TripMonthGrid.shift(month, by: step, calendar: calendar)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(TravelStyle.body)
                .frame(width: 44, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func dayCell(_ day: Date, column: Int) -> some View {
        let role = selection.role(of: day, calendar: calendar)
        let edge = role == .start || role == .end || role == .single
        return Button {
            selection.tap(day, calendar: calendar)
        } label: {
            ZStack {
                band(role)
                if edge {
                    Circle().fill(TravelStyle.primary).frame(width: 40, height: 40)
                }
                Text("\(calendar.component(.day, from: day))")
                    .travelFont(16, edge ? .bold : .regular)
                    .foregroundStyle(edge ? Color.white : (column == 0 ? TravelStyle.red : TravelStyle.ink))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TripDateText.day(day, calendar: calendar))
        .accessibilityAddTraits(edge ? [.isSelected] : [])
    }

    @ViewBuilder
    private func band(_ role: TripDateRangeSelection.Role) -> some View {
        switch role {
        case .inside:
            TravelStyle.rangeBand
        case .start:
            HStack(spacing: 0) {
                Color.clear
                TravelStyle.rangeBand
            }
        case .end:
            HStack(spacing: 0) {
                TravelStyle.rangeBand
                Color.clear
            }
        case .none, .single:
            Color.clear
        }
    }
}

/// 기간을 바꾸면 밖으로 나가는 예약 — 「오는 편이 새 기간 밖이에요」(270 · 시안 TB-Edit-Ask).
/// 기간을 넓혀 저장 · 이대로 저장(예약은 그대로 남아 예약 칸 「다른 날 예약」에 보인다) · 취소(고치던 창으로).
struct TripOutsideAskSheet: View {
    let ask: TripOutsideBookings
    let onWiden: () -> Void
    let onKeep: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(ask.title)
                        .travelFont(19, .bold, tracking: -0.02)
                        .foregroundStyle(TravelStyle.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(ask.message)
                        .travelFont(14)
                        .foregroundStyle(TravelStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(Array(ask.rows.enumerated()), id: \.element.id) { index, row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .travelFont(15, .semibold)
                                .foregroundStyle(TravelStyle.ink)
                            Text(row.detail)
                                .travelFont(13)
                                .foregroundStyle(TravelStyle.sub)
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .overlay(alignment: .bottom) {
                            if index < ask.rows.count - 1 {
                                Rectangle().fill(TravelStyle.cardBorder).frame(height: 1)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 8).fill(TravelStyle.box))
                VStack(spacing: 8) {
                    Button(ask.widenTitle, action: onWiden)
                        .buttonStyle(TripEntryPrimaryButtonStyle())
                        .accessibilityIdentifier("trip.outside.widen")
                    Button(action: onKeep) {
                        Text("이대로 저장")
                            .travelFont(16, .semibold)
                            .foregroundStyle(TravelStyle.ink)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(RoundedRectangle(cornerRadius: 6).fill(TravelStyle.chip))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trip.outside.keep")
                    Button(action: onCancel) {
                        Text("취소")
                            .travelFont(15)
                            .foregroundStyle(TravelStyle.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, TravelStyle.gutter)
            .padding(.top, 22)
            .padding(.bottom, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(TravelStyle.page)
    }
}
