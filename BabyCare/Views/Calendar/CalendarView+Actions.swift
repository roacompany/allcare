import SwiftUI

extension CalendarView {
    // MARK: - Add Button (FAB)

    var addButton: some View {
        Button {
            openAdd()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(
                    Circle()
                        .fill(DS2.Color.accent)
                        .shadow(color: DS2.Color.accent.opacity(0.32), radius: 9, y: 6)
                )
        }
        .accessibilityLabel("기록 더하기")
        .padding(.trailing, 18)
        .padding(.bottom, 20)
        .confirmationDialog(upcomingChoiceTitle, isPresented: $showUpcomingChoice, titleVisibility: .visible) {
            upcomingChoices
        }
        .sheet(item: $upcomingSheet, onDismiss: upcomingFormClosed) { upcomingForm($0) }
    }

    // MARK: - Actions

    /// 고른 날로 기록 창을 연다 — 지난 날은 그날 정오에서 시작하고, 창을 닫을 때까지 그날에 적힌다.
    func openRecording() {
        calendarVM.followToday()   // 켜 둔 채 자정을 넘겼으면 「오늘」은 새 날이다
        activityVM.resetForm(day: calendarVM.selectedDate, knownRecords: calendarVM.activitiesForDate)
        showRecording = true
    }

    /// 고치거나(updated) 지운다(nil) — 줄은 바로 바뀌고, 안 되면 제자리로 돌아오며 까닭이 뜬다.
    func change(_ activity: Activity, to updated: Activity?) {
        guard let userId = babyVM.resolvedUserId(auth: authVM) else { return }
        Task {
            let reason = await calendarVM.change(activity, to: updated) {
                if let updated {
                    await activityVM.updateActivity(updated, userId: userId)
                } else {
                    await activityVM.deleteActivity(activity, userId: userId)
                }
            }
            if let reason {
                failureReason = reason
            } else {
                await loadWeek()   // 그날의 마지막 기록을 지웠으면 점도 사라진다
            }
        }
    }

    func toggleTodo(_ todo: TodoItem) async {
        guard let userId = authVM.currentUserId else { return }
        await todoVM.toggleComplete(todo, userId: userId)
        // 로컬 업데이트
        if let index = calendarVM.todosForDate.firstIndex(where: { $0.id == todo.id }) {
            calendarVM.todosForDate[index].isCompleted.toggle()
        }
    }

    func loadData() async {
        await loadWeek()
        await loadDateData()
    }

    func loadWeek() async {
        guard let currentUserId = authVM.currentUserId,
              let userId = babyVM.resolvedUserId(auth: authVM),
              let babyId = babyVM.selectedBaby?.id else { return }
        await calendarVM.loadWeekActivities(userId: userId, babyId: babyId, currentUserId: currentUserId)
    }

    func loadDateData() async {
        guard let userId = babyVM.resolvedUserId(auth: authVM),
              let babyId = babyVM.selectedBaby?.id else { return }
        await calendarVM.loadActivitiesForDate(userId: userId, babyId: babyId)
    }
}
