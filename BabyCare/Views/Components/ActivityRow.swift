import SwiftUI

/// 캘린더 「활동 기록」 줄 — 동그라미 34 · 제목 15/600 · 아래에 시각과 내용(사이 8) · 오른쪽 「몇 분 전」(시안 캘린더).
struct ActivityRow: View {
    let activity: Activity

    var body: some View {
        BoardRowShell {
            BoardDisc(type: activity.type, size: 34, pointSize: 16)
        } content: {
            BoardTitle(activity.displayLabel)
            details
        } trailing: {
            Text(activity.startTime.timeAgo())
                .font(.footnote)
                .foregroundStyle(AppColors.ink2)
                .lineLimit(1)
        }
    }

    private var details: some View {
        HStack(spacing: 8) {
            Text(DateFormatters.shortTime.string(from: activity.startTime))
                .monospacedDigit()

            if let duration = activity.durationText {
                Text(duration)
            }

            if let amount = activity.amountText {
                Text(amount)
            }

            if let side = activity.side {
                Text(side.displayName)
            }

            if let temp = activity.temperature {
                Text(temp.temperatureText)
                    .foregroundStyle(temp >= 38.0 ? AppColors.urgent : AppColors.ink2)
            }

            if let med = activity.medicationName {
                Text(med)
            }

            if let dosage = activity.medicationDosage {
                Text(dosage)
            }

            if activity.type.category == .solid {
                // 「소고기애호박죽 1통, 다 먹음」 한 줄(점검표 28) — 알레르기는 빨갛게 따로
                MealRowDetail(activity: activity, isCompact: true)
                if activity.foodAllergyFlag {
                    Text(Activity.FoodReaction.allergy.displayName)
                        .foregroundStyle(AppColors.urgent)
                }
            }

            if let color = activity.stoolColor {
                Text(color.displayName)
                    .foregroundStyle(color.needsAttention ? AppColors.urgent : AppColors.ink2)
            }

            if let quality = activity.sleepQuality {
                Text(quality.displayName)
            }
        }
        .font(.footnote)
        .foregroundStyle(AppColors.ink2)
        .lineLimit(1)
    }
}
