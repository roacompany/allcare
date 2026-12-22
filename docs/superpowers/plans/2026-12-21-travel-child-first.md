# 여행 탭 — 아이 맞춤 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 캔버스 「아이 맞춤(안)」 Version 102 시안 27장대로 여행 탭을 바꾼다.

**Architecture:** 판정 · 글자는 순수 타입(`Services/` · `Models/`)이 만들고 화면은 그 글자를 그린다(ADR 0001). 새 저장 칸은 여행 문서의 선택 칸으로, 칸 하나씩 쓴다.

**Tech Stack:** Swift 6 · SwiftUI · Firestore(여행 문서) · XCTest(맥 Catalyst 복사본 `$S/u1/t.sh`).

**Spec:** `docs/superpowers/specs/2026-12-21-travel-child-first-design.md`

## Global Constraints

- 시안 글자를 그대로 쓴다 · 시안 밖 칸 · 단추 · 상태를 더하지 않는다.
- 시험 · 문서 날짜는 2027-05 가상 일정(예: 2027.5.10(월)–5.14(금)) · 실제 가족 여행 날짜 · 편명 · 숙소 금지.
- 새 저장 칸은 선택(없어도 읽힘) · 모르는 값은 `unknown` 으로 읽고 저장하지 않는다.
- 새 Firestore 메서드는 `TripFirestoreProviding` · `FirestoreService+Trip` · `UITestTripFirestore`(TripStore.swift) · `MockTripFirestore` 넷에 같이.
- 누르는 자리는 44 이상(보이는 알약 크기는 그대로, contentShape · 바깥 여백).
- 의학 안내에는 면책 문구 · 번호와 규칙은 공식 출처 + 확인일.
- 고칠 때는 바뀐 시험 클래스만 돌린다 · 전체 시험과 새 눈 검토는 끝에 한 번.

## Review Focus

- 같은 기록이 두 번 들어온 아기(시드 · 동기화 중복) — 리듬 · 짐 수가 두 배가 되거나 사라지지 않는다.
- 여행 중 하루가 지난 뒤 — 지난 마감은 홈에서 빠지고 준비 「출발 전에 하지 못했어요」로 간다, 오는 편 마감은 남는다.
- 일본 밖 도시로 이미 만든 여행 — 그대로 열리고 지워지지 않는다.
- 기간을 줄였다가 「이대로 저장」 — 기간 밖 예약은 지우지 않고 「다른 날 예약」에 남는다.
- 망이 끊긴 채 일정 칸 — 「계산 중」에 멈추지 않고 「연결되면 이동 시간을 다시 계산해요」.

---

## 1부 — 저장을 안 바꾸는 것

### Task 1: 같은 기록 두 번 · 낮잠 「날마다 달라요」 (268)
**Files:** `Services/BabyRhythmSummary.swift` · `Services/TravelSpaceSummary.swift`(TravelChildText) · `Views/Travel/Space/TravelHomeView.swift` · `TravelChildView.swift` · Test `BabyCareTests+Travel.swift` BabyRhythmSummaryTests · `+TravelSpace.swift` TravelChildTextTests
- [x] 시험: `testRhythm_duplicateNapsStillCluster`(7일 × 같은 낮잠 2번 → 묶음 그대로) · `testRhythm_separateNapsStayTwo`(09:30-10:10, 10:30-11:00 → 둘) · `testRhythm_duplicateFeedsKeepInterval`(같은 시작 수유 2번 → 간격 그대로) · `testRhythm_napsVaryFlag`(잠 기록 있고 묶음 0 → `napsVary == true`)
- [x] `BabyRhythm.napsVary: Bool` · cluster 전에 같은 날 겹치는 낮잠을 긴 쪽 하나로 · 수유는 같은 시작 분을 하나로
- [x] 홈 · 아이 칸: 낮잠이 없고 `napsVary` 면 「날마다 달라요」

### Task 2: 홈 카드 다시 읽기 · 아이 이름 (267 · 263)
**Files:** `App/TravelSpaceRouter.swift` · `Views/Dashboard/DashboardView.swift` · `TripHomeCard.swift` · `ViewModels/TripListViewModel.swift` · Test `+TravelSpace.swift`
- [x] 시험: `testTravelSpaceRouter_closeBumpsCount` · `testTripList_loadsEveryBaby`(아기 둘 → 두 아기의 여행, 시작일 순)
- [x] `TravelSpaceRouter.closeCount: Int`(close() 가 +1) · DashboardView `.onChange(of: closeCount)` → loadTrips
- [x] `TripListViewModel.load(currentUserId:babies:)` — 아기마다 주인 경로(`BabyViewModel.ownerUserId(for:currentUserId:)`)로 읽어 합친다 · 홈 카드 · 여행 메뉴가 쓴다
- [x] 홈 카드 둘째 줄 「{아이 이름} · {기간} · {상태}」 · 메뉴 줄 「{도시}」 + 「{기간} · {아이 이름}」 · 다른 아이 여행을 고르면 그 아이로 연다

### Task 3: 「나가기」 · 지우기 전에 이름 (55 · 264 · 259)
**Files:** `TravelBottomBar.swift` · `TravelSpaceView.swift` · `TripBookingEditSheet.swift` · `TripEntryControls.swift` · Test `+TravelSpace.swift` TravelSpaceRenderTests · `+TravelEntry.swift`
- [x] 시험: `testDeleteQuestion_namesTrip`(「오사카·교토 · 5.10(월)–5.14(금)」) · `testDeleteQuestion_namesBooking`(「교토 숙소, 5.10(월)–5.12(수) 되돌릴 수 없어요.」)
- [x] 아래 바 왼쪽 동그라미 = 화살표 + 「나가기」(12)
- [x] 여행 삭제 물음 메시지 = 「{도시} · {기간}\n예약과 체크한 할 일도 함께 삭제돼요. 되돌릴 수 없어요.」
- [x] 예약 고치는 창 아래 빨간 「예약 삭제」 → 「이 예약을 삭제할까요?」 「{이름}, {기간} 되돌릴 수 없어요.」 「삭제」 「취소」

### Task 4: 이동 글 (258) · 망 끊김 (266)
**Files:** `ItineraryBabyDay.swift:139` · `ItineraryWalker.swift:162-170` · `ItineraryScreens.swift:15` · `Itinerary.swift`(TripRouteAnswer) · `TripDetailViewModel+Live.swift` · Test `+Itinerary.swift` ItineraryBabyTests · ItineraryScreensTests
- [x] 시험: `testBabyLine_duringDriveSaysMoving`(「이동 중이에요」) · `testRouteLine_saysByCar`(「교토 숙소까지 차로 가면 약 1시간 36분, 구글지도 기준」) · `testRouteLine_offlineSaysRecalculate`(`.failed` → 제목 「{곳}까지」 · 아래 「연결되면 이동 시간을 다시 계산해요」)
- [x] `TripRouteAnswer.failed`(망 오류) — 다음에 다시 묻는다(`routeQuestions` 에 남는다)

### Task 5: 빈칸 물음 (266 · 271 · 54)
**Files:** `Services/TripEditForm.swift` · `TripFlightEntrySheet.swift` · `TripBookingForm.swift` · `TripBookingEditSheet.swift` · Test `+TripEdit.swift` TripEditFormTests · `+TravelEntry.swift` TripFlightEntryTests · `+Travel.swift` TripBookingFormTests
- [x] 시험: `testEditForm_missingReturnDayAsks`(「귀국일을 골라 주세요」) · `testFlightForm_numberOnlyIsNotEnough`(「출발 공항을 골라 주세요」 → 「도착 공항을 골라 주세요」) · `testRentalForm_newNeedsCompany`(새 렌터카 · 업체 빈칸 → 「업체 이름을 입력해 주세요」, 고칠 때는 통과)
- [x] 물음 글은 「추가 · 만들기」 위 13 회색 한 줄 · 단추 흐림

### Task 6: 오는 편 날 · 사진은 항공편만 (260 · 261)
**Files:** `TripEntryChoices.swift` · `TripFlightEntrySheet.swift` · `TripBookingsSection.swift` · `TripCaptureSheet.swift` · Test `+TravelEntry.swift` TripEntryChoicesTests
- [x] 시험: `testFlightDay_returnDefaultsToLastDay` · `testFlightDay_outboundDefaultsToFirstDay`
- [x] 「Babycare AI로 추가」 아래 「이 기기에서는 항공편만 읽어요」

### Task 7: 저장하지 않고 닫기 (255)
**Files:** `TripEntryControls.swift`(TripEntryScaffold) · 넣는 창들 · Test `+TravelEntry.swift`
- [x] 시험: `testEntryDraft_changedAfterTyping`(처음 값과 다르면 true · 같으면 false)
- [x] 바뀐 것이 있으면 `interactiveDismissDisabled` + 「취소」 · 쓸어 닫기에 「저장하지 않고 닫을까요?」 「넣은 내용은 저장되지 않아요.」 「닫기」 「취소」

### Task 8: 한 주는 일요일부터 (62 나)
**Files:** `ViewModels/CalendarViewModel.swift:92` · 캘린더 요일 줄 · Test `+Calendar.swift`
- [x] 시험: `testCalendarWeek_startsOnSunday`(수요일 → 그 주 일요일)
- [x] 요일 줄 「일 월 화 수 목 금 토」 · 주간 리포트 · 할 일 주 묶음은 그대로

### Task 9: 누르는 자리 44 (265 · 273)
**Files:** 감사 273 자리 전부(`TripEntryControls.swift:188 · :289` · `TripCreateSheet.swift:172 · :180` · `TripTasksSection.swift:287` · `TravelHomeView.swift:105` · `TravelPrepView.swift:53` · `TravelStyle.swift:277` · `TripBookingEditSheet.swift:214` · `TripCaptureSheet.swift:156`) · 테두리 #8B95A1
- [x] 확인: Catalyst 복사본 접근성 틀로 여행 다섯 칸에서 44 미만 0건

### Task 10: 일본 여행만 (254 가)
**Files:** `Models/Trip.swift`(`isJapan`) · `TripTaskEngine.swift:56` · `TripDetailViewModel.swift:109` · `ItineraryWalker.swift:59` · `TripEditForm.swift` · `TripCreateSheet.swift` · 도시 나라 찾기(`TripCityList` + 지도 검색 isoCountryCode) · Test `+TripEdit.swift`
- [x] 시험: `testEditForm_nonJapanCityBlocks`(다낭 → 「지금은 일본 여행만 만들 수 있어요」) · `testTrip_isJapan`
- [x] 도시 아래 「{도시}은(는) {나라}에 있어요.」 · 고칠 때 기존 여행의 나라는 그대로

### Task 11: 기간 줄이기 물음 (270)
**Files:** `TripEditForm.swift`(`outsideBookings(trip:start:end:)`) · `TripCreateSheet.swift` · Test `+TripEdit.swift`
- [x] 시험: `testEditForm_shrinkingTripListsOutsideBookings`(오는 편 · 렌터카 반납) · `testEditForm_extendKeepsQuiet`
- [x] 물음 시트: 「오는 편이 새 기간 밖이에요」 · 줄마다 예약 · 「기간을 {날}까지로」 · 「이대로 저장」 · 「취소」

### Task 12: 지난 할 일 (269)
**Files:** `TripTaskEngine.swift`(`TripTask.anchor`) · `TravelSpaceSummary.swift` · `TripTasksSection.swift` · `TravelHomeView.swift` · Test `+Travel.swift` TripTaskEngineTests · `+TravelSpace.swift` TravelHomeSummaryTests
- [x] 시험: `testTasks_afterDepartureLeaveHome`(출발 다음 날 → 가는 편 배시넷 · 반입 계획 홈 0, 오는 편 배시넷 남음) · `testRecommended_neverAfterAnchor`
- [x] 준비: 「출발 전에 하지 못했어요」 묶음(머리 오른쪽 「홈에서는 뺐어요」 · 「이미 했다면 체크해 두세요.」) · 줄 아래 「{가는 편} {날} {시각} 출발로 지났어요」 · 「끝낸 할 일 n개」 접기 · 머리 「남은 할 일 / 여행 n일째 {날}」
- [x] 홈: 남은 할 일 = 안 지난 것 · 아래 「출발 전에 하지 못한 할 일 n개는 준비에 있어요 ›」

### Task 13: 오늘 밤 숙소 · 일정 추가 (272)
**Files:** `Itinerary.swift`(Day.tonight 홈 줄) · `TravelHomeView.swift` · Test `+TravelSpace.swift` TravelHomeScheduleTests
- [x] 시험: `testHomeSchedule_stayNightShowsHotel`(묵는 날 → 「오늘 밤 {숙소}」 · 다음 날 다른 숙소면 「내일 {날} {숙소}로 옮겨요」)
- [x] 예약 · 이동 0이면 「오늘 넣은 예약과 이동은 없어요」 + 「+ 일정 추가」(일정 칸의 넣는 창)

### Task 14: 알림 꺼짐 · 알림 누르면 준비 (262 · 266)
**Files:** `TravelPrepView.swift`(TripReminderSettings) · `TripReminderPlanner.swift` · `NotificationRouter.swift` · `DeepLinkRouter.swift` · `TravelSpaceRouter.swift` · Test `+Travel.swift` TripReminderPlannerTests
- [x] 시험: `testTripReminder_carriesTripId`(userInfo type=trip_deadline · tripId) · `testNotificationRoute_tripDeadlineOpensPrep`
- [x] 알림 칸 머리 오른쪽 「이 휴대폰에만 와요」 · 꺼져 있으면 주황 상자 「휴대폰 알림이 꺼져 있어요」 + 「설정 열기」, 스위치 흐림

### Task 15: 대한항공이 아닌 편 (257)
**Files:** `Models/TripRuleCatalog.swift`(`airlineInfant = "airline_infant"`) · `TripTaskEngine.swift` · Test `+Travel.swift` TripTaskEngineTests
- [x] 시험: `testTasks_nonKEIntlFlightAsksAirline`(OZ 국제선 · 24개월 미만 → 「항공사에 배시넷과 유아식 신청 기한 묻기」 · 「{편}, 대한항공이 아니라 기한을 몰라요」) · `testTasks_domesticKENoBassinet`

### Task 16: 여행 중 홈 아이 칸 (시안 여행 중 홈)
**Files:** `TravelSpaceSummary.swift`(`TravelChildNow`) · `TravelHomeView.swift` · Test `+TravelSpace.swift`
- [x] 시험: `testChildNow_nextNap`(13:20 · 낮잠 14:10 80분 → 「50분 뒤」 · 「14:10 약 80분」) · `testChildNow_nextFeedAfterNap`(「다음 수유 15:30쯤, 낮잠에서 깬 뒤」) · 출발 전엔 칸 그대로
- [x] 여행 중이면 아이 칸이 맨 위(머리 아래) · 「다음 낮잠」 파랑 · 「밤잠 {시각}」 · 「최근 7일 기록으로 계산했어요」

## 2부 — 새 칸

### Task 17: 준비 = 할 일 · 짐 · 규칙 + 짐 (4 가)
**Files:** `TravelPrepView.swift` · 새 `Services/TripPackSummary.swift` · `TripDetailViewModel.swift`(짐 수 · 보험 연락처) · `Models/Trip.swift`(`insuranceContact`) · FirestoreService+Trip · TripStore · MockTripFirestore · Test 새 `+TravelPack.swift`
- [x] 시험: `testPack_diapersPerDayTimesDays`(7일 49번 → 하루 7장 × 5일 = 35장) · `testPack_formulaCountAndAmount`(하루 4번 · 약 180ml · 20번) · `testPack_solidsTimes`(하루 2번 · 08:10과 17:40) · `testPack_skipsDaysWithoutRecords` · `testPack_duplicateRecordsCountOnce` · `testTrip_decodesWithoutNewFields`
- [x] 기본 준비 셋(체크 · 담당 = taskStates `pack-*`) · 아이 짐 · 이유식 「고기 든 이유식은 일본 반입 제한 ›」(규칙 카드) · 아래 「기록이 없는 날은 빼고 셌어요. 숫자는 어림이라 여유분은 따로 챙겨 주세요.」
- [x] 「여행자 보험」 줄 → 연락처 창(판단 2)

### Task 18: 할 일 직접 적기 (9 가)
**Files:** `Models/Trip.swift`(`TripCustomTask` · `customTasks`) · `TripTaskEngine.swift`(직접 적은 일을 같은 목록에) · `TripDetailViewModel.swift` · 새 넣는 창 · Firestore 넷 · Test `+Travel.swift`
- [x] 시험: `testTasks_customTaskJoinsList`(날 있으면 권장일 = 그날 · 없으면 출발 전 주) · `testCustomTask_roundTrip` · `testCustomTask_deleteRemovesState`
- [x] 「할 일 적기」 창: 이름 · 담당 칩 · 날짜 칩(날짜 없음 · 출발 전날 {날} · 다른 날) · 「추가」

### Task 19: 일정 추가 — 관광 · 식당 (8 가)
**Files:** `Models/Trip.swift`(`TripPlan` · `plans`) · `ItineraryWalker.swift`(ItineraryEvent `.plan`) · 일정 추가 창(종류 칩) · Firestore 넷 · Test `+Itinerary.swift`
- [x] 시험: `testItinerary_planLineAtTime` · `testItinerary_planWithoutTimeIsOpen` · `testPlan_unknownKindNotDrawn`
- [x] 종류 이동이면 지금 이동 창 그대로 · 관광 · 식당은 장소 칩(숙소 · 다른 곳 찾기) · 날짜 · 시각

### Task 20: 아이가 아플 때 (6 가)
**Files:** 새 `Models/TripEmergencyCatalog.swift`(나라 → 구급 번호 · 출처 · 확인일) · 새 `Views/Travel/Space/TravelSickView.swift` · `TravelHomeView.swift` · Test `+TravelSpace.swift`
- [x] 시험: `testEmergency_japanIs119WithSource` · `testSickGuide_insuranceFromPack`
- [x] 구급 빨간 상자 「119 / 일본에서 구급차와 소방은 119예요」 + 「119에 전화」 · 소아과(오늘 밤 숙소 근처 지도) · 보험 · 면책 「이 안내는 진료를 대신하지 않아요. 급하면 먼저 119에 전화하세요.」

### Task 21: 규칙 카드 다시 확인 (53)
**Files:** `Models/TripRuleCatalog.swift` · `TripTasksSection.swift`(확인일 줄) · Test `+Travel.swift`
- [x] 시험: `testRuleSources_haveNoWorkMemos`(「검색 요약」 · 「접속이 막혀」 0건) · 확인일 = 다시 확인한 날
- [x] 출처 = 조사 결과(rule-sources.json)

### Task 22: 공항 수유실 15곳 (5)
**Files:** `Models/AirportFacilityCatalog.swift`(공항 · 터미널 · 항공사 → 터미널) · `TripDetailViewModel.swift:119` · `TripRulesSection.swift` · `TripScheduleSection.swift` · Test `+Travel.swift`
- [x] 시험: `testFacility_everySelectableAirportHasOne` · `testFacility_terminalByAirline` · `testFacility_unknownAirportNone`
- [x] 출처 = 조사 결과(airports.json) · 15곳 밖 「이 공항은 아직 정보가 없어요」

## 3부 — 끝

### Task 23: 확인
- [x] 단위 시험 전체 한 번(「Executed N tests, with 0 failures」) — 2026-12-22 맥 Catalyst 1653 · 실패 0 · 건너뜀 22
- [x] 새 눈 검토 한 번(쓴 세션이 아닌 새 맥락) — 20건 중 18 고침 · 2건 결함 아님
- [x] Catalyst 복사본으로 시안 27장과 만든 화면 나란히 · 넣는 창은 자판 띄워 직접 치고 그림 — 같음 17 · 다른 점 4 · 글로 확인 6(물음 창 · 메뉴 · 알림 · 일본 밖 도시) · 복사본엔 화면 자판이 없어 글자를 바로 넣음 · `TripWholeTripFlowTests` 보류(시뮬레이터 막힘 · 시험이 찾는 글자는 앱에 모두 있음)
- [x] PO 자리: 대조 그림 + 판단 13가지 — PO 2026-12-22 「네」(물음: 「대조와 판단 13가지가 이대로면, 이 업데이트를 커밋해 저장소에 올리고 합치기 요청을 연 뒤, 검사가 통과하면 합치고 TestFlight 에 2.8.16 으로 올릴까요?」)
- [V] 올리기 전: 빈 여행에 전부 넣는 순서를 Catalyst 복사본으로 누르고 그림을 본다(`TripWholeTripFlowTests` 대신 · trip-itinerary.md) — 2026-12-22. 시험 `testEnteringTheWholeTripReadsLikeARealTrip` 과 같은 순서로 항공편 둘, 숙소 둘, 렌터카 하나를 넣었다. 1~5일차가 사람이 움직이는 순서로 읽혔고, 5일차 미정은 2곳, 00:00 은 0건이었다. 일정의 「시각 넣기」로 11:55 를 넣자 준비에 「오는 편 마감 12.27(일) 11:55」가 생겼다. 예약과 홈도 시험이 찾는 글자와 순서 그대로였다.
- [S] TestFlight 2.8.16 빌드 120(ASC 최고 빌드 119 + 1) — 2026-12-22 main 97a883c(PR #96) 에서 올림 · ASC VALID · 내부 테스트 중
