import Foundation

@MainActor @Observable
final class AnnouncementViewModel: UserScoped {
    var announcements: [Announcement] = []
    var isLoading = false
    var errorMessage: String?

    /// 공지 푸시 탭 → 설정 탭 진입 후 공지 목록까지 자동 push 하기 위한 1회성 플래그.
    /// Notification post 방식은 설정 탭 미마운트 시 유실 — 플래그+onAppear/onChange 소비로 레이스 회피.
    var pendingOpenFromPush = false

    /// 공지 읽음 상태 저장 키 (기기 전역) — 로그아웃하면 `reset()` 이 지운다.
    static let readStorageKey = "readAnnouncementIds"

    private let firestoreService = FirestoreService.shared
    private let readKey = AnnouncementViewModel.readStorageKey

    // MARK: - Computed

    var hasUnread: Bool { unreadCount > 0 }

    var unreadCount: Int {
        let readIds = readAnnouncementIds
        return announcements.filter { announcement in
            guard let id = announcement.id else { return false }
            return !readIds.contains(id)
        }.count
    }

    // MARK: - Actions

    func reset() {
        announcements = []
        allAnnouncements = []
        pendingOpenFromPush = false
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: readKey)
    }

    func loadAnnouncements() async {
        isLoading = true
        do {
            announcements = try await firestoreService.fetchActiveAnnouncements()
        } catch {
            errorMessage = "공지사항을 불러올 수 없습니다"
        }
        isLoading = false
    }

    func markAsRead(_ announcement: Announcement) {
        guard let id = announcement.id else { return }
        var ids = readAnnouncementIds
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: readKey)
    }

    func markAllAsRead() {
        let ids = Set(announcements.compactMap(\.id))
        UserDefaults.standard.set(Array(ids), forKey: readKey)
    }

    func isRead(_ announcement: Announcement) -> Bool {
        guard let id = announcement.id else { return true }
        return readAnnouncementIds.contains(id)
    }

    // MARK: - Admin

    var allAnnouncements: [Announcement] = []

    func loadAllAnnouncements() async {
        isLoading = true
        do {
            allAnnouncements = try await firestoreService.fetchAllAnnouncements()
        } catch {
            errorMessage = "공지사항 목록을 불러올 수 없습니다"
        }
        isLoading = false
    }

    func createAnnouncement(title: String, content: String, priority: Announcement.Priority, isActive: Bool) async {
        let announcement = Self.newAnnouncement(
            title: title, content: content, priority: priority, isActive: isActive, now: Date()
        )
        do {
            try await firestoreService.saveAnnouncement(announcement)
            await loadAllAnnouncements()
        } catch {
            errorMessage = "공지사항 등록에 실패했습니다"
        }
    }

    /// 새 공지 한 건. 「활성화」 칸 값을 그대로 담는다(2026-11-07 전엔 늘 켜진 채로 저장됐다).
    nonisolated static func newAnnouncement(
        title: String,
        content: String,
        priority: Announcement.Priority,
        isActive: Bool,
        now: Date
    ) -> Announcement {
        Announcement(title: title, content: content, createdAt: now, isActive: isActive, priority: priority)
    }

    func updateAnnouncement(_ announcement: Announcement) async {
        do {
            try await firestoreService.saveAnnouncement(announcement)
            await loadAllAnnouncements()
        } catch {
            errorMessage = "공지사항 수정에 실패했습니다"
        }
    }

    func deleteAnnouncement(_ announcement: Announcement) async {
        guard let id = announcement.id else { return }
        do {
            try await firestoreService.deleteAnnouncement(id)
            await loadAllAnnouncements()
        } catch {
            errorMessage = "공지사항 삭제에 실패했습니다"
        }
    }

    func toggleActive(_ announcement: Announcement) async {
        var updated = announcement
        updated.isActive.toggle()
        await updateAnnouncement(updated)
    }

    // MARK: - Private

    private var readAnnouncementIds: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: readKey) ?? [])
    }
}
