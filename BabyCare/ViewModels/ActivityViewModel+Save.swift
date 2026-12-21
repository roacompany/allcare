import Foundation
import SwiftUI

@MainActor
extension ActivityViewModel {
    // MARK: - Save Activity (낙관적 업데이트 + 롤백)

    /// 기록 창의 저장. 저장되면 칸을 비우고 저장된 그 기록을 돌려준다.
    /// 비슷한 시간에 같은 기록이 있으면(`.needsConfirm`) **저장하지 않고** 돌아간다 — 칸과 타이머는 그대로다.
    /// 창이 묻고, 「저장」을 누르면 `confirmedDuplicate: true` 로 다시 부른다.
    /// 🩸 점검표 173: 묻기만 했는데 창은 저장된 줄 알고 안내 · 재고 · 비우기를 해, 「저장」을 누르면 빈 기록이 남았다.
    /// - Parameter userId: 데이터 저장 path (가족 공유 시 owner uid). babyVM.dataUserId() 사용.
    /// - Parameter currentUserId: 배지 부여 대상 본인 uid. 호출자(authVM.currentUserId).
    ///   (H-4 회귀 fix: 배지는 항상 본인 path에 저장 — 가족 공유 시 owner 배지 격리)
    func saveActivity(userId: String, currentUserId: String, babyId: String, type: Activity.ActivityType,
                      confirmedDuplicate: Bool = false, now: Date = Date()) async -> RecordSaveOutcome {
        guard !form.isDoubleTap(type, now: now) else { return .blocked }
        // 저장할 수 있는 값일 때만 묻는다 — 아니면 아래 commit 이 까닭을 말한다(「저장」을 누르고 나서야 「오류」가 뜨지 않게).
        if !confirmedDuplicate,
           case .success(let activity) = ActivityDraftBuilder.build(formDraft(type: type, babyId: babyId, now: now), now: now),
           hasDuplicateRecord(type: type, startTime: activity.startTime) {
            errorMessage = nil
            return .needsConfirm
        }

        let draft = makeDraft(type: type, babyId: babyId, now: now)
        guard let saved = await commit(draft: draft, userId: userId, currentUserId: currentUserId) else { return .blocked }
        clearInputs(saved: type, babyId: babyId, now: now)
        return .saved(saved)
    }

    // MARK: - Unified Pipeline (P0) — 단일 저장 경로

    /// 저장할 초안 — 저장될 기록이면 이 기록의 타이머를 멈춘다(부수효과). 검증에 걸리면(분유 600ml · 24시간 넘은 잠)
    /// 타이머는 그대로 두고 고치게 한다.
    /// (🩸 2026-11-16 검토: 먼저 멈추고 검증해, 「오류」 뒤엔 타이머가 이미 꺼져 있었다)
    func makeDraft(type: Activity.ActivityType, babyId: String, now: Date = Date()) -> ActivityDraft {
        let draft = formDraft(type: type, babyId: babyId, now: now)
        if isTimerRunning(type, babyId: babyId), case .success = ActivityDraftBuilder.build(draft, now: now) {
            timerManager.stopTimer()
        }
        return draft
    }

    /// 지금 칸에 적힌 그대로의 초안 — 아무것도 바꾸지 않는다(타이머도 그대로).
    func formDraft(type: Activity.ActivityType, babyId: String, now: Date) -> ActivityDraft {
        draft(from: form, type: type, babyId: babyId, now: now)
    }

    /// 그 칸에 적힌 그대로의 초안 — 다른 탭에 넣던 것도 같은 규칙으로 읽는다.
    func draft(from form: RecordForm, type: Activity.ActivityType, babyId: String, now: Date) -> ActivityDraft {
        // 같은 종류라도 다른 아기의 타이머는 가져가지 않는다(쌍둥이) — 판정은 TimerRules.belongs 하나.
        let running = isTimerRunning(type, babyId: babyId) ? timerManager.running : nil
        let isTypedSleep = isTypedSleep(type, babyId: babyId)
        // 고른 날이 있거나 타이머 없이 적는 잠이면 시각은 칸에 보이는 그대로다 — 「지금」으로 채우지 않는다.
        let isTimeGiven = form.isTimeAdjusted || form.day != nil || isTypedSleep
        // 시각 = 타이머 값 + 사람이 고친 값(TimerRules.formTimes — 수동이 이긴다 · 시작만 고쳤으면 고친 시작부터 잰다)
        let times = TimerRules.formTimes(
            timerDuration: running.map { max(0, now.timeIntervalSince($0.startedAt)) },
            manualStart: form.startTime, manualEnd: isTypedSleep ? form.wakeTime : form.endTime,
            wasManuallyAdjusted: isTimeGiven, isSleep: type == .sleep, now: now
        )
        var d = ActivityDraft(babyId: babyId, type: type, startTime: times.start)
        d.endTime = times.end
        d.duration = times.duration
        d.wasManuallyAdjusted = isTimeGiven

        let input = form.input
        d.side = input.selectedSide
        d.amountText = input.amount
        d.feedingContent = input.selectedFeedingContent
        d.pumpStorage = input.selectedPumpStorage
        d.foodName = input.foodName
        d.foodAmount = input.foodAmount
        d.foodReaction = input.foodReaction
        d.foodServings = input.foodServings
        d.foodEatenShare = input.foodEatenShare
        d.foodAllergy = input.foodAllergy
        d.foodAllergyIngredients = input.foodAllergyIngredients
        d.foodNewIngredients = newFoods(in: type, input: input, at: times.start, editing: nil)
        d.temperatureText = input.temperatureInput
        d.medicationName = input.medicationName
        d.medicationDosage = input.medicationDosage
        d.sleepQuality = input.sleepQuality
        d.sleepMethod = input.sleepMethod
        d.stoolColor = input.stoolColor
        d.stoolConsistency = input.stoolConsistency
        d.hasRash = input.hasRash
        d.note = input.note
        return d
    }

    /// 단일 저장 진입. draft 검증 → 성공 시 persist. 저장된 activity 반환(실패 시 nil + errorMessage).
    @discardableResult
    func commit(draft: ActivityDraft, userId: String, currentUserId: String) async -> Activity? {
        errorMessage = nil
        switch ActivityDraftBuilder.build(draft) {
        case .failure(let err):
            if err == .unknownType { logUnknownSaveBlocked() } else { errorMessage = err.message }
            return nil
        case .success(var activity):
            activity.createdBy = currentUserId
            let ok = await persist(activity, userId: userId, currentUserId: currentUserId)
            return ok ? activity : nil
        }
    }

    /// 공용 저장 꼬리 — 낙관적 insert → Firestore save → 부수효과, 실패 시 오프라인 큐(전 경로 일관).
    /// 큐잉 = 사용자 관점 저장 성공이므로 true 반환.
    @discardableResult
    private func persist(_ activity: Activity, userId: String, currentUserId: String) async -> Bool {
        insertIntoLists(activity)   // 낙관적 업데이트
        do {
            try await firestoreService.saveActivity(activity, userId: userId)
            deriveLatestActivities()
            scheduleActivityReminderIfNeeded(type: activity.type, babyName: "아기")
            schedulePumpExpiryIfNeeded(activity)
            if activity.type == .temperature, isShown(activity), registerTemperature(activity) {
                NotificationService.shared.scheduleTemperatureTrendAlert(babyName: currentBabyName)
            }
            evaluateBadgesIfNeeded(type: activity.type, babyId: activity.babyId, currentUserId: currentUserId, at: activity.startTime)
            AnalyticsService.shared.logRecordSaved(activity)   // 출처=app (activity.source 가 말한다)
            return true
        } catch {
            enqueueOfflineActivity(activity, userId: userId, babyId: activity.babyId)
            deriveLatestActivities()
            InfoToastCenter.shared.offlineSaved()
            // 큐잉 = 이 앱의 저장 성공 계약과 동일 → 같은 이벤트를 낸다(오프라인 사용자가 통계에서 사라지지 않게).
            AnalyticsService.shared.logRecordSaved(activity)
            return true   // 큐잉됨 = 사용자 관점 성공
        }
    }

    /// 보이는 목록의 아기 것인가 — 쌍둥이에서 다른 아기의 기록이 지금 아기의 목록 · 합계 · 「마지막 ○○」에 끼지 않게(2026-11-16 검토).
    private func isShown(_ activity: Activity) -> Bool {
        TimerRules.showsInToday(savedBabyId: activity.babyId, todayBabyId: shownBaby?.id)
    }

    /// 저장한 기록을 불러왔을 때와 같은 목록에 넣는다 — 오늘에 걸친 것은 오늘 목록, 지난 7일에 시작한 것은 지난 7일 목록.
    /// 🩸 지난 날 기록이 저장하자마자 홈 「오늘의 기록」 맨 위에 끼어 있었다(다시 불러올 때까지).
    private func insertIntoLists(_ activity: Activity, now: Date = Date()) {
        guard isShown(activity) else { return }
        if isLoading { changesWhileLoading.note(activity.id, activity) }
        let todayStart = now.startOfDay
        if ActivityDayAttribution.overlaps(activity, day: now) { todayActivities.insert(activity, at: 0) }
        if activity.startTime < todayStart, activity.startTime >= todayStart.adding(days: -7) {
            recentWeekActivities.append(activity)
        }
        if recordingDay != nil { knownRecords.append(activity) }
        if activity.type.category == .solid {
            if isLoadingFoodHistory { foodHistoryChanges.note(activity.id, activity) }
            if foodRecordsBabyId == activity.babyId { foodRecords.insert(activity, at: 0) }
        }
    }

    /// .unknown 저장 시도 진단 로깅 (forward-compat 센티넬은 정상 흐름에서 도달 불가 — 도달 시 버그 신호)
    private func logUnknownSaveBlocked() {
        AppLogger.firestore.warning("ActivityType.unknown 저장 차단 — read-only 센티넬은 영속 불가 (forward-compat)")
    }

    /// 오프라인 큐에 activity 저장
    private func enqueueOfflineActivity(_ activity: Activity, userId: String, babyId: String) {
        // 오프라인 큐는 saveActivity 가드를 우회하는 별도 쓰기 경로 → .unknown 차단 (데이터 손실 방지)
        guard activity.type != .unknown else { return logUnknownSaveBlocked() }
        let collectionPath = FirestoreCollections.babyChildPath(userId: userId, babyId: babyId, collection: FirestoreCollections.activities)
        if !OfflineQueue.shared.enqueueSave(activity, collectionPath: collectionPath, documentId: activity.id) {
            // L3: 인코딩 실패 시 적재 생략 — 로깅으로 데이터 손실 가시화
            AppLogger.firestore.error("오프라인 큐 인코딩 실패 — activity \(activity.id) 큐잉 누락")
        }
    }

    /// QuickInputSheet에서 미리 구성된 Activity 저장 (체온/투약/분유 등) — 공용 persist 꼬리 경유(오프라인 큐 획득).
    func savePrebuiltActivity(_ activity: Activity, userId: String, currentUserId: String) async {
        guard activity.type != .unknown else { return logUnknownSaveBlocked() }
        errorMessage = nil
        var a = activity
        a.createdBy = currentUserId
        _ = await persist(a, userId: userId, currentUserId: currentUserId)
    }

    /// 저장한 그 기록을 돌려준다(저장되지 않았으면 nil) — 「되돌리기」가 이것만 지운다.
    @discardableResult
    func quickSave(userId: String, currentUserId: String, babyId: String, type: Activity.ActivityType) async -> Activity? {
        // 빠른 기록: 최소 draft로 commit (오프라인 큐·부수효과 전 경로 일관 — P0).
        var draft = ActivityDraft(babyId: babyId, type: type)
        if type == .feedingBreast { draft.side = .left }   // 모유수유 방향 기본값 보존
        return await commit(draft: draft, userId: userId, currentUserId: currentUserId)
    }

    // MARK: - Badge Hook

    /// 저장 성공 후 배지를 센다 — 기다리지 않는다(배지 대상 아닌 타입은 no-op).
    /// 배지는 항상 본인(currentUserId) path에 저장 — 가족 공유 시 owner 배지 격리.
    private func evaluateBadgesIfNeeded(type: Activity.ActivityType, babyId: String, currentUserId: String, at date: Date) {
        guard let kind = BadgeEvaluator.eventKind(for: type) else { return }
        badges.award(.init(kind: kind, babyId: babyId, at: date), userId: currentUserId) { [weak self] in
            await self?.noteRecordsMilestoneIfEligible(currentUserId: currentUserId)
        }
    }

    /// 누적 핵심 활동 기록이 임계값(20)을 넘으면 앱 평가 대기 신호. 이미 소진됐으면 stats fetch도 생략.
    private func noteRecordsMilestoneIfEligible(currentUserId: String) async {
        guard !AppReviewPromptService.shared.isConsumed else { return }
        let stats = try? await firestoreService.fetchStats(userId: currentUserId)
        guard AppReviewPromptService.coreActivityTotal(stats) >= AppReviewPromptService.recordsMilestoneThreshold else { return }
        AppReviewPromptService.shared.noteTrigger(.recordsMilestone)
    }

    // MARK: - 고치기 · 지우기

    /// 화면은 바로 바뀌고, 서버가 거부하면 그 기록만 되돌린다.
    /// - Returns: 안 된 까닭(nil = 됐다). 부른 화면이 바로 보인다 — `errorMessage` 에 두면 나중에 연 기록 창에서 뜬다.
    @discardableResult
    func updateActivity(_ activity: Activity, userId: String) async -> String? {
        // .unknown(forward-compat 센티넬)은 편집/영속 불가 — 목록을 바꾸기 전에 막는다(저장 안 된 것이 저장된 것처럼 보이지 않게).
        guard activity.type != .unknown else { logUnknownSaveBlocked(); return nil }
        let rejection = await change(activity, to: activity) {
            try await firestoreService.updateActivity(activity, userId: userId)
        }
        return rejection.map { "기록을 고치지 못했습니다. \($0.rejectionReason)" }
    }

    /// - Returns: 안 된 까닭(nil = 지워졌다).
    @discardableResult
    func deleteActivity(_ activity: Activity, userId: String) async -> String? {
        let rejection = await change(activity, to: nil) {
            try await firestoreService.deleteActivity(activity.id, userId: userId, babyId: activity.babyId)
        }
        return rejection.map { "기록을 지우지 못했습니다. \($0.rejectionReason)" }
    }

    /// 들고 있는 기록 목록 전부 — 하나라도 빠지면 「마지막 ○○」 · 열 경고 · 유축 재고가 지운 기록을 본다.
    static let recordLists: [ReferenceWritableKeyPath<ActivityViewModel, [Activity]>] = [
        \.todayActivities, \.recentWeekActivities, \.recentTemperatureActivities, \.inventoryActivities, \.foodRecords
    ]

    private func change(_ activity: Activity, to updated: Activity?, _ write: () async throws -> Void) async -> Error? {
        let babyId = shownBaby?.id
        let undos = Self.recordLists.compactMap { list in
            ListUndo(&self[keyPath: list], id: activity.id, to: updated).map { (list: list, undo: $0) }
        }
        if isLoading, isShown(activity) { changesWhileLoading.note(activity.id, updated) }
        if isLoadingFoodHistory, isShown(activity) { foodHistoryChanges.note(activity.id, updated) }
        if !undos.isEmpty { recordsDidChange() }
        guard let rejection = await serverRejection(of: write) else { return nil }
        changesWhileLoading.forget(activity.id)
        foodHistoryChanges.forget(activity.id)   // 지난 끼니를 받는 사이 고쳤다가 거부됐으면 받은 목록에 얹지 않는다
        // 기다리는 사이 다른 아기를 골랐거나(쌍둥이) 로그아웃했으면 그 목록에 넣지 않는다
        if !undos.isEmpty, shownBaby?.id == babyId {
            for (list, undo) in undos { undo.putBack(in: &self[keyPath: list]) }
            recordsDidChange()
        }
        return rejection
    }

    /// 기록 목록이 바뀌었다 — 「마지막 ○○」 · 다음 수유 예상 · 위젯을 다시 맞춘다.
    func recordsDidChange() {
        deriveLatestActivities()
        syncWidgetData()
    }

    // MARK: - 유축 재고 (P5)

    /// 재고 화면용 — 최근 6개월 짜기/유축먹이기 활동 로드(freezer 장기 배치 포함).
    func loadPumpInventory(userId: String, babyId: String) async {
        let sixMonthsAgo = Date().addingTimeInterval(-6 * 30 * AppConstants.secondsPerDay)
        let asked = shownBaby?.id
        do {
            let all = try await firestoreService.fetchActivities(userId: userId, babyId: babyId, from: sixMonthsAgo, to: Date())
            guard shownBaby?.id == asked else { return }   // 기다리는 사이 다른 아기로 바뀌었거나 로그아웃했다
            inventoryActivities = all.filter { $0.type == .feedingPumping || $0.isBreastMilkBottle }
        } catch {
            logSilent("유축 재고를 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
        }
    }

    /// 짜기 배치 폐기 — pumpDiscarded=true 저장(재고서 제외). 낙관적 업데이트 + 실패 롤백.
    func discardPumpBatch(_ activityId: String, userId: String) async {
        guard let idx = inventoryActivities.firstIndex(where: { $0.id == activityId }) else { return }
        let original = inventoryActivities[idx]
        var activity = original
        activity.pumpDiscarded = true
        inventoryActivities[idx] = activity   // 낙관적
        do {
            try await firestoreService.saveActivity(activity, userId: userId)
            NotificationService.shared.cancelPumpExpiryAlert(activityId: activityId)   // 폐기 확정 → 알림 취소
        } catch {
            inventoryActivities[idx] = original
            errorMessage = "재고 수정에 실패했습니다."
        }
    }

    /// 짜기(feedingPumping) 배치 저장 후 유통기한 임박 알림 예약 (토글 ON·발화 시각 미래일 때만).
    private func schedulePumpExpiryIfNeeded(_ activity: Activity) {
        guard activity.type == .feedingPumping, let storage = activity.pumpStorage,
              let fire = PumpExpiryNotification.fireDate(pumpedAt: activity.startTime, storage: storage, now: Date())
        else { return }
        NotificationService.shared.schedulePumpExpiryAlert(activityId: activity.id, fireDate: fire)
    }
}
