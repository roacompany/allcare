import SwiftUI

/// 홈 「관심 항목」 칸 — 디자인 개선 2판(PO 2026-12-22 확정, 시안 `.superpowers/design-refresh-v2/mockup/home.py`).
///
/// - 흰 칸, 모서리 20, 높이 124 이상, 안 여백 14 — 두 칸씩 나란히 놓는다.
/// - 위 줄: 그림 13(묶음 색) + 이름 13/600(진한 글자색 — 흰 바탕에서 읽히게, 162) + 꺾쇠 11.
/// - 숫자 28/600, 단위 13(회색). 「5시간 0분」처럼 단위가 사이에 끼면 숫자마다 나눠 그린다.
/// - 아래 글 11(회색) 두 줄까지(150 에서 글이 길어진다).
struct HealthStyleFavoriteCard: View {
    let icon: String
    let title: String
    let value: String
    let unit: String?
    let supporting: String?
    /// 둘째 줄 — 섭취량 칸의 「이유식 2끼에서 철분 0.4mg」.
    let detail: String?
    /// 그림 색.
    let tint: Color
    /// 이름 글자색 — 없으면 그림 색.
    let titleColor: Color?
    /// 아직 모르는 값 — 숫자 대신 빈 자리를 그린다(0 으로 보이거나 읽히지 않게).
    let isWaiting: Bool

    init(
        icon: String,
        title: String,
        value: String,
        unit: String? = nil,
        supporting: String? = nil,
        detail: String? = nil,
        tint: Color,
        titleColor: Color? = nil,
        isWaiting: Bool = false
    ) {
        self.icon = icon
        self.title = title
        self.value = value
        self.unit = unit
        self.supporting = supporting
        self.detail = detail
        self.tint = tint
        self.titleColor = titleColor
        self.isWaiting = isWaiting
    }

    /// 숫자와 단위 — 단위를 따로 받으면 한 벌, 아니면 「5시간 0분」을 나눈다.
    private var runs: [ValueRuns.Run] {
        if let unit { return [ValueRuns.Run(number: value, unit: unit)] }
        return ValueRuns.split(value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(titleColor ?? tint)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            Group {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                        Text(run.number)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.primary)
                        if !run.unit.isEmpty {
                            Text(run.unit)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppColors.ink2)
                                .padding(.leading, 2)
                                .padding(.trailing, 4)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .monospacedDigit()
                .padding(.top, 14)
                if let supporting {
                    Text(supporting)
                        .font(.caption2)
                        .foregroundStyle(AppColors.ink2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(AppColors.ink2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .redacted(reason: isWaiting ? .placeholder : [])
            .accessibilityHidden(isWaiting)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
        .background(Board.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

#Preview("Apple Health Favorites — Light") {
    ZStack {
        Color(.systemGroupedBackground).ignoresSafeArea()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("관심 항목")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Text("전체 보기")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DS2.Color.accent)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    HealthStyleFavoriteCard(
                        icon: "waterbottle.fill", title: "수유", value: "8", unit: "회",
                        supporting: "오늘, 오후 1:23 · 480ml",
                        tint: AppColors.feedingColor
                    )
                    HealthStyleFavoriteCard(
                        icon: "moon.zzz.fill", title: "수면", value: "5시간 32분",
                        supporting: "오늘, 오전 6:00",
                        tint: AppColors.sleepColor
                    )
                    HealthStyleFavoriteCard(
                        icon: "humidity.fill", title: "기저귀", value: "6", unit: "회",
                        supporting: "오늘, 오후 1:54",
                        tint: AppColors.diaperColor
                    )
                }
            }
            .padding(16)
        }
    }
}

#Preview("Apple Health Favorites — Dark") {
    ZStack {
        Color(.systemGroupedBackground).ignoresSafeArea()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("관심 항목")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Text("전체 보기")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DS2.Color.accent)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    HealthStyleFavoriteCard(
                        icon: "waterbottle.fill", title: "수유", value: "8", unit: "회",
                        supporting: "오늘, 오후 1:23 · 480ml",
                        tint: AppColors.feedingColor
                    )
                    HealthStyleFavoriteCard(
                        icon: "moon.zzz.fill", title: "수면", value: "5시간 32분",
                        supporting: "오늘, 오전 6:00",
                        tint: AppColors.sleepColor
                    )
                }
            }
            .padding(16)
        }
    }
    .preferredColorScheme(.dark)
}
