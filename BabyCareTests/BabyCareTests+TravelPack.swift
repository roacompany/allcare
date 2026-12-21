import XCTest
@testable import BabyCare

/// 준비 「짐」 칸(시안 TB-Pack) — 최근 7일 기록으로 센 아이 짐 · 기본 준비 셋 · 여행자 보험 연락처.
final class TripPackSummaryTests: XCTestCase {
    // 🩸 2026-12-22 「7일 동안 35 / 번 갈았어요」 — 숫자와 단위 사이에 줄 바꿈 자리가 없어야 한다
    func testTravelText_keepsNumbersWithTheirUnits() {
        let wj = "\u{2060}"
        XCTAssertEqual(TravelText.keepNumbersWithUnits("7일 동안 35번 갈았어요"), "7\(wj)일 동안 35\(wj)번 갈았어요")
        XCTAssertEqual(TravelText.keepNumbersWithUnits("한 번에 약 170ml예요"), "한 번에 약 170\(wj)ml예요")
        XCTAssertEqual(TravelText.keepNumbersWithUnits("221 · 278번 게이트"), "221 · 278\(wj)번 게이트", "숫자 사이 점은 줄 바꿈 자리로 둔다")
        XCTAssertEqual(TravelText.keepNumbersWithUnits("KE725"), "KE725")
    }

    private let cal = TravelTestClock.cal
    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { TravelTestClock.at(2027, 5, d, h, m) }

    /// 5/2~5/8 하루 7번 기저귀(합 49) · 병수유 하루 4번 180ml(RhythmFixtures 에 양을 붙임) · 이유식 08:10 · 17:40.
    private func week(diaperDays: ClosedRange<Int> = 2...8, amount: Double? = 180) -> [Activity] {
        var list = RhythmFixtures.week().map { a -> Activity in
            var a = a
            if a.type == .feedingBottle { a.amount = amount }
            return a
        }
        for d in diaperDays {
            for (i, h) in [7, 9, 11, 13, 15, 17, 19].enumerated() {
                list.append(Activity(id: "d\(i)-\(d)", babyId: "b1", type: i.isMultiple(of: 2) ? .diaperWet : .diaperDirty, startTime: at(d, h)))
            }
        }
        return list
    }

    private func build(_ activities: [Activity]) -> TripPackSummary {
        let rhythm = BabyRhythmSummary.build(activities: activities, window: RhythmFixtures.window, calendar: cal)
        return TripPackSummary.build(activities: activities, window: RhythmFixtures.window, trip: TravelFixtures.osakaTrip(),
                                     rhythm: rhythm, calendar: cal)
    }

    private func item(_ s: TripPackSummary, _ id: String) -> TripPackSummary.Item? { s.items.first { $0.id == id } }

    func testPack_diapersPerDayTimesDays() throws {
        let s = build(week())
        XCTAssertEqual(s.title, "아이 짐, 4박 5일")
        let d = try XCTUnwrap(item(s, "pack-diapers"))
        XCTAssertEqual(d.title, "기저귀")
        XCTAssertEqual(d.detail, "하루 평균 7장으로 5일이에요. 7일 동안 49번 갈았어요.")
        XCTAssertEqual(d.count, "35장")
        XCTAssertEqual(s.items.map(\.id), ["pack-diapers", "pack-formula", "pack-solids"])
    }

    func testPack_formulaCountAndAmount() throws {
        let f = try XCTUnwrap(item(build(week()), "pack-formula"))
        XCTAssertEqual(f.title, "분유 소분")
        XCTAssertEqual(f.detail, "하루 4번, 한 번에 약 180ml예요. 5일이면 20번이에요.")
        XCTAssertEqual(f.count, "20번")
        XCTAssertEqual(item(build(week(amount: nil)), "pack-formula")?.detail, "하루 4번이에요. 5일이면 20번이에요.", "양을 안 적었으면 양은 빼고")
        XCTAssertEqual(item(build(week(amount: 175)), "pack-formula")?.detail, "하루 4번, 한 번에 약 180ml예요. 5일이면 20번이에요.", "10ml 단위로")
        // 유축한 모유 병수유는 분유가 아니다
        let breastMilk = week().map { a -> Activity in
            var a = a
            if a.type == .feedingBottle { a.feedingContent = .breastMilk }
            return a
        }
        let none = try XCTUnwrap(item(build(breastMilk), "pack-formula"))
        XCTAssertEqual(none.detail, "최근 7일에 분유 기록이 없어요")
        XCTAssertNil(none.count)
    }

    func testPack_solidsTimes() throws {
        let s = try XCTUnwrap(item(build(week()), "pack-solids"))
        XCTAssertEqual(s.title, "이유식")
        XCTAssertEqual(s.detail, "하루 2번, 08:10과 17:40쯤 먹었어요.")
        XCTAssertEqual(s.count, "10끼")
        let noSolids = week().filter { $0.type != .feedingSolid }
        XCTAssertEqual(item(build(noSolids), "pack-solids")?.detail, "최근 7일에 이유식 기록이 없어요")
        XCTAssertNil(item(build(noSolids), "pack-solids")?.count)
    }

    func testPack_skipsDaysWithoutRecords() throws {
        // 기저귀를 5/3~5/4 이틀만 적었다 — 나머지 날을 0장으로 치지 않는다
        let d = try XCTUnwrap(item(build(week(diaperDays: 3...4)), "pack-diapers"))
        XCTAssertEqual(d.detail, "하루 평균 7장으로 5일이에요. 2일 동안 14번 갈았어요.")
        XCTAssertEqual(d.count, "35장")
        let none = try XCTUnwrap(item(build(week().filter { $0.type.category != .diaper }), "pack-diapers"))
        XCTAssertEqual(none.detail, "최근 7일에 기저귀 기록이 없어요")
        XCTAssertNil(none.count)
        // 창 밖(5/9 이후 · 여행 중) 기록은 세지 않는다
        let later = week() + (0..<10).map { Activity(id: "late-\($0)", babyId: "b1", type: .diaperWet, startTime: at(10, 8, $0)) }
        XCTAssertEqual(item(build(later), "pack-diapers")?.detail, "하루 평균 7장으로 5일이에요. 7일 동안 49번 갈았어요.")
    }

    func testPack_duplicateRecordsCountOnce() throws {
        let list = week()
        let doubled = list + list.filter { $0.type.category == .diaper }
        XCTAssertEqual(item(build(doubled), "pack-diapers")?.detail, "하루 평균 7장으로 5일이에요. 7일 동안 49번 갈았어요.")
        // 다른 id 로 같은 시각에 두 번 적힌 기저귀도 한 번
        let twice = list + [Activity(id: "again", babyId: "b1", type: .diaperWet, startTime: at(2, 7))]
        XCTAssertEqual(item(build(twice), "pack-diapers")?.detail, "하루 평균 7장으로 5일이에요. 7일 동안 49번 갈았어요.")
    }

    func testPack_basicPrepThree() {
        XCTAssertEqual(TripPackSummary.basics.map(\.id), ["pack-passport", "pack-insurance", "pack-medicine"])
        XCTAssertEqual(TripPackSummary.basics.map(\.title), ["아이 여권", "여행자 보험", "상비약"])
        XCTAssertEqual(TripPackSummary.basics.map(\.detail), [
            "아이 이름으로 된 여권이 있는지, 만료일을 확인해요",
            "아이도 보험에 들었는지 확인해요",
            "평소 쓰던 해열제와 체온계를 챙겨요. 약은 소아과에서 들은 대로 써 주세요."
        ])
    }

    func testTrip_decodesWithoutNewFields() throws {
        var trip = TravelFixtures.osakaTrip()
        XCTAssertNil(trip.insuranceContact)
        trip.insuranceContact = "여행자 보험 1588-0000"
        let back = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip))
        XCTAssertEqual(back.insuranceContact, "여행자 보험 1588-0000")
        let legacy = #"{"id":"t1","babyId":"b1","countryCode":"JP","city":"오사카","startDay":"2027-05-10","endDay":"2027-05-14","createdAt":0,"updatedAt":0}"#
        XCTAssertNil(try JSONDecoder().decode(Trip.self, from: Data(legacy.utf8)).insuranceContact)
    }
}

/// 짐 칸 저장 — 체크 · 담당은 할 일과 같은 taskStates · 보험 연락처는 칸 하나.
@MainActor
final class TripPackViewModelTests: XCTestCase {
    private final class MemoryPreferences: TripReminderPreferencesStoring {
        var options: TripReminderOptions = .all
    }

    private func model(_ store: MockTripFirestore, childData: MockTripChildData = MockTripChildData()) async -> TripDetailViewModel {
        let trip = TravelFixtures.osakaTrip()
        try? await store.createTrip(trip, userId: "o")
        return TripDetailViewModel(trip: trip, ownerUserId: "o", currentUserId: "p", babyBirthDate: TravelTestClock.at(2026, 8, 30),
                                   provider: store, childData: childData, reminders: MockTripReminderScheduler(),
                                   reminderPreferences: MemoryPreferences(), now: { TravelTestClock.at(2027, 5, 3, 9, 0) },
                                   calendar: TravelTestClock.cal)
    }

    func testInsuranceContact_savesTrimmedAndClears() async throws {
        let store = MockTripFirestore()
        let vm = await model(store)
        await vm.setInsuranceContact("  여행자 보험 1588-0000 \n")
        XCTAssertEqual(vm.trip.insuranceContact, "여행자 보험 1588-0000")
        let saved = try await store.fetchTrips(userId: "o", babyId: "b1").first
        XCTAssertEqual(saved?.insuranceContact, "여행자 보험 1588-0000")
        await vm.setInsuranceContact("   ")
        XCTAssertNil(vm.trip.insuranceContact)
        let cleared = try await store.fetchTrips(userId: "o", babyId: "b1").first
        XCTAssertNil(cleared?.insuranceContact)
    }

    func testPack_loadChildBuildsPack() async {
        let childData = MockTripChildData()
        childData.activities = RhythmFixtures.week()
        let vm = await model(MockTripFirestore(), childData: childData)
        await vm.loadChild()
        XCTAssertEqual(vm.pack?.items.first { $0.id == "pack-solids" }?.count, "10끼")
        await vm.toggleDone("pack-passport")
        XCTAssertEqual(vm.state(for: "pack-passport")?.isDone, true)
        XCTAssertFalse(vm.tasks.contains { $0.id.hasPrefix("pack-") }, "짐은 할 일 목록에 섞이지 않는다")
    }
}
