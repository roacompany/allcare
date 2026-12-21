import Foundation

/// 알림 탭 시 딥링크 라우팅
@MainActor
final class NotificationRouter: ObservableObject {
    static let shared = NotificationRouter()

    enum Destination {
        case dashboard
        case announcements
        case reorderProduct(productId: String, coupangURL: String?)
        /// 여행 마감 알림 — 그 여행의 준비 칸 할 일(262).
        case tripTasks(tripId: String)
    }

    @Published var pendingDestination: Destination?

    private init() {}

    func handleNotification(userInfo: [AnyHashable: Any]) {
        guard let type = userInfo["type"] as? String else { return }

        switch type {
        case "announcement":
            pendingDestination = .announcements
        case "return_nudge":
            // D1 복귀 넛지 (이탈 방지 P0-2) — 복귀 계측 후 대시보드로.
            AnalyticsService.shared.trackEvent(AnalyticsEvents.returnNudgeOpened)
            pendingDestination = .dashboard
        case TripReminderPlanner.notificationType:
            guard let tripId = userInfo["tripId"] as? String else {
                pendingDestination = .dashboard
                return
            }
            pendingDestination = .tripTasks(tripId: tripId)
        case "reorder":
            let productId = userInfo["productId"] as? String ?? ""
            let coupangURLString = userInfo["coupangURL"] as? String
            let coupangURL = (coupangURLString?.isEmpty == false) ? coupangURLString : nil
            pendingDestination = .reorderProduct(productId: productId, coupangURL: coupangURL)
        default:
            pendingDestination = .dashboard
        }
    }

    func consumeDestination() -> Destination? {
        let dest = pendingDestination
        pendingDestination = nil
        return dest
    }
}
