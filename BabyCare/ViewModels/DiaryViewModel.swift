import FirebaseFirestore
import Foundation
import UIKit

@MainActor @Observable
final class DiaryViewModel: OptimisticReplaceable, UserScoped {
    var entries: [DiaryEntry] = []
    var isLoading = false
    var isLoadingMore = false
    var hasMorePages = true
    var errorMessage: String?
    var showAddEntry = false

    // Gallery / analysis UI state
    var showGallery = false

    nonisolated(unsafe) private var lastDocument: DocumentSnapshot?
    /// 들고 있는 일기의 주인 — 답이 왔을 때 달라져 있으면 그 답은 버린다(로그아웃하면 nil).
    private var shownBabyId: String?

    // Form
    var content = ""
    var selectedMood: DiaryEntry.Mood?
    var selectedPhotos: [UIImage] = []
    var entryDate = Date()
    var editingEntry: DiaryEntry?
    var existingPhotoURLs: [String] = []
    /// 창을 열었을 때의 모습 — 그 뒤로 달라졌는지 이것과 견준다.
    private var opened = DiaryEntry(babyId: "")

    private let firestoreService: DiaryFirestoreProviding
    private let storageService: StorageServiceProviding

    init(firestoreService: DiaryFirestoreProviding = FirestoreService.shared,
         storageService: StorageServiceProviding = StorageService.shared) {
        self.firestoreService = firestoreService
        self.storageService = storageService
        entryDate = opened.date
    }

    // MARK: - Validation

    var isFormValid: Bool {
        !content.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - Analysis Computed Properties

    /// 이번 달 월간 기분 분포
    var currentMonthSummary: MonthlyMoodDistribution {
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        return DiaryAnalysisService.monthlyDistribution(
            entries: entries,
            year: comps.year ?? 2024,
            month: comps.month ?? 1
        )
    }

    /// N개월 전 오늘 회고 카드 목록
    var throwbackEntries: [ThrowbackEntry] {
        DiaryAnalysisService.throwbackEntries(entries: entries)
    }

    /// 최근 6개월 기분 트렌드
    var moodTrends: [MoodTrend] {
        DiaryAnalysisService.moodTrends(entries: entries)
    }

    /// 사진 갤러리용 (entry, url) 쌍
    var photoItems: [(entry: DiaryEntry, url: String)] {
        DiaryAnalysisService.allPhotoItems(from: entries)
    }

    // MARK: - CRUD

    /// 이 아기의 일기를 보기 시작한다 — 다른 아기를 보고 있었으면 답을 기다리지 않고 비운다.
    func show(babyId: String) {
        guard babyId != shownBabyId else { return }
        clearEntries()
        shownBabyId = babyId
    }

    private func clearEntries() {
        shownBabyId = nil
        entries = []
        lastDocument = nil
        hasMorePages = true
        isLoading = false
        isLoadingMore = false
    }

    func loadEntries(userId: String, babyId: String) async {
        show(babyId: babyId)
        isLoading = true
        lastDocument = nil
        hasMorePages = true
        defer { if shownBabyId == babyId { isLoading = false } }
        do {
            let result = try await firestoreService.fetchDiaryEntries(
                userId: userId, babyId: babyId, limit: 20, after: nil
            )
            guard shownBabyId == babyId else { return }
            entries = result.entries
            lastDocument = result.lastDocument
            hasMorePages = result.lastDocument != nil
        } catch {
            logSilent("일기를 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            guard shownBabyId == babyId else { return }
            errorMessage = "일기를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    func loadMoreEntries(userId: String, babyId: String) async {
        guard hasMorePages, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        defer { if shownBabyId == babyId { isLoadingMore = false } }
        do {
            let result = try await firestoreService.fetchDiaryEntries(
                userId: userId, babyId: babyId, limit: 20, after: lastDocument
            )
            guard shownBabyId == babyId else { return }
            entries.append(contentsOf: result.entries)
            lastDocument = result.lastDocument
            hasMorePages = result.lastDocument != nil
        } catch {
            logSilent("일기를 더 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            guard shownBabyId == babyId else { return }
            errorMessage = "일기를 더 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    /// 「+」 — 앞에 읽던 일기가 남아 있어도 늘 빈 일기로 연다.
    func startNewEntry() {
        resetForm()
        showAddEntry = true
    }

    /// 쓰던 것이 있나 — 있으면 쓸어내려도 창이 닫히지 않는다(닫히면 비우므로 글이 사라진다).
    var hasUnsavedChanges: Bool {
        content != opened.content || selectedMood != opened.mood || entryDate != opened.date
            || existingPhotoURLs != opened.photoURLs || !selectedPhotos.isEmpty
    }

    func startEditing(_ entry: DiaryEntry) {
        editingEntry = entry
        opened = entry
        content = entry.content
        selectedMood = entry.mood
        entryDate = entry.date
        selectedPhotos = []
        existingPhotoURLs = entry.photoURLs
    }

    func addEntry(userId: String, babyId: String) async {
        guard isFormValid else {
            errorMessage = "내용을 입력해주세요."
            return
        }

        isLoading = true
        defer { isLoading = false }

        if let existing = editingEntry {
            // 수정 모드
            var updated = existing
            updated.content = content.trimmingCharacters(in: .whitespaces)
            updated.mood = selectedMood
            updated.date = entryDate
            updated.updatedAt = Date()

            do {
                // Upload newly added photos and merge with kept existing URLs
                var newPhotoURLs: [String] = []
                for (index, photo) in selectedPhotos.enumerated() {
                    let url = try await storageService.uploadDiaryPhoto(
                        photo, userId: userId, babyId: babyId,
                        diaryId: existing.id, index: existingPhotoURLs.count + index
                    )
                    newPhotoURLs.append(url)
                }
                updated.photoURLs = existingPhotoURLs + newPhotoURLs
            } catch {
                // 사진 업로드는 온라인 필요 — 오프라인 큐 대상 아님 (작성 내용 유지, 재시도 가능)
                logSilent("일기 수정에 실패했습니다", error: error, logger: AppLogger.firestore)
                errorMessage = "일기 수정에 실패했습니다. 잠시 후 다시 시도해 주세요."
                return
            }

            do {
                try await firestoreService.saveDiaryEntry(updated, userId: userId)
            } catch {
                enqueueOfflineDiaryEntry(updated, userId: userId, type: .update)
                InfoToastCenter.shared.offlineSaved()
            }
            if let idx = entries.firstIndex(where: { $0.id == updated.id }) {
                entries[idx] = updated
            }
            resetForm()
            showAddEntry = false
        } else {
            // 신규 생성
            var entry = DiaryEntry(
                babyId: babyId,
                date: entryDate,
                content: content.trimmingCharacters(in: .whitespaces),
                mood: selectedMood
            )

            do {
                var photoURLs: [String] = []
                for (index, photo) in selectedPhotos.enumerated() {
                    let url = try await storageService.uploadDiaryPhoto(
                        photo, userId: userId, babyId: babyId,
                        diaryId: entry.id, index: index
                    )
                    photoURLs.append(url)
                }
                entry.photoURLs = photoURLs
            } catch {
                // 사진 업로드는 온라인 필요 — 오프라인 큐 대상 아님 (작성 내용 유지, 재시도 가능)
                logSilent("일기 저장에 실패했습니다", error: error, logger: AppLogger.firestore)
                errorMessage = "일기 저장에 실패했습니다. 잠시 후 다시 시도해 주세요."
                return
            }

            do {
                try await firestoreService.saveDiaryEntry(entry, userId: userId)
            } catch {
                enqueueOfflineDiaryEntry(entry, userId: userId, type: .create)
                InfoToastCenter.shared.offlineSaved()
            }
            entries.insert(entry, at: 0)
            resetForm()
            showAddEntry = false
        }
    }

    /// 오프라인 저장 폴백 — 연결 복구 시 자동 동기화 (Activity 큐 경로와 동일 계약).
    private func enqueueOfflineDiaryEntry(_ entry: DiaryEntry, userId: String, type: PendingOperation.OperationType) {
        let path = FirestoreCollections.babyChildPath(userId: userId, babyId: entry.babyId, collection: FirestoreCollections.diary)
        if !OfflineQueue.shared.enqueueSave(entry, collectionPath: path, documentId: entry.id, type: type) {
            AppLogger.firestore.error("오프라인 큐 인코딩 실패 — diary \(entry.id) 큐잉 누락")
        }
    }

    /// 돌려주는 글 = 안 된 까닭(nil = 지워졌다).
    func deleteEntry(_ entry: DiaryEntry, userId: String) async -> String? {
        let rejection = await optimisticDelete(entry.id, in: \.entries, stillShown: { shownBabyId == entry.babyId }, delete: {
            try await firestoreService.deleteDiaryEntry(entry, userId: userId)
        })
        return rejection.map { "일기를 지우지 못했습니다. \($0.rejectionReason)" }
    }

    func reset() {
        clearEntries()
        showGallery = false
        showAddEntry = false
        resetForm()
    }

    func resetForm() {
        opened = DiaryEntry(babyId: "")
        content = ""
        selectedMood = nil
        selectedPhotos = []
        existingPhotoURLs = []
        entryDate = opened.date
        editingEntry = nil
        errorMessage = nil
    }
}
