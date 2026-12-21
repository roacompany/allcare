import SwiftUI

extension ProductDetailView {
    @ViewBuilder
    var purchaseSections1: some View {
            // 구매 관리
            Section("구매 관리") {
                Button {
                    if let url = CoupangAffiliateService.reorderURL(for: product) {
                        safariURL = url
                        showSafari = true
                    }
                } label: {
                    if product.coupangURL != nil {
                        Label("재주문", systemImage: "arrow.clockwise.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    } else {
                        Label("쿠팡에서 검색", systemImage: "magnifyingglass")
                    }
                }

                Text("쿠팡 파트너스 활동의 일환으로 일정액의 수수료를 제공받습니다.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Button {
                    showAddPurchase = true
                } label: {
                    Label {
                        Text("구매 기록 추가")
                    } icon: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                let productRecords = purchaseVM.recordsForProduct(product.id)
                if !productRecords.isEmpty {
                    NavigationLink {
                        productPurchaseHistory(productRecords)
                    } label: {
                        Label {
                            HStack {
                                Text("구매 이력")
                                Spacer()
                                Text("\(productRecords.count)건")
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(.purple)
                        }
                    }
                }

                if let avgDays = purchaseVM.averageReorderDays(for: product.id) {
                    reorderPredictionCard(avgDays: avgDays)
                }
            }

            // Low stock banner
            if product.isLowStock {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("재고가 부족합니다")
                                .font(.subheadline.weight(.medium))
                            if let remaining = product.remainingQuantity {
                                Text("\(remaining)개 남음")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            if let url = CoupangAffiliateService.reorderURL(for: product) {
                                safariURL = url
                                showSafari = true
                            }
                        } label: {
                            Text(product.coupangURL != nil ? "재주문" : "구매하기")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Color.orange)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.orange.opacity(0.08))
            }
    }

    @ViewBuilder
    func reorderPredictionCard(avgDays: Int) -> some View {
        let nextDate = purchaseVM.nextReorderDate(for: product.id)
        let isOverdue = nextDate.map { $0 < Date() } ?? false
        let cal = Calendar.current

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(isOverdue ? .orange : Color.blue)
                Text("평균 재주문 주기: \(avgDays)일")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isOverdue ? .orange : Color.blue)
            }
            if let next = nextDate {
                let month = cal.component(.month, from: next)
                let day = cal.component(.day, from: next)
                if isOverdue {
                    Text("재주문 시기가 지났습니다")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text("다음 재주문 예상: \(month)월 \(day)일")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isOverdue ? Color.orange.opacity(0.08) : Color.blue.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }

    @ViewBuilder
    var purchaseSections2: some View {
            // Purchase info
            Section("구매 정보") {
                if let date = product.purchaseDate {
                    HStack {
                        Text("구매일")
                        Spacer()
                        Text(DateFormatters.fullDate.string(from: date))
                            .foregroundStyle(.secondary)
                    }
                }
                if let price = product.priceText {
                    HStack {
                        Text("가격")
                        Spacer()
                        Text(price)
                            .foregroundStyle(.secondary)
                    }
                }
                if let store = product.purchaseStore {
                    HStack {
                        Text("구매처")
                        Spacer()
                        Text(store)
                            .foregroundStyle(.secondary)
                    }
                }
                if let size = product.size {
                    HStack {
                        Text("사이즈")
                        Spacer()
                        Text(size)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Baby reaction
            if product.babyReaction != nil || product.allergyNote != nil || product.rating != nil {
                Section("아기 반응") {
                    if let reaction = product.babyReaction {
                        HStack {
                            Text("반응")
                            Spacer()
                            Text("\(reaction.emoji) \(reaction.displayName)")
                        }
                    }
                    if let rating = product.rating {
                        HStack {
                            Text("평점")
                            Spacer()
                            HStack(spacing: 2) {
                                ForEach(1...5, id: \.self) { star in
                                    Image(systemName: star <= rating ? "star.fill" : "star")
                                        .font(.caption)
                                        .foregroundStyle(star <= rating ? .yellow : .secondary)
                                }
                            }
                        }
                    }
                    if let allergyNote = product.allergyNote {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("알러지/주의사항")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(allergyNote)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }

            // Dates
            if product.openedDate != nil || product.expiryDate != nil {
                Section("날짜") {
                    if let opened = product.openedDate {
                        HStack {
                            Text("개봉일")
                            Spacer()
                            Text(DateFormatters.shortDate.string(from: opened))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let expiry = product.expiryDate {
                        HStack {
                            Text("유통기한")
                            Spacer()
                            Text(DateFormatters.shortDate.string(from: expiry))
                                .foregroundStyle(product.isExpired ? .red : product.isExpiringSoon ? .orange : .secondary)
                        }
                    }
                }
            }

            // Note
            if let note = product.note {
                Section("메모") {
                    Text(note)
                }
            }

            // Actions
            Section {
                Button {
                    Task {
                        guard let userId = authVM.currentUserId else { return }
                        await productVM.toggleActive(product, userId: userId)
                    }
                } label: {
                    Label(
                        product.isActive ? "사용 완료로 변경" : "사용 중으로 변경",
                        systemImage: product.isActive ? "checkmark.circle" : "arrow.uturn.backward"
                    )
                }

                Button(role: .destructive) {
                    deletingProduct = product
                } label: {
                    Label("삭제", systemImage: "trash")
                }
            }
        }
    }
