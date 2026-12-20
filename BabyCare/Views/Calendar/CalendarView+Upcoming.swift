import SwiftUI

// MARK: - 앞날에 넣는 것

/// 앞날에는 수유나 잠 기록 대신 할 일과 병원 예약만 넣는다(점검표 177).
extension CalendarView {
    enum UpcomingSheet: Identifiable {
        case todo
        case hospitalVisit

        var id: Self { self }
    }

    var isFutureDaySelected: Bool {
        DayPolicy.isFuture(calendarVM.selectedDate, now: Date())
    }

    /// 추가 단추와 빈 화면의 단추가 같이 쓴다.
    func openAdd() {
        if isFutureDaySelected {
            showUpcomingChoice = true
        } else {
            openRecording()
        }
    }

    var upcomingChoiceTitle: String {
        "\(DateFormatters.shortDate.string(from: calendarVM.selectedDate))에 무엇을 넣을까요?"
    }

    @ViewBuilder
    var upcomingChoices: some View {
        Button("할 일") {
            todoVM.startAdding(dueDate: DayPolicy.morning(of: calendarVM.selectedDate))
            upcomingSheet = .todo
        }
        Button("병원 예약") { upcomingSheet = .hospitalVisit }
        Button("취소", role: .cancel) {}
    }

    @ViewBuilder
    func upcomingForm(_ sheet: UpcomingSheet) -> some View {
        switch sheet {
        case .todo:
            AddTodoView()
        case .hospitalVisit:
            HospitalVisitFormSheet(visit: nil, date: DayPolicy.morning(of: calendarVM.selectedDate)) { visit in
                saveHospitalVisit(visit)
            }
        }
    }

    func saveHospitalVisit(_ visit: HospitalVisit) {
        guard let userId = babyVM.resolvedUserId(auth: authVM) else { return }
        Task {
            await healthVM.saveHospitalVisit(visit, userId: userId)
            await loadData()
        }
    }

    /// 창이 닫힌 뒤 — 넣은 것이 그날 목록과 점에 바로 보이게 다시 불러온다.
    func upcomingFormClosed() {
        todoVM.resetForm()
        Task { await loadData() }
    }
}
