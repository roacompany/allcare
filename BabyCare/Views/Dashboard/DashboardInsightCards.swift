import SwiftUI

// MARK: - DashboardInsightCards

/// 홈 「오늘의 인사이트」 — 한 판에 줄로(디자인 개선 2판, PO 2026-12-22 확정).
struct DashboardInsightCards: View {
    let insights: [DashboardInsight]
    /// 마지막 체온이 정상일 때의 줄(160) — 「마지막 체온 36.8도」 · 「어제 가장 높았던 체온 38.4도」.
    var temperatureLine: TemperatureStatus.Line?

    var body: some View {
        if insights.isEmpty && temperatureLine == nil {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                BoardSectionHeader(title: NSLocalizedString("insight.section.title", comment: ""))

                VStack(spacing: 0) {
                    if let temperatureLine {
                        BoardRow(title: temperatureLine.title, subtitle: temperatureLine.subtitle) {
                            BoardDisc(type: .temperature)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    ForEach(Array(insights.enumerated()), id: \.element.id) { idx, insight in
                        if idx > 0 || temperatureLine != nil {
                            BoardDivider()
                        }
                        NavigationLink {
                            destination(for: insight)
                        } label: {
                            InsightCardRow(insight: insight)
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded {
                            AnalyticsService.shared.logInsightTapped(
                                metricKey: insight.analyticsKey,
                                category: insight.analyticsKey,
                                position: idx
                            )
                        })
                    }
                }
                .boardCard()
            }
        }
    }

    /// 카드 kind → 목적지 (매핑 계약은 DashboardInsight.tapDestination 테스트가 잠금)
    @ViewBuilder
    private func destination(for insight: DashboardInsight) -> some View {
        switch insight.tapDestination {
        case .stats: StatsView()
        case .milestones: MilestoneListView()
        case .vaccinations: VaccinationListView()
        }
    }
}

// MARK: - InsightCardRow

private struct InsightCardRow: View {
    let insight: DashboardInsight

    /// 동그라미 그림 색 — 묶음 색 이름을 그림용 진한 색으로(없는 이름은 그대로).
    private var ink: Color {
        switch insight.colorName {
        case "feedingColor": Color("feedingInkColor")
        case "sleepColor": Color("sleepInkColor")
        case "solidColor": Color("solidInkColor")
        case "healthColor": Color("healthInkColor")
        case "warmOrangeColor": AppColors.watch
        default: Color(insight.colorName)
        }
    }

    var body: some View {
        BoardRow(title: insight.primaryText, subtitle: insight.secondaryText) {
            BoardDisc(icon: insight.icon, ink: ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            var parts = [insight.primaryText]
            if let sub = insight.secondaryText { parts.append(sub) }
            return parts.joined(separator: ". ")
        }())
    }
}
