import SwiftUI

/// 모든 기록 뷰에서 재사용하는 시간 조정 섹션.
/// 탭하면 확장되어 시작/종료 시간을 자유롭게 조정 가능.
struct TimeAdjustmentSection: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM

    /// 시각 그림 · 고친 시각 · 빠른 칩은 진분홍 한 색(디자인 개선 2판).
    private let accentColor = DS2.Color.accent
    /// 종료 시간 입력을 표시할지 여부 (수유/수면처럼 duration이 있는 활동)
    var showEndTime: Bool = false
    /// 이 창이 쓰는 기록 — 도는 타이머가 이 기록(지금 아기) 것이면 「시작」을 타이머가 켜진 때로 보여 준다.
    /// 🩸 2026-11-16: 탭을 옮겼다 오거나 배너로 다시 열면 「시작」이 창을 연 시각으로 보였다(저장은 타이머 시작).
    var recordType: Activity.ActivityType?
    /// 펼침을 밖에서 정할 때(잠의 「깬 시각을 넣어 주세요」가 편다) — 없으면 이 칸이 스스로 여닫는다.
    var expansion: Binding<Bool>?

    /// 보이는 시작 = 저장될 시작.
    private var shownStart: Date {
        activityVM.formStartTime(for: recordType, babyId: babyVM.selectedBaby?.id)
    }

    /// 보이는 끝 = 저장될 끝. 타이머 없이 적는 잠은 늘 있다(깬 시각).
    private var shownEnd: Date? {
        activityVM.formEndTime(for: recordType, babyId: babyVM.selectedBaby?.id)
    }

    /// 타이머 없이 적는 잠 — 「종료 시간」을 켜고 끄지 않고 두 시각을 늘 받는다.
    private var isTypedSleep: Bool {
        activityVM.isTypedSleep(recordType, babyId: babyVM.selectedBaby?.id)
    }

    private var isSleep: Bool { recordType == .sleep }

    /// 저장 막대가 이 칸으로 데려올 때 쓰는 표시.
    static let scrollID = "timeAdjustment"

    /// 끝 시각을 넣기 전에 — 보이던 시작을 입력 칸에 옮겨 둔다(고친 뒤 저장이 보이던 시작에서 출발하게).
    private func pinStart() {
        activityVM.pinFormStart(for: recordType, babyId: babyVM.selectedBaby?.id)
    }

    private func setEnd(_ date: Date) {
        activityVM.setFormEnd(date, for: recordType, babyId: babyVM.selectedBaby?.id)
    }

    @State private var ownExpansion = false
    private var isExpanded: Binding<Bool> { expansion ?? $ownExpansion }

    private var timeFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "a h:mm"
        f.locale = Locale(identifier: "ko_KR")
        return f
    }

    private var dateFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "M/d (E)"
        f.locale = Locale(identifier: "ko_KR")
        return f
    }

    var body: some View {
        @Bindable var vm = activityVM

        VStack(spacing: 0) {
            // 요약 행 (항상 표시)
            Button {
                withAnimation(.spring(duration: 0.3)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(accentColor)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(isSleep ? "잠든 시각" : "시작")
                                .font(.caption)
                                .foregroundStyle(AppColors.ink2)
                            Text(formatTime(shownStart))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(vm.isTimeAdjusted ? accentColor : .primary)
                        }

                        if showEndTime, let endTime = shownEnd {
                            HStack(spacing: 8) {
                                Text(isSleep ? "깬 시각" : "종료")
                                    .font(.caption)
                                    .foregroundStyle(AppColors.ink2)
                                Text(formatTime(endTime))
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(accentColor)

                                if endTime > shownStart {
                                    let dur = endTime.timeIntervalSince(shownStart)
                                    Text("(\(dur.shortDuration))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Spacer()

                    if vm.isTimeAdjusted {
                        Button {
                            vm.form.resetTimes()
                        } label: {
                            Text("초기화")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Image(systemName: isExpanded.wrappedValue ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 확장 영역 (DatePicker)
            if isExpanded.wrappedValue {
                Divider()
                    .padding(.horizontal, 14)

                VStack(spacing: 12) {
                    // 시작 시간
                    DatePicker(
                        isSleep ? "잠든 시각" : "시작 시간",
                        selection: Binding(
                            get: { shownStart },
                            set: { vm.form.setStart($0) }   // 미래 시점 차단은 여기서 한 번 더(range 는 표시 제한)
                        ),
                        in: ...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "ko_KR"))

                    // 종료 시간 (선택 가능한 경우)
                    if showEndTime {
                        // 종료 시간 토글
                        if !isTypedSleep {
                            HStack {
                                Text(isSleep ? "깬 시각" : "종료 시간")
                                    .font(.subheadline)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { vm.manualEndTime != nil },
                                    set: {
                                        if $0 {
                                            pinStart()
                                            vm.manualEndTime = vm.form.defaultEnd(now: Date())
                                            vm.isTimeAdjusted = true
                                        } else {
                                            vm.form.removeEnd()
                                        }
                                    }
                                ))
                                .labelsHidden()
                                .tint(accentColor)
                            }
                        }

                        if shownEnd != nil {
                            DatePicker(
                                isSleep ? "깬 시각" : "종료 시간",
                                selection: Binding(
                                    get: { shownEnd ?? Date() },
                                    set: { setEnd($0) }
                                ),
                                in: activityVM.formEndRange(for: recordType, babyId: babyVM.selectedBaby?.id),
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .datePickerStyle(.compact)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                        }
                    }

                    // 빠른 시간 버튼 — 종료 시간이 있으면 시작/종료 각각 조정
                    // (기존 버그: 15분 전 등이 항상 시작시간에만 먹힘)
                    // 지난 날을 적을 때는 두지 않는다 — 「지금」 · 「5분 전」은 오늘의 시각이다.
                    if vm.recordingDay != nil {
                        EmptyView()
                    } else if showEndTime, shownEnd != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            quickLabeledRow(isSleep ? "잠든 시각" : "시작 빠르게", target: .start)
                            quickLabeledRow(isSleep ? "깬 시각" : "종료 빠르게", target: .end)
                        }
                    } else {
                        quickRow(target: .start)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .background(BoardSegmentStyle.track)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
        .id(Self.scrollID)
        // 시각은 종류마다 따로다(모유를 잰 시각이 분유에 섞이지 않게)
        .onChange(of: recordType, initial: true) { _, type in activityVM.showKind(type, babyId: babyVM.selectedBaby?.id) }
    }

    // MARK: - Helpers

    private func formatTime(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        return "\(dateFormatter.string(from: date)) \(timeFormatter.string(from: date))"
    }

    private enum TimeTarget { case start, end }

    private func quickLabeledRow(_ title: String, target: TimeTarget) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            quickRow(target: target)
        }
    }

    private func quickRow(target: TimeTarget) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                quickTimeButton("지금", minutesAgo: 0, target: target)
                quickTimeButton("5분 전", minutesAgo: 5, target: target)
                quickTimeButton("15분 전", minutesAgo: 15, target: target)
                quickTimeButton("30분 전", minutesAgo: 30, target: target)
                quickTimeButton("1시간 전", minutesAgo: 60, target: target)
                quickTimeButton("2시간 전", minutesAgo: 120, target: target)
            }
        }
    }

    private func quickTimeButton(_ label: String, minutesAgo: Int, target: TimeTarget) -> some View {
        Button(label) {
            let date = RecordForm.quickTime(minutesAgo: minutesAgo)   // 화면을 그린 때가 아니라 누른 때부터
            switch target {
            case .start where minutesAgo == 0:
                activityVM.form.resetTimes()   // 「지금」은 고친 시각이 아니다 — 저장하는 때를 따라간다
            case .start:
                activityVM.form.setStart(date)
            case .end:
                setEnd(date)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(accentColor.opacity(0.12))
        .foregroundStyle(accentColor)
        .clipShape(Capsule())
    }
}
