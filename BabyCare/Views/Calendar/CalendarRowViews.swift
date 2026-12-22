import SwiftUI

// 캘린더 목록 줄 — 시안 캘린더(디자인 개선 2판, PO 2026-12-22 확정).
// 줄 = 동그라미 32 · 제목 15/600 + 회색 표, 오른쪽에 상태. 색은 위험(접종 지연)만 빨강, 나머지는 회색.

// MARK: - Calendar Hospital Row

struct CalendarHospitalRow: View {
    let visit: HospitalVisit

    var body: some View {
        BoardRowShell(minHeight: 48, verticalPadding: 6) {
            BoardDisc(icon: visit.visitType.icon, ink: Color(hex: visit.visitType.color), size: 32, pointSize: 14)
        } content: {
            HStack(spacing: 6) {
                BoardTitle(visit.hospitalName)
                BoardTag(text: visit.visitType.displayName)
            }
            if let purpose = visit.purpose, !purpose.isEmpty {
                Text(purpose)
                    .font(.footnote)
                    .foregroundStyle(AppColors.ink2)
                    .lineLimit(1)
            }
        } trailing: {
            Text(DateFormatters.shortTime.string(from: visit.visitDate))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(AppColors.ink2)
        }
    }
}

// MARK: - Calendar Vaccination Row

struct CalendarVaccinationRow: View {
    let vaccination: Vaccination

    var body: some View {
        BoardRowShell(minHeight: 48, verticalPadding: 6) {
            BoardDisc(icon: "syringe.fill", ink: AppColors.ink2, background: Color(.tertiarySystemFill),
                      size: 32, pointSize: 14)
        } content: {
            HStack(spacing: 6) {
                BoardTitle(vaccination.vaccine.displayName)
                BoardTag(text: "\(vaccination.doseNumber)차")
            }
            if let hospital = vaccination.hospital, !hospital.isEmpty {
                Text(hospital)
                    .font(.footnote)
                    .foregroundStyle(AppColors.ink2)
                    .lineLimit(1)
            }
        } trailing: {
            BoardTag(text: status.text, tone: status.isLate ? .urgent : .neutral, isPill: true)
        }
    }

    private var status: (text: String, isLate: Bool) {
        if vaccination.isCompleted { return ("접종 완료", false) }
        if vaccination.isUnrecordedPast { return ("기록 전", false) }
        if vaccination.isOverdue { return ("접종 지연", true) }
        return ("접종 예정", false)
    }
}

// MARK: - Calendar Todo Row

struct CalendarTodoRow: View {
    let todo: TodoItem
    let onToggle: () -> Void

    var body: some View {
        BoardRowShell(minHeight: 48, verticalPadding: 6) {
            Button(action: onToggle) {
                Image(systemName: todo.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(todo.isCompleted ? DS2.Color.accent : Color(.tertiaryLabel))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(todo.isCompleted ? "완료 취소" : "완료")
        } content: {
            Text(todo.title)
                .font(.subheadline.weight(.semibold))
                .strikethrough(todo.isCompleted)
                .foregroundStyle(todo.isCompleted ? AppColors.ink2 : .primary)

            HStack(spacing: 6) {
                BoardTag(text: todo.category.displayName)

                if let desc = todo.description, !desc.isEmpty {
                    Text(desc)
                        .font(.footnote)
                        .foregroundStyle(AppColors.ink2)
                        .lineLimit(1)
                }
            }
        }
    }
}
