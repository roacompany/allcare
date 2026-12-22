import SwiftUI
import UIKit

// MARK: - TimerView
// Reusable circular timer component. Reads / writes ActivityViewModel state.
// 지난 날을 적는 창에는 나오지 않는다 — 타이머는 지금을 잰다(점검표 165).

struct TimerView: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM

    let type: Activity.ActivityType
    /// 원과 단추는 진분홍 한 색(디자인 개선 2판).
    private let accentColor = DS2.Color.accent

    // Local animation state
    @State private var isPulsing = false
    /// 다른 타이머가 도는 중에 「시작」을 눌렀다 — 돌던 것을 어떻게 할지 묻는 중.
    @State private var startPrompt: TimerStartPrompt?

    var body: some View {
        if activityVM.recordingDay == nil { timer }
    }

    /// 원 212(진분홍 13% 선 8) 안에 숫자 60/300, 아래 「시작」 연분홍 알약 132×50(시안 기록하기).
    private var timer: some View {
        VStack(spacing: 20) {
            // ── Circular ring display ──────────────────────────────────────
            ZStack {
                // Background track
                Circle()
                    .stroke(accentColor.opacity(0.13), lineWidth: 8)
                    .frame(width: 212, height: 212)

                // Animated ring (only while running)
                if isActiveTimer {
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [accentColor.opacity(0.2), accentColor],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .frame(width: 212, height: 212)
                        .rotationEffect(.degrees(-90))
                        .rotationEffect(.degrees(isPulsing ? 360 : 0))
                        .animation(
                            .linear(duration: 4).repeatForever(autoreverses: false),
                            value: isPulsing
                        )
                }

                // Time label
                VStack(spacing: 4) {
                    Text(displayTime)
                        .font(.system(size: 60, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())

                    if isActiveTimer {
                        Text("기록 중")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                }
                .frame(width: 180)
            }
            .onAppear {
                if isActiveTimer {
                    isPulsing = true
                }
            }

            // ── Start / Stop button ────────────────────────────────────────
            Button(action: toggleTimer) {
                HStack(spacing: 8) {
                    Image(systemName: isActiveTimer ? "stop.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(isActiveTimer ? "정지" : startTitle)
                        .font(.headline)
                }
                .padding(.horizontal, 24)
                .frame(minWidth: 132, minHeight: 50)
                .background(isActiveTimer ? accentColor : AppColors.accentSoft, in: Capsule())
                .foregroundStyle(isActiveTimer ? .white : accentColor)
            }
            .animation(.spring(duration: 0.3), value: isActiveTimer)
            .accessibilityLabel(isActiveTimer ? "타이머 정지. 현재 \(displayTime)" : "타이머 \(startTitle)")
        }
        .timerStartPrompt($startPrompt) { isPulsing = true }
    }

    // MARK: - Helpers

    /// 잠은 이미 잔 것을 적을 때도 이 창을 연다 — 이 단추는 지금부터 잴 때만이라고 말한다(점검표 168).
    private var startTitle: String { type == .sleep ? "지금 재우기 시작" : "시작" }

    /// 이 기록(종류 · 지금 아기)의 타이머만 제 것 — 다른 아기 · 다른 종류의 타이머를 이 창이 멈추거나 저장하지 않는다.
    private var isActiveTimer: Bool {
        activityVM.isTimerRunning(type, babyId: babyVM.selectedBaby?.id)
    }

    private var displayTime: String {
        if isActiveTimer {
            return activityVM.elapsedTime.formattedDuration
        }
        // 「정지」한 뒤 — 탭을 옮겼다 와도 잰 시간이 그대로 보인다
        return activityVM.measuredDuration(for: type)?.formattedDuration ?? "00:00"
    }

    private func toggleTimer() {
        if isActiveTimer {
            activityVM.stopTimer()
            isPulsing = false
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        } else {
            guard let owner = babyVM.timerOwner(currentUserId: authVM.currentUserId) else { return }
            // 모유는 창에서 고른 방향을 타이머가 들고 간다(띠 ■ 로 저장해도 그 방향)
            let side: Activity.BreastSide? = type == .feedingBreast ? activityVM.selectedSide : nil
            let decision = activityVM.requestTimerStart(type: type, owner: owner, side: side)
            if decision == .start {
                isPulsing = true
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
            // 다른 기록이 돌면 말없이 덮어쓰지 않고 묻는다(저장하고 시작 · 먼저 끝내기)
            startPrompt = TimerStartPrompt(decision: decision, newType: type, owner: owner, newSide: side, babies: babyVM.babies)
        }
    }
}

#Preview {
    TimerView(type: .feedingBreast)
        .environment(ActivityViewModel())
        .environment(BabyViewModel())
        .environment(AuthViewModel())
        .padding()
}
