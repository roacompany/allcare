import SwiftUI

/// 더 보기 칸의 목록 — 아래 바에 「여행」이 들어가 칸이 넘쳐 건강·설정을 여기 모은다(설계 2026-11-05 §1).
enum MoreItem: String, Hashable, Identifiable, CaseIterable {
    case health, settings
    var id: String { rawValue }
}

/// 직접 만든 「더 보기」 — 아이폰 기본 「더 보기」는 칸 화면을 자기 내비게이션 안에 넣어
/// 건강·설정의 NavigationStack 과 겹친다(중첩 금지). 그래서 고른 화면을 그대로 열고, 그 화면 왼쪽 위 「더 보기」로 돌아온다.
struct MoreTabView: View {
    @Binding var selection: MoreItem?

    var body: some View {
        switch selection {
        case .health:
            HealthView(onBackToMore: { selection = nil })
                .onAppear { AnalyticsService.shared.trackScreen(AnalyticsScreens.health) }
        case .settings:
            SettingsView(onBackToMore: { selection = nil })
                .onAppear { AnalyticsService.shared.trackScreen(AnalyticsScreens.settings) }
        case nil:
            NavigationStack {
                List {
                    row(.health, title: "건강",
                        icon: SFSymbolFallback.prefer("heart.text.clipboard.fill", else: "heart.text.square.fill"),
                        tile: Self.healthTile)
                    row(.settings, title: "설정", icon: "gearshape.fill", tile: Color(.systemGray))
                }
                .listStyle(.insetGrouped)
                .contentMargins(.horizontal, 16, for: .scrollContent)   // 판 바깥 16(시안 · 기본 20)
                .navigationTitle("더 보기")
            }
        }
    }

    /// 건강 줄의 색 네모(시안 더 보기 #E8506A).
    static let healthTile = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0xEC / 255, green: 0x6A / 255, blue: 0x80 / 255, alpha: 1)
            : UIColor(red: 0xE8 / 255, green: 0x50 / 255, blue: 0x6A / 255, alpha: 1)
    })

    /// 한 줄 — 색 네모(30 · 모서리 8) 안의 흰 그림 + 17 글 + 꺾쇠(시안 더 보기).
    private func row(_ item: MoreItem, title: String, icon: String, tile: Color) -> some View {
        Button {
            selection = item
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))   // 줄 52 · 네모는 판 안 14(시안)
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
    }
}
