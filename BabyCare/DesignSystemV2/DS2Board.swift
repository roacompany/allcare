import SwiftUI

/// 디자인 개선 2판의 판 부품 — PO 2026-12-22 확정(캔버스 「디자인 개선(안)」 Version 19).
///
/// 시안 = `.superpowers/design-refresh-v2/mockup/common.py`:
/// 흰 판(모서리 22) 위에 줄(높이 60 · 동그라미 36 · 제목 15/600 · 아래 글 13) 을 쌓고, 줄 사이 선은 왼쪽 62 에서 시작한다.
/// 같은 일은 한 판에 줄로 묶는다. 테두리 0, 그림자는 떠 있는 주인공(`boardHero`)만.
enum Board {
    static let radius: CGFloat = 22
    /// 줄 사이 선이 시작하는 자리 — 동그라미(36) + 왼쪽 여백(14) + 사이(12).
    static let dividerInset: CGFloat = 62
    /// 판 바탕 — 밝은 화면 흰색, 어두운 화면 시스템 묶음 바탕.
    static let surface = Color(.secondarySystemGroupedBackground)
    static let page = Color(.systemGroupedBackground)
}

// MARK: - 판

extension View {
    /// 흰 판 — 안의 줄이 판 모서리에 맞춰 잘린다.
    func boardCard(radius: CGFloat = Board.radius) -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Board.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// 떠 있는 주인공 판(다음 수유) — 테두리 대신 그림자로 띄운다.
    func boardHero() -> some View {
        self
            .boardCard()
            .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.07), radius: 14, y: 10)
    }
}

/// 줄 사이 선(왼쪽 62 에서 시작).
struct BoardDivider: View {
    var inset: CGFloat = Board.dividerInset
    @Environment(\.displayScale) private var scale

    var body: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(height: 1 / max(scale, 1))
            .padding(.leading, inset)
    }
}

// MARK: - 동그라미 그림

/// 동그라미 안의 그림 — 바탕은 그림 색 10%(어두운 화면 22%).
struct BoardDisc: View {
    let icon: String
    let ink: Color
    var background: Color?
    var size: CGFloat = 36
    var pointSize: CGFloat = 17

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: pointSize, weight: .regular))
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(background ?? ink.opacity(scheme == .dark ? 0.22 : 0.10), in: Circle())
            .accessibilityHidden(true)
    }
}

extension BoardDisc {
    /// 기록 종류의 그림과 색.
    init(type: Activity.ActivityType, size: CGFloat = 36, pointSize: CGFloat = 17) {
        self.init(icon: type.icon, ink: Color(type.inkColor), size: size, pointSize: pointSize)
    }

    /// 묶음(수유 · 수면 · 기저귀 …)의 그림과 색.
    init(category: Activity.ActivityCategory, size: CGFloat = 36, pointSize: CGFloat = 17) {
        self.init(icon: category.icon, ink: Color(category.inkColor), size: size, pointSize: pointSize)
    }

    /// 위험(빨강) 줄.
    static func urgent(_ icon: String) -> BoardDisc {
        BoardDisc(icon: icon, ink: AppColors.urgent, background: AppColors.urgentSoft)
    }

    /// 살펴볼 것(주황) 줄.
    static func watch(_ icon: String) -> BoardDisc {
        BoardDisc(icon: icon, ink: AppColors.watch, background: AppColors.watchSoft)
    }

    /// 진분홍 줄(여행 · 기록 안내).
    static func accent(_ icon: String) -> BoardDisc {
        BoardDisc(icon: icon, ink: DS2.Color.accent, background: AppColors.accentSoft)
    }
}

// MARK: - 줄

/// 줄의 틀 — 왼쪽(동그라미) · 가운데 글 · 오른쪽 · 꺾쇠, 여백 14/11, 높이 60 이상.
/// 가운데에 글이 여러 줄이거나 색이 다른 줄이 섞이면 이 틀에 직접 담는다.
struct BoardRowShell<Leading: View, Content: View, Trailing: View>: View {
    var showsChevron = false
    var minHeight: CGFloat = 60
    /// 위아래 여백 — 보통 11, 촘촘한 목록(캘린더 예방접종 줄 48)은 6.
    var verticalPadding: CGFloat = 11
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var content: () -> Content
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
            if showsChevron {
                BoardChevron()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, verticalPadding)
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
    }
}

extension BoardRowShell where Trailing == EmptyView {
    init(showsChevron: Bool = false, minHeight: CGFloat = 60, verticalPadding: CGFloat = 11,
         @ViewBuilder leading: @escaping () -> Leading, @ViewBuilder content: @escaping () -> Content) {
        self.init(showsChevron: showsChevron, minHeight: minHeight, verticalPadding: verticalPadding,
                  leading: leading, content: content, trailing: { EmptyView() })
    }
}

// MARK: - 작은 표

/// 줄 안의 작은 표 — 「3차」 · 「담당 없음」(회색 네모), 「접종 지연」(빨간 알약), 「오늘」(진분홍 네모).
struct BoardTag: View {
    enum Tone {
        case neutral, urgent, accent
    }

    let text: String
    var tone: Tone = .neutral
    /// 알약(끝이 둥근) 모양 — 상태를 말하는 표. 아니면 모서리 6 네모.
    var isPill = false

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, isPill ? 9 : 7)
            .padding(.vertical, isPill ? 4 : 3)
            .background(fill, in: RoundedRectangle(cornerRadius: isPill ? 999 : 6, style: .continuous))
            .fixedSize()
    }

    private var ink: Color {
        switch tone {
        case .neutral: AppColors.ink2
        case .urgent: AppColors.urgent
        case .accent: DS2.Color.accent
        }
    }

    private var fill: Color {
        switch tone {
        case .neutral: Color(.tertiarySystemFill)
        case .urgent: AppColors.urgentSoft
        case .accent: AppColors.accentSoft
        }
    }
}

/// 줄 제목(15/600).
struct BoardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 줄 아래 글(13 · 회색) — 색을 바꿔 링크(진분홍)나 주의(주황)로도 쓴다.
struct BoardSubtitle: View {
    let text: String
    var color: Color = AppColors.ink2
    init(_ text: String, color: Color = AppColors.ink2) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 판 안의 한 줄 — 동그라미 + 제목(15/600) + 아래 글(13) + 오른쪽 + 꺾쇠.
struct BoardRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    var subtitleColor: Color = AppColors.ink2
    var showsChevron = false
    var minHeight: CGFloat = 60
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        BoardRowShell(showsChevron: showsChevron, minHeight: minHeight, leading: leading, content: {
            BoardTitle(title)
            if let subtitle, !subtitle.isEmpty {
                BoardSubtitle(subtitle, color: subtitleColor)
            }
        }, trailing: trailing)
    }
}

extension BoardRow where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, subtitleColor: Color = AppColors.ink2,
         showsChevron: Bool = false, minHeight: CGFloat = 60,
         @ViewBuilder leading: @escaping () -> Leading) {
        self.init(title: title, subtitle: subtitle, subtitleColor: subtitleColor, showsChevron: showsChevron,
                  minHeight: minHeight, leading: leading, trailing: { EmptyView() })
    }
}

/// 누를 수 있는 줄의 꺾쇠(13 · 옅은 회색).
struct BoardChevron: View {
    var color: Color = Color(.tertiaryLabel)

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

// MARK: - 묶음 제목

/// 판 위의 묶음 제목(20/600) — 오른쪽에 진분홍 링크를 둘 수 있다.
struct BoardSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
                .font(.subheadline)
                .foregroundStyle(DS2.Color.accent)
        }
        .padding(.horizontal, 4)
        .padding(.top, 16)
    }
}

extension BoardSectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title, trailing: { EmptyView() })
    }
}

// MARK: - 큰 숫자를 숫자와 단위로 나누기

/// 「5시간 0분」 → [(5, 시간), (0, 분)] — 숫자는 크게, 단위는 작게 그리려고 나눈다(관심 항목 · 다음 수유).
enum ValueRuns {
    struct Run: Equatable {
        let number: String
        let unit: String
    }

    static func split(_ text: String) -> [Run] {
        var runs: [Run] = []
        var number = ""
        var unit = ""
        func flush() {
            if !number.isEmpty || !unit.isEmpty {
                runs.append(Run(number: number, unit: unit.trimmingCharacters(in: .whitespaces)))
            }
            number = ""
            unit = ""
        }
        for ch in text {
            let isNumberPart = ch.isNumber || ((ch == "." || ch == ",") && !number.isEmpty && unit.isEmpty)
            if isNumberPart {
                if !unit.isEmpty { flush() }
                number.append(ch)
            } else {
                unit.append(ch)
            }
        }
        flush()
        return runs
    }
}

// MARK: - 고르는 칸(회색 틀 + 흰 표시)

/// 고르는 칸 하나 — 글, 그림, 그림 색(없으면 글 색을 따른다).
struct BoardSegmentOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var icon: String?
    var iconColor: Color?
    var id: Value { value }
}

enum BoardSegmentStyle {
    /// 고른 칸의 흰 표시 — 어두운 화면에선 한 단 밝은 회색.
    static let thumb = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemGray4 : .white })
    static let track = Color(.tertiarySystemFill)
}

/// 회색 틀(모서리 20 · 안 여백 4) 안에서 고른 칸만 흰 표시(모서리 16)가 얹히고, 고르면 표시가 미끄러진다(시안 기록하기).
/// 고른 칸 글 600 · 진한 색, 나머지 400 · 회색. 그림 색은 칸마다 그대로(종류 색).
struct BoardSegmented<Value: Hashable>: View {
    enum Layout {
        /// 그림 위 · 글 아래(기록 종류 다섯 칸).
        case stacked
        /// 그림과 글 한 줄(수유 종류 · 수유 방향).
        case inline
    }

    let options: [BoardSegmentOption<Value>]
    let selected: Value
    var layout: Layout = .inline
    var minHeight: CGFloat = 44
    let onSelect: (Value) -> Void

    @Namespace private var thumbSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let isOn = option.value == selected
                Button {
                    guard !isOn else { return }
                    onSelect(option.value)
                } label: {
                    label(option, isOn: isOn)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, minHeight: minHeight)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(BoardSegmentStyle.thumb)
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: thumbSpace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(BoardSegmentStyle.track, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.12), value: selected)
    }

    @ViewBuilder
    private func label(_ option: BoardSegmentOption<Value>, isOn: Bool) -> some View {
        let textColor: Color = isOn ? .primary : AppColors.ink2
        switch layout {
        case .stacked:
            VStack(spacing: 5) {
                if let icon = option.icon {
                    Image(systemName: icon)
                        .font(.system(size: 21))
                        .foregroundStyle(option.iconColor ?? textColor)
                        .accessibilityHidden(true)
                }
                Text(option.label)
                    .font(.footnote.weight(isOn ? .semibold : .regular))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        case .inline:
            HStack(spacing: 6) {
                if let icon = option.icon {
                    Image(systemName: icon)
                        .font(.system(size: 16))
                        .foregroundStyle(option.iconColor ?? textColor)
                        .accessibilityHidden(true)
                }
                Text(option.label)
                    .font(.subheadline.weight(isOn ? .semibold : .regular))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}
