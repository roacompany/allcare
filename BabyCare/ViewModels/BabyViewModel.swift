import Foundation
import UIKit

@MainActor @Observable
final class BabyViewModel: UserScoped {
    var babies: [Baby] = []
    var selectedBaby: Baby?
    var isLoading = true
    private(set) var hasInitialLoad = false
    var errorMessage: String?
    var showAddBaby = false

    // Form fields
    var babyName = ""
    var babyBirthDate = Date()
    var babyGender: Baby.Gender = .male
    var babyBloodType: Baby.BloodType?
    var babyPhoto: UIImage?

    private let firestoreService: BabyFirestoreProviding
    private let storageService: StorageServiceProviding
    /// 로그아웃할 때마다 오른다 — 묻는 사이 달라졌으면 그 답은 앞사람의 것이라 버린다(점검표 73).
    private var session = 0

    init(firestoreService: BabyFirestoreProviding = FirestoreService.shared,
         storageService: StorageServiceProviding = StorageService.shared) {
        self.firestoreService = firestoreService
        self.storageService = storageService
    }

    // MARK: - Data User Resolution

    /// Returns the userId whose Firestore path should be used for data loading/saving.
    /// For shared babies this is the owner's userId; for own babies it falls back to the current user.
    func dataUserId(currentUserId: String?) -> String? {
        selectedBaby?.ownerUserId ?? currentUserId
    }

    /// Resolves the data userId for the selected baby.
    /// Returns nil if no authenticated user.
    func resolvedUserId(auth: AuthViewModel) -> String? {
        guard let currentUserId = auth.currentUserId else { return nil }
        return dataUserId(currentUserId: currentUserId) ?? currentUserId
    }

    /// 시리(App Intents)가 읽을 "어디에 기록할지" 스냅샷을 갱신한다.
    ///
    /// 🔒 로그인 안 됐거나 아기를 안 골랐으면 **지운다**. 남겨두면 시리가 로그아웃 뒤에도
    ///    이전 경로에 계속 쓴다 — 공유 아기면 `dataUserId` 가 `currentUserId` 없이도
    ///    소유자 uid 를 돌려주므로 여기서 막지 않으면 새지 않는 것처럼 보이면서 샌다.
    func publishSiriContext(currentUserId: String?) {
        guard let currentUserId, let baby = selectedBaby else {
            return SiriRecordContextStore.clear()
        }
        SiriRecordContextStore.update(
            ownerUserId: dataUserId(currentUserId: currentUserId),
            babyId: baby.id,
            babyName: baby.name
        )
    }

    /// 지금 켜는 타이머의 주인 — 시리 스냅숏과 같은 해석(`dataUserId` + 고른 아기).
    /// 🔒 로그인 확인이 먼저다 — `dataUserId` 는 로그아웃 뒤에도 공유 아기의 소유자 uid 를 돌려준다(위 `publishSiriContext` 와 같은 까닭).
    func timerOwner(currentUserId: String?) -> TimerOwner? {
        guard let currentUserId, let baby = selectedBaby else { return nil }
        return SiriRecordContext.resolve(
            ownerUserId: dataUserId(currentUserId: currentUserId),
            babyId: baby.id,
            babyName: nil
        ).timerOwner
    }

    // MARK: - Account Switch Reset

    /// 로그아웃/계정 전환 시 사용자 데이터 초기화 (계정 간 잔존 방지).
    func reset() {
        session += 1
        babies = []
        selectedBaby = nil
        isLoading = false
        hasInitialLoad = false
        errorMessage = nil
        resetForm()
    }

    /// 새 목록 기준 선택 아기 재검증 — 현재 선택이 목록에 없으면 첫 아기로(계정 전환 stale 선택 방지).
    static func resolveSelection(current: Baby?, in babies: [Baby]) -> Baby? {
        if let current, babies.contains(where: { $0.id == current.id }) { return current }
        return babies.first
    }

    /// **특정 아기**에 대한 데이터 경로 userId — 그 아기의 owner 를 직접 사용(현재 선택 아기와 무관).
    /// `dataUserId()`는 selectedBaby 기준이라, 비선택 공유 아기를 삭제/수정할 때 엉뚱한 경로를
    /// 가리켜 삭제가 조용히 실패하는 버그(RC1)를 유발 → 대상 아기의 ownerUserId 를 직접 쓴다.
    static func ownerUserId(for baby: Baby, currentUserId: String?) -> String? {
        baby.ownerUserId ?? currentUserId
    }

    /// 이 사람이 이 아기를 지워도 되나 — 처음 등록한 사람(주인)만.
    /// 규칙은 공유받은 가족에게도 아기와 그 밑 쓰기를 열어 둔다(기록을 같이 쓰려고) → 막는 자리는 앱이다.
    /// 🩸 2026-11-14 검토: 공유받은 가족이 「아기 삭제」를 누르면 주인의 기록이 통째로 지워지고, 주인 숫자 칸에서만 막혀 「실패」로 보였다.
    nonisolated static func mayDelete(_ baby: Baby, currentUserId: String?) -> Bool {
        guard let currentUserId else { return false }
        return (baby.ownerUserId ?? currentUserId) == currentUserId
    }

    // MARK: - Validation

    var isFormValid: Bool {
        !babyName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - CRUD

    func loadBabies(userId: String) async {
        // UI 테스트 모드: 즉시 목 데이터 사용 (또는 UI_TESTING_NO_BABY 시 empty state)
        if CommandLine.arguments.contains("UI_TESTING") {
            hasInitialLoad = true
            isLoading = false
            if CommandLine.arguments.contains("UI_TESTING_NO_BABY") {
                babies = []
                selectedBaby = nil
            } else {
                let mockBaby = Baby(
                    id: "mock-baby-id",
                    name: "테스트 아기",
                    birthDate: Calendar.current.date(byAdding: .month, value: -6, to: Date()) ?? Date(),
                    gender: .female
                )
                babies = [mockBaby]
                selectedBaby = mockBaby
            }
            return
        }

        let mine = session
        isLoading = true
        defer {
            if session == mine {
                isLoading = false
                hasInitialLoad = true
            }
        }
        do {
            var allBabies = try await RetryHelper.withRetry {
                try await self.firestoreService.fetchBabies(userId: userId)
            }

            // 공유된 아기도 로드 (병렬 패치, 1개 실패해도 나머지 계속)
            let sharedAccess: [SharedBabyAccess]
            do {
                sharedAccess = try await firestoreService.fetchSharedAccess(userId: userId)
            } catch {
                logSilent("공유 접근 로드 실패", error: error, logger: AppLogger.firestore)
                sharedAccess = []
            }
            let sharedBabies = await withTaskGroup(of: Baby?.self) { group in
                for access in sharedAccess {
                    group.addTask {
                        do {
                            guard var baby = try await self.firestoreService.fetchBaby(userId: access.ownerUserId, babyId: access.babyId) else {
                                // owner가 아기를 삭제 → 본인 stale sharedAccess 자가정리 (권한상 본인 문서만 가능, #2 admin 공유통계 과대 방지)
                                try? await self.firestoreService.removeSharedAccess(accessId: "\(access.ownerUserId)_\(access.babyId)", userId: userId)
                                return nil
                            }
                            // Tag shared baby with its owner's userId so all data loads use the correct Firestore path
                            baby.ownerUserId = access.ownerUserId
                            return baby
                        } catch {
                            logSilent("공유 아기 로드 실패: \(access.babyId)", error: error, logger: AppLogger.firestore)
                            return nil
                        }
                    }
                }
                var results: [Baby] = []
                for await baby in group {
                    if let baby { results.append(baby) }
                }
                return results
            }
            for baby in sharedBabies where !allBabies.contains(where: { $0.id == baby.id }) {
                allBabies.append(baby)
            }

            // Tag own babies with the current user's ID for consistency
            for index in allBabies.indices where allBabies[index].ownerUserId == nil {
                allBabies[index].ownerUserId = userId
            }

            guard session == mine else { return }
            babies = allBabies
            // 계정 전환 시 이전 계정 selectedBaby 잔존 방지 — 새 목록 기준 재검증
            selectedBaby = Self.resolveSelection(current: selectedBaby, in: babies)
        } catch {
            logSilent("아기 정보를 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            guard session == mine else { return }
            errorMessage = "아기 정보를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 아기를 등록한다 — 사진은 기다리지 않는다. 돌려주는 것은 뒤에서 사진을 올리는 일(없으면 nil).
    /// 🩸 점검표 143: 사진을 먼저 올려, 사진이 안 올라가면 등록이 통째로 실패했다.
    @discardableResult
    func addBaby(userId: String) async -> Task<Void, Never>? {
        guard !isLoading else { return nil }   // 중복 탭/재진입 방지 (RC2: 서로 다른 UUID 중복 생성 차단)
        guard isFormValid else {
            errorMessage = "아기 이름을 입력해주세요."
            return nil
        }

        let mine = session
        isLoading = true
        defer { if session == mine { isLoading = false } }
        errorMessage = nil

        var baby = Baby(
            name: babyName.trimmingCharacters(in: .whitespaces),
            birthDate: babyBirthDate,
            gender: babyGender,
            bloodType: babyBloodType
        )
        let photo = babyPhoto   // 「저장」을 누를 때의 사진

        var isWaitingForNetwork = false
        do {
            try await firestoreService.createBaby(baby, userId: userId)
        } catch ServerConfirmationError.timedOut {
            // 기기에 남아 연결되면 들어간다 — 실패로 알리면 다시 눌러 같은 아기가 둘 생긴다.
            isWaitingForNetwork = true
        } catch {
            logSilent("아기 추가에 실패했습니다", error: error, logger: AppLogger.firestore)
            if session == mine { errorMessage = "아기 추가에 실패했습니다. 잠시 후 다시 시도해 주세요." }
            return nil
        }
        guard session == mine else { return nil }
        if isWaitingForNetwork { InfoToastCenter.shared.show("연결되면 저장됩니다") }

        baby.ownerUserId = userId
        babies.append(baby)
        if selectedBaby == nil { selectedBaby = baby }
        resetForm()
        showAddBaby = false

        guard let photo else { return nil }
        return Task { await attachPhoto(photo, to: baby.id, userId: userId) }
    }

    /// 등록한 아기에 사진을 붙인다 — 안 올라가도 아기는 그대로다.
    private func attachPhoto(_ photo: UIImage, to babyId: String, userId: String) async {
        let mine = session
        do {
            let url = try await storageService.uploadBabyPhoto(photo, userId: userId, babyId: babyId)
            guard session == mine else { return }
            let rejection = await serverRejection {
                try await firestoreService.updateBabyPhoto(url, babyId: babyId, userId: userId)
            }
            if let rejection { throw rejection }
            if let index = babies.firstIndex(where: { $0.id == babyId }) { babies[index].photoURL = url }
            if selectedBaby?.id == babyId { selectedBaby?.photoURL = url }
        } catch {
            logSilent("아기 사진을 붙이지 못했습니다", error: error, logger: AppLogger.storage)
            guard session == mine else { return }
            InfoToastCenter.shared.show("사진은 아기 정보에서 다시 넣어 주세요")
        }
    }

    func updateBaby(_ baby: Baby, userId: String) async {
        let mine = session
        var updated = baby
        updated.updatedAt = Date()
        guard let undo = ListUndo(&babies, id: baby.id, to: updated) else { return }

        do {
            try await firestoreService.updateBaby(updated, userId: userId)
            if selectedBaby?.id == baby.id {
                selectedBaby = updated
            }
        } catch {
            logSilent("아기 정보 수정에 실패했습니다", error: error, logger: AppLogger.firestore)
            guard session == mine else { return }
            undo.putBack(in: &babies)
            errorMessage = "아기 정보 수정에 실패했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 사진 포함 업데이트 — 새 사진이 있으면 Storage 업로드 후 photoURL 반영하여 저장.
    func updateBaby(_ baby: Baby, photo: UIImage?, userId: String) async {
        guard let photo else {
            await updateBaby(baby, userId: userId)
            return
        }
        let mine = session
        var updated = baby
        do {
            updated.photoURL = try await storageService.uploadBabyPhoto(photo, userId: userId, babyId: baby.id)
        } catch {
            logSilent("사진 업로드에 실패했습니다", error: error, logger: AppLogger.firestore)
            guard session == mine else { return }
            errorMessage = "사진 업로드에 실패했습니다. 잠시 후 다시 시도해 주세요."
            return
        }
        await updateBaby(updated, userId: userId)
    }

    /// 아기를 지운다 — 주인만(`mayDelete`). 공유받은 가족이면 아무것도 지우지 않고 「실패」(문구는 전과 같다).
    func deleteBaby(_ baby: Baby, currentUserId: String) async {
        guard Self.mayDelete(baby, currentUserId: currentUserId) else {
            errorMessage = "아기 삭제에 실패했습니다. 잠시 후 다시 시도해 주세요."
            return
        }
        let userId = currentUserId // 주인 = 나 — 지우는 경로는 내 아래뿐
        let mine = session
        let undo = ListUndo(&babies, id: baby.id, to: nil)
        let wasSelected = selectedBaby?.id == baby.id
        if wasSelected { selectedBaby = babies.first }
        let movedTo = selectedBaby?.id

        do {
            try await firestoreService.deleteBaby(baby.id, userId: userId)
            // Firestore cascade 성공 후 Storage 사진도 정리 (PII 잔존 방지).
            // 실패는 기록만 — 문서는 이미 삭제됐으므로 롤백·삭제 UX 차단 대상 아님.
            do {
                try await storageService.deleteBabyStorage(userId: userId, babyId: baby.id)
            } catch {
                logSilent("아기 Storage 사진 정리 실패", error: error, logger: AppLogger.storage)
            }
        } catch {
            logSilent("아기 삭제에 실패했습니다", error: error, logger: AppLogger.firestore)
            guard session == mine else { return }
            undo?.putBack(in: &babies)
            if wasSelected, selectedBaby?.id == movedTo { selectedBaby = baby }   // 그사이 고른 아기는 바꾸지 않는다
            errorMessage = "아기 삭제에 실패했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    func selectBaby(_ baby: Baby) {
        selectedBaby = baby
    }

    func resetForm() {
        babyName = ""
        babyBirthDate = Date()
        babyGender = .male
        babyBloodType = nil
        babyPhoto = nil
        errorMessage = nil
    }
}
