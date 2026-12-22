import SwiftUI

extension CalendarView {
    // MARK: - Date Header & Daily Summary

    /// 「12월 22일」 22/600 + 「오늘」 표, 그 아래 하루 요약 한 판 3칸(시안 캘린더).
    var dateHeader: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(DateFormatters.shortDate.string(from: calendarVM.selectedDate))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                if calendarVM.selectedDate.isToday {
                    BoardTag(text: "오늘", tone: .accent)
                }
                Spacer()
            }
            .padding(.horizontal, 20)

            // 일일 요약 (데이터가 있을 때만)
            if calendarVM.hasDailySummary {
                daySummaryCard
                    .padding(.horizontal, 16)
            }
        }
        .padding(.top, 18)
        .padding(.bottom, 6)
    }

    private var daySummaryCard: some View {
        HStack(spacing: 0) {
            summaryCell(
                category: .feeding,
                value: "\(calendarVM.feedingCount)회",
                detail: calendarVM.intake.displayText
            )
            summaryDivider
            summaryCell(
                category: .sleep,
                value: String(format: "%.1f시간", calendarVM.sleepHours),
                detail: nil
            )
            summaryDivider
            summaryCell(
                category: .diaper,
                value: "\(calendarVM.diaperCount)회",
                detail: nil
            )
        }
        .frame(minHeight: 62)
        .boardCard(radius: 18)
    }

    /// 칸 사이 세로 선 — 높이를 정해 둔다(늘어나는 선은 판을 화면 높이까지 키웠다 · 2026-12-22 맥 화면).
    private var summaryDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 0.5, height: 30)
    }

    func summaryCell(category: Activity.ActivityCategory, value: String, detail: String?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: category.icon)
                .font(.system(size: 16))
                .foregroundStyle(Color(category.inkColor))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(AppColors.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Events List

    var hasAnyEvents: Bool {
        !calendarVM.activitiesForDate.isEmpty ||
        !calendarVM.hospitalVisitsForDate.isEmpty ||
        !calendarVM.vaccinationsForDate.isEmpty ||
        !calendarVM.todosForDate.isEmpty
    }

    private var emptyDay: some View {
        isFutureDaySelected
            ? EmptyStateView(
                icon: "calendar.badge.plus",
                title: "일정 없음",
                message: "이 날짜에 일정이 없습니다.\n할 일이나 병원 예약을 넣어보세요.",
                actionTitle: "일정 추가",
                action: { openAdd() }
            )
            : EmptyStateView(
                icon: "calendar.badge.plus",
                title: "기록 없음",
                message: "이 날짜에 기록이 없습니다.\n아래 버튼으로 활동을 기록해보세요.",
                actionTitle: "기록 추가",
                action: { openAdd() }
            )
    }

    var eventsList: some View {
        Group {
            if calendarVM.isLoadingDate {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text("기록을 불러오는 중...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 40)
            } else if !hasAnyEvents {
                emptyDay
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    // 할 일
                    if !calendarVM.todosForDate.isEmpty {
                        Section {
                            ForEach(calendarVM.todosForDate) { todo in
                                CalendarTodoRow(todo: todo) {
                                    Task { await toggleTodo(todo) }
                                }
                                .calendarBoardRow(separatorInset: 58)
                            }
                        } header: {
                            CalendarSectionTitle(title: "할 일")
                        }
                    }

                    // 예방접종
                    if !calendarVM.vaccinationsForDate.isEmpty {
                        Section {
                            ForEach(calendarVM.vaccinationsForDate) { vax in
                                CalendarVaccinationRow(vaccination: vax)
                                    .calendarBoardRow(separatorInset: 58)
                            }
                        } header: {
                            CalendarSectionTitle(title: "예방접종")
                        }
                    }

                    // 병원 방문
                    if !calendarVM.hospitalVisitsForDate.isEmpty {
                        Section {
                            ForEach(calendarVM.hospitalVisitsForDate) { visit in
                                CalendarHospitalRow(visit: visit)
                                    .calendarBoardRow(separatorInset: 58)
                            }
                        } header: {
                            CalendarSectionTitle(title: "병원 방문")
                        }
                    }

                    // 활동 기록
                    if !calendarVM.activitiesForDate.isEmpty {
                        Section {
                            ForEach(calendarVM.activitiesForDate) { activity in
                                ActivityRow(activity: activity)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        guard activity.type != .unknown else { return }   // .unknown은 read-only — 편집 차단
                                        editingActivity = activity
                                    }
                                    .swipeToDelete { deletingActivity = activity }
                                    .swipeActions(edge: .leading) {
                                        if activity.type != .unknown {
                                            Button {
                                                editingActivity = activity
                                            } label: {
                                                Label("수정", systemImage: "pencil")
                                            }
                                            .tint(.blue)
                                        }
                                    }
                                    .calendarBoardRow(separatorInset: 60)
                            }
                        } header: {
                            CalendarSectionTitle(title: "활동 기록")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .contentMargins(.bottom, 80, for: .scrollContent)
                .listSectionSpacing(4)
            }
        }
    }
}

// MARK: - 판 모양 목록(시안 캘린더)

/// 목록 위 묶음 제목(20/600) — 판 밖 왼쪽 20.
struct CalendarSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(Color.primary)   // 묶음 머리글 기본(회색)을 덮는다 — .primary 는 그 회색을 따른다
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
            .listRowInsets(EdgeInsets(top: 18, leading: 4, bottom: 10, trailing: 4))
    }
}

extension View {
    /// 판 안 줄 — 여백은 줄이 직접 갖고, 줄 사이 선은 글이 시작하는 자리에서.
    func calendarBoardRow(separatorInset: CGFloat) -> some View {
        self
            .listRowInsets(EdgeInsets())
            .listRowBackground(Board.surface)
            .alignmentGuide(.listRowSeparatorLeading) { _ in separatorInset }
    }
}
