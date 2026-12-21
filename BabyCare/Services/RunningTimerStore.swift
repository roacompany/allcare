import Foundation

/// 지금 도는 타이머 — 앱(`ActivityTimerManager`)과 시리(App Intents)가 **같은 것을 본다**.
struct RunningTimer: Equatable, Sendable {
    let type: Activity.ActivityType
    let startedAt: Date
    /// 누구의 기록인가 — 주인을 안 남기던 옛 판이 켠 타이머는 nil(멈출 때 지금 고른 아기로 저장한다).
    var owner: TimerOwner? = nil
    /// 모유 방향 — 기록 창에서 고른 것. 창 밖(띠 ■) 저장까지 간다(없으면 저장이 「왼쪽」으로 둔다).
    var side: Activity.BreastSide? = nil
}

/// 앱 안에만 있던 타이머 상태를 App Group 으로 옮긴 자리.
///
/// 왜 옮겼나: 시리는 앱 화면 없이 도는 별도 진입점이라 ViewModel 을 못 본다.
/// 두 곳에 따로 두면 「잠들었어」와 앱 배너가 갈라진다 — **판정은 하나**.
///
/// 키는 `siri_` 접두 규약을 따른다 → 로그아웃 시 `SiriSharedStore.clearAll()` 이 저절로 지운다.
enum RunningTimerStore {
    private enum Keys {
        static let start = "siri_timer_start"
        static let type = "siri_timer_type"
        static let ownerUserId = "siri_timer_ownerUserId"
        static let babyId = "siri_timer_babyId"
        static let side = "siri_timer_side"
    }

    /// 옮겨오기 전 자리(앱 전용이던 시절). 이관 뒤에는 쓰지 않는다.
    private enum LegacyKeys {
        static let start = "babycare_timer_start"
        static let type = "babycare_timer_type"
    }

    private static var defaults: UserDefaults { WidgetDataStore.defaults }

    static func current() -> RunningTimer? {
        let interval = defaults.double(forKey: Keys.start)
        guard interval > 0,
              let raw = defaults.string(forKey: Keys.type),
              let type = Activity.ActivityType.known(rawValue: raw) else { return nil }
        let side = defaults.string(forKey: Keys.side).flatMap(Activity.BreastSide.init(rawValue:))
        return RunningTimer(type: type, startedAt: Date(timeIntervalSince1970: interval), owner: storedOwner(), side: side)
    }

    /// 주인 없이 켜면(옛 판에서 옮겨 온 타이머) 앞 타이머의 주인을 **지운다** — 남으면 새 타이머가 남의 아기에게 저장된다.
    /// 도는 타이머의 방향만 바꾼다 — 도는 것이 없으면 아무것도 적지 않는다(방향만 남지 않게).
    static func updateSide(_ side: Activity.BreastSide) {
        guard current() != nil else { return }
        defaults.set(side.rawValue, forKey: Keys.side)
    }

    static func start(type: Activity.ActivityType, at date: Date, owner: TimerOwner? = nil, side: Activity.BreastSide? = nil) {
        guard type != .unknown else { return }
        defaults.set(date.timeIntervalSince1970, forKey: Keys.start)
        defaults.set(type.rawValue, forKey: Keys.type)
        if let owner {
            defaults.set(owner.dataUserId, forKey: Keys.ownerUserId)
            defaults.set(owner.babyId, forKey: Keys.babyId)
        } else {
            defaults.removeObject(forKey: Keys.ownerUserId)
            defaults.removeObject(forKey: Keys.babyId)
        }
        if let side {
            defaults.set(side.rawValue, forKey: Keys.side)
        } else {
            defaults.removeObject(forKey: Keys.side)   // 앞 수유의 방향이 새 타이머에 붙지 않게
        }
    }

    static func clear() {
        [Keys.start, Keys.type, Keys.ownerUserId, Keys.babyId, Keys.side].forEach { defaults.removeObject(forKey: $0) }
    }

    /// 빈 값은 주인이 아니다 — `users//babies/...` 같은 깨진 경로를 만들지 않는다(`SiriRecordContext.resolve` 와 같은 규칙).
    private static func storedOwner() -> TimerOwner? {
        guard let user = defaults.string(forKey: Keys.ownerUserId)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !user.isEmpty,
              let baby = defaults.string(forKey: Keys.babyId)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !baby.isEmpty else { return nil }
        return TimerOwner(dataUserId: user, babyId: baby)
    }

    /// 🩸 업데이트 순간 타이머가 돌고 있었다면 잃지 않도록 옛 자리에서 한 번 옮겨 온다.
    /// 옮긴 뒤 옛 자리를 비워 두 곳이 갈라지지 않게 한다.
    static func migrateFromStandardDefaultsIfNeeded() {
        let legacyInterval = UserDefaults.standard.double(forKey: LegacyKeys.start)
        guard legacyInterval > 0 else { return }
        defer {
            UserDefaults.standard.removeObject(forKey: LegacyKeys.start)
            UserDefaults.standard.removeObject(forKey: LegacyKeys.type)
        }
        guard defaults.double(forKey: Keys.start) == 0,
              let raw = UserDefaults.standard.string(forKey: LegacyKeys.type),
              let type = Activity.ActivityType.known(rawValue: raw) else { return }
        start(type: type, at: Date(timeIntervalSince1970: legacyInterval))
    }
}
