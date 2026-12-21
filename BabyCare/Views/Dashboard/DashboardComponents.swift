import SwiftUI

// MARK: - Dashboard Alert Banner

struct DashboardAlertBanner: View {
    let icon: String
    let message: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(color.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Quick Action Button

struct QuickActionButton: View {
    let label: String
    let icon: String
    let colorName: String
    let showsBothBadge: Bool
    let action: () async -> Void

    @State private var isPressed = false

    init(type: Activity.ActivityType, action: @escaping () async -> Void) {
        self.label = type.displayName
        self.icon = type.icon
        self.colorName = type.color
        self.showsBothBadge = (type == .diaperBoth)
        self.action = action
    }

    /// content 프리셋 타일(분유/모유(병)) 렌더용 — label이 type.displayName과 다를 수 있음.
    init(tile: RecordTile, action: @escaping () async -> Void) {
        self.label = tile.label
        self.icon = tile.icon
        self.colorName = tile.colorName
        self.showsBothBadge = (tile.type == .diaperBoth)
        self.action = action
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await action() }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(colorName).opacity(0.15))
                        .frame(height: 52)
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundStyle(Color(colorName))
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .bottomTrailing) {
                    // 소변+대변 배지 — 대변 타일과 아이콘·색이 같아(SF 한계) 이름 외 변별자 추가 (2026-08-20 재작업)
                    if showsBothBadge {
                        ZStack {
                            Circle()
                                .fill(Color(.systemBackground))
                                .frame(width: 18, height: 18)
                                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                            Image(systemName: "drop.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(AppColors.diaperEmphasis)
                        }
                        .offset(x: -4, y: -4)
                        .accessibilityHidden(true)
                    }
                }
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)   // 타일 이름 회색 → 진하게 (2026-08-20 재작업)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) 빠른 기록")
        .scaleEffect(isPressed ? 0.93 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isPressed)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }
}

// MARK: - Pumped Milk Stock Card (유축 재고)

/// 대시보드 유축 재고 카드 — 유축한 모유 총 잔량 + 유통기한 임박 힌트. 잔량 0이면 미노출.
/// 유통기한은 의료 감수 전 초안이라 카피에 '참고용' 면책 동반(safety.md).
struct PumpedMilkStockCard: View {
    let state: PumpedMilkInventory.State
    var onTap: (() -> Void)? = nil

    var body: some View {
        if state.totalRemaining > 0 {
            Button { onTap?() } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "drop.fill")
                            .foregroundStyle(AppColors.pumpingColor)
                        Text("유축한 모유 약 \(Int(state.totalRemaining))mL")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    if let soonest = state.soonestExpiry, soonest.timeIntervalSinceNow < AppConstants.secondsPerDay {
                        Text("일부가 곧 만료될 수 있어요 · 유통기한은 초안(참고용)")
                            .font(.caption)
                            .foregroundStyle(AppColors.coralColor)
                    } else {
                        Text("유통기한은 의료 감수 전 초안이라 참고용이에요")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppColors.pumpingColor.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("유축 재고 화면 열기")
        }
    }
}

// MARK: - Timeline Row

struct TimelineRow: View {
    let activity: Activity

    /// 자정을 넘긴 구간 기록(밤잠)의 범위 라벨 — "어제 오후 9:15 → 오전 8:43".
    /// 같은 날 안에 끝난 기록은 nil (기존 표시 유지).
    private var crossDayRangeText: String? {
        guard let end = activity.endTime,
              !Calendar.current.isDate(activity.startTime, inSameDayAs: end) else { return nil }
        let startPrefix = Calendar.current.isDateInYesterday(activity.startTime)
            ? "어제 "
            : "\(DateFormatters.shortDate.string(from: activity.startTime)) "
        let startText = startPrefix + DateFormatters.shortTime.string(from: activity.startTime)
        let endText = DateFormatters.shortTime.string(from: end)
        return "\(startText) → \(endText)"
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(activity.type.color).opacity(0.18))
                    .frame(width: 40, height: 40)
                Image(systemName: activity.type.icon)
                    .font(.body)
                    .foregroundStyle(Color(activity.type.color))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 3) {
                // displayLabel — 모유(병) 기록이 홈 타임라인에서만 '분유'로 보이던 표기 이원화 수리 (2026-08-20)
                Text(activity.displayLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)

                HStack(spacing: 6) {
                    if let rangeText = crossDayRangeText {
                        Text(rangeText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let durationText = activity.durationText {
                        Text(durationText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let amountText = activity.amountText {
                        Text(amountText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let note = activity.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if activity.type.category == .solid {
                    MealRowDetail(activity: activity)
                }
            }

            Spacer()

            Text(activity.startTime.timeAgo())
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            var parts = [activity.displayLabel]
            if activity.type.category == .solid { parts.append(MealText.rowLine(activity)) }
            if let durationText = activity.durationText { parts.append(durationText) }
            if let amountText = activity.amountText { parts.append(amountText) }
            parts.append(activity.startTime.timeAgo())
            return parts.joined(separator: ", ")
        }())
    }
}
