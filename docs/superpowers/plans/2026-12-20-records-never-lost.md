# 적은 기록이 사라지거나 섞이지 않게 — 구현 계획 (업데이트 1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 부모가 넣은 기록이 말없이 사라지거나, 다른 날 · 다른 아기 것으로 들어가거나, 두 번 저장되지 않는다.

**Architecture:** 판정은 화면이 아니라 값 하나에서 한다 — 저장해도 되나(`ActivityDraftBuilder`), 넣은 것이 있나(`RecordFormInput` 비교), 저장이 어떻게 끝났나(`RecordSaveOutcome`). 화면은 그 답을 그리기만 한다. 서버를 기다리는 일(배지 · 알림 · 사진)은 창이 닫히는 길에서 떼어 낸다. 지우기는 「고르고 → 묻고 → 빼고 → 거부되면 되돌린다」 한 꼴로 맞춘다.

**Tech Stack:** Swift 6.0 · SwiftUI(iOS 17+) · `@MainActor @Observable` 뷰모델 · Firebase 11.9 · XCTest

**Spec:** `.superpowers/usability-audit/2026-12-20-fix-plan.md` §1(점검표 28줄 — 줄마다 고친 뒤 · 방법 · 확인). 이 맥에만 있는 파일이라 새 클론엔 없다 → 줄 번호와 값은 아래 각 작업에 옮겨 적었다. 이 중 5줄(118 · 119 · 163 · 164 · 171)은 타이머 판(`fix/timer-never-lost` · 설계 `docs/superpowers/specs/2026-11-16-timer-never-lost-design.md`)에서 끝났고, 남은 23줄이 이 계획이다.

## Global Constraints

- 바탕 = `fix/timer-never-lost` `a8b837d`. 올리기 · 커밋 · PR 은 PO 「네」 뒤에만.
- 타이머는 저장되거나 사람이 버리기를 고를 때만 끝난다. 화면은 `stopTimer` 를 부르지 않는다(`TimerView` 「정지」 하나만 예외).
- 화면 · 타이머 상태는 저장을 기다리기 전에 바꾼다. 서버 답을 기다리는 쓰기는 `*Confirmed` 만 쓰고, `.timedOut` 은 실패가 아니다(기기에 남았다가 이어지면 간다).
- enum `switch` 에 `default:` 금지 · `isLoading` 은 `withLoading` · 조용한 실패는 `logSilent` · Firestore 는 `FirestoreService+X.swift` 안에서만 · 새 컬렉션 접근은 narrow protocol + Mock.
- 공유 아기의 기록 경로 = `babyVM.dataUserId()` · 할 일은 로그인한 사람 uid.
- iOS 17 에 있는 SF Symbol 만. 밀어 여는 화면의 body 뿌리에 `NavigationStack` 금지.
- 지우기 물음의 꼴 하나: 제목에 무엇을 지우는지(「오후 3:20 분유 120ml 를 지울까요?」), 단추는 「삭제」「취소」. 밀기는 `allowsFullSwipe: false`, 단추는 `.tint(.red)`(지우는 역할을 주면 답하기 전에 줄이 먼저 빠진다).
- 화면 글은 해요체(앱의 말) — 새 글만 쓰고 다른 글은 안 고친다. 단추 · 칸을 더하지 않는다(날짜 한 줄은 165 에 적힌 것).
- 새 시험은 고치기 전에 빨갛게 본다. 이미 있던 시험이 옛 동작을 못박고 있으면 까닭을 적고 고친다.

## Review Focus

1. 지난 날짜 창에서 **자정을 넘긴 밤잠**(12/18 22:00~12/19 06:00)을 적는다 → 저장되고 두 날이 나눠 갖는다(Task 5 `testRecordingDay_overnightSleep`).
2. **비행기 모드**에서 저장 · 지우기 · 아기 등록 → 창이 닫히고 목록이 맞다. 다시 누르게 만들지 않는다(Task 3 · 8 · 15).
3. **쌍둥이** — 첫째 타이머가 도는 중 둘째로 바꿔 적는다 → 둘째 기록에 첫째가 잰 시간이 섞이지 않고, 첫째 타이머는 계속 돈다(Task 7 `testMeasuredTime_staysWithItsBaby`).
4. 「정지」로 재고 **다른 탭에 다녀온 뒤** 저장한다 → 잰 시간 그대로(Task 7 `testMeasuredTime_survivesTabChange`).
5. 지우기 물음이 떠 있는 동안 **목록이 바뀐다**(가족이 먼저 지움) → 고른 그 기록만 지우고 다른 줄을 지우지 않는다(Task 10 은 번호가 아니라 항목을 든다).

## 시험 돌리는 법

시뮬레이터가 막힌 맥이라 Mac Catalyst 복사본에서 단위 시험을 돌린다(도구 = 이 세션의 임시 폴더 · 저장소 밖). 아래에서 「시험」 = 그 복사본의 `-only-testing:BabyCareTests/<클래스>/<시험>`, 「전부」 = 빼고 전부. 바탕 기준 = 1,344개 · 실패 0 · 건너뜀 12(에뮬레이터 10 · 임신 2). 시뮬레이터가 되는 기기면 `make test`.

---

### Task 1: 저장해도 되나 — 깬 시각 없는 잠 · 앞날 (6 · 177 일부)

**Files:** Modify `BabyCare/Models/ActivityDraft.swift` · `ActivityDraftBuilder.swift` · `TimerOwnership.swift` · `SiriRecordPlanner.swift` · `SiriSleepPlanner.swift` / Test `BabyCareTests/BabyCareTests+ActivityDraft.swift`

**Interfaces — Produces:** `RecordValidationError.needsWakeTime`(「깬 시각을 넣어 주세요.」) · `.inFuture`(「앞날 기록은 저장할 수 없습니다.」) · `ActivityDraftBuilder.build(_:now: Date = Date())`. `ActivityDraft.wasManuallyAdjusted` 의 뜻 = **사람이 넣은 시각**(타이머가 잰 값은 false).

- 규칙: 잠은 사람이 넣은 시각이거나 끝 · 걸린 시간이 둘 다 없으면 60초 이상이어야 한다. 타이머가 잰 잠은 지금처럼 1초 이상. 시작이 `now` 보다 300초 넘게 뒤면 막는다.
- `TimerRules.stopDecision`: 새 두 경우 모두 `.openForm`.

- [x] 시험 `testDraft_rejectsZeroSleep`: 손으로 21:00~21:00 → `.needsWakeTime` · 21:00~21:20 → 성공 · 끝이 없는 잠 → `.needsWakeTime` · 타이머가 잰 30초 잠 → 성공
- [x] 시험 `testDraft_rejectsFuture`: 내일 12시 기저귀 → `.inFuture` · 2분 뒤 → 성공
- [x] 빨강 확인 → 구현 → 초록 → 전부

### Task 2: 저장은 셋 중 하나로 끝난다 — 중복 물음이 입력을 지우지 않는다 (173)

**Files:** Modify `ActivityViewModel.swift` · `ActivityViewModel+Save.swift` · `Models/RecordSaveFlow.swift`(있는 곳) · `ProductPickerSheet.swift` · `RecordingView.swift` · `FeedingRecordView.swift` · `SleepRecordView.swift` · `DiaperRecordView.swift` · `HealthRecordView.swift` / Test Create `BabyCareTests/BabyCareTests+RecordForm.swift` · Modify `BabyCareTests+RecordSaveFlow.swift`

**Interfaces — Produces:**
`enum RecordSaveOutcome: Equatable { case saved(Activity), needsConfirm, blocked }` ·
`ActivityViewModel.saveActivity(userId:currentUserId:babyId:type:confirmedDuplicate: Bool = false) async -> RecordSaveOutcome` ·
`RecordSaveFlow.askDuplicate()` / `isAskingDuplicate` · `View.duplicateQuestion(flow:onSave:)`.
`showDuplicateWarning` · `pendingDuplicateSave` 는 없앤다.

- 창의 안내 · 재고 · 분석 · 비우기는 `.saved(기록)` 일 때만. 내용물과 분석 값은 칸이 아니라 **돌려받은 기록**에서 읽는다(지금은 칸이 이미 비워진 뒤에 읽어, 병에 담은 모유가 분유를 줄인다).
- ⚠️ 기록하기에서 재고가 **기본 단위만** 빠지는 것은 지금 그대로 둔다 — 먹인 양만큼 빼는 일은 점검표 170 이고, 가루 분유를 몇 g 뺄지는 PO 결정 13 이 먼저다(양을 넘기면 g 짜리 용품에서 150g 씩 빠진다).
- 견주는 시각은 「지금」이 아니라 **저장될 시작 시각**(도는 타이머면 켠 때). 저장할 수 없는 값이면 묻지 않고 까닭부터.
- 물음의 말은 그대로: 「중복 기록」 「비슷한 시간에 같은 기록이 있습니다. 저장할까요?」 「저장」 「취소」. 「취소」면 칸 · 타이머 그대로.

- [x] 시험 `testDuplicate_keepsDraft`: 분유 120 저장 → 바로 130 저장 → `.needsConfirm`, `amount == "130"`, 저장 1건 → `confirmedDuplicate: true` → `.saved`, 양 130, 저장 2건, 칸 빈칸
- [x] 시험 `testDuplicate_cancelKeepsTimer`: 도는 잠 타이머 + 1분 안의 잠 → `.needsConfirm` 이고 타이머가 계속 돈다
- [x] 시험 `testSaveOutcome_blockedKeepsInput`: 분유 600 → `.blocked`, 까닭 있음, `amount == "600"`
- [x] 시험 `testSaveFlow_duplicateQuestion`: `askDuplicate()` → 물음 켜짐 · 저장 중 아님 · 다시 `begin()` 가능
- [x] 빨강 → 구현 → 초록 → 전부

### Task 3: 배지를 기다리지 않는다 (87 · 210)

**Files:** Modify `ActivityViewModel.swift`(배지 판정기 주입) · `+Save.swift` · `GrowthViewModel.swift` · `RoutineViewModel.swift` · `GrowthView.swift` · `GrowthView+Records.swift` / Test `BabyCareTests+RecordForm.swift` · Modify `MockBadgeFirestore.swift`(끝나지 않는 쓰기)

**Interfaces — Produces:** `@MainActor struct BadgeAwarder { var makeEvaluator; var celebrate; func award(_ event:, userId:, then:) }`(`ViewModels/Helpers/BadgeAwarder.swift` — 기다리지 않고 바로 돌아온다. 만들 때 서버에 붙지 않게 판정기는 쓸 때 만든다) · 세 뷰모델의 `init(firestoreService:, badges: BadgeAwarder = BadgeAwarder())` · `GrowthViewModel.isSaving` · narrow protocol `GrowthFirestoreProviding` · `RoutineFirestoreProviding` + Mock.

- [x] 시험 `testSave_finishesWhileBadgeWriteHangs`: 배지 쓰기가 끝나지 않는 대역 → 저장이 1초 안에 끝나고 오늘 기록 1개
- [x] 시험 `testGrowthSave_finishesWhileBadgeWriteHangs`: 같은 대역 → 1초 안, 목록 1줄 · 연달아 두 번 → 1건
- [x] 시험 `testRoutineReset_finishesWhileBadgeWriteHangs`: 하루가 바뀐 루틴 → 1초 안
- [x] 빨강 → 구현(떼어 낸 `Task` 에서 판정 → 축하 → 앱 평가 신호) → 초록 → 전부

### Task 4: 빠른 단추를 두 번 눌러도 하나 (151)

**Files:** Create `BabyCare/Models/QuickSaveRule.swift` · Modify `+Save.swift`(`quickSave`) · `DashboardView.swift` · `DashboardView+Actions.swift` · `DashboardView+Shortcuts.swift`(칸) · `UnifiedRecordSheet.swift`(`onSaved` 에 기록) · Create `BabyCare/ViewModels/Helpers/SavedFeedback.swift`

**Interfaces — Produces:** `enum QuickSaveRule { enum Answer { case save, ignore, ask } ; static func answer(type:babyId:records:now:) -> Answer }`(같은 종류 · 같은 아기, 1초 안 = 무시, 60초 안 = 묻기) · `quickSave(...) async -> Activity?` · `@MainActor @Observable final class SavedFeedback { private(set) var saved: Activity?; func show(_:for: Duration = .seconds(3)); func hide() }`.

- [x] 시험 `testQuickSaveRule`: 0.3초 → 무시 · 30초 → 묻기 · 61초 → 저장 · 다른 아기 · 다른 종류 → 저장
- [x] 시험 `testUndo_targetsOwnRecord`: 소변 → 대변 저장 → `saved` 는 대변 · 소변의 시간이 지나도 대변 안내가 남음
- [x] 빨강 → 구현(물음 「한 번 더 적을까요?」 · 「한 번 더」「취소」) → 초록 → 전부

### Task 5: 고른 날이 창을 닫을 때까지 간다 (165 · 177)

**Files:** Modify `ActivityViewModel.swift` · `+Save.swift` · `RecordingView.swift` · `TimeAdjustmentSection.swift` · 폼 4개(`TimerView` 는 오늘만) · `CalendarView.swift` · `CalendarView+Actions.swift` · `CalendarView+Detail.swift` · `ActivityEditSheet.swift` / Test `BabyCareTests+RecordForm.swift`

**Interfaces — Produces:** `struct RecordForm`(`day` · `baseTime` · `startTime` · `endTime` · `isTimeAdjusted` · `knownRecords` · `resetTimes(now:)` · `defaultEnd(now:)` · `endRange(from:now:)`) — 뷰모델은 `form` 한 벌을 들고 `manualStartTime` 등은 이 값으로 잇는다 · `recordingDay: Date?`(오늘이면 nil) · `resetForm(day:knownRecords:)`(창을 열고 닫을 때 — 전부 비움) · `clearInputs()`(탭을 옮기거나 한 건 저장한 뒤 — 날은 그대로) · `refreshBaseTime()` · `recordingDayText: String?`(「12월 18일에 적는 중」) · `DayPolicy.isFuture(_:now:)` · `DayPolicy.morning(of:)`.

- 지난 날 창에는 타이머를 두지 않는다(타이머는 지금을 잰다). 도는 타이머는 건드리지 않는다.
- 앞날이면 추가 단추와 빈 화면의 「기록 추가」가 「할 일」「병원 예약」만 준다.
- 끝 시각 고르기의 범위 끝 = `max(지금, 시작)`(`TimeAdjustmentSection` · `ActivityEditSheet` 두 곳 — 앞날로 적힌 기록을 열면 앱이 꺼지던 자리).

- [x] 시험 `testRecordingDay_survivesTabChange`: 12/18 로 열기 → `clearInputs()` → 기저귀 저장 → 12/18 정오 · 이어서 수면 22:00~22:40 저장 → 12/18 · 새로 열고 아무것도 안 넣음 → `isTimeAdjusted == false`
- [x] 시험 `testRecordingDay_leavesRunningTimerAlone`: 오늘 도는 모유 타이머 + 12/18 창에서 모유 저장 → 12/18 정오 기록, 타이머 그대로
- [x] 시험 `testRecordingDay_overnightSleep`: 12/18 22:00~12/19 06:00 → 저장 · 18일 몫 2시간, 19일 몫 6시간
- [x] 시험 `testEndRange_neverInverted`: 시작이 내일인 기록 → 범위 끝 ≥ 시작
- [x] 빨강 → 구현 → 초록 → 전부
- [x] 읽다 찾음: 지난 날 기록이 저장하자마자 홈 「오늘의 기록」에 끼던 것 — 오늘에 걸친 것만 오늘 목록, 지난 7일에 시작한 것은 지난 7일 목록(`insertIntoLists`). 중복 질문은 그날 기록(`knownRecords`)까지 본다.

### Task 6: 잠은 잠든 시각과 깬 시각을 같이 받는다 (168)

**Files:** Modify `TimerOwnership.swift`(`TimerRules.formEnd`) · `ActivityViewModel.swift` · `+Save.swift` · `TimeAdjustmentSection.swift` · `RecordingComponents.swift`(`SaveBar.title`) · `SleepRecordView.swift` · `UnifiedRecordSheet.swift` · `TimerView.swift` · `InsightService+Cards.swift`

**Interfaces — Produces:** `ActivityViewModel.formEndTime(for:babyId:) -> Date?`(타이머 없는 잠 = `manualEndTime ?? max(시작, baseTime)` · 그 밖 = `manualEndTime`) · `needsWakeTime(babyId:) -> Bool` · `Activity.isOngoingSleep(at:)`(끝이 없고 24시간이 안 지남 · 마지막 잠만 본다).

- 타이머가 돌면 지금 그대로. 안 돌면 「잠든 시각」「깬 시각」 두 줄, 60초 미만이면 저장 막대가 「깬 시각을 넣어 주세요」(누르면 시각 칸이 펼쳐진다). 타이머 단추는 「지금 재우기 시작」.

- [x] 시험 `testSleepForm_needsWakeTime`: 타이머 없이 바로 → `needsWakeTime`, 저장 → `.blocked` · 21:00~22:30 → 90분, 오늘 수면 90분 · 보이는 깬 시각 == 저장된 깬 시각
- [x] 시험 `testOldOpenSleep_isNotSleeping`: 끝 없는 25시간 전 잠 → 자는 중 아님 · 2시간 전 → 자는 중
- [x] 빨강 → 구현 → 초록 → 전부
- [x] 시험이 찾음: 앱을 다시 켜 되살린 타이머의 시작이 입력 칸에도 적혀, 쌍둥이의 다른 아기 창이 그 시각을 제 잠으로 저장할 수 있었다 — 입력 칸에는 적지 않는다(보이는 시작은 `formStartTime` 이 타이머에서 읽는다).
- [x] 지난 날 창은 깬 시각을 지어내지 않는다(잠든 시각과 같게 두고 넣어 달라고 한다).

### Task 7: 넣은 것이 있으면 묻고 닫는다 (167)

**Files:** Create `BabyCare/Models/RecordFormInput.swift` · `BabyCare/ViewModels/ActivityViewModel+Form.swift` · Modify `RecordForm.swift` · `ActivityViewModel.swift` · `+Save.swift` · `RecordingView.swift` · `UnifiedRecordSheet.swift` · 폼 4개 · `TimerView.swift` · `TimeAdjustmentSection.swift` · `RecordingComponents.swift`

**Interfaces — Produces:** `struct RecordFormInput: Equatable`(입력 칸 16개 한 벌 — 뷰모델의 칸 이름은 이 값으로 잇는 계산 속성) · `RecordForm`(탭 하나 = 날 + 시각 + 넣은 것): `prefill(_:)`(저절로 채운 값 — 넣은 것으로 안 센다 · 이미 넣은 것이 있으면 안 건드림) · `isTouched` · `keepMeasured(_:from:to:)`(「정지」) · `show(_ type:)`(그 기록 칸이 열렸다 — 잰 시간은 제 기록 칸에서만) · `measuredDuration(for:)` · `ActivityViewModel.moveTab(from:to:)` · `otherTabs` · `hasUnsavedInput` · `unsavedInputText` · `prefillFeeding(_:babyId:content:)` · `View.unsavedInputGuard(isAsking:close:)`.

- `hasUnsavedInput` = 지금 탭의 칸이 처음(저절로 채운 값 포함)과 다름, 시각을 고침, 저장 안 한 잰 시간, 또는 **다른 탭에 넣던 것**이 있음. 두 창의 「닫기」와 쓸어내리기가 같은 값을 쓴다.
- 계획보다 넓힌 것: 탭을 옮기면 넣던 것을 비우던 것을 **탭마다 남긴다**. 수유에 100ml 을 넣고 기저귀 탭에 다녀오면 말없이 지난 양(120)으로 바뀌어 있었다 — 닫을 때 묻기만 해서는 이것을 못 막는다. 다른 탭에 넣던 것이 있으면 닫을 때 어느 탭인지 말한다.
- 새 눈 검토 뒤 한 번 더 넓힌 것(2026-12-21): 한 탭 안에서도 **종류마다 남긴다**(값 · 메모 · 시각 한 벌). 체온 38.5 를 넣고 투약을 저장하면 체온이 말없이 지워지고 닫을 때도 묻지 않았다. 사람이 넣는 길은 `RecordForm.enter` 하나 · 시각이나 메모만 넣었으면 다음에 고른 종류로 따라간다 · 같은 칸을 쓰는 종류(분유와 유축 · 이유식과 간식)끼리는 값도 따라간다.
- 앱을 눌러 보고 더 막은 것(2026-12-21): 기록 창이 **다른 창에 밀려 닫히는** 길 둘. ① 뒤 화면의 알림 창(투약을 처음 저장할 때의 「다음 투약 알림」 · 늦게 온 실패 알림) — 창이 떠 있는 동안 기다린다(`failureAlert` · `medicationQuestion`). ② 위젯의 기록 단추 — 쓰던 기록이나 일기가 있으면 새 창으로 바꾸지 않는다(`AppState.isTypingInWindow`). 시험 `RecordingWindowTests` 6(화면 부품을 실제로 띄워 잰다). 병원 · 알레르기 · 접종 · 성장 · 구매 · 루틴 · 기록 고치는 창은 쓸어 닫을 때부터 묻지 않는다 — 점검표 255(업데이트 14)에 넣었다.
- 쓸어내리기: 넣은 것이 있으면 창이 닫히지 않고 튕겨 돌아온다(묻는 것은 「닫기」). 쓸어내릴 때 바로 묻게 하려면 UIKit 다리가 필요한데 이 맥에서는 확인할 수 없어 넣지 않았다.

- [x] 시험 `testHasUnsavedInput_*`: 아무것도 안 넣음 → 아니오 · 16칸과 시각 하나하나 → 예 · 저절로 채운 값만 → 아니오 · 지난 날로 열기만 → 아니오 · 타이머가 든 방향 → 아니오
- [x] 시험 `testMovingTabs_keepsWhatWasTyped` · `testUnsavedInputText_namesEveryTab`
- [x] 시험 `testMeasuredTime_survivesTabChange`: 잠 「정지」 → 기저귀 저장 → 잠 칸으로 → 잰 시작 · 끝 그대로, 저장 → 그 시각
- [x] 시험 `testMeasuredTime_staysWithItsRecord`: 모유 「정지」 → 분유 칸 → 분유에는 지금, 모유 칸으로 → 잰 시간
- [x] 시험 `testMeasuredTime_endsWithTheWindow` · `_resetDropsIt` · `testTypedTime_staysWhenTheKindChanges`
- [x] 시험 `testStopTimer_afterEditingTheStart_keepsBothEnds`(찾은 것: 재는 중 시작을 고치고 「정지」하면 끝이 안 적혔다)
- [x] 빨강 → 구현 → 초록 → 전부

### Task 8: 기록 지우기 — 묻고, 안 되면 되돌린다 (126 · 127 · 189)

**Files:** Create `BabyCare/Utils/DeleteQuestion.swift` · `BabyCare/Views/Components/DeletePrompts.swift` · Modify `ViewModelHelpers.swift` · `+Save.swift` · `CalendarViewModel.swift` · `ActivityFirestoreProviding.swift` · `FirestoreService+Activity.swift` · `+ConfirmedWrite.swift` · `CalendarView*.swift` · `DashboardView*.swift` / Test Create `BabyCareTests/BabyCareTests+DeleteAndUndo.swift`

**Interfaces — Produces:** `DeleteQuestion.record(_ activity:) -> String`(「오후 3:20 분유 120ml를 지울까요?」 조사는 `KoreanParticle`) · `ListUndo(&items, id:, to:)` · `putBack(in:)`(하나만 제자리로) · `serverRejection(of:) async -> Error?`(`.timedOut` = 거부 아님) · `Error.rejectionReason` · `@discardableResult updateActivity/deleteActivity(...) async -> String?`(안 된 까닭 · nil = 됐다) · `CalendarViewModel.change(_:to:save:)` · `ActivityFirestoreProviding.updateActivity(_:userId:)`(서버 확인 쓰기 · 새 기록 저장은 지금처럼 기다리지 않는다) · `View.deleteQuestion(_:text:onDelete:)` · `View.failureAlert(_:)`.

- 들고 있는 목록 넷(오늘 · 지난 7일 · 48시간 체온 · 유축 재고)에서 같이 빼고 되돌린다 — Task 5 부터 지난 날 기록이 저장하자마자 지난 7일 목록에 들어간다(안 빼면 「마지막 기저귀」와 중복 질문이 지운 기록을 본다).
- 까닭은 `errorMessage` 에 두지 않고 돌려준다 — 두면 나중에 연 기록 창에서 뜬다(189 의 뿌리). 홈도 같은 길이라 홈에서도 바로 보인다.
- 지우기와 고치기는 서버 거부만 실패로 본다(`.timedOut` = 됨). 위젯의 나이를 빈칸으로, 이름을 「아기」로 바꾸던 것도 함께 고친다.
- 찾은 것: `optimisticReplace` 가 옛 자리 번호로 되돌려, 기다리는 사이 기록이 들어오면 같은 기록이 둘로 보였다 → `ListUndo`.

- [x] 시험 `testDelete_rejected_putsOnlyThatRecordBack` · `_slowAnswer_isDone` · `_leavesEveryList` · `_keepsTheNameAndAgeOnTheWidget` · `_rejectedAfterChoosingAnotherBaby_staysOut`
- [x] 시험 `testUpdate_rejected_putsTheOriginalBack` · `_slowAnswer_isDone`
- [x] 시험 `testCalendar_rejected_comesBackOnlyToItsDay` · `_accepted_staysChanged` · `_editedToAnotherDay_leavesThisDay`
- [x] 시험 `testDeleteQuestion_saysWhichRecord`
- [x] 빨강 → 구현 → 초록 → 전부

### Task 9: 병원 기록 지우기와 알림 (205)

**Files:** Create `NotificationService+Hospital.swift`(병원 알림 넷을 옮김) · `BabyCareTests/MockHealthFirestore.swift` · Modify `HealthViewModel.swift` · `FirestoreService+Health.swift` · `HospitalVisitListView.swift` · `HospitalVisitFormSheet.swift` · `HospitalVisitFormFields.swift` / Test `BabyCareTests+DeleteAndUndo.swift`

**Interfaces — Produces:** `HealthFirestoreProviding`(`FirestoreService+Health.swift` 위 — 접종 · 발달 · 병원) · `HospitalReminderScheduling.scheduleHospitalReminders(for:babyName:)` · `cancelHospitalReminders(visitId:)`(두 id 를 함께) · `HealthViewModel.init(firestoreService:reminders:allergies:activities:)` · `DeleteQuestion.hospitalVisit(_:)`.

- 저장 화면이 따로 걸던 다음 방문 알림(`hospital_`)도 저장하는 자리에서 건다 — 지우기가 안 돼 되돌릴 때 똑같이 다시 걸 수 있게. 거는 조건 · 글 · 이름은 그대로(하나로 모으기는 81번).

- [x] 시험 `testSave_setsItsReminders` · `testDelete_dropsTheRemindersRightAway`(서버 답 전) · `_rejected_bringsBackVisitAndReminders` · `_slowAnswer_isDone` · `testDeleteQuestion_saysWhichVisit`
- [x] 빨강 → 구현 → 초록 → 전부(Task 10 과 함께)

### Task 10: 일기 · 알레르기 · 루틴 · 할 일 · 용품 지우기 (218 · 236 · 233)

**Files:** Modify `DiaryView.swift` · `AllergyListView.swift` · `RoutineView.swift` · `TodoView.swift` · `ProductListView.swift` · `ProductDetailView.swift` · 그 뷰모델 다섯 · `FirestoreService+Allergy/Diary/Todo/Routine/Product.swift` · `ViewModelHelpers.swift` · `DeletePrompts.swift` · `DeleteQuestion.swift` / Create `MockAllergyFirestore.swift` · `MockTodoFirestore.swift` · `MockDiaryFirestore.swift`

**Interfaces — Produces:** `OptimisticReplaceable.optimisticDelete(_ id:in:delete:) async -> Error?` · `View.swipeToDelete(_:)`(끝까지 밀어도 묻기만) · `AllergyFirestoreProviding` · `TodoFirestoreProviding` · `DiaryFirestoreProviding` · `HealthViewModel.deleteAllergyRecord(...)` · `DiaryViewModel.deleteEntry(_:userId:)` · `RoutineViewModel.deleteRoutine` · `ProductViewModel.deleteProduct` · `TodoViewModel.deleteTodos(_:userId:)` — 모두 `async -> String?`(안 된 까닭 · nil = 지워졌다) · `DeleteQuestion.diary/allergy/routine/completedTodos/product`.

- 루틴: 2일 이상이면 「5일 연속 기록도 함께 사라집니다」. 할 일: 물을 때의 목록만 지운다. 용품: 번호가 아니라 고른 용품 · 용품 상세도 같은 말로 묻는다.
- 용품 화면의 바깥 `NavigationStack` 을 벗긴다(5월에 앱이 꺼졌던 구조).
- **224 를 함께 고침:** 알레르기 화면의 목록 복사본(`records`)을 없애고 `healthVM.allergyRecords` 하나만 본다 — 안 지워진 줄을 되돌리는 자리가 하나가 되고, 저장한 알레르기가 「식품 안전」에 바로 보인다.
- 할 일 한 줄 밀기는 묻지 않는다(236 은 「모두 삭제」만).

- [x] 시험 `testDeleteAllergy_rejected_restoresRow` · `testSaveAllergy_updatesFoodSafety` · `testDeleteDiary_rejected_restoresRow` · `testDeleteRoutine_rejected_restoresRow` · `testDeleteTodos_onlyTheAskedOnes` · `testDeleteQuestion_lists`
- [x] 시험 `test_pushedScreensHaveNoNavigationStackAtRoot`: 밀어 여는 화면 가운데 뿌리가 `NavigationStack` 인 것 0건(일부러 되돌려 빨강을 봤다)
- [x] 빨강 → 구현 → 초록 → 전부

### Task 11: 「+」는 늘 빈 일기 (214)

**Files:** Modify `DiaryView.swift` · `DiaryViewModel.swift` / Test `BabyCareTests+DeleteAndUndo.swift`

**Interfaces — Produces:** `DiaryViewModel.startNewEntry()` · `hasUnsavedChanges: Bool`.

- [x] 시험 `testDiary_newEntryAfterReading_isBlank` · `testDiary_hasUnsavedChanges`(열기만 → 아니오 · 글 · 기분 · 날짜 · 사진 더하기 · 넣어 둔 사진 빼기 → 예)
- [x] 빨강 → 구현 → 초록 → 전부

### Task 12: 아기가 섞이지 않는다 (71 · 72 · 152)

**Files:** Modify `Baby.swift` · `ActivityViewModel.swift` · `+Save.swift` · `+Reminders.swift` · `HealthViewModel.swift` · `FirestoreService+Health.swift` · `InsightService.swift` · `WidgetDataStore.swift` · `GrowthViewModel.swift` · `ContentView.swift` · `HealthView.swift` · `TemperatureSection.swift` · `DashboardView+Actions/Header/Shortcuts.swift` · `HealthStyleFavoriteCard.swift` · `RecordingView.swift` · 개월 수를 저마다 세던 10곳 / Test Create `BabyCareTests+BabySwitch.swift` · `MockHealthFirestore.swift`

**Interfaces — Produces:**
- `Baby.ageInMonths(at: Date = Date()) -> Int` — 개월 수는 여기서만 센다(0 아래로 자르기는 부르는 쪽 · 여행 둘과 투약 안전은 자기 규칙이 있어 그대로).
- `ActivityViewModel.shownBaby: Baby?` · `hasLoadedRecords` · `isWaitingForRecords` · `loadTodayActivities(userId:baby:) -> Task<Void, Never>`(다른 아기면 답을 기다리지 않고 비운다 · 같은 아기를 받는 중이면 그 일에 붙는다 · 늦게 온 답은 버린다) · `syncWidgetData()`(받은 뒤에만, 이름과 숫자를 한 벌로). `babyAgeInMonths` 는 `shownBaby` 에서 나온다(밖에서 넣지 않는다).
- `HealthViewModel.show(_:)` · `generateScheduleIfNeeded` 는 그 아기의 목록을 받아 본 뒤에만 만든다(모르고 만들면 접종 일정이 두 벌). 망이 없어 빈 답이 온 것은 「모른다」(nil)로 가른다 · 세 목록은 답이 오는 대로 넣는다.
- `WidgetDataStore.Keys.babyId` · `growthPercentile(of:)`(아기마다 따로 · 옛 값은 다른 아기로 처음 바뀔 때 버린다) · `InsightService.reset()` · `ContentView.followSelectedBaby()`(어느 화면에서 바꿨든 한 번에 따라간다).

- [x] 시험 `BabySwitchTests` 12 · `HealthBabySwitchTests` 3
- [x] 빨강 → 구현 → 초록 → 전부(1429 · 건너뜀 12 · 실패 0)

### Task 13: 초대받은 가족의 캘린더 점 (178)

**Files:** Modify `CalendarViewModel.swift` · `CalendarView.swift` · `CalendarView+Actions.swift` · `ContentView.swift` · `firestore-tests/rules.test.mjs` / Test Create `BabyCareTests+Calendar.swift`(대역은 있는 `MockActivity/Health/TodoFirestore` 를 쓴다 — 새 protocol 없음)

**Interfaces — Produces:** `CalendarViewModel.init(activities:health:todos:)` · `loadWeekActivities(userId:babyId:currentUserId:)`(네 물음을 따로 기다린다 · 할 일은 로그인한 사람의 자리) · `show(babyId:)` · `shownBabyId` · `static func weekDots(activities:visits:vaccinations:todos:from:to:)`.

- 늦게 온 답(앞 아기 · 앞 날 · 앞 주)은 버린다. 비워 둔 하루는 「기록 없음」이 아니라 불러오는 중이다.
- 캘린더에서 적거나 고치거나 지우면 그 주의 점도 다시 찍는다.
- 아무도 안 부르던 달 단위 불러오기(`loadMonthActivities` — 같은 결함의 사본)는 지웠다. 193번(맞은 날 · 다음 방문 날의 점)은 `weekDots` 에 두 줄을 더하면 된다.

- [x] 시험 `testWeekDots_todosUseLoginUser` · `testWeekDots_oneFailureKeepsTheOthers`(넷을 하나씩) · `testCalendar_anotherBaby_clearsAtOnce` · `testCalendar_lateAnswerOfTheOtherBaby_isDropped` · `testDay_lateAnswerOfAnotherDay_isDropped` · `testWeek_lateAnswerOfAnotherWeek_isDropped` · 규칙 시험 8a
- [x] 빨강 → 구현 → 초록 → 전부(1435 · 건너뜀 12 · 실패 0)

### Task 14: 로그아웃하면 남는 것이 없다 (73)

**Files:** Create `BabyCare/App/UserScoped.swift` · Modify `AppState.swift` · AppState 에 있는 18개(뷰모델 16 · `InsightService` · `BadgePresenter`) · `HospitalVisitComponents.swift` · `HospitalVisitListView.swift`(다시 만들기는 `clearReport()`) / Test Modify `BabyCareTests+AccountReset.swift` · `+BabySwitch.swift` · `+Calendar.swift`

**Interfaces — Produces:**
- `@MainActor protocol UserScoped: AnyObject { func reset() }` — 새 칸을 더하면 같은 파일의 `reset()` 에도 더한다.
- `AppState.userScoped: [any UserScoped]` — 빠뜨리면 `testEveryViewModelIsUserScoped` 가 빨강. 목록을 저절로 훑게(Mirror) 하지 않은 까닭: 출시 빌드에서 반사 정보가 빠지면 조용히 아무것도 안 비운다.
- 늦게 온 답: 건강 · 캘린더는 보고 있는 아기가 없으면 버린다. `loadRecentSolidFoods` · `loadAllergyRecords` 도 먼저 `show(babyId:)`.

- [x] 시험 `testEveryViewModelIsUserScoped` · `testSignOut_leavesNothing`(18곳에 「앞사람」을 채우고 로그아웃 → **값**으로 찾아 0곳) · 늦게 온 답 셋(`testSignOut_lateAnswer_isDropped` · `testSignOut_lateAnswers_areDropped` · `testSignOut_forgetsEverything`) · `testSignOut_goesBackToToday`
- [x] 빨강 → 구현 → 초록 → 전부
- 걸려 있던 알림(78)과 위젯(140)은 뒤 업데이트의 줄이라 건드리지 않았다.

### Task 15: 사진 · 망 때문에 아기 등록이 막히지 않는다 (143)

**Files:** Modify `BabyViewModel.swift` · `FirestoreService+Baby.swift` · `FirestoreService+ConfirmedWrite.swift` · `AddBabyView.swift` / Test Create `MockBabyFirestore.swift` · Modify `BabyCareTests+BabyCRUD.swift`

**Interfaces — Produces:**
- `BabyFirestoreProviding`(아기 뷰모델이 쓰는 여덟 가지) + Mock · `createBaby(_:userId:)`(아기와 주인 숫자를 한 묶음으로, 서버 답까지) · `updateBabyPhoto(_:babyId:userId:)`(사진 주소 한 칸만).
- `FirestoreService.awaitServerConfirmation(timeout:_:)` — 「답을 기다리고 거부를 던지고 시간이 넘으면 `.timedOut`」 한 곳. `*Confirmed` 쓰기가 모두 이것을 쓴다.
- `addBaby` = 아기 먼저, 사진은 뒤에(`attachPhoto`). 시간 초과 = 「연결되면 저장됩니다」 · 거부 = 까닭을 말하고 칸은 그대로 · 사진 실패 = 「사진은 아기 정보에서 다시 넣어 주세요」.
- 저장하는 동안 「취소」와 쓸어내리기를 막는다 — 이미 보낸 아기는 닫아도 등록된다.

- [x] 시험 `testAddBaby_ownerIsMe` · `_photoGoesUpAfterwards` · `_photoFailureKeepsBaby` · `_photoAddressTimedOutCountsAsSaved` · `_photoAddressRejected_isNotShown` · `_timedOutCountsAsSaved` · `_rejectedShowsReason` · `_keepsThePhotoPickedWhenSaving`
- [x] 빨강 → 구현 → 초록 → 전부
- 사진 저장 공간(Storage)과 결제가 꺼져 있는 동안은 아기만 등록되고 사진은 실패한다 — 켜는 것은 PO 결정.

### Task 16: 끝 확인

- [x] 전부 · `swiftlint` · `scripts/arch_test.sh` · `make symbols-check` · `make data-layout-check` · `make design-verify` — 단위 1,530(건너뜀 21) · 에뮬레이터 19 · 규칙 29 · 실패 0 · 새 경고 0 · 아이폰용 출시 빌드 성공(2026-12-21 이 맥, 서명 없음)
- [x] 바뀐 화면을 맥에서 띄워 눌러 본다(여기서 기록 창이 밀려 닫히는 길 둘이 더 나와 고쳤다): 기록 창(오늘 · 지난 날 · 앞날) · 잠 · 중복 · 빠른 단추 · 지우기 물음 7곳 · 아기 바꾸기 · 아기 등록
- [x] 새 눈 검토(이 대화를 모르는 검토자에게 바뀐 코드만) → 나온 것을 고치고 다시 전부
  - 네 번째 검토는 멈추고(PO 2026-12-21 「지금 온갖 검사하면서 토큰 낭비하는 건 아닌지?」) 그때까지 찾은 것만 받았다. 고친 것 둘 = 이유식의 양 · 반응이 간식으로 넘어가 사라짐, 투약 알림 물음이 용품 고르기 창과 겹침. 바뀐 시험 클래스 둘만 다시 돌렸다(70 · 실패 0) — 전부는 PR 의 CI 가 돌린다. 용품 고르기와 겹치는 경우는 앱에서 눌러 보지 않았다. 남긴 것 = 점검표 9(유축에 다른 종류의 지난 양) · 255(입력 창 뒤의 알림). 기저귀는 한 번 간 것이라 세 종류가 한 벌인 것이 맞다.
- [x] 점검표 · 계획 페이지의 23줄을 개발 완료로(남은 것 = 커밋 · 합치기 요청 · 앱스토어, 모두 PO 「네」 뒤)
