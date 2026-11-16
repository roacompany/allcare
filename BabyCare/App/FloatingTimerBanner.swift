import SwiftUI

// MARK: - Floating Timer Banner
// 진행 중인 활동 타이머를 메인 화면 어디서나 표시.
// 누르면 그 기록 창(종류까지)을 다시 열고, ■ 는 멈추고 **저장**한다 — 어디서 켰든(홈 · 기록 창 · 시리 · 앱을 다시 켠 뒤).
// 🩸 2026-11-16 점검: ■ 가 홈 「모유」로 켠 것만 저장하고 나머지는 저장 없이 껐다(낮잠·밤잠이 말없이 사라짐).

struct FloatingTimerBanner: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM

    /// 그 기록 창을 연다 — 배너를 눌렀을 때, 그리고 ■ 인데 창에서 더 넣어야 저장되는 기록(분유 양)일 때.
    var onOpenForm: (RunningTimer) -> Void

    var body: some View {
        if let running = activityVM.runningTimer {
            let type = running.type
            HStack(spacing: 10) {
                Image(systemName: type.icon)
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .symbolEffect(.pulse, isActive: true)

                Text(label(for: running))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(activityVM.elapsedTime.formattedDuration)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .monospacedDigit()
                    .contentTransition(.numericText())

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                    stopAndSave()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label(for: running)) 타이머 멈추고 저장")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(bannerColor(for: type).gradient)
                    .shadow(color: bannerColor(for: type).opacity(0.3), radius: 8, y: 4)
            )
            .padding(.horizontal, 20)
            .contentShape(Capsule())
            .onTapGesture {
                onOpenForm(running)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.spring(duration: 0.3), value: activityVM.isTimerRunning)
        }
    }

    /// 아기가 둘 이상이면 누구 것인지 붙인다 — 쌍둥이 집에서 「수면」만으로는 누구 잠인지 모른다.
    private func label(for running: RunningTimer) -> String {
        guard babyVM.babies.count > 1,
              let babyId = running.owner?.babyId,
              let name = babyVM.babies.first(where: { $0.id == babyId })?.name else { return running.type.displayName }
        return "\(name) · \(running.type.displayName)"
    }

    /// 타이머가 들고 있는 주인에게 저장한다 — 주인을 안 남기던 옛 판의 타이머면 지금 고른 아기에게.
    private func stopAndSave() {
        guard let currentUserId = authVM.currentUserId else { return }
        Task {
            let outcome = await activityVM.stopAndSaveRunningTimer(
                currentUserId: currentUserId,
                fallbackOwner: babyVM.timerOwner(currentUserId: currentUserId)
            )
            if case .needsForm(let running) = outcome { onOpenForm(running) }
        }
    }

    private func bannerColor(for type: Activity.ActivityType) -> Color {
        switch type {
        case .feedingBreast, .feedingBottle: return AppColors.feedingColor
        case .sleep: return AppColors.sleepColor
        default: return .pink
        }
    }
}

// MARK: - 다른 아기의 타이머

/// 도는 타이머가 지금 고르지 않은 아기 것일 때 알리는 말(쌍둥이).
/// 배너가 몰래 아기를 바꾸지 않는다 — 바꾸면 홈 숫자가 옛 아기 것으로 남는다. ■ 는 그대로 그 아기에게 저장한다.
struct OtherBabyTimerNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    init(running: RunningTimer, babyName: String) {
        let kind = running.type.displayName
        let pick = "홈에서 \(babyName)\(KoreanParticle.object(after: babyName)) 고른 뒤"
        title = "\(babyName)의 \(kind) 타이머예요"
        if running.type == .feedingBottle {
            message = "\(kind)는 양을 넣어야 저장돼요. \(pick) 아래 타이머를 눌러 양을 넣어 주세요."
        } else {
            message = "\(pick) 아래 타이머를 누르면 기록 창에서 볼 수 있어요. ■ 를 누르면 \(babyName)에게 바로 저장돼요."
        }
    }
}
