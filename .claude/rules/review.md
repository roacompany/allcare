---
globs: "**/*.swift"
---

# Code Review Process

## 주요 변경 시 리뷰 프로세스

1. **구현 완료 후**: `make verify` 통과 확인
2. **리뷰 요청**: `/review` 또는 `hoyeon:code-reviewer` (다중 모델 교차 검증)
3. **UI 변경 시**: 3-Agent QA (Visual/UX + Code Quality + Mobile Responsive)

## 교차 검증 도구

- `/review` — PR diff 기반 구조적 리뷰
- `hoyeon:code-reviewer` — Gemini + Codex + Claude 교차 리뷰, SHIP/NEEDS_FIXES 판정
- `/tribunal` — Risk/Value/Feasibility 3관점 리뷰
- `/qa` — 브라우저 기반 시각 검증 (웹 컴포넌트 해당 시)

## 리뷰 필수 대상

- Firestore 스키마/컬렉션 변경
- 인증/가족공유 로직 변경
- AI 가드레일 관련 코드
- 새 서비스 클래스 추가
- 도는 상태(타이머·진행 중 기록)를 끝내거나 넘기는 코드 — **끝에 새 눈 검토 1회**(쓴 세션이 아닌 새 맥락). 🩸 2026-11-16 타이머: 새 눈 검토 11건 중 가장 큰 것(망이 끊기면 「저장하고 시작」이 몇 시간 늦음)은 쓴 세션의 검토가 못 봤다.

## Verify/Review 방법론

- **git diff가 ground truth**: Verify agent는 반드시 `git diff HEAD -- <file>` 로 실제 변경 확인. Read tool은 세션 중 stale cache 반환 가능 — Read 결과와 git diff가 다르면 git diff 채택. pregnancy-mode-v2 P1-3에서 verify worker Read tool이 stale 내용 반환해 false FAILED 보고함.
- **`FeatureFlags.pregnancyModeEnabled=false` 면 PregnancyFlowTests 8개는 SKIP 이 정상 — FAIL 이면 회귀**: `skipUnlessPregnancyUIEnabled()`(`XCTSkipUnless`)로 게이팅돼 있다. 기준선 = 18개 중 통과 10 · 건너뜀 8 · 실패 0(2026-09-27, 시뮬레이터를 끈 상태에서 시작). 이전엔 이 8개가 FAIL 로 방치돼 `make ui-test` 가 영구 빨강이었다.
- **그 밖에 pre-existing 실패가 있는 스위트는 branch baseline과 diff**: main 동일 branch에서 같은 failure pattern인지 확인한 뒤 회귀 여부를 판단.
- **3-Agent QA 실행 순서**: single-host machine에서 시뮬레이터 경합 방지 — Code Quality (no sim) → Mobile Responsive (static) → Visual/UX (sim). 병렬 launch 시 `signal kill` 발생하면 serial 재실행.
- **새 시험은 한 번 일부러 빨갛게 본다** — 고친 코드를 되돌리거나 한 줄씩 고장 내서(돌연변이) 그 시험이 빨개지는지 확인한다. 통과만 본 시험은 늘 참일 수 있다. 「안 남았나」는 **키 이름이 아니라 값**으로 잰다(그 uid·아기 id 가 저장소 어디에도 없나) — 이름(접두)으로 재면 다른 이름으로 남은 값을 놓친다. 🩸 2026-11-16 타이머 시험: 일부러 고장 낸 10곳으로 늘 참인 시험 2개를 찾았다.
