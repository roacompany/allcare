import SwiftUI

// 홈 부품 — 디자인 개선 2판(PO 2026-12-22 확정, 시안 `.superpowers/design-refresh-v2/mockup/home.py`).
// 판과 줄의 틀은 `DesignSystemV2/DS2Board.swift` 에 있다.

// MARK: - Quick Action Button

/// 「빠른 기록」 한 칸 — 칸 없이 동그라미 44 와 이름(12/600)만 둔다. 한 줄에 다섯 칸(`QuickActionGrid`).
/// 동그라미 밑에 흰 바탕을 깔아 색은 전과 같다(PO 2026-12-22 「빠른기록에 흰 네모배경 없어도 되지 않나? … 그냥 좀 밀도있게 놓는게 좋지 않을나요?」).
struct QuickActionButton: View {
    let label: String
    let icon: String
    let ink: Color
    let showsBothBadge: Bool
    let action: () async -> Void

    @State private var isPressed = false

    init(type: Activity.ActivityType, action: @escaping () async -> Void) {
        self.label = type.displayName
        self.icon = type.icon
        self.ink = Color(type.inkColor)
        self.showsBothBadge = (type == .diaperBoth)
        self.action = action
    }

    /// content 프리셋 타일(분유/모유(병)) 렌더용 — label이 type.displayName과 다를 수 있음.
    init(tile: RecordTile, action: @escaping () async -> Void) {
        self.label = tile.label
        self.icon = tile.icon
        self.ink = Color(tile.type.inkColor)
        self.showsBothBadge = (tile.type == .diaperBoth)
        self.action = action
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await action() }
        } label: {
            VStack(spacing: 6) {
                BoardDisc(icon: icon, ink: ink, size: 44, pointSize: 19)
                    .background(Board.surface, in: Circle())
                    .overlay(alignment: .bottomTrailing) {
                        // 소변+대변 표시 — 대변 칸과 그림·색이 같아(SF 한계) 작은 물방울로 가른다(2026-08-20 재작업).
                        if showsBothBadge {
                            Image(systemName: "drop.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Color(Activity.ActivityType.diaperWet.inkColor))
                                .frame(width: 18, height: 18)
                                .background(Board.surface, in: Circle())
                                .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                                .offset(x: 4, y: 3)
                                .accessibilityHidden(true)
                        }
                    }
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) 빠른 기록")
        .scaleEffect(isPressed ? 0.95 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isPressed)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }
}

/// 「빠른 기록」 칸들 — 한 줄에 다섯 칸. 글자를 아주 크게 하면(접근성 크기) 이름이 잘리지 않게 세 칸.
struct QuickActionGrid: View {
    let types: [Activity.ActivityType]
    let action: (Activity.ActivityType) async -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 3 : 5
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: count), spacing: 12) {
            ForEach(types, id: \.self) { type in
                QuickActionButton(type: type) { await action(type) }
            }
        }
    }
}

// MARK: - Pumped Milk Stock Row (유축 재고)

/// 홈 유축 재고 줄 — 유축한 모유 총 잔량 + 유통기한 임박 힌트. 잔량 0이면 안 그린다.
/// 여행 줄과 한 판에 놓는다(시안). 유통기한은 의료 감수 전 초안이라 카피에 '참고용' 면책 동반(safety.md).
struct PumpedMilkStockRow: View {
    let state: PumpedMilkInventory.State
    var onTap: (() -> Void)?

    static func isVisible(_ state: PumpedMilkInventory.State) -> Bool { state.totalRemaining > 0 }

    private var expiresSoon: Bool {
        guard let soonest = state.soonestExpiry else { return false }
        return soonest.timeIntervalSinceNow < AppConstants.secondsPerDay
    }

    var body: some View {
        if Self.isVisible(state) {
            Button { onTap?() } label: {
                BoardRowShell(showsChevron: true) {
                    BoardDisc(type: .feedingPumping)
                } content: {
                    BoardTitle("유축한 모유 약 \(Int(state.totalRemaining))mL")
                    if expiresSoon {
                        Label {
                            Text("일부가 곧 만료될 수 있어요")
                        } icon: {
                            Image(systemName: "clock.badge.exclamationmark.fill")
                                .font(.system(size: 11))
                        }
                        .labelStyle(BoardInlineLabelStyle())
                        .font(.caption)
                        .foregroundStyle(AppColors.watch)
                        BoardSubtitle("유통기한은 초안(참고용)")
                    } else {
                        BoardSubtitle("유통기한은 의료 감수 전 초안이라 참고용이에요")
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("유축 재고 화면 열기")
        }
    }
}

/// 글 앞의 작은 그림(사이 4) — 「일부가 곧 만료될 수 있어요」.
struct BoardInlineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: - Timeline Row

/// 「오늘의 기록」 한 줄 — 동그라미 34 + 이름 + 내용(방향 · 시간 · 양), 오른쪽에 시각과 「…전」(93).
struct TimelineRow: View {
    let activity: Activity
    var now = Date()

    private var details: String { HomeLines.details(activity).joined(separator: " ") }
    private var clock: String { HomeLines.clock(activity.startTime, now: now) }
    private var ago: String { activity.startTime.timeAgo(now: now) }

    var body: some View {
        BoardRowShell(minHeight: 58) {
            BoardDisc(type: activity.type, size: 34, pointSize: 16)
        } content: {
            // displayLabel — 모유(병) 기록이 홈 타임라인에서만 '분유'로 보이던 표기 이원화 수리 (2026-08-20)
            BoardTitle(activity.displayLabel)
            if !details.isEmpty {
                BoardSubtitle(details)
                    .monospacedDigit()
            }
            if let note = activity.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(AppColors.ink2)
                    .lineLimit(1)
            }
            if activity.type.category == .solid {
                MealRowDetail(activity: activity)
            }
        } trailing: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(clock)
                    .font(.caption)
                    .foregroundStyle(.primary)
                Text(ago)
                    .font(.caption2)
                    .foregroundStyle(AppColors.ink2)
            }
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            var parts = [activity.displayLabel]
            if activity.type.category == .solid { parts.append(MealText.rowLine(activity)) }
            parts.append(contentsOf: HomeLines.details(activity))
            parts.append(clock)
            parts.append(ago)
            return parts.joined(separator: ", ")
        }())
    }
}

// MARK: - Home Wash

/// 홈 맨 위의 옅은 분홍 — 위 330 에서 판 바탕으로 사라진다(시안). 어두운 화면에서는 같은 분홍의 20%.
struct HomeWash: View {
    var body: some View {
        ZStack(alignment: .top) {
            Board.page
            LinearGradient(colors: [AppColors.accentSoft, AppColors.accentSoft.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 330)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
