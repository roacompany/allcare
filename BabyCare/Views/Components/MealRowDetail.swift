import SwiftUI

// MARK: - 기록 줄의 끼니 내용 (2026-12-21 시안 V3 · 점검표 16 · 19 · 26 · 28)
// 「소고기애호박죽 1통, 다 먹음 80g」 · 먹은 재료와 g · 철분 · 「시금치 처음」 · 빠진 것(누르면 고치기 창).

struct MealRowDetail: View {
    let activity: Activity
    /// 캘린더처럼 한 줄만 보일 때.
    var isCompact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(MealText.rowLine(activity))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(isCompact ? 1 : 2)
            if !isCompact {
                if let ingredients = MealText.rowIngredients(activity), let n = activity.mealNutrients {
                    (Text(ingredients + " ") + Text("철분 \(NutrientText.iron(n.iron))").bold())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                let tags = MealText.rowTags(activity)
                let asks = MealText.rowAsks(activity)
                if !tags.isEmpty || !asks.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(tags, id: \.self) { tag in
                            label(tag, color: tag.hasPrefix("알레르기") ? .red : AppColors.solidEmphasis, isFilled: true)
                        }
                        ForEach(asks, id: \.self) { ask in label(ask, color: .secondary, isFilled: false) }
                    }
                }
            }
        }
    }

    private func label(_ text: String, color: Color, isFilled: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(isFilled ? color.opacity(0.14) : Color.clear, in: Capsule())
            .overlay { if !isFilled { Capsule().stroke(Color.secondary.opacity(0.4), lineWidth: 1) } }
            .foregroundStyle(color)
    }
}
