import Foundation
import UserNotifications

@MainActor @Observable
final class ProductViewModel: OptimisticReplaceable, UserScoped {
    var products: [BabyProduct] = []
    var isLoading = false
    var errorMessage: String?
    var showAddProduct = false
    var selectedCategory: BabyProduct.ProductCategory?
    var searchText = ""

    // Form
    var name = ""
    var brand = ""
    var category: BabyProduct.ProductCategory = .diaper
    var purchaseDate = Date()
    var hasPurchaseDate = true
    var purchasePrice = ""
    var purchaseStore = ""
    var quantity = ""
    var quantityUnit: BabyProduct.QuantityUnit = .count
    var size = ""
    var rating: Int?
    var babyReaction: BabyProduct.BabyReaction?
    var allergyNote = ""
    var note = ""
    var isActive = true
    var expiryDate: Date?
    var hasExpiry = false
    var reorderReminder = false
    var reorderThreshold = ""
    var selectedBabyId: String?

    // Catalog
    var catalog: [CatalogProduct] = []
    var isCatalogLoading = false
    var catalogError: String?
    var selectedCatalogProduct: CatalogProduct?

    let firestoreService = FirestoreService.shared

    func loadCatalog() async {
        isCatalogLoading = true
        catalogError = nil
        do {
            catalog = try await CatalogService.fetchCatalog()
            if catalog.isEmpty {
                catalogError = "Firestore 조회 성공, 문서 0개"
            }
        } catch {
            logSilent("카탈로그 로드 실패", error: error, logger: AppLogger.catalog)
            catalogError = "추천 목록을 불러오지 못했어요. 잠시 후 다시 시도해 주세요."
        }
        isCatalogLoading = false
    }

    // MARK: - Filtered Lists

    var filteredProducts: [BabyProduct] {
        var result = products

        if let cat = selectedCategory {
            result = result.filter { $0.category == cat }
        }

        if !searchText.isEmpty {
            let query = searchText.lowercased()
            result = result.filter {
                $0.name.lowercased().contains(query) ||
                ($0.brand?.lowercased().contains(query) ?? false)
            }
        }

        return result.sorted { $0.updatedAt > $1.updatedAt }
    }

    var activeProducts: [BabyProduct] {
        filteredProducts.filter(\.isActive)
    }

    var inactiveProducts: [BabyProduct] {
        filteredProducts.filter { !$0.isActive }
    }

    var lowStockProducts: [BabyProduct] {
        products.filter(\.isLowStock)
    }

    var expiringSoonProducts: [BabyProduct] {
        products.filter { $0.isExpiringSoon || $0.isExpired }
    }

    var totalSpent: Int {
        products.compactMap(\.purchasePrice).reduce(0, +)
    }

    var spentByCategory: [(BabyProduct.ProductCategory, Int)] {
        let grouped = Dictionary(grouping: products) { $0.category }
        return grouped.compactMap { category, items in
            let total = items.compactMap(\.purchasePrice).reduce(0, +)
            return total > 0 ? (category, total) : nil
        }.sorted { $0.1 > $1.1 }
    }

    // MARK: - Catalog Suggestions

    func fetchCatalogSuggestions(text: String, category: BabyProduct.ProductCategory) -> [CatalogProduct] {
        CatalogService.findMatches(userText: text, category: category, catalog: catalog)
    }

    // MARK: - Age-based Recommendations

    /// 아기 월령 기반 추천 용품 목록 (정적 카탈로그).
    /// babyAgeMonths를 외부에서 주입받아 computed property로 노출합니다.
    func ageBasedRecommendations(ageInMonths: Int) -> [ProductRecommendation] {
        ProductRecommendationService.recommendations(for: ageInMonths)
    }

    // MARK: - Popular Products (카탈로그 기반)

    /// 카탈로그에서 인기 용품 top-N을 반환합니다.
    func popularCatalogProducts(limit: Int = 5) -> [CatalogProduct] {
        CatalogService.popularProducts(from: catalog, limit: limit)
    }

    // MARK: - Reorder Insights

    /// 재구매 임박 소모품 목록 (7일 이내).
    func reorderInsights(reorderDates: [String: Date]) -> [BabyProduct] {
        ProductRecommendationService.reorderCandidates(
            from: activeProducts,
            reorderDates: reorderDates,
            thresholdDays: 7
        )
    }

    // MARK: - Coupang Deep Link (추천용)

    /// 추천 용품에 대한 쿠팡 검색 URL을 반환합니다.
    func coupangURL(for recommendation: ProductRecommendation) -> URL? {
        CoupangAffiliateService.searchURL(for: recommendation)
    }
}
