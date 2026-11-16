import SwiftUI

/// 모든 기록 뷰에서 재사용하는 시간 조정 섹션.
/// 탭하면 확장되어 시작/종료 시간을 자유롭게 조정 가능.
struct TimeAdjustmentSection: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM

    var accentColor: Color = .pink
    /// 종료 시간 입력을 표시할지 여부 (수유/수면처럼 duration이 있는 활동)
    var showEndTime: Bool = false
    /// 이 창이 쓰는 기록 — 도는 타이머가 이 기록(지금 아기) 것이면 「시작」을 타이머가 켜진 때로 보여 준다.
    /// 🩸 2026-11-16: 탭을 옮겼다 오거나 배너로 다시 열면 「시작」이 창을 연 시각으로 보였다(저장은 타이머 시작).
    var recordType: Activity.ActivityType?

    /// 보이는 시작 = 저장될 시작.
    private var shownStart: Date {
        activityVM.formStartTime(for: recordType, babyId: babyVM.selectedBaby?.id)
    }

    /// 끝 시각을 넣기 전에 — 보이던 시작을 입력 칸에 옮겨 둔다(고친 뒤 저장이 보이던 시작에서 출발하게).
    private func pinStart() {
        activityVM.pinFormStart(for: recordType, babyId: babyVM.selectedBaby?.id)
    }

    @State private var isExpanded = false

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
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock.fill")
                        .font(.subheadline)
                        .foregroundStyle(accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("시작")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(formatTime(shownStart))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(vm.isTimeAdjusted ? accentColor : .primary)
                        }

                        if showEndTime, let endTime = vm.manualEndTime {
                            HStack(spacing: 4) {
                                Text("종료")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(formatTime(endTime))
                                    .font(.subheadline.weight(.semibold))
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
                            vm.manualStartTime = Date()
                            vm.manualEndTime = nil
                            vm.isTimeAdjusted = false
                        } label: {
                            Text("초기화")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)

            // 확장 영역 (DatePicker)
            if isExpanded {
                Divider()
                    .padding(.horizontal, 14)

                VStack(spacing: 12) {
                    // 시작 시간
                    DatePicker(
                        "시작 시간",
                        selection: Binding(
                            get: { shownStart },
                            set: { newValue in
                                // 미래 시점 차단 (DatePicker range는 표시 제한, set 시점에 실시간 클램프)
                                vm.manualStartTime = min(newValue, Date())
                                vm.isTimeAdjusted = true
                            }
                        ),
                        in: ...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "ko_KR"))

                    // 종료 시간 (선택 가능한 경우)
                    if showEndTime {
                        // 종료 시간 토글
                        HStack {
                            Text("종료 시간")
                                .font(.subheadline)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { vm.manualEndTime != nil },
                                set: {
                                    if $0 {
                                        pinStart()
                                        // 시작 시간 이후인 현재 시각을 기본값으로 설정
                                        let now = Date()
                                        vm.manualEndTime = now > vm.manualStartTime ? now : vm.manualStartTime.addingTimeInterval(60)
                                        vm.isTimeAdjusted = true
                                    } else {
                                        vm.manualEndTime = nil
                                    }
                                }
                            ))
                            .labelsHidden()
                            .tint(accentColor)
                        }

                        if vm.manualEndTime != nil {
                            DatePicker(
                                "종료 시간",
                                selection: Binding(
                                    get: { vm.manualEndTime ?? Date() },
                                    set: { newValue in
                                        pinStart()
                                        // 미래 시점 차단 + 시작 시간 이전 차단
                                        let clamped = min(max(newValue, vm.manualStartTime), Date())
                                        vm.manualEndTime = clamped
                                        vm.isTimeAdjusted = true
                                    }
                                ),
                                in: shownStart...Date(),
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .datePickerStyle(.compact)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                        }
                    }

                    // 빠른 시간 버튼 — 종료 시간이 있으면 시작/종료 각각 조정
                    // (기존 버그: 15분 전 등이 항상 시작시간에만 먹힘)
                    if showEndTime, vm.manualEndTime != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            quickLabeledRow("시작 빠르게", target: .start)
                            quickLabeledRow("종료 빠르게", target: .end)
                        }
                    } else {
                        quickRow(target: .start)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .background(accentColor.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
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
                quickTimeButton("지금", date: Date(), target: target)
                quickTimeButton("5분 전", date: Date().adding(minutes: -5), target: target)
                quickTimeButton("15분 전", date: Date().adding(minutes: -15), target: target)
                quickTimeButton("30분 전", date: Date().adding(minutes: -30), target: target)
                quickTimeButton("1시간 전", date: Date().adding(hours: -1), target: target)
                quickTimeButton("2시간 전", date: Date().adding(hours: -2), target: target)
            }
        }
    }

    private func quickTimeButton(_ label: String, date: Date, target: TimeTarget) -> some View {
        Button(label) {
            switch target {
            case .start:
                activityVM.manualStartTime = date
                activityVM.isTimeAdjusted = (label != "지금")
                // 종료가 새 시작보다 앞서면 함께 이동 (역전 방지)
                if let end = activityVM.manualEndTime, end < date {
                    activityVM.manualEndTime = min(date, Date())
                }
            case .end:
                pinStart()
                activityVM.manualEndTime = min(max(date, activityVM.manualStartTime), Date())
                activityVM.isTimeAdjusted = true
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

// MARK: - Date Helper

private extension Date {
    func adding(minutes: Int) -> Date {
        Calendar.current.date(byAdding: .minute, value: minutes, to: self) ?? self
    }
}
