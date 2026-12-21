import Foundation

// MARK: - LoadingStateful (withLoading)

/// `isLoading` 토글 보일러를 헬퍼로 추상화. ViewModel 이 채택 후 `withLoading { ... }` 사용.
///
/// 정책:
/// - `defer { isLoading = false }` 누락 invariant 보장 — early-return / throw / cancellation 모두 안전.
/// - 중첩 호출은 외부 wrapper 만 effective (안쪽에서 다시 true→false 토글되어도 손해 없음).
@MainActor
protocol LoadingStateful: AnyObject {
    var isLoading: Bool { get set }
}

extension LoadingStateful {
    /// async 블록을 실행하는 동안 `isLoading = true`, 종료 시 자동 false.
    /// throws 도 rethrows 로 전파 — 상위가 do/catch 처리.
    func withLoading<T>(_ op: () async throws -> T) async rethrows -> T {
        isLoading = true
        defer { isLoading = false }
        return try await op()
    }
}

// MARK: - ListUndo · serverRejection

/// 목록에서 하나를 먼저 바꾸고(nil = 뺀다), 저장이 안 되면 **그 하나만** 제자리로 돌린다.
/// 🩸 목록을 통째로 되돌리거나 옛 자리 번호로 덮어쓰면, 서버를 기다리는 사이 들어온 다른 기록이 사라지거나 둘로 보였다.
struct ListUndo<Item: Identifiable> {
    private let original: Item
    private let index: Int
    /// 바로 뒤에 있던 것 — 그사이 앞에 새 기록이 들어와도 제자리를 찾는다.
    private let next: Item.ID?

    /// 목록에 없던 것이면 nil(되돌릴 것도 없다).
    init?(_ items: inout [Item], id: Item.ID, to updated: Item?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        self.index = index
        original = items[index]
        next = items.indices.contains(index + 1) ? items[index + 1].id : nil
        if let updated { items[index] = updated } else { items.remove(at: index) }
    }

    func putBack(in items: inout [Item]) {
        if let now = items.firstIndex(where: { $0.id == original.id }) {
            items[now] = original
        } else if let next {
            items.insert(original, at: items.firstIndex { $0.id == next } ?? min(index, items.count))
        } else {
            items.append(original)
        }
    }
}

/// 불러오는 동안 이 휴대폰에서 적고 고치고 지운 기록 — 그 전에 물은 답이 목록을 덮지 않게 다시 얹는다.
/// 🩸 앱을 열자마자 적은 기저귀가 잠시 뒤 홈에서 사라졌다(저장은 됐다). 오늘 기록은 두 번 나눠 물어, 첫 답 뒤에 적은 것은 답에 없다.
struct RecordChanges {
    private var latest: [Activity.ID: Activity?] = [:]

    /// - Parameter record: 적거나 고친 기록. 지웠으면 nil.
    mutating func note(_ id: Activity.ID, _ record: Activity?) {
        latest.updateValue(record, forKey: id)
    }

    /// 서버가 거부했다 — 답에 있는 그대로가 맞다.
    mutating func forget(_ id: Activity.ID) {
        latest.removeValue(forKey: id)
    }

    /// - Parameter belongs: 이 목록에 드는 기록인가.
    func applied(to answer: [Activity], where belongs: (Activity) -> Bool) -> [Activity] {
        guard !latest.isEmpty else { return answer }
        let mine = latest.values.compactMap { $0 }.filter(belongs)
        return (answer.filter { !latest.keys.contains($0.id) } + mine).sorted { $0.startTime > $1.startTime }
    }
}

/// 서버가 거부했으면 그 에러, 받아들였으면 nil. 답이 늦는 것(`.timedOut`)은 거부가 아니다 —
/// 쓰기는 기기에 남았고 연결되면 서버에도 간다(FirestoreService+ConfirmedWrite).
@MainActor
func serverRejection(of write: () async throws -> Void) async -> Error? {
    do {
        try await write()
        return nil
    } catch ServerConfirmationError.timedOut {
        return nil
    } catch {
        return error
    }
}

// MARK: - OptimisticReplaceable (optimisticReplace)

/// Optimistic update + 자동 rollback 패턴 추상화.
///
/// 정책:
/// - save 성공 시 nil 반환, 실패 시 error 반환 (호출자가 errorMessage 매핑).
/// - 배열의 같은 `id` 원소를 찾아 교체. firstIndex 검색 + rollback 모두 helper 내부.
/// - LoadingStateful 와 직교 — 두 protocol 모두 채택 가능.
@MainActor
protocol OptimisticReplaceable: AnyObject {}

extension OptimisticReplaceable {
    /// 배열의 같은 id 원소를 `updated` 로 교체 → save → 실패 시 `original` 로 rollback.
    /// 항목을 찾지 못하면 save 만 수행하고 결과 반환.
    @discardableResult
    func optimisticReplace<Item: Identifiable>(
        in items: ReferenceWritableKeyPath<Self, [Item]>,
        original: Item,
        with updated: Item,
        save: () async throws -> Void
    ) async -> Error? where Item.ID: Equatable {
        let undo = ListUndo(&self[keyPath: items], id: original.id, to: updated)
        do {
            try await save()
            return nil
        } catch {
            undo?.putBack(in: &self[keyPath: items])
            return error
        }
    }

    /// 배열에서 하나를 먼저 빼고 지운다 — 서버가 거부하면 그 하나만 제자리로 돌리고 그 에러를 돌려준다(nil = 지워졌다).
    /// - Parameter stillShown: 답이 왔을 때도 같은 아기의 목록인가 — 아니면 되돌리지 않는다(다른 아기 목록에 끼어든다).
    func optimisticDelete<Item: Identifiable>(
        _ id: Item.ID, in items: ReferenceWritableKeyPath<Self, [Item]>,
        stillShown: () -> Bool = { true }, delete: () async throws -> Void
    ) async -> Error? {
        let undo = ListUndo(&self[keyPath: items], id: id, to: nil)
        let rejection = await serverRejection(of: delete)
        if rejection != nil, stillShown() { undo?.putBack(in: &self[keyPath: items]) }
        return rejection
    }
}
