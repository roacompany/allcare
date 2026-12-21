import SwiftUI
import UserNotifications

extension DashboardView {
    // MARK: - Actions

    func loadData() async {
        guard let currentUserId = authVM.currentUserId,
              let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId

        // 알림 권한 요청 — 데이터 로딩을 차단하지 않도록 별도 Task.
        // UI_TESTING: 시스템 권한 다이얼로그가 헤드리스 스크린샷을 가리므로 skip (ContentView 마이그레이션 skip과 동일 패턴).
        if !CommandLine.arguments.contains("UI_TESTING") {
            Task {
                do {
                    _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
                } catch {
                    logSilent("알림 권한 요청 실패", error: error, logger: AppLogger.push)
                }
            }
        }

        // 병렬 로딩: 활동 + 건강 + 용품 + 공지
        async let loadActivities: Void = activityVM.loadTodayActivities(userId: dataUserId, baby: baby).value
        async let loadHealth: Void = healthVM.loadAll(userId: dataUserId, baby: baby).value
        async let loadProducts: Void = productVM.loadProducts(userId: currentUserId)
        async let loadAnnouncements: Void = announcementVM.loadAnnouncements()

        _ = await (loadActivities, loadHealth, loadProducts, loadAnnouncements)
        guard babyVM.selectedBaby?.id == baby.id else { return }   // 기다리는 사이 다른 아기를 골랐다

        // 스케줄 자동 생성 (필요 시)
        healthVM.generateScheduleIfNeeded(for: baby, userId: dataUserId)

        // 인사이트 카드 갱신
        insightService.refresh(
            todayActivities: activityVM.todayActivities,
            recentActivities: activityVM.recentWeekActivities,
            recentTemperatureActivities: activityVM.recentTemperatureActivities,
            baby: babyVM.selectedBaby,
            pendingMilestones: healthVM.pendingMilestones,
            upcomingVaccinations: healthVM.upcomingVaccinations
        )
    }

    /// 타일 단위 진입 — 분유/모유(병) 프리셋 구분 지원 (유축 동선 B안, 2026-08-20).
    func quickSave(tile: RecordTile) async {
        if RecordEntryRule.mode(for: tile.type) == .detail {
            quickInputTile = tile
            return
        }
        await quickSave(type: tile.type)
    }

    /// - Parameter confirmedRepeat: 「한 번 더 적을까요?」에 「한 번 더」를 누른 뒤의 저장.
    func quickSave(type: Activity.ActivityType, confirmedRepeat: Bool = false) async {
        // 상세 입력이 필요한 타입은 통합 기록 시트로 (RecordEntryRule 단일 정책 — 기존 needsQuickInput 대체)
        if RecordEntryRule.mode(for: type) == .detail {
            quickInputTile = RecordTile(type)
            return
        }

        guard let currentUserId = authVM.currentUserId,
              let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        if RecordEntryRule.mode(for: type) == .timer {
            // 모유: 타이머 즉시 시작 → '수유 중' 배너, ■ 를 누르면 시간과 함께 저장(타이머가 주인을 들고 있다)
            guard let owner = babyVM.timerOwner(currentUserId: currentUserId) else { return }
            activityVM.currentBabyName = baby.name   // 잠금화면 실시간 표시 이름 — 아기를 바꾼 뒤에도 지금 아기로
            let decision = activityVM.requestTimerStart(type: type, owner: owner)
            if decision == .start {
                AnalyticsService.shared.trackEvent(AnalyticsEvents.dashboardQuickRecord, parameters: [AnalyticsParams.category: type.rawValue])
            }
            // 다른 기록(잠 등)이 돌면 덮어쓰지 않고 묻는다 — 전엔 묻지 않고 덮어써 그 잠이 사라졌다(2026-11-16 점검)
            timerStartPrompt = TimerStartPrompt(decision: decision, newType: type, owner: owner, babies: babyVM.babies)
            return
        }
        if !confirmedRepeat {
            switch QuickSaveRule.answer(type: type, babyId: baby.id, records: activityVM.todayActivities, now: Date()) {
            case .save:
                break
            case .ignore:
                return
            case .ask:
                repeatQuestionType = type
                return
            }
        }
        guard let saved = await activityVM.quickSave(
            userId: dataUserId, currentUserId: currentUserId, babyId: baby.id, type: type
        ) else { return }
        // 저장 성공 후 발화. category = 영어 rawValue (한글 displayName 금지 — GA4 차원 파편화)
        AnalyticsService.shared.trackEvent(AnalyticsEvents.dashboardQuickRecord, parameters: [AnalyticsParams.category: type.rawValue])
        showSavedFeedback(for: saved)

        if let candidates = await productVM.deductStockForActivity(type, userId: currentUserId) {
            productCandidates = candidates
        }
    }

    // MARK: - 고치기 · 지우기 — 안 되면 줄은 제자리로 돌아오고(뷰모델) 까닭이 바로 뜬다

    func update(_ activity: Activity) {
        guard let userId = babyVM.resolvedUserId(auth: authVM) else { return }
        Task {
            if let reason = await activityVM.updateActivity(activity, userId: userId) { failureReason = reason }
        }
    }

    func delete(_ activity: Activity) {
        guard let userId = babyVM.resolvedUserId(auth: authVM) else { return }
        Task {
            if let reason = await activityVM.deleteActivity(activity, userId: userId) { failureReason = reason }
        }
    }

    /// 저장 성공 피드백 — 햅틱 + 홈 위쪽 안내(`savedToast`). 그리드 즉시저장 + 통합 시트 공용.
    func showSavedFeedback(for activity: Activity) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        savedFeedback.show(activity)
    }

}
