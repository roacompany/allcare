import SwiftUI

extension DashboardView {
    // MARK: - Weekly Insights Card

    @ViewBuilder
    var weeklyInsightsCard: some View {
        if !activityVM.weeklyInsights.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("이번 주 하이라이트")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                ForEach(Array(activityVM.weeklyInsights.enumerated()), id: \.element.id) { idx, insight in
                    NavigationLink {
                        StatsView()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: insightSymbol(for: insight.category))
                                .font(.body)
                                .foregroundStyle(insightColor(for: insight.category))
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(insight.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(insight.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if let changePercent = insight.changePercent, abs(changePercent) >= 5 {
                                Text("\(changePercent > 0 ? "↑" : "↓")\(Int(abs(changePercent).rounded()))%")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(changePercent > 0 ? Color.green : Color.red)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded {
                        AnalyticsService.shared.logInsightTapped(
                            metricKey: insight.metricKey,
                            category: insight.category.rawValue,
                            position: idx
                        )
                    })
                    .onAppear {
                        AnalyticsService.shared.logInsightShown(
                            metricKey: insight.metricKey,
                            category: insight.category.rawValue,
                            position: idx
                        )
                    }
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(.systemGroupedBackground))
            )
            .accessibilityIdentifier("weeklyInsightsCardV1")
        }
    }

    private func insightSymbol(for category: InsightCategory) -> String {
        switch category {
        case .feeding: return "fork.knife"
        case .sleep:   return "moon.zzz.fill"
        case .diaper:  return "drop.fill"
        case .health:  return "heart.fill"
        }
    }

    private func insightColor(for category: InsightCategory) -> Color {
        switch category {
        case .feeding: return feedingColor
        case .sleep:   return sleepColor
        case .diaper:  return diaperColor
        case .health:  return Color.red
        }
    }

    // MARK: - Prediction

    @ViewBuilder
    var predictionSection: some View {
        // 받는 중이면 자리만 잡는다(글은 가려진다) — 「수유 기록을 추가하면 …」이 잠깐 스치지 않게
        let isWaiting = activityVM.isWaitingForRecords
        if let predictionText = isWaiting ? "약 2시간 후" : activityVM.nextFeedingText {
            HStack(spacing: 12) {
                Image(systemName: activityVM.isFeedingOverdue
                       ? "exclamationmark.circle.fill"
                       : "clock.fill")
                    .font(.title3)
                    .foregroundStyle(activityVM.isFeedingOverdue ? .red : feedingColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("다음 수유 예상")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Group {
                        Text(predictionText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(activityVM.isFeedingOverdue ? .red : .primary)
                        Text(activityVM.nextFeedingSubtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .redacted(reason: isWaiting ? .placeholder : [])
                    .accessibilityHidden(isWaiting)
                }

                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(activityVM.isFeedingOverdue
                          ? Color.red.opacity(0.08)
                          : feedingColor.opacity(0.08))
            )
        } else if activityVM.todayFeedingCount == 0 {
            HStack(spacing: 12) {
                Image(systemName: "lightbulb.fill")
                    .font(.title3)
                    .foregroundStyle(feedingColor.opacity(0.6))

                VStack(alignment: .leading, spacing: 2) {
                    Text("다음 수유 예상")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("수유 기록을 추가하면 다음 수유 시간을 예측해드려요")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(feedingColor.opacity(0.04))
            )
        }
    }

    // MARK: - Summary Cards

    var summaryCardsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Apple Health Summary "Favorites" section
            HStack {
                Text("관심 항목")
                    .font(.title3.weight(.bold))
                Spacer()
                NavigationLink {
                    StatsView()
                } label: {
                    Text("전체 보기")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.blue)
                }
            }
            .padding(.top, 4)

            healthStyleFavorites
        }
    }

    // MARK: - V3 Apple Health Favorites (list-stack 1 column)
    @ViewBuilder
    private var healthStyleFavorites: some View {
        VStack(spacing: 12) {
            NavigationLink {
                StatsView()
            } label: {
                HealthStyleFavoriteCard(
                    icon: "drop.fill",
                    title: "수유",
                    value: "\(activityVM.todayFeedingCount)",
                    unit: "회",
                    supporting: feedingSupportingText,
                    tint: AppColors.feedingColor,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)

            Button { showIntakeToday = true } label: {
                HealthStyleFavoriteCard(
                    icon: "fork.knife",
                    title: "섭취량",
                    value: activityVM.todayIntake.totalText,
                    unit: activityVM.todayIntake.unitText,
                    supporting: activityVM.todayIntake.partsText ?? "오늘 기록 없음",
                    detail: intakeIronText,
                    tint: AppColors.solidEmphasis,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.intake")

            NavigationLink {
                StatsView()
            } label: {
                HealthStyleFavoriteCard(
                    icon: "moon.zzz.fill",
                    title: "수면",
                    value: sleepValueText,
                    supporting: sleepSupportingText,
                    tint: AppColors.sleepColor,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                StatsView()
            } label: {
                HealthStyleFavoriteCard(
                    icon: "humidity.fill",
                    title: "기저귀",
                    value: "\(activityVM.todayDiaperCount)",
                    unit: "회",
                    supporting: diaperSupportingText,
                    tint: AppColors.diaperColor,
                    isWaiting: activityVM.isWaitingForRecords
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var feedingSupportingText: String {
        var parts: [String] = []
        if let last = activityVM.lastFeeding {
            parts.append("\(last.startTime.timeAgo())")
        }
        if activityVM.todayTotalMl > 0 {
            parts.append("\(Int(activityVM.todayTotalMl))ml")
        }
        return parts.isEmpty ? "오늘 기록 없음" : parts.joined(separator: " · ")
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

    private var sleepSupportingText: String {
        guard let last = activityVM.lastSleep else { return "오늘 기록 없음" }
        return "마지막 \(last.startTime.timeAgo())"
    }

    private var diaperSupportingText: String {
        guard let last = activityVM.lastDiaper else { return "오늘 기록 없음" }
        return "마지막 \(last.startTime.timeAgo())"
    }
}
