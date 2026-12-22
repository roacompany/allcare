import SwiftUI

// MARK: - FlowLayout (칩 정렬용)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth, currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            positions.append(CGPoint(x: currentX, y: currentY))
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: currentY + lineHeight), positions)
    }
}

// MARK: - BreastSidePicker

/// 수유 · 유축 방향 — 회색 틀 안 세 칸(높이 52), 고른 칸만 흰 표시가 미끄러진다(시안 기록하기).
struct BreastSidePicker: View {
    let selected: Activity.BreastSide
    let onSelect: (Activity.BreastSide) -> Void

    var body: some View {
        BoardSegmented(
            options: Activity.BreastSide.allCases.map {
                BoardSegmentOption(value: $0, label: $0.displayName, icon: Self.icon($0))
            },
            selected: selected,
            minHeight: 52,
            onSelect: onSelect
        )
    }

    static func icon(_ side: Activity.BreastSide) -> String {
        switch side {
        case .left:  "arrow.left"
        case .right: "arrow.right"
        case .both:  "arrow.left.arrow.right"
        }
    }
}

/// 방향 칸 위의 작은 제목 — 13/600 회색 + 그림(시안 「수유 방향」).
struct RecordFieldLabel: View {
    let title: String
    let icon: String

    var body: some View {
        Label(title, systemImage: icon)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AppColors.ink2)
            .labelStyle(RecordFieldLabelStyle())
    }
}

private struct RecordFieldLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}
