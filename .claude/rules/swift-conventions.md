---
globs: "**/*.swift"
---

# Swift Conventions

- Swift 6.0, iOS 17+, 100% SF Symbols
- **SF Symbol 이름은 지원 판(iOS 17)에 있는 것만** — 없는 이름·나중 판 이름은 오류 없이 빈칸으로 그려진다(🩸 2026-11-14 후기 이유식 `bowl.fill` · iOS 18 이름 6곳). 새 이름은 같은 그림의 옛 이름(별칭)이 있으면 그것을, 없으면 `SFSymbolFallback.prefer("새", else: "옛")`. 검사 = `make symbols-check`.
- 모델: `Identifiable, Codable, Hashable` 채택, 신규 필드 optional

## Forward-compat: `Activity.ActivityType.unknown` 센티넬 (2026-06-09)

- **`"unknown"` rawValue는 영구 예약** — 실제 ActivityType에 절대 재사용 금지. 미지의(신버전이 추가한) type rawValue를 디코드하는 read-only 센티넬 (`init(from:)` 폴백). `FeedingContent`/`outcomeType` rawValue 영구계약과 동일 성격.
- `.unknown` 은 **영속 불가** — `encode(to:)`가 throw (데이터 손실 봉쇄). 새 쓰기 경로 추가 시 `.unknown` 가드 불필요(encode가 구조적으로 차단)하나, 저장 진입점은 early-guard로 팬텀에딧 방지.
- **`.unknown.category == .unknown`** (중립 버킷) → `category == .feeding/.diaper/...` 양수 필터는 자동 배제. **위험: 활동을 type/category 필터 없이 전수 순회(`for x in activities`)하거나 음수 필터(`!= .pumping`)하는 집계/내보내기는 `.unknown`을 포함시킨다.** `.unknown`은 amount/temperature/note 등 형제 필드를 보존하므로(커스텀 Codable은 `type`만 관할) 의료 수치가 샌다. 신규 전수-순회 사이트는 `filter { $0.type.category != .unknown }` 필수 (선례: `analyzeSummary`/`HospitalChecklistService.symptomItems`/`ExportService`). 타임라인 렌더만 `.unknown`을 보여준다.
- raw String → enum 재구성은 `ActivityType.known(rawValue:)` 사용 (`init?(rawValue:)`는 센티넬 부활 우회).
- 색상: `AppColors` enum (Asset Catalog 18개 Dynamic Color)
- 위젯 다크모드: `WidgetColors` adaptive enum
- 의학 데이터: 면책 문구 필수
- 테스트: BabyCareTests.swift 단일 파일에 append
- UIView는 단일 parent만 가능 — 여러 SwiftUI 컨텍스트에서 동일 UIView 인스턴스 공유 금지. UIViewRepresentable은 per-instance로 생성 (BannerAdManager per-instance 패턴 참조). 빌드 59 회귀 원인.
- **NavigationLink로 push되는 View는 body root에 NavigationStack 금지** — 중첩 NavigationStack 패턴은 iOS 17/18에서 toolbar items 결합 시 latent crash hotspot. PR #9에서 8개 view 일괄 해소 (StatsView/AIAdviceView/CryAnalysisView/DiaryView/GrowthView/SoundPlayerView/TodoView/DashboardPregnancyView). 사용자 "통계 누르면 종료" 회귀 root cause. 새 View 추가 시 push-only 면 NavigationStack 제거하고 부모(Dashboard/Settings/Health) 의 NavigationStack 사용. Tab root + push dual-use 시 push 측에서 wrap (DashboardView.swift:52 패턴).

## Swift 6 Strict Concurrency

- **동일 optional inout 프로퍼티 read+write 한 줄 금지** — exclusive access 위반. `p?.x = p?.x ?? y` 대신 `if p?.x == nil { p?.x = y }` 로 분리. pregnancy-mode-v2 P2-3에서 컴파일 에러 발생.
- **Protocol은 default parameter 값 선언 불가** — protocol extension으로 convenience overload 제공:
  ```swift
  protocol P { func f(x: Int) }
  extension P { func f() { f(x: 5) } }
  ```
- **@MainActor @Observable class의 상수는 `nonisolated static let`** — test context(non-MainActor)에서 MainActor 호핑 없이 접근 가능. 예: `nonisolated static let threshold: TimeInterval = 60`.
- **Switch exhaustive 강제**: AppContext 등 4-state enum switch에서 `default:` case 금지. 새 case 추가 시 컴파일러가 모든 call-site 알림 (빌드 58 silent skip 회귀 방지 패턴).
- **`[String: Any]` protocol 시그니처 금지**: Swift 6 Sendable 위반. Codable + Sendable struct 를 교환 통화로 사용, dict 직렬화는 구현체 내부 격리.
- **SwiftLint `statement_position`**: `do { try x() } catch { ... }` 한 줄 패턴 금지 — multi-line `do { ... } catch { ... }` 필수.

## Logging (AppLogger)

- **`print()` 사용 금지** — 모든 진단은 `AppLogger.<category>` 경유 (OSLog 기반 PII 마스킹, Console.app/Instruments 필터).
- **`Logger(subsystem:category:)` 직접 선언 금지** — `private static let logger = Logger(...)` / `static let log = Logger(...)` 패턴 금지. `AppLogger.<category>` 사용 (subsystem 단일 소스 보장). `import OSLog` 도 불필요 (AppLogger 경유 시). Round 7 (#16) baseline=0 — Service self-declared Logger 0건 유지.
- **15 카테고리** (`Utils/AppLogger.swift`): admin / analysis / analytics / auth / badge / calendar / catalog / firestore / highlight / liveActivity / ml / pregnancy / push / sound / todo. 신규 카테고리는 알파벳 정렬 유지.
- **non-fatal silent error**: `logSilent(_ message: String, error: Error? = nil, logger: Logger)` 사용. `try? await` / empty catch 의도적 흘리기 진단용.
  ```swift
  // ❌ print("fetch failed: \(error)")
  // ❌ try? await op()  // 어디서 실패했는지 알 수 없음
  // ✅
  do { try await op() }
  catch { logSilent("op 실패", error: error, logger: AppLogger.ml) }
  ```
- **사용자에게 errorMessage 노출하는 분기에 `logSilent` 중복 사용 금지** (이중 표시 방지).
- **`try? await` 의도적 skip 허용 예외 3종** (Round 7 잔존 15건 패턴): (1) `Task.sleep(nanoseconds:)` — CancellationError 만 발생, 흘려도 안전 (2) `FeatureFlagService.fetchAndActivate()` — safety.md A-18, 실패 시 defaults=false 강제 (3) AppLogger.swift 내 doc comment 예시 코드. 그 외 `try? await` 는 `logSilent` 패턴으로 변환.
- 향후 Crashlytics non-fatal 연동 시 `logSilent` 단일 후크 포인트.

## ViewModel Helper Protocol

`ViewModels/Helpers/ViewModelHelpers.swift` 의 2 protocol 활용:

- **`LoadingStateful`** — `isLoading: Bool` 가진 VM 채택. `await withLoading { ... }` 로 defer 누락 invariant 보장 (early-return / throw / cancellation 모두 안전). 직접 토글 금지.
- **`OptimisticReplaceable`** — 배열 1개 item 교체 + Firestore save + 실패 시 rollback 패턴. ReferenceWritableKeyPath 로 배열 binding:
  ```swift
  if let error = await optimisticReplace(
      in: \.items, original: old, with: updated,
      save: { try await self.firestoreService.saveX(updated) }
  ) {
      errorMessage = "...: \(error.localizedDescription)"
  }
  ```
- 두 protocol 직교 — 동시 채택 가능. 단일 item 교체만 지원 (in-place mutation / append-or-replace 패턴은 별도 helper 후속 예정).

## Swift Charts 색 표 — 표에 없는 값이 오면 앱이 꺼진다 (2026-10-25)

- **`chartForegroundStyleScale` 의 표(domain)를 손으로 적지 말 것.** 데이터에 표에 없는 값이 오면 Charts 가 `ConcreteScale+Discrete.swift:96` 에서 nil 을 강제로 풀다 앱을 끈다. 2.8.11 패턴 분석: 표가 수유·수면·기저귀·건강 넷이라 유축 기록이 있으면 종료.
- domain 은 **그 차트 데이터에 실제로 들어온 값**에서 만들고, 값 → 색은 default 없는 switch 한 곳에 둔다(선례: `PatternReport+Summary.swift` `donutColor`).
- **재현은 단위 테스트로 된다** — `ImageRenderer(content: 차트뷰).uiImage` 로 실제로 그리면 같은 자리에서 테스트 호스트가 죽는다. 에뮬레이터·시뮬레이터 화면 없이 RED 를 만든다(선례: `testPatternSummaryDonut_rendersEveryRecordableCategory`).

## 타이머 — 저장되거나, 사람이 버리기를 고를 때만 끝난다 (2026-11-16)

- 도는 타이머를 끝낼지는 `TimerRules`(`Models/TimerOwnership.swift`) 한 곳이 정한다. **화면(`Views/` · `App/`)은 `stopTimer` 를 직접 부르지 않는다** — 탭·칸·아기 바꾸기와 창 닫기는 타이머를 끄지 않는다. 막는 시험 = `test_screensNeverStopTheTimerBehindTheUsersBack`(예외는 「정지」 단추가 있는 `TimerView` 하나).
- 도는 타이머는 주인(데이터 경로 uid · 아기 id)과 모유 방향을 App Group 에 같이 둔다. 값을 더하면 키를 `siri_` 로 시작할 것 — 로그아웃 때 `SiriSharedStore.clearAll` 이 이 접두로 지운다.
- 「○○ 저장하고 ○○ 시작」은 새 타이머를 **바로** 켜고(`switchRunningTimer`) 돌던 것의 저장은 그 뒤에 따로 기다린다(`savePendingTimer`) — firestore-rules.md 「로컬 상태 전환을 저장 뒤에 두지 말 것」.
- 🩸 2026-11-16 점검: 띠 ■ · 다른 「시작」 · 탭 옮기기가 타이머를 저장 없이 끝내 부모의 잠·수유 기록이 말없이 사라졌다. 설계 = `docs/superpowers/specs/2026-11-16-timer-never-lost-design.md`.
