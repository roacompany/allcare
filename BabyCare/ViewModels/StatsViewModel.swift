import Foundation

@MainActor @Observable
final class StatsViewModel: UserScoped {
    var weeklyActivities: [Activity] = []
    /// 기간에 **걸친** 기록까지 포함(하루 앞당겨 부른 조회 결과) — 시간 합계 전용.
    /// weeklyActivities 는 기간 안에서 시작한 것만 담아 CSV·PDF·횟수의 뜻이 바뀌지 않게 한다.
    var spanningActivities: [Activity] = []
    var isLoading = false
    var errorMessage: String?
    var selectedPeriod: StatsPeriod = .week

    enum StatsPeriod: String, CaseIterable {
        case week = "주간"
        case month = "월간"
    }

    private let activities: ActivityFirestoreProviding
    private let growth: GrowthFirestoreProviding
    /// 지금 보는 것 — 답이 왔을 때 달라져 있으면 그 답은 버린다(로그아웃하면 nil).
    private struct Subject: Equatable {
        let babyId: String
        let period: StatsPeriod
    }
    private var subject: Subject?

    init(activities: ActivityFirestoreProviding = FirestoreService.shared,
         growth: GrowthFirestoreProviding = FirestoreService.shared) {
        self.activities = activities
        self.growth = growth
    }

    // MARK: - Computed Feeding Stats

    var feedingActivities: [Activity] {
        weeklyActivities.filter { $0.type.category == .feeding }
    }

    var dailyFeedingCounts: [(date: Date, count: Int)] {
        groupByDay(feedingActivities).map { ($0.key, $0.value.count) }
            .sorted { $0.date < $1.date }
    }

    var dailyFeedingAmounts: [(date: Date, amount: Double)] {
        groupByDay(feedingActivities).map { date, activities in
            (date, activities.compactMap(\.amount).reduce(0, +))
        }
        .sorted { $0.date < $1.date }
    }

    var averageFeedingInterval: TimeInterval? {
        let sorted = feedingActivities.sorted { $0.startTime < $1.startTime }
        guard sorted.count >= 2 else { return nil }
        var intervals: [TimeInterval] = []
        for i in 1..<sorted.count {
            let interval = sorted[i].startTime.timeIntervalSince(sorted[i-1].startTime)
            // 밤사이 공백(6시간 초과) 제외 — 평균 수유 간격 왜곡 방지
            if interval <= 21600 {
                intervals.append(interval)
            }
        }
        guard !intervals.isEmpty else { return nil }
        return intervals.reduce(0, +) / Double(intervals.count)
    }

    // MARK: - Computed Pumping Stats (유축 — 섭취와 분리, spec §5.2)

    var pumpingActivities: [Activity] {
        weeklyActivities.filter { $0.type.category == .pumping }
    }

    var dailyPumpingAmounts: [(date: Date, amount: Double)] {
        groupByDay(pumpingActivities).map { date, activities in
            (date, activities.compactMap(\.amount).reduce(0, +))
        }
        .sorted { $0.date < $1.date }
    }

    // MARK: - Computed Sleep Stats

    var sleepActivities: [Activity] {
        weeklyActivities.filter { $0.type == .sleep }
    }

    /// 전날 밤 시작해 기간 첫날 새벽까지 이어진 잠을 포함한 목록 — 시간 합계는 이걸 자른다.
    private var spanningSleepActivities: [Activity] {
        spanningActivities.isEmpty ? sleepActivities : spanningActivities.filter { $0.type == .sleep }
    }

    var dailySleepDurations: [(date: Date, hours: Double)] {
        // 하루 귀속(자정 클립) — 자정 넘김 밤잠이 시작일 막대에 몰리는 왜곡 방지 (D1).
        // 한계: 해당 날짜에 시작 기록이 하나도 없으면 막대 자체가 없음(키 생성은 시작일 기준 유지).
        groupByDay(sleepActivities).map { date, _ in
            let hours = ActivityDayAttribution.totalClippedDuration(spanningSleepActivities, on: date) / 3600
            return (date, hours)
        }
        .sorted { $0.date < $1.date }
    }

    var averageSleepHours: Double {
        let durations = dailySleepDurations
        guard !durations.isEmpty else { return 0 }
        return durations.map(\.hours).reduce(0, +) / Double(durations.count)
    }

    // MARK: - Computed Diaper Stats

    var diaperActivities: [Activity] {
        weeklyActivities.filter { $0.type.category == .diaper }
    }

    var dailyDiaperCounts: [(date: Date, count: Int)] {
        groupByDay(diaperActivities).map { ($0.key, $0.value.count) }
            .sorted { $0.date < $1.date }
    }

    // MARK: - Load Data

    func reset() {
        subject = nil
        clearRecords()
        isLoading = false
        errorMessage = nil
    }

    private func clearRecords() {
        weeklyActivities = []
        spanningActivities = []
    }

    func loadStats(userId: String, babyId: String) async {
        let asked = Subject(babyId: babyId, period: selectedPeriod)
        if subject != asked { clearRecords() }   // 앞 아기나 앞 기간의 것을 치운다
        subject = asked
        isLoading = true
        defer { if subject == asked { isLoading = false } }

        let calendar = Calendar.current
        let endDate = Date()
        let startDate: Date

        switch selectedPeriod {
        case .week:
            startDate = calendar.date(byAdding: .day, value: -7, to: endDate) ?? endDate
        case .month:
            startDate = calendar.date(byAdding: .month, value: -1, to: endDate) ?? endDate
        }

        do {
            // -1d: 전날 밤 시작해 기간 첫날 새벽에 끝난 잠을 함께 불러온다.
            // (기간 조회는 시작 시각만 묻기 때문에, 앞당기지 않으면 첫날 새벽 몫이 통째로 빠진다)
            let fetched = try await activities.fetchActivities(
                userId: userId, babyId: babyId,
                from: startDate.startOfDay.adding(days: -1), to: endDate.endOfDay
            )
            guard subject == asked else { return }
            spanningActivities = fetched
            weeklyActivities = ActivityDayAttribution.startedWithin(
                fetched, from: startDate.startOfDay, to: endDate.endOfDay
            )
        } catch {
            guard subject == asked else { return }
            weeklyActivities = []
            spanningActivities = []
            errorMessage = "통계 데이터를 불러오지 못했습니다."
        }
    }

    // MARK: - Export

    func generateCSVExport(activities: [Activity], babyName: String) -> URL? {
        ExportService.generateCSV(activities: activities, babyName: babyName)
    }

    func generatePDFReport(baby: Baby, activities: [Activity], growthRecords: [GrowthRecord], periodDays: Int) -> URL? {
        PDFReportService.generateReport(baby: baby, activities: activities, growthRecords: growthRecords, periodDays: periodDays)
    }

    func fetchGrowthRecords(userId: String, babyId: String) async -> [GrowthRecord] {
        do {
            return try await growth.fetchGrowthRecords(userId: userId, babyId: babyId)
        } catch {
            return []
        }
    }

    // MARK: - Helper

    private func groupByDay(_ activities: [Activity]) -> [Date: [Activity]] {
        Dictionary(grouping: activities) { $0.startTime.startOfDay }
    }
}
