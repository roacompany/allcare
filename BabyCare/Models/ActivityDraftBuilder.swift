import Foundation

/// ActivityDraft(순수 스냅샷) → 검증된 Activity 변환. 부수효과 없음(테스트 용이).
/// 현행 ActivityViewModel+Save 의 applyTypeFields / validateActivity 로직 이관.
enum ActivityDraftBuilder {
    /// 손으로 넣은 잠의 최소 길이 — 이보다 짧으면 깬 시각을 안 넣은 것이다.
    nonisolated static let minimumSleepSeconds: TimeInterval = 60
    /// 앞날로 치지 않는 어긋남 — 휴대폰끼리 시계가 조금 다르다.
    nonisolated static let futureToleranceSeconds: TimeInterval = 300

    nonisolated static func build(_ draft: ActivityDraft, now: Date = Date()) -> Result<Activity, RecordValidationError> {
        guard draft.type != .unknown else { return .failure(.unknownType) }

        var a = Activity(babyId: draft.babyId, type: draft.type)
        a.source = draft.source          // 어디서 만든 기록인지 — 앱/시리 채택률의 유일한 근거
        a.startTime = draft.startTime
        if let end = draft.endTime { a.endTime = end }
        if let dur = draft.duration { a.duration = dur }

        if let err = applyTypeFields(draft, to: &a) { return .failure(err) }
        if let err = validate(draft, activity: a, now: now) { return .failure(err) }

        let trimmed = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { a.note = trimmed }
        return .success(a)
    }

    /// 타입별 필드 적용. 검증 실패 시 에러 반환(성공 nil). 현행 applyTypeFields 이관.
    /// default: 없이 exhaustive 유지 — 신규 ActivityType이 조용히 누락되지 않도록(swift-conventions).
    private nonisolated static func applyTypeFields(_ draft: ActivityDraft, to a: inout Activity) -> RecordValidationError? {
        switch draft.type {
        case .feedingBreast:
            a.side = draft.side ?? .left
        case .feedingBottle:
            guard let ml = Double(draft.amountText), ml > 0, ml <= 500 else { return .invalidAmount(isPumping: false) }
            a.amount = ml
            a.feedingContent = draft.feedingContent
        case .feedingPumping:
            guard let ml = Double(draft.amountText), ml > 0, ml <= 500 else { return .invalidAmount(isPumping: true) }
            a.amount = ml
            a.side = draft.side
            a.pumpStorage = draft.pumpStorage   // 짜기 배치 보관(유통기한·재고)
        case .feedingSolid:
            a.foodName = draft.foodName.isEmpty ? nil : draft.foodName
            a.foodAmount = draft.foodAmount.isEmpty ? nil : draft.foodAmount
            a.foodReaction = draft.foodReaction
        case .feedingSnack:
            a.foodName = draft.foodName.isEmpty ? nil : draft.foodName
            a.foodAmount = draft.foodAmount.isEmpty ? nil : draft.foodAmount
        case .sleep:
            a.sleepQuality = draft.sleepQuality
            a.sleepMethod = draft.sleepMethod
        case .diaperWet:
            break
        case .diaperDirty, .diaperBoth:
            a.stoolColor = draft.stoolColor
            a.stoolConsistency = draft.stoolConsistency
            a.hasRash = draft.hasRash ? true : nil
        case .temperature:
            guard let t = Double(draft.temperatureText), t >= 34.0, t <= 43.0 else { return .invalidTemperature }
            a.temperature = t
        case .medication:
            a.medicationName = draft.medicationName.isEmpty ? nil : draft.medicationName
            a.medicationDosage = draft.medicationDosage.isEmpty ? nil : draft.medicationDosage
        case .bath:
            break
        case .unknown:
            return .unknownType
        }
        return nil
    }

    /// 저장 전 공통 검증 — 앞날 · 최소 1초 · 잠의 깬 시각 · 잠 24시간.
    private nonisolated static func validate(_ draft: ActivityDraft, activity a: Activity, now: Date) -> RecordValidationError? {
        if a.startTime.timeIntervalSince(now) > futureToleranceSeconds { return .inFuture }
        if let dur = a.duration, dur < 1, !draft.wasManuallyAdjusted { return .tooShort }
        guard draft.type == .sleep else { return nil }
        // 잠은 깬 시각이 있어야 기록이다 — 손으로 넣었거나 끝이 없으면 1분을 넘어야 한다.
        // 타이머가 잰 잠은 위의 1초 규칙만 본다(띠 ■ 가 잰 시간을 말없이 버리지 않게).
        let slept = a.duration ?? a.endTime?.timeIntervalSince(a.startTime)
        if draft.wasManuallyAdjusted || slept == nil, (slept ?? 0) < minimumSleepSeconds { return .needsWakeTime }
        if let slept, slept > AppConstants.secondsPerDay { return .sleepTooLong }
        return nil
    }
}
