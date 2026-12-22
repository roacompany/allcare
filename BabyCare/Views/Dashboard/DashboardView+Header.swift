import SwiftUI

extension DashboardView {
    // MARK: - Header — 판 위에 크게(시안 2판: 동그라미 48 · 이름 17/600 · 개월 수 12 — 글자는 앱스토어 판 크기 · 2026-12-22)

    var homeHeader: some View {
        Button {
            if babyVM.babies.count > 1 {
                showBabySelector = true
            }
        } label: {
            HStack(spacing: 12) {
                if let baby = babyVM.selectedBaby {
                    HomeAvatar(baby: baby)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(baby.name)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if babyVM.babies.count > 1 {
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppColors.ink2)
                                    .accessibilityHidden(true)
                            }
                        }
                        Text(baby.ageText)
                            .font(.caption)
                            .foregroundStyle(AppColors.ink2)
                    }
                } else {
                    Text("아기 선택")
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(babyVM.babies.count > 1 ? "다른 아기로 바꾸기" : "")
        .confirmationDialog("아기 선택", isPresented: $showBabySelector, titleVisibility: .visible) {
            ForEach(babyVM.babies) { baby in
                Button(baby.name) {
                    // 도는 타이머는 그 아기 것으로 계속 돈다(타이머가 주인을 들고 있다) — 아기를 바꿔도 끄지 않는다.
                    // 전엔 「타이머 중지 후 전환」이 저장 없이 껐다(2026-11-16 점검).
                    babyVM.selectBaby(baby)
                    savedFeedback.hide()   // 「되돌리기」는 앞 아기의 기록이다
                    Task { await loadData() }
                }
            }
            Button("취소", role: .cancel) {}
        }
    }

    // MARK: - 급한 판(157) — 접종 지연 · 체온(열 · 저체온) · 유통기한이 지난 분유

    @ViewBuilder
    var urgentCardIfNeeded: some View {
        let items = HomeUrgency.items(
            overdueVaccinationCount: healthVM.overdueVaccinations.count,
            temperature: activityVM.temperatureStatus,
            expiredFormula: HomeUrgency.expiredFormula(in: productVM.products),
            now: Date()
        )
        if !items.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { BoardDivider() }
                    urgentRow(item)
                }
            }
            .boardCard()
        }
    }

    @ViewBuilder
    private func urgentRow(_ item: HomeUrgency.Item) -> some View {
        switch item.kind {
        case .overdueVaccinations:
            NavigationLink {
                VaccinationListView()
            } label: {
                BoardRow(title: item.title, subtitle: item.subtitle, showsChevron: true) {
                    BoardDisc.urgent(item.icon)
                }
            }
            .buttonStyle(.plain)
        case .temperature:
            // 누르지 않는 줄(시안) — 알리기만 한다.
            BoardRow(title: item.title, subtitle: item.subtitle) {
                BoardDisc.urgent(item.icon)
            }
            .accessibilityElement(children: .combine)
        case let .expiredFormula(productId):
            if let product = productVM.products.first(where: { $0.id == productId }) {
                NavigationLink {
                    ProductDetailView(product: product)
                } label: {
                    BoardRow(title: item.title, subtitle: item.subtitle, showsChevron: true) {
                        BoardDisc.urgent(item.icon)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 다른 안내(156) — 관심 항목 아래 한 판. 줄마다 눌러서 그곳으로 간다.

    @ViewBuilder
    var otherNoticesCardIfNeeded: some View {
        let notices = homeNotices
        if !notices.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(notices.enumerated()), id: \.element.id) { index, notice in
                    if index > 0 { BoardDivider() }
                    noticeRow(notice)
                }
            }
            .boardCard()
        }
    }

    private var homeNotices: [HomeNotice] {
        var out: [HomeNotice] = []
        let unrecorded = healthVM.unrecordedPastVaccinations.count
        if unrecorded > 0 { out.append(.unrecordedVaccinations(unrecorded)) }
        let upcoming = healthVM.upcomingVaccinations.count
        if upcoming > 0 { out.append(.upcomingVaccinations(upcoming)) }
        // 지난 분유는 급한 판에 있다 — 나머지 곧 지나는 · 지난 용품을 두 개까지(재고 부족 띠는 재주문 판 하나로).
        let expiring = HomeUrgency.noticeProducts(in: productVM.products)
        for (index, product) in expiring.shown.enumerated() {
            // 두 줄까지 — 남은 수는 마지막 줄에(「… 외 2건」 · 빠지는 용품 0)
            out.append(.expiring(product, more: index == expiring.shown.count - 1 ? expiring.more : 0))
        }
        return out
    }

    @ViewBuilder
    private func noticeRow(_ notice: HomeNotice) -> some View {
        switch notice {
        case let .unrecordedVaccinations(count):
            NavigationLink {
                VaccinationListView()
            } label: {
                BoardRow(title: "앱 사용 전 접종 \(count)건 기록하기", showsChevron: true) {
                    BoardDisc.accent("syringe.fill")
                }
            }
            .buttonStyle(.plain)
        case let .upcomingVaccinations(count):
            NavigationLink {
                VaccinationListView()
            } label: {
                BoardRow(title: "30일 이내 접종 \(count)건", showsChevron: true) {
                    BoardDisc.accent("syringe.fill")
                }
            }
            .buttonStyle(.plain)
        case let .expiring(product, more):
            NavigationLink {
                ProductDetailView(product: product)
            } label: {
                BoardRow(title: product.isExpired ? "유통기한이 지난 용품" : "유통기한 임박",
                         subtitle: HomeNotice.expiryLine(product, more: more), showsChevron: true) {
                    BoardDisc.watch("clock.badge.exclamationmark.fill")
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Reorder Summary Card

    @ViewBuilder
    var reorderSummaryCard: some View {
        if !productVM.lowStockProducts.isEmpty {
            NavigationLink {
                ProductListView()
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    BoardRow(title: "재주문 필요",
                             subtitle: "\(productVM.lowStockProducts.count)개 용품의 재고가 부족합니다",
                             showsChevron: true) {
                        BoardDisc.watch("cart.fill")
                    }
                    VStack(spacing: 0) {
                        ForEach(productVM.lowStockProducts.prefix(3)) { product in
                            HStack(spacing: 12) {
                                Text(product.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if let remaining = product.remainingQuantity {
                                    Text("\(remaining)\(product.effectiveUnit.displayName) 남음")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppColors.watch)
                                        .monospacedDigit()
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                    .padding(.leading, Board.dividerInset)
                    .padding(.trailing, 16)
                    .padding(.top, -4)
                    .padding(.bottom, 12)
                }
                .boardCard()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("재주문 필요. \(productVM.lowStockProducts.count)개 용품의 재고가 부족합니다.")
        }
    }

    // MARK: - AI Advice Shortcut

    var aiAdviceShortcut: some View {
        NavigationLink {
            AIAdviceView()
        } label: {
            BoardRow(title: "AI 육아 조언", subtitle: "궁금한 점을 물어보세요", showsChevron: true) {
                BoardDisc(icon: "bubble.left.and.text.bubble.right.fill", ink: .purple)
            }
            .boardCard()
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sound Shortcut

    var soundShortcutCard: some View {
        let player = SoundPlayerService.shared

        return Group {
            if player.isPlaying, let sound = player.currentSound {
                // 재생 중: 미니 플레이어
                BoardRow(title: sound.name,
                         subtitle: player.timerText.map { "타이머 \($0)" } ?? "재생 중",
                         subtitleColor: player.timerText == nil ? AppColors.ink2 : AppColors.watch) {
                    BoardDisc(icon: sound.icon, ink: .blue)
                        .symbolEffect(.pulse, isActive: true)
                } trailing: {
                    HStack(spacing: 4) {
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(.blue)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(player.isPlaying ? "일시 정지" : "재생")

                        Button { player.stop() } label: {
                            Image(systemName: "stop.circle.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(AppColors.ink2)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("멈춤")
                    }
                }
                .boardCard()
            } else {
                // 미재생: 소리 바로가기
                NavigationLink {
                    SoundPlayerView()
                } label: {
                    BoardRow(title: "아기 소리", subtitle: "백색소음, 자장가 등", showsChevron: true) {
                        BoardDisc(icon: "speaker.wave.2.fill", ink: .blue)
                    }
                    .boardCard()
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 다른 안내 판의 한 줄(156).
enum HomeNotice: Identifiable {
    case unrecordedVaccinations(Int)
    case upcomingVaccinations(Int)
    case expiring(BabyProduct, more: Int)

    var id: String {
        switch self {
        case .unrecordedVaccinations: "unrecorded"
        case .upcomingVaccinations: "upcoming"
        case let .expiring(product, _): "expiring-\(product.id)"
        }
    }

    /// 마지막 줄 — 남은 것이 있으면 「… 외 2건」.
    static func expiryLine(_ product: BabyProduct, more: Int) -> String {
        more > 0 ? "\(expiryLine(product)) 외 \(more)건" : expiryLine(product)
    }

    /// 「순한 물티슈, 12월 25일까지」.
    static func expiryLine(_ product: BabyProduct) -> String {
        let until = product.expiryDate.map { "\(DateFormatters.shortDate.string(from: $0))까지" }
        return [product.name, until].compactMap { $0 }.joined(separator: ", ")
    }
}

/// 홈 머리의 동그라미(48) — 사진이 있으면 사진, 없으면 이름 첫 글자(시안).
struct HomeAvatar: View {
    let baby: Baby

    private var initial: some View {
        Text(String(baby.name.prefix(1)))
            .font(.title3.weight(.semibold))
            .foregroundStyle(DS2.Color.accent)
            .frame(width: 48, height: 48)
            .background(Board.surface, in: Circle())
            .overlay(Circle().stroke(Color.black.opacity(0.06), lineWidth: 0.5))
    }

    var body: some View {
        Group {
            if let photoURL = baby.photoURL {
                CachedAsyncImage(url: photoURL, size: CGSize(width: 48, height: 48)) {
                    initial
                }
                .frame(width: 48, height: 48)
                .clipShape(Circle())
            } else {
                initial
            }
        }
        .accessibilityHidden(true)
    }
}
