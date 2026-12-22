import SwiftUI

extension CalendarView {
    // MARK: - Week Header

    /// 주 넘기기 — 진분홍 꺾쇠(44×44) 사이에 주 제목 15/600(시안 캘린더).
    var weekHeader: some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { calendarVM.previousWeek() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("지난주")

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Text(calendarVM.weekTitle)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.primary)   // 꺾쇠만 진분홍 — 제목은 검정(시안)

                if calendarVM.isLoading {
                    ProgressView()
                        .controlSize(.small)
                }

                if !calendarVM.isCurrentWeek {
                    Button {
                        withAnimation(.spring(duration: 0.3)) {
                            calendarVM.goToToday()
                        }
                    } label: {
                        Text("이번 주")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS2.Color.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppColors.accentSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 4)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { calendarVM.nextWeek() }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("다음 주")
        }
        .foregroundStyle(DS2.Color.accent)
        .padding(.horizontal, 6)
    }

    // MARK: - Week Grid (1행 7일)

    var weekGrid: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weekdays, id: \.self) { day in
                    Text(day)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(AppColors.ink2)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 4)

            HStack(spacing: 0) {
                ForEach(calendarVM.daysInWeek, id: \.self) { date in
                    dayCell(date: date)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 30)
                    .onEnded { value in
                        let dx = value.translation.width
                        if dx < -50 {
                            withAnimation(.easeInOut(duration: 0.2)) { calendarVM.nextWeek() }
                        } else if dx > 50 {
                            withAnimation(.easeInOut(duration: 0.2)) { calendarVM.previousWeek() }
                        }
                    }
            )
        }
    }

    /// 날짜 칸 — 고른 날은 진분홍 동그라미 40(흰 글 600), 오늘은 연분홍, 그날 기록 점은 가로로(시안 캘린더).
    func dayCell(date: Date) -> some View {
        let isSelected = date.isSameDay(as: calendarVM.selectedDate)
        let isToday = date.isToday
        let events = calendarVM.eventDots[date.startOfDay] ?? []

        return Button {
            calendarVM.selectDate(date)
        } label: {
            VStack(spacing: 5) {
                Text(DateFormatters.dayOfMonth.string(from: date))
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white : isToday ? DS2.Color.accent : Color.primary)
                    .frame(width: 40, height: 40)
                    .background {
                        if isSelected {
                            Circle().fill(DS2.Color.accent)
                        } else if isToday {
                            Circle().fill(AppColors.accentSoft)
                        }
                    }

                HStack(spacing: 3) {
                    ForEach(Self.dotColors(for: events), id: \.self) { color in
                        Circle().fill(color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 그날 점의 색 — 순서는 수유 · 수면 · 기저귀 · 병원 · 접종 · 할 일(전과 같은 여섯).
    static func dotColors(for events: Set<CalendarEventType>) -> [Color] {
        var colors: [Color] = []
        if events.contains(.activity(.feeding)) { colors.append(Color(Activity.ActivityCategory.feeding.inkColor)) }
        if events.contains(.activity(.sleep)) { colors.append(Color(Activity.ActivityCategory.sleep.inkColor)) }
        if events.contains(.activity(.diaper)) { colors.append(Color(Activity.ActivityCategory.diaper.inkColor)) }
        if events.contains(.hospitalVisit) { colors.append(AppColors.indigoColor) }
        if events.contains(.vaccination) { colors.append(AppColors.coralColor) }
        if events.contains(.todo) { colors.append(AppColors.softPurpleColor) }
        return colors
    }
}
