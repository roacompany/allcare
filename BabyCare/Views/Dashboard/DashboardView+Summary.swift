import SwiftUI

extension DashboardView {
    // MARK: - Insight Cards

    /// 오늘의 인사이트 — 마지막 체온이 정상이면 「마지막 체온 36.8도」 줄을 맨 앞에 바로 그린다(160 · 불러온 뒤 적은 체온도 따라온다).
    var insightCardsSection: some View {
        DashboardInsightCards(
            insights: insightService.insights,
            temperatureLine: activityVM.temperatureStatus.insightLine(now: Date())
        )
    }

    // MARK: - Quick Actions

    var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            BoardSectionHeader(title: "빠른 기록")

            LazyVGrid(columns: gridColumns, spacing: 8) {
                ForEach(QuickRecordSettings.enabledTypes, id: \.self) { type in
                    QuickActionButton(type: type) {
                        await quickSave(type: type)
                    }
                }
            }
        }
    }

    // MARK: - Timeline

    var timelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            BoardSectionHeader(title: "오늘의 기록")

            if activityVM.isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                        .padding(.vertical, 32)
                    Spacer()
                }
                .boardCard()
            } else if activityVM.todayActivities.isEmpty {
                emptyTimelineView
            } else {
                let now = Date()
                VStack(spacing: 0) {
                    ForEach(activityVM.todayActivities) { activity in
                        if activity.id != activityVM.todayActivities.first?.id {
                            BoardDivider()
                        }
                        TimelineRow(activity: activity, now: now)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard activity.type != .unknown else { return }   // .unknown은 read-only — 편집 시트 진입 차단
                                editingActivity = activity
                            }
                            .contextMenu {
                                if activity.type != .unknown {
                                    Button {
                                        editingActivity = activity
                                    } label: {
                                        Label("시간 수정", systemImage: "pencil")
                                    }
                                }
                                Button(role: .destructive) { deletingActivity = activity } label: {
                                    Label("삭제", systemImage: "trash")
                                }
                            }
                    }
                }
                .boardCard()
            }
        }
    }

    var emptyTimelineView: some View {
        VStack(spacing: 12) {
            Image(systemName: "list.bullet.clipboard")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("활동이 없습니다")
                .font(.subheadline)
                .foregroundStyle(AppColors.ink2)
            Text("빠른 기록 버튼으로 첫 번째 기록을 추가해보세요")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .boardCard()
    }

}
