import SwiftUI

/// 홈 상단 배지 스트립. 최근 획득 5개 + "전체 보기". 0개일 때는 empty prompt.
struct BadgeHomeStrip: View {
    @Environment(AuthViewModel.self) private var authVM
    @Environment(BabyViewModel.self) private var babyVM
    @State private var vm = BadgeViewModel()
    @State private var shownBadge: ShownBadge?
    private let presenter = AppState.shared.badgePresenter

    var body: some View {
        Group {
            if !vm.isLoaded {
                // 로드 전에도 공간 유지: empty prompt placeholder 노출 (race 시에도 strip 사라짐 방지)
                emptyPrompt.redacted(reason: .placeholder)
            } else if vm.earned.isEmpty {
                emptyPrompt
            } else {
                stripContent
            }
        }
        .task(id: authVM.currentUserId ?? "") {
            if let uid = authVM.currentUserId {
                await vm.load(userId: uid)
            }
        }
        .onChange(of: presenter.current?.id) { _, newId in
            // 새 배지 획득 스낵바가 뜰 때 strip 자동 reload
            guard newId != nil, let uid = authVM.currentUserId else { return }
            Task { await vm.load(userId: uid) }
        }
    }

    private var emptyPrompt: some View {
        NavigationLink {
            BadgeGalleryView()
        } label: {
            BoardRow(title: NSLocalizedString("badge.home.empty", comment: ""), showsChevron: true) {
                BoardDisc(icon: "star.fill", ink: Color(Activity.ActivityCategory.feeding.inkColor))
            }
            .boardCard()
        }
        .buttonStyle(.plain)
    }

    /// 받은 배지 — 누르면 언제 받았는지 보이는 창(162 · 갤러리의 BadgeDetailSheet 를 그대로 쓴다).
    private var stripContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey("badge.gallery.title"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                NavigationLink {
                    BadgeGalleryView()
                } label: {
                    Text(LocalizedStringKey("badge.home.seeAll"))
                        .font(.subheadline)
                        .foregroundStyle(DS2.Color.accent)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(vm.recentBadges, id: \.id) { badge in
                        if let def = BadgeCatalog.definition(id: badge.id) {
                            Button {
                                shownBadge = ShownBadge(definition: def, badge: badge)
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: def.iconSFSymbol)
                                        .font(.system(size: 24))
                                        .foregroundStyle(DS2.Color.accent)
                                        .frame(width: 56, height: 56)
                                        .background(AppColors.accentSoft, in: Circle())
                                    Text(LocalizedStringKey(def.titleKey))
                                        .font(.caption2)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(width: 72)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    NavigationLink {
                        BadgeGalleryView()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 20))
                                .foregroundStyle(AppColors.ink2)
                                .frame(width: 56, height: 56)
                                .background(Circle().stroke(Color(.separator), lineWidth: 1))
                            Text(LocalizedStringKey("badge.home.seeAll"))
                                .font(.caption2)
                                .foregroundStyle(AppColors.ink2)
                                .frame(width: 72)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .boardCard()
        .sheet(item: $shownBadge) { shown in
            BadgeDetailSheet(definition: shown.definition, earned: shown.badge, stats: vm.stats)
                .presentationDetents([.medium])
        }
    }
}

/// 홈에서 누른 배지 하나.
private struct ShownBadge: Identifiable {
    let definition: BadgeCatalog.Definition
    let badge: Badge
    var id: String { badge.id }
}
