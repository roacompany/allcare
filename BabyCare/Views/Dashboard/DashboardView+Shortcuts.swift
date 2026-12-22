import SwiftUI

extension DashboardView {
    // MARK: - Weekly Insights Card — 이번 주 하이라이트(159 색 · 18 같은 발열 일수)

    @ViewBuilder
    var weeklyInsightsCard: some View {
        let lines = weeklyHighlightLines
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                BoardSectionHeader(title: "이번 주 하이라이트")

                VStack(spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                        if idx > 0 { BoardDivider() }
                        NavigationLink {
                            StatsView()
                        } label: {
                            BoardRow(title: line.display.title, subtitle: line.display.detail) {
                                BoardDisc(icon: line.icon, ink: Color(line.ink))
                            } trailing: {
                                if let change = line.display.change {
                                    Text(change)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(line.display.tone == .watch ? AppColors.watch : AppColors.ink2)
                                        .monospacedDigit()
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded {
                            AnalyticsService.shared.logInsightTapped(
                                metricKey: line.insight.metricKey,
                                category: line.insight.category.rawValue,
                                position: idx
                            )
                        })
                        .onAppear {
                            AnalyticsService.shared.logInsightShown(
                                metricKey: line.insight.metricKey,
                                category: line.insight.category.rawValue,
                                position: idx
                            )
                        }
                    }
                }
                .boardCard()
            }
            .accessibilityIdentifier("weeklyInsightsCardV1")
        }
    }

    /// 화면에 그릴 줄 — 발열은 지금 센 일수로 다시 쓰고, 열이 모두 지워진 줄은 뺀다.
    private var weeklyHighlightLines: [WeeklyHighlightLine] {
        let liveFever = activityVM.feverDaysThisWeek.count
        return activityVM.weeklyInsights.compactMap { insight in
            insight.display(liveFeverDays: liveFever).map { WeeklyHighlightLine(insight: insight, display: $0) }
        }
    }

    // MARK: - Prediction — 홈의 큰 숫자 하나(19 · 94)

    @ViewBuilder
    var predictionSection: some View {
        // 받는 중이면 자리만 잡는다(글은 가려진다) — 「수유 기록을 추가하면 …」이 잠깐 스치지 않게
        let isWaiting = activityVM.isWaitingForRecords
        let overdue = activityVM.isFeedingOverdue && !isWaiting
        let predictionText = isWaiting ? "약 2시간 후" : activityVM.nextFeedingText
        if predictionText != nil || activityVM.lastFeeding != nil || activityVM.todayFeedingCount == 0 {
            VStack(alignment: .leading, spacing: 0) {
                Label {
                    Text("다음 수유 예상")
                } icon: {
                    Image(systemName: overdue ? "exclamationmark.circle.fill" : "clock.fill")
                        .font(.caption)
                }
                .labelStyle(BoardInlineLabelStyle())
                .font(.caption.weight(.semibold))
                .foregroundStyle(overdue ? AppColors.urgent : DS2.Color.accent)

                if let predictionText {
                    Group {
                        PredictionNumber(text: predictionText, color: overdue ? AppColors.urgent : .primary)
                            .padding(.top, 8)
                        BoardSubtitle(activityVM.nextFeedingSubtitle)
                            .padding(.top, 6)
                    }
                    .redacted(reason: isWaiting ? .placeholder : [])
                    .accessibilityHidden(isWaiting)
                } else {
                    BoardSubtitle("수유 기록을 추가하면 다음 수유 시간을 예측해드려요")
                        .padding(.top, 8)
                }

                if let last = activityVM.lastFeeding, !isWaiting {
                    Divider()
                        .padding(.top, 14)
                    (Text("마지막").foregroundStyle(AppColors.ink2)
                     + Text("  ")
                     + Text(HomeLines.lastFeeding(last, now: Date())).foregroundStyle(.primary))
                        .font(.caption)
                        .monospacedDigit()
                        .padding(.top, 12)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 16)
            .boardHero()
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Summary Cards — 관심 항목 두 칸씩(150 · 162)

    var summaryCardsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            BoardSectionHeader(title: "관심 항목") {
                NavigationLink {
                    StatsView()
                } label: {
                    Text("전체 보기")
                }
            }

            healthStyleFavorites
        }
    }

    @ViewBuilder
    private var healthStyleFavorites: some View {
        let now = Date()
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            NavigationLink {
                StatsView()
            } label: {
                HealthStyleFavoriteCard(
                    icon: Activity.ActivityCategory.feeding.icon,
                    title: "수유",
                    value: "\(activityVM.todayFeedingCount)",
                    unit: "회",
                    supporting: HomeLines.feedingSupporting(lastFeedingStart: activityVM.lastFeeding?.startTime,
                                                            todayTotalMl: activityVM.todayTotalMl, now: now),
                    tint: Color(Activity.ActivityCategory.feeding.inkColor),
                    titleColor: AppColors.feedingEmphasis,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)

            Button { showIntakeToday = true } label: {
                HealthStyleFavoriteCard(
                    icon: Activity.ActivityCategory.solid.icon,
                    title: "섭취량",
                    value: activityVM.todayIntake.totalText,
                    unit: activityVM.todayIntake.unitText,
                    supporting: activityVM.todayIntake.partsText ?? "오늘 기록 없음",
                    detail: intakeIronText,
                    tint: Color(Activity.ActivityCategory.solid.inkColor),
                    titleColor: AppColors.solidEmphasis,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.intake")

            NavigationLink {
                StatsView()
            } label: {
                HealthStyleFavoriteCard(
                    icon: Activity.ActivityCategory.sleep.icon,
                    title: "수면",
                    value: sleepValueText,
                    supporting: HomeLines.sleepSupporting(
                        lastSleep: activityVM.lastSleep,
                        isSleepTimerRunning: activityVM.isTimerRunning(.sleep, babyId: babyVM.selectedBaby?.id),
                        now: now
                    ),
                    tint: Color(Activity.ActivityCategory.sleep.inkColor),
                    titleColor: AppColors.sleepEmphasis,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                StatsView()
            } label: {
                HealthStyleFavoriteCard(
                    icon: Activity.ActivityCategory.diaper.icon,
                    title: "기저귀",
                    value: "\(activityVM.todayDiaperCount)",
                    unit: "회",
                    supporting: diaperSupportingText(now: now),
                    tint: Color(Activity.ActivityCategory.diaper.inkColor),
                    titleColor: AppColors.diaperEmphasis,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)
        }
    }

    /// 「이유식 2끼에서 철분 0.4mg」 — 영양을 아는 끼니가 있을 때만.
    private var intakeIronText: String? {
        let day = activityVM.todayMealNutrients
        guard day.meals > 0 else { return nil }
        return "이유식 \(day.meals)끼에서 철분 \(NutrientText.iron(day.total.iron))"
    }

    private var sleepValueText: String {
        let dur = activityVM.todaySleepDuration
        if dur <= 0 { return "0분" }
        return dur.shortDuration
    }

    private func diaperSupportingText(now: Date) -> String {
        guard let last = activityVM.lastDiaper else { return "오늘 기록 없음" }
        return "마지막 \(last.startTime.timeAgo(now: now))"
    }
}

/// 이번 주 하이라이트 한 줄 — 그릴 글과 그림.
struct WeeklyHighlightLine: Identifiable {
    let insight: WeeklyInsightService.Insight
    let display: WeeklyInsightService.Insight.Display

    var id: UUID { insight.id }

    /// 무엇을 잰 줄인지 보이는 그림 — 열은 체온계, 약은 약, 잠은 달(시안).
    var icon: String { Self.kind(of: insight).icon }
    var ink: String { Self.kind(of: insight).inkColor }

    static func kind(of insight: WeeklyInsightService.Insight) -> Activity.ActivityType {
        switch insight.metricKey {
        case "health.fever": return .temperature
        case "health.medication": return .medication
        case "diaper.wet": return .diaperWet
        case "diaper.dirty": return .diaperDirty
        default:
            switch insight.category {
            case .feeding: return .feedingBottle
            case .sleep: return .sleep
            case .diaper: return .diaperWet
            case .health: return .temperature
            }
        }
    }
}

/// 「약 56분 후」 — 숫자는 28, 나머지 글은 15(앱스토어 판 관심 항목 숫자 크기 · PO 2026-12-22 「전부 텍스트 크기 줄여야할듯」). 숫자가 없는 글(「곧 수유 시간이에요」)은 15 로만.
struct PredictionNumber: View {
    let text: String
    var color: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(ValueRuns.split(text).enumerated()), id: \.offset) { _, run in
                if !run.number.isEmpty {
                    Text(run.number)
                        .font(.system(size: 28, weight: .semibold))
                }
                if !run.unit.isEmpty {
                    Text(run.unit)
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.leading, run.number.isEmpty ? 0 : 2)
                        .padding(.trailing, 4)
                }
            }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
