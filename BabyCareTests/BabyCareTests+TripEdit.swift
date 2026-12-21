import XCTest
import SwiftUI
@testable import BabyCare

// MARK: - 여행 수정·만들기 — 여행 일정 앱처럼(PO 2026-11-06 「여행일정 앱처럼... 제발....」)

private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { TravelTestClock.at(y, m, d, h, mi) }

// MARK: - 그림 — 「지금 → 바뀐 뒤」(/tmp/babycare_screenshots/tripedit_*_<tag>.png)

@MainActor
final class TripEditRenderTests: XCTestCase {
    private let dir = "/tmp/babycare_screenshots"
    private let tag = "after"

    private func render<V: View>(_ view: V, height: CGFloat, wait: TimeInterval = 1.6) throws -> UIImage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: height)
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(wait))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        return image
    }

    func testTripEditScreensRender() throws {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let vm = TripDetailViewModel(trip: TravelFixtures.osakaTrip(), ownerUserId: "o", currentUserId: "p",
                                     babyBirthDate: at(2026, 8, 30), provider: MockTripFirestore(), childData: MockTripChildData(),
                                     reminders: MockTripReminderScheduler(), now: { at(2027, 5, 6, 10, 0) }, calendar: TravelTestClock.cal)
        let header = try render(NavigationStack {
            TravelHomeView(vm: vm, trips: [vm.trip], onSelect: { _ in }, onCreate: {}, onDelete: { _ in }, onDeleteTrip: {},
                           onShowSchedule: { _ in }, onShowTasks: {}, onShowChild: {})
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)
        }, height: 500)
        try header.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/tripedit_header_\(tag).png"))
        let edit = try render(TripCreateSheet(editing: vm.trip, calendar: TravelTestClock.cal, onDelete: {}) { _, _, _ in }, height: 852)
        try edit.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/tripedit_edit_\(tag).png"))
        let create = try render(TripCreateSheet(calendar: TravelTestClock.cal) { _, _, _ in }, height: 852)
        try create.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/tripedit_create_\(tag).png"))
        let ask = try XCTUnwrap(TripEditForm.outsideBookings(trip: vm.trip, start: at(2027, 5, 10), end: at(2027, 5, 13), calendar: TravelTestClock.cal))
        let asking = try render(TripOutsideAskSheet(ask: ask, onWiden: {}, onKeep: {}, onCancel: {}), height: 520)
        try asking.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/tripedit_outside_\(tag).png"))
        XCTAssertGreaterThan(edit.size.height, 0)
    }
}

// MARK: - 기간 고르기 — 첫 탭 = 시작 · 둘째 탭 = 끝(앞이면 새 시작) · 셋째 탭 = 다시 시작

final class TripDateRangeSelectionTests: XCTestCase {
    private let cal = TravelTestClock.cal

    func testFirstTapStartsSecondTapEndsThirdTapRestarts() {
        var s = TripDateRangeSelection()
        s.tap(at(2027, 5, 10, 15), calendar: cal)
        XCTAssertEqual(s.start, at(2027, 5, 10), "시각은 버리고 그날 0시")
        XCTAssertNil(s.end)
        XCTAssertFalse(s.isComplete)
        s.tap(at(2027, 5, 14), calendar: cal)
        XCTAssertEqual(s.start, at(2027, 5, 10))
        XCTAssertEqual(s.end, at(2027, 5, 14))
        XCTAssertTrue(s.isComplete)
        s.tap(at(2027, 5, 21), calendar: cal)
        XCTAssertEqual(s.start, at(2027, 5, 21))
        XCTAssertNil(s.end)
    }

    func testSecondTapBeforeStartBecomesNewStart() {
        var s = TripDateRangeSelection(start: at(2027, 5, 10), end: nil)
        s.tap(at(2027, 5, 6), calendar: cal)
        XCTAssertEqual(s.start, at(2027, 5, 6))
        XCTAssertNil(s.end)
    }

    func testSameDayTwiceIsDayTrip() {
        var s = TripDateRangeSelection()
        s.tap(at(2027, 5, 10), calendar: cal)
        s.tap(at(2027, 5, 10), calendar: cal)
        XCTAssertEqual(s.end, at(2027, 5, 10))
        XCTAssertTrue(s.isComplete)
    }

    func testRoleOfEachDay() {
        let s = TripDateRangeSelection(start: at(2027, 5, 10), end: at(2027, 5, 14))
        XCTAssertEqual(s.role(of: at(2027, 5, 10), calendar: cal), .start)
        XCTAssertEqual(s.role(of: at(2027, 5, 12), calendar: cal), .inside)
        XCTAssertEqual(s.role(of: at(2027, 5, 14), calendar: cal), .end)
        XCTAssertEqual(s.role(of: at(2027, 5, 15), calendar: cal), .none)
        XCTAssertEqual(TripDateRangeSelection(start: at(2027, 5, 10), end: at(2027, 5, 10)).role(of: at(2027, 5, 10), calendar: cal), .single)
        XCTAssertEqual(TripDateRangeSelection(start: at(2027, 5, 10), end: nil).role(of: at(2027, 5, 10), calendar: cal), .single)
    }
}

final class TripDateRangeTextTests: XCTestCase {
    private let cal = TravelTestClock.cal

    func testNightsAndDays() {
        XCTAssertEqual(TripDateRangeText.nightsDays(start: at(2027, 5, 10), end: at(2027, 5, 14), calendar: cal), "4박 5일")
        XCTAssertEqual(TripDateRangeText.nightsDays(start: at(2027, 5, 10), end: at(2027, 5, 11), calendar: cal), "1박 2일")
        XCTAssertEqual(TripDateRangeText.nightsDays(start: at(2027, 5, 10), end: at(2027, 5, 10), calendar: cal), "당일")
    }

    func testSpan() {
        XCTAssertEqual(TripDateRangeText.span(start: at(2027, 5, 10), end: at(2027, 5, 14), calendar: cal), "5.10(월) – 5.14(금)")
    }
}

// MARK: - 여행지 — Trip.city 는 「·」로 이은 글자 그대로(저장 모양 안 바꿈)

/// 나라 찾기 3초 상한 — 늦은 답을 기다리지 않는다(새 눈 검토 2026-12-22 · 작업 묶음은 그만둔 일도 끝까지 기다렸다).
final class TripFirstAnswerTests: XCTestCase {
    func testFirstAnswer_doesNotWaitForASlowAnswer() async {
        let started = Date()
        let value: String? = await FirstAnswer.within(seconds: 0.2) {
            // 지도처럼 그만두라는 말을 듣지 않는 답
            let end = Date().addingTimeInterval(1.5)
            while Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
            return "JP"
        }
        XCTAssertNil(value)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
    }

    func testFirstAnswer_fastAnswerWins() async {
        let value: String? = await FirstAnswer.within(seconds: 2) { "JP" }
        XCTAssertEqual(value, "JP")
    }
}

final class TripCityListTests: XCTestCase {
    func testSplitTrimsDropsBlanksAndDuplicates() {
        XCTAssertEqual(TripCityList.split(" 오사카 · 교토 ·· 오사카 "), ["오사카", "교토"])
        XCTAssertEqual(TripCityList.split(""), [])
        XCTAssertEqual(TripCityList.split("오사카, 교토"), ["오사카", "교토"])
    }

    func testJoin() {
        XCTAssertEqual(TripCityList.join(["오사카", " 교토 ", "", "오사카"]), "오사카·교토")
    }

    func testAdding() {
        XCTAssertEqual(TripCityList.adding(" 교토 ", to: ["오사카"]), ["오사카", "교토"])
        XCTAssertEqual(TripCityList.adding("오사카", to: ["오사카"]), ["오사카"])
        XCTAssertEqual(TripCityList.adding("  ", to: ["오사카"]), ["오사카"])
    }

    func testSuggestionsSkipChosen() {
        let s = TripCityList.suggestions(excluding: ["오사카", "교토"])
        XCTAssertEqual(s.first, "도쿄")
        XCTAssertFalse(s.contains("오사카"))
        XCTAssertEqual(TripCityList.suggestions(excluding: []).count, 10)
    }
}

// MARK: - 달력 한 달 — 일요일 시작 · 1일 앞 빈칸

final class TripMonthGridTests: XCTestCase {
    private let cal = TravelTestClock.cal

    func testNovember2026StartsOnSunday() {
        let cells = TripMonthGrid.cells(month: at(2026, 11, 20), calendar: cal)
        XCTAssertEqual(cells.count, 30)
        XCTAssertEqual(cells.first ?? nil, at(2026, 11, 1))
        XCTAssertEqual(cells.last ?? nil, at(2026, 11, 30))
    }

    func testDecember2026HasTwoLeadingBlanks() {
        let cells = TripMonthGrid.cells(month: at(2026, 12, 1), calendar: cal)
        XCTAssertEqual(cells.prefix(2).filter { $0 == nil }.count, 2)
        XCTAssertEqual(cells[2], at(2026, 12, 1))
        XCTAssertEqual(cells.count, 33)
    }

    func testTitleAndShift() {
        XCTAssertEqual(TripMonthGrid.title(at(2026, 11, 20), calendar: cal), "2026년 11월")
        XCTAssertEqual(TripMonthGrid.shift(at(2026, 11, 20), by: 1, calendar: cal), at(2026, 12, 1))
        XCTAssertEqual(TripMonthGrid.shift(at(2026, 1, 15), by: -1, calendar: cal), at(2025, 12, 1))
    }
}

final class TripEditFormTests: XCTestCase {
    func testCanSaveNeedsCityAndBothDates() {
        let full = TripDateRangeSelection(start: at(2027, 5, 10), end: at(2027, 5, 14))
        XCTAssertTrue(TripEditForm.canSave(cities: ["오사카"], selection: full))
        XCTAssertFalse(TripEditForm.canSave(cities: [], selection: full))
        XCTAssertFalse(TripEditForm.canSave(cities: ["오사카"], selection: TripDateRangeSelection(start: at(2027, 5, 10), end: nil)))
        XCTAssertFalse(TripEditForm.canSave(cities: ["오사카"], selection: TripDateRangeSelection()))
    }

    // 271 — 「만들기」가 흐린 까닭을 단추 위에 적는다
    func testEditForm_missingReturnDayAsks() {
        let full = TripDateRangeSelection(start: at(2027, 5, 10), end: at(2027, 5, 14))
        XCTAssertEqual(TripEditForm.problem(cities: [], selection: full), "여행지를 넣어 주세요")
        XCTAssertEqual(TripEditForm.problem(cities: ["오사카"], selection: TripDateRangeSelection()), "출발일을 골라 주세요")
        XCTAssertEqual(TripEditForm.problem(cities: ["오사카"], selection: TripDateRangeSelection(start: at(2027, 5, 10), end: nil)), "귀국일을 골라 주세요")
        XCTAssertNil(TripEditForm.problem(cities: ["오사카"], selection: full))
    }

    // 254 가 — 일본 밖 도시는 만들기를 막는다(PO 2026-12-21 「7:가」) · 이미 있던 도시는 그대로
    func testEditForm_nonJapanCityBlocks() {
        let full = TripDateRangeSelection(start: at(2027, 5, 10), end: at(2027, 5, 14))
        let vn = ["다낭": "VN", "제주": "KR", "히로시마": "JP"]
        XCTAssertEqual(TripEditForm.problem(cities: ["다낭"], selection: full, countries: vn), "지금은 일본 여행만 만들 수 있어요")
        XCTAssertEqual(TripEditForm.problem(cities: ["오사카", "다낭"], selection: TripDateRangeSelection(), countries: vn),
                       "지금은 일본 여행만 만들 수 있어요", "여행지 칸이 맨 위 — 날짜보다 먼저")
        XCTAssertFalse(TripEditForm.canSave(cities: ["다낭"], selection: full, countries: vn))
        XCTAssertNil(TripEditForm.problem(cities: ["히로시마"], selection: full, countries: vn))
        XCTAssertNil(TripEditForm.problem(cities: ["가나자와"], selection: full, countries: vn), "지도가 답을 못 주면 막지 않는다")
        XCTAssertNil(TripEditForm.problem(cities: ["제주"], selection: full, countries: vn, kept: ["제주"]), "고칠 때 이미 있던 도시는 그대로")
        XCTAssertEqual(TripEditForm.problem(cities: ["제주", "다낭"], selection: full, countries: vn, kept: ["제주"]),
                       "지금은 일본 여행만 만들 수 있어요")
        XCTAssertEqual(TripEditForm.countryLines(cities: ["오사카", "다낭", "제주"], countries: vn, kept: []),
                       ["다낭은 베트남에 있어요.", "제주는 대한민국에 있어요."])
        XCTAssertEqual(TripEditForm.countryLines(cities: ["제주"], countries: vn, kept: ["제주"]), [])
    }

    // 270 — 기간을 바꿔 예약이 밖으로 나가면 저장 전에 묻는다(시안 TB-Edit-Ask)
    func testEditForm_shrinkingTripListsOutsideBookings() {
        let cal = TravelTestClock.cal
        let trip = TravelFixtures.osakaTrip()  // 5.10–5.14 · 오는 편 5.14 11:55 · 숙소 체크아웃 5.14 10:00 · 렌터카 반납 5.14 09:30
        let ask = TripEditForm.outsideBookings(trip: trip, start: at(2027, 5, 10), end: at(2027, 5, 13), calendar: cal)
        XCTAssertEqual(ask?.title, "오는 편이 새 기간 밖이에요")
        XCTAssertEqual(ask?.message, "여행을 5.10(월)–5.13(목)로 줄이면 아래 세 예약이 기간 밖에 남아요.")
        XCTAssertEqual(ask?.rows.map(\.title), ["오는 편 KE724 간사이 → 인천", "오사카 숙소 체크아웃", "렌터카 반납"])
        XCTAssertEqual(ask?.rows.map(\.detail), ["5.14(금) 11:55 출발", "5.14(금) 10:00", "5.14(금) 09:30, 간사이공항"])
        XCTAssertEqual(ask?.widenTitle, "기간을 5.14(금)까지로")
        XCTAssertEqual(ask?.widenStart, at(2027, 5, 10))
        XCTAssertEqual(ask?.widenEnd, at(2027, 5, 14))

        let late = TripEditForm.outsideBookings(trip: trip, start: at(2027, 5, 11), end: at(2027, 5, 14), calendar: cal)
        XCTAssertEqual(late?.title, "가는 편이 새 기간 밖이에요")
        XCTAssertEqual(late?.message, "여행을 5.11(화)–5.14(금)로 줄이면 아래 두 예약이 기간 밖에 남아요.")
        XCTAssertEqual(late?.rows.map(\.title), ["가는 편 KE725 인천 → 간사이", "렌터카 인수"])
        XCTAssertEqual(late?.widenTitle, "기간을 5.10(월)부터로")

        let moved = TripEditForm.outsideBookings(trip: TravelFixtures.osakaTrip(bookings: [TravelFixtures.inbound()]),
                                                 start: at(2027, 5, 11), end: at(2027, 5, 13), calendar: cal)
        XCTAssertEqual(moved?.message, "여행을 5.11(화)–5.13(목)로 줄이면 아래 예약이 기간 밖에 남아요.")
        let shifted = TripEditForm.outsideBookings(trip: TravelFixtures.osakaTrip(bookings: [TravelFixtures.inbound()]),
                                                   start: at(2027, 5, 12), end: at(2027, 5, 16), calendar: cal)
        XCTAssertNil(shifted, "오는 편이 새 기간 안이면 묻지 않는다")
        let away = TripEditForm.outsideBookings(trip: TravelFixtures.osakaTrip(bookings: [TravelFixtures.outbound()]),
                                                start: at(2027, 5, 12), end: at(2027, 5, 16), calendar: cal)
        XCTAssertEqual(away?.message, "여행을 5.12(수)–5.16(일)로 바꾸면 아래 예약이 기간 밖에 남아요.")
        XCTAssertEqual(away?.widenTitle, "기간을 5.10(월)부터로")
    }

    func testEditForm_extendKeepsQuiet() {
        let cal = TravelTestClock.cal
        let trip = TravelFixtures.osakaTrip()
        XCTAssertNil(TripEditForm.outsideBookings(trip: trip, start: at(2027, 5, 9), end: at(2027, 5, 15), calendar: cal))
        XCTAssertNil(TripEditForm.outsideBookings(trip: trip, start: at(2027, 5, 10), end: at(2027, 5, 14), calendar: cal))
        var later = TravelFixtures.inbound()
        later.depart = .at(at(2027, 5, 20, 11, 55))
        XCTAssertNil(TripEditForm.outsideBookings(trip: TravelFixtures.osakaTrip(bookings: [later]),
                                                  start: at(2027, 5, 10), end: at(2027, 5, 13), calendar: cal),
                     "이미 기간 밖에 있던 예약은 묻지 않는다")
    }

    func testTrip_isJapan() {
        var trip = TravelFixtures.osakaTrip()
        XCTAssertTrue(trip.isJapan)
        trip.countryCode = "jp"
        XCTAssertTrue(trip.isJapan)
        trip.countryCode = "KR"
        XCTAssertFalse(trip.isJapan)
    }
}

/// 도시 나라 찾기 — 자주 가는 일본 도시는 묻지 않고, 같은 도시는 한 번만 묻는다(254 가).
@MainActor
final class TripCountryCheckerTests: XCTestCase {
    private final class FakeLookup: TripCountryLooking, @unchecked Sendable {
        var asked: [String] = []
        let answers: [String: String]
        init(_ answers: [String: String]) { self.answers = answers }
        func countryCode(of city: String) async -> String? {
            asked.append(city)
            return answers[city]
        }
    }

    func testCountryChecker_asksOnlyUnknownCities() async {
        let lookup = FakeLookup(["다낭": "vn"])
        let checker = TripCountryChecker(lookup: lookup)
        checker.check(["오사카", "다낭"])
        checker.check(["다낭"])
        await checker.settle(["오사카", "다낭"])
        XCTAssertEqual(lookup.asked, ["다낭"], "자주 가는 일본 도시는 묻지 않고, 묻는 중인 도시는 다시 묻지 않는다")
        XCTAssertEqual(checker.countries["다낭"], "VN")
        XCTAssertEqual(checker.countries["오사카"], "JP")
    }
}
