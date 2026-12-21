import Foundation
import UserNotifications

/// 병원 방문 알림 — 기록 하나에 걸린 것을 한자리에서 걸고 지운다. 시험은 대역(MockHospitalReminders)을 끼운다.
/// 🩸 저장 화면과 뷰모델이 따로 걸고 따로 지워, 줄을 밀어 지우면 다음 방문 알림이 남았다(점검표 205).
@MainActor
protocol HospitalReminderScheduling {
    /// 앞날의 예약일 · 방문일 · 다음 방문일 하루 전 아침 9시.
    func scheduleHospitalReminders(for visit: HospitalVisit, babyName: String)
    func cancelHospitalReminders(visitId: String)
}

extension NotificationService: HospitalReminderScheduling {
    func scheduleHospitalReminders(for visit: HospitalVisit, babyName: String) {
        scheduleVisitReminder(visit: visit, babyName: babyName)
        scheduleNextVisitReminder(visit: visit)
    }

    func cancelHospitalReminders(visitId: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [Self.visitReminderID(visitId), Self.nextVisitReminderID(visitId)]
        )
    }

    private static func visitReminderID(_ visitId: String) -> String { "hospital-d1-\(visitId)" }
    private static func nextVisitReminderID(_ visitId: String) -> String { "hospital_\(visitId)" }

    /// 이 방문(예약일이 있으면 예약일) 하루 전.
    private func scheduleVisitReminder(visit: HospitalVisit, babyName: String) {
        let targetDate = visit.scheduledDate ?? visit.visitDate
        guard targetDate > Date(),
              let alertDate = Calendar.current.date(byAdding: .day, value: -1, to: targetDate),
              alertDate > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = "내일 병원 방문 예정"
        content.body = "\(babyName) · \(visit.hospitalName) 방문이 내일입니다."
        content.sound = .default
        content.categoryIdentifier = "HOSPITAL_REMINDER"

        var components = Calendar.current.dateComponents(
            [.year, .month, .day],
            from: alertDate
        )
        components.hour = 9
        components.minute = 0

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: Self.visitReminderID(visit.id),
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// 예약일이나 다음 방문일 하루 전 — AI 리포트를 권한다.
    private func scheduleNextVisitReminder(visit: HospitalVisit) {
        guard let targetDate = visit.scheduledDate ?? visit.nextVisitDate, targetDate > Date(),
              let reminderDate = Calendar.current.date(byAdding: .day, value: -1, to: targetDate),
              reminderDate > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = "내일 병원 방문"
        content.body = "\(visit.hospitalName) 방문이 내일입니다. AI 리포트를 확인해보세요."
        content.sound = .default

        var components = Calendar.current.dateComponents([.year, .month, .day], from: reminderDate)
        components.hour = 9

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: Self.nextVisitReminderID(visit.id),
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }
}
