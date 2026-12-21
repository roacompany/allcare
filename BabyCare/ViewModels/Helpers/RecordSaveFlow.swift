import Foundation

/// 「저장」 한 번의 끝 — 창은 `saved` 일 때만 안내 · 재고 · 비우기를 한다.
enum RecordSaveOutcome: Equatable {
    /// 저장됐다(망이 끊겨 기기에 담아 둔 것도 저장이다). 들고 있는 것이 저장된 그 기록이다.
    case saved(Activity)
    /// 비슷한 시간에 같은 기록이 있다 — 저장하지 않았고 칸과 타이머는 그대로다. 사람에게 묻는다.
    case needsConfirm
    /// 저장할 수 없는 값 — 까닭은 `ActivityViewModel.errorMessage`. 방금 저장한 「저장」을 잇달아 누른 것이면 까닭 없이 이것만(할 일이 없다).
    case blocked
}

/// 기록 저장 → (같은 종류 용품이 둘 이상이면) 「사용할 용품 선택」 → 끝(단추 멈춤 · 창 닫기 · 저장 안내).
///
/// `Saved` = 끝낼 때 넘길 값(통합 기록 시트는 저장한 기록 · 칸별 기록 화면은 `Void`).
struct RecordSaveFlow<Saved> {
    private(set) var isSaving = false
    private(set) var productCandidates: [BabyProduct] = []
    /// 고르기 창을 띄우나 — 목록과 따로 둔다(닫히며 내려가는 동안에도 목록은 그려져야 한다).
    private(set) var isPickingProduct = false
    /// 「중복 기록」을 묻는 중 — 저장은 멈춰 있다.
    private(set) var isAskingDuplicate = false
    private var pending: Saved?

    mutating func begin() {
        isSaving = true
        isAskingDuplicate = false
        productCandidates = []
        isPickingProduct = false
        pending = nil
    }

    /// 비슷한 시간에 같은 기록이 있다 — 저장을 멈추고 묻는다. 「저장」이면 `begin()` 부터 다시, 「취소」면 그대로 끝.
    mutating func askDuplicate() {
        failed()
        isAskingDuplicate = true
    }

    /// 물음 창이 닫힌다 — 띄움만 끈다(「저장」으로 이미 다시 시작했으면 그 저장은 이어진다).
    mutating func dismissDuplicateQuestion() {
        isAskingDuplicate = false
    }

    /// 저장이 실패했다 — 끝(안내 없이 단추만 멈춤).
    mutating func failed() {
        isSaving = false
        productCandidates = []
        isPickingProduct = false
        pending = nil
    }

    /// 저장됐다. 고를 용품이 있으면 고르기로 가고 nil(아직 안 끝남), 없으면 끝 — 돌려준 값으로 끝을 알린다.
    mutating func saved(_ value: Saved, candidates: [BabyProduct]?) -> Saved? {
        if let candidates, !candidates.isEmpty {
            productCandidates = candidates
            isPickingProduct = true
            pending = value
            return nil
        }
        isSaving = false
        pending = nil
        return value
    }

    /// 시트 바인딩이 닫기 시작할 때 — 띄움만 끈다. 목록은 다 닫힌 뒤(`pickerClosed`) 비운다
    /// (먼저 비우면 닫히며 내려가는 동안 빈 목록이 비친다 · 2026-11-14 검토).
    mutating func dismissPicker() {
        isPickingProduct = false
    }

    /// 고르기 창이 닫혔다 — 골랐든 「건너뛰기」든 아래로 내렸든. 저장 중이었으면 끝(저장한 값을 돌려준다),
    /// 이미 끝났거나 저장 중이 아니면 nil(끝은 한 번만).
    mutating func pickerClosed() -> Saved? {
        isPickingProduct = false
        productCandidates = []
        guard isSaving, let value = pending else { return nil }
        isSaving = false
        pending = nil
        return value
    }
}
