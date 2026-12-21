import SwiftUI

struct ProductDetailView: View {
    let product: BabyProduct
    @Environment(ProductViewModel.self) var productVM
    @Environment(PurchaseViewModel.self) var purchaseVM
    @Environment(AuthViewModel.self) var authVM
    @Environment(\.dismiss) var dismiss

    /// 「용품 삭제」를 눌렀다 — 지울지 묻는 중.
    @State var deletingProduct: BabyProduct?
    @State var useAmount = 1
    @State var showSafari = false
    @State var safariURL: URL?
    @State var showAddPurchase = false
    @State var showPurchaseConfirmAlert = false

    var body: some View {
        List {
                infoSections
                purchaseSections1
                purchaseSections2
        }
        .navigationTitle(product.category.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .deleteQuestion($deletingProduct, text: DeleteQuestion.product) { product in
            guard let userId = authVM.currentUserId else { return }
            dismiss()   // 화면은 바로 닫는다 — 안 되면 닫힌 뒤에도 보이는 안내로 알린다
            Task {
                if let reason = await productVM.deleteProduct(product, userId: userId) {
                    InfoToastCenter.shared.show(reason)
                }
            }
        }
        .sheet(isPresented: $showSafari, onDismiss: {
            showPurchaseConfirmAlert = true
        }) {
            if let url = safariURL {
                SafariView(url: url)
                    .ignoresSafeArea()
            }
        }
        .alert("구매를 완료하셨나요?", isPresented: $showPurchaseConfirmAlert) {
            Button("구매 기록 추가") {
                showAddPurchase = true
            }
            Button("나중에", role: .cancel) {}
        } message: {
            Text("구매 기록을 추가하면 재고와 지출을 관리할 수 있습니다.")
        }
        .sheet(isPresented: $showAddPurchase) {
            AddPurchaseRecordView(product: product)
        }
        .task {
            guard let userId = authVM.currentUserId else { return }
            if purchaseVM.records.isEmpty {
                await purchaseVM.loadRecords(userId: userId)
            }
        }
    }
}
