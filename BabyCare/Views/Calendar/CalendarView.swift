import SwiftUI

struct CalendarView: View {
    @Environment(CalendarViewModel.self) var calendarVM
    @Environment(ActivityViewModel.self) var activityVM
    @Environment(BabyViewModel.self) var babyVM
    @Environment(AuthViewModel.self) var authVM
    @Environment(TodoViewModel.self) var todoVM
    @Environment(HealthViewModel.self) var healthVM

    @State var editingActivity: Activity?
    /// 「삭제」를 눌렀다 — 지울지 묻는 중.
    @State var deletingActivity: Activity?
    /// 지우기 · 고치기가 안 된 까닭.
    @State var failureReason: String?
    @State var showRecording = false
    @State var showUpcomingChoice = false
    @State var upcomingSheet: UpcomingSheet?
    @State var showBabySelector = false

    let weekdays = CalendarViewModel.weekdayTitles
    let feedingColor = AppColors.feedingColor
    let sleepColor = AppColors.sleepColor
    let diaperColor = AppColors.diaperColor

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                VStack(spacing: 0) {
                    // 흰 머리(주 넘기기 · 날짜 칸) 아래로 회색 바탕 — 시안 캘린더
                    VStack(spacing: 0) {
                        weekHeader
                        weekGrid
                            .padding(.horizontal, 10)
                    }
                    .background(Board.surface.ignoresSafeArea(edges: .top))
                    .overlay(alignment: .bottom) { BoardDivider(inset: 0) }

                    dateHeader

                    eventsList
                }
                .background(Board.page)

                // FAB: 기록 추가
                addButton
            }
            .navigationTitle("캘린더")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if babyVM.babies.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showBabySelector = true
                        } label: {
                            HStack(spacing: 4) {
                                Text(babyVM.selectedBaby?.name ?? "아기")
                                    .font(.subheadline.weight(.medium))
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                            }
                        }
                        .confirmationDialog("아기 선택", isPresented: $showBabySelector, titleVisibility: .visible) {
                            ForEach(babyVM.babies) { baby in
                                Button(baby.name) {
                                    babyVM.selectBaby(baby)
                                }
                            }
                            Button("취소", role: .cancel) {}
                        }
                    }
                }
            }
            .task {
                calendarVM.followToday()
                await loadData()
            }
            .onChange(of: calendarVM.currentMonth) {
                Task { await loadWeek() }
            }
            .onChange(of: calendarVM.selectedDate) {
                AnalyticsService.shared.trackEvent(AnalyticsEvents.calendarDateSelect)
                Task { await loadDateData() }
            }
            .onChange(of: babyVM.selectedBaby?.id) {
                Task { await loadData() }
            }
            .sheet(item: $editingActivity) { activity in
                Group {
                    if activity.type.category == .solid {
                        MealEditSheet(activity: activity, onSave: { change(activity, to: $0) },
                                      onDelete: { change($0, to: nil) })
                    } else {
                        ActivityEditSheet(activity: activity) { change(activity, to: $0) }
                            .presentationDetents([.medium])
                    }
                }
                .onAppear {
                    // category = 영어 rawValue (한글 displayName 금지)
                    AnalyticsService.shared.trackEvent(
                        AnalyticsEvents.calendarRecordOpen,
                        parameters: [AnalyticsParams.category: activity.type.rawValue]
                    )
                }
            }
            .sheet(isPresented: $showRecording, onDismiss: {
                activityVM.resetForm()
                Task { await loadData() }   // 새로 적은 날에 점도 찍힌다
            }) {
                // ＋탭과 같은 기록 폼(라이브 v2.8.6) — 캘린더만 다른 UI를 여는 불일치 제거.
                RecordingView(isPresented: $showRecording, initialCategory: nil)
            }
            .deleteQuestion($deletingActivity, text: DeleteQuestion.record) { change($0, to: nil) }
            .failureAlert($failureReason)
        }
    }
}
