import SwiftUI

struct ActivityRow: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: 12) {
            // Icon
            Image(systemName: activity.type.icon)
                .font(.title3)
                .foregroundStyle(colorForType(activity.type))
                .frame(width: 40, height: 40)
                .background(colorForType(activity.type).opacity(0.15))
                .clipShape(Circle())

            // Details
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.displayLabel)
                    .font(.subheadline.weight(.medium))

                HStack(spacing: 8) {
                    Text(DateFormatters.shortTime.string(from: activity.startTime))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let duration = activity.durationText {
                        Text(duration)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let amount = activity.amountText {
                        Text(amount)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let side = activity.side {
                        Text(side.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let temp = activity.temperature {
                        Text(temp.temperatureText)
                            .font(.caption)
                            .foregroundStyle(temp >= 38.0 ? .red : .secondary)
                    }

                    if let med = activity.medicationName {
                        Text(med)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let dosage = activity.medicationDosage {
                        Text(dosage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if activity.type.category == .solid {
                        // 「소고기애호박죽 1통, 다 먹음」 한 줄(점검표 28) — 알레르기는 빨갛게 따로
                        MealRowDetail(activity: activity, isCompact: true)
                        if activity.foodAllergyFlag {
                            Text(Activity.FoodReaction.allergy.displayName)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    if let color = activity.stoolColor {
                        HStack(spacing: 2) {
                            Circle()
                                .fill(Color(hex: color.colorHex))
                                .frame(width: 10, height: 10)
                            Text(color.displayName)
                                .font(.caption)
                                .foregroundStyle(color.needsAttention ? .red : .secondary)
                        }
                    }

                    if let quality = activity.sleepQuality {
                        Text(quality.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            // Time ago
            Text(activity.startTime.timeAgo())
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }

    private func colorForType(_ type: Activity.ActivityType) -> Color {
        switch type.category {
        case .feeding: AppColors.feedingColor
        case .solid: AppColors.solidColor
        case .sleep: AppColors.sleepColor
        case .diaper: AppColors.diaperColor
        case .health: AppColors.medicationColor
        case .pumping: AppColors.pumpingColor
        case .unknown: AppColors.neutralGray
        }
    }
}
