import SwiftUI

// MARK: - 오늘 먹은 양 (2026-12-21 시안 V3 · 점검표 23 · 24)
// 섭취량(분유 ml + 이유식 g) · 이유식 영양(철분 · 단백질 · 열량)과 철분이 온 재료 · 최근 7일 철분 · 권장섭취량 한 줄 · 면책.

struct IntakeTodaySheet: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(\.dismiss) private var dismiss

    private let accent = AppColors.solidEmphasis

    var body: some View {
        let intake = activityVM.todayIntake
        let day = activityVM.todayMealNutrients
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("오늘 " + DateFormatters.shortDate.string(from: Date()))
                        .font(.subheadline).foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("섭취량").font(.footnote.weight(.semibold)).foregroundStyle(AppColors.feedingColor)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(intake.totalText).font(.system(size: 34, weight: .semibold, design: .rounded))
                            Text(intake.unitText).font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(intake.partsText ?? "오늘 기록 없음").font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColors.feedingColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))

                    Text("이유식 \(day.meals)끼에서 먹은 영양").font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        tile("철분", NutrientText.number(day.total.iron), "mg")
                        tile("단백질", String(format: "%.1f", day.total.protein), "g")
                        tile("열량", "\(Int(day.total.kcal.rounded()))", "kcal")
                    }
                    let sources = day.total.topIronSources()
                    if !sources.isEmpty {
                        Text("철분은 " + sources.map { "\($0.name) \(NutrientText.iron($0.iron))" }.joined(separator: ", ") + "에서 왔습니다.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }

                    weekIron

                    if let reference = NutrientReference.text(ageInMonths: babyVM.selectedBaby?.ageInMonths() ?? 0) {
                        Text(reference)
                            .font(.footnote)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
                    }
                    Text(NutrientReference.disclaimer).font(.caption).foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("오늘 먹은 양")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }.foregroundStyle(.secondary)
                }
            }
        }
    }

    private func tile(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title3.weight(.semibold).monospacedDigit())
                Text(unit).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    /// 최근 7일 철분 — 오늘과 지난 6일, 그날 시작한 끼니만.
    private var weekIron: some View {
        let records = activityVM.todayActivities + activityVM.recentWeekActivities
        let today = Calendar.current.startOfDay(for: Date())
        let days = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
        let values = days.map { MealMath.dayNutrients(ActivityDayAttribution.startedOn(records, day: $0)).total.iron }
        let top = max(values.max() ?? 0, 0.01)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("최근 7일 철분").font(.subheadline.weight(.semibold))
                Text("mg").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(zip(days, values)), id: \.0) { date, value in
                    VStack(spacing: 4) {
                        Text(value > 0 ? NutrientText.number(value) : "").font(.caption2).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Calendar.current.isDateInToday(date) ? accent : accent.opacity(0.4))
                            .frame(height: max(3, 76 * value / top))
                        Text("\(Calendar.current.component(.day, from: date))일").font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(Calendar.current.component(.day, from: date))일 철분 \(NutrientText.iron(value))")
                }
            }
            .frame(height: 110, alignment: .bottom)
        }
    }
}
