import SwiftUI

/// 준비 「짐」 칸(시안 TB-Pack) — 기본 준비 셋(체크 · 담당) · 아이 짐(최근 7일 기록으로 센 수 · 체크) · 어림 안내.
/// 체크 · 담당은 할 일과 같은 taskStates(`pack-*`). 「여행자 보험」 줄을 누르면 연락처 한 칸짜리 창(설계 판단 2).
/// TravelList 안에서 줄 여러 개를 낸다.
struct TripPackSection: View {
    let vm: TripDetailViewModel
    /// 줄이 여는 창 — 목록에 단다(TravelSheets · 줄에 달면 그 줄이 그려질 때까지 안 뜬다).
    var sheets: Binding<TravelSheets> = .constant(TravelSheets())

    var body: some View {
        TravelSectionHeader(title: "기본 준비")
            .travelRow()
        ForEach(TripPackSummary.basics) { item in
            basicRow(item)
        }
        TravelBandRow()
        if let pack = vm.pack {
            TravelSectionHeader(title: pack.title, trailing: "최근 \(BabyRhythmSummary.windowDays)일 기록으로 셌어요")
                .travelRow()
            ForEach(pack.items) { item in
                packRow(item)
            }
            Text("기록이 없는 날은 빼고 셌어요. 숫자는 어림이라 여유분은 따로 챙겨 주세요.")
                .travelFont(13)
                .travelLineHeight(1.55, size: 13)
                .foregroundStyle(TravelStyle.muted)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(TravelStyle.box))
                .padding(.top, 6)
                .travelRow(bottom: 16)
        } else if vm.childLoadFailed {
            Label("아기 기록을 불러오지 못해 아이 짐 수를 세지 못했어요.", systemImage: "exclamationmark.circle")
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .travelRow()
        }
        Color.clear
            .frame(height: 1)
            .travelRow()
    }

    // MARK: - 줄

    /// 기본 준비 한 줄 — 할 일 줄과 같은 모양(체크 · 제목 · 담당 칩 옆 설명).
    private func basicRow(_ item: TripPackSummary.Item) -> some View {
        let state = vm.state(for: item.id)
        let isDone = state?.isDone == true
        let isInsurance = item.id == TripPackSummary.insuranceId
        return HStack(alignment: .top, spacing: 12) {
            check(item.id, isDone: isDone)
            VStack(alignment: .leading, spacing: 3) {
                title(item.title, isDone: isDone)
                HStack(alignment: .top, spacing: 6) {
                    TravelAssigneeChipMenu(state: state, small: true) { a in
                        Task { await vm.setAssignee(a, for: item.id) }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TravelText.keepNumbersWithUnits(item.detail))
                            .foregroundStyle(TravelStyle.sub)
                        if isInsurance {
                            Button {
                                sheets.wrappedValue.insurance = true
                            } label: {
                                HStack(spacing: 2) {
                                    Text(vm.trip.insuranceContact.map { "보험 연락처 \($0)" } ?? "보험 연락처 적기")
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(TravelStyle.primary)
                                .travelHitPadding(horizontal: 0, vertical: 13)
                            }
                            .buttonStyle(.borderless)
                            .travelHitArea(horizontal: 0, vertical: 13)
                            .accessibilityIdentifier("trip.pack.insuranceContact")
                        }
                    }
                    .travelFont(13)
                    .travelLineHeight(1.45, size: 13)
                    .padding(.top, 1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { TravelHairline() }
        .contentShape(Rectangle())
        .onTapGesture {
            if isInsurance { sheets.wrappedValue.insurance = true }
        }
        .accessibilityIdentifier("trip.pack.\(item.id)")
        .travelRow()
    }

    /// 아이 짐 한 줄 — 체크 · 제목 · 셈 설명 · 오른쪽 굵은 수(15).
    @ViewBuilder
    private func packRow(_ item: TripPackSummary.Item) -> some View {
        if item.count == nil {
            // 기록이 없으면 그 줄(확인 · 이름 · 수)을 빼고 「최근 7일에 {종류} 기록이 없어요」만(설계 2026-12-21 §6 · 검토 2026-12-22)
            Text(item.detail)
                .travelFont(13)
                .travelLineHeight(1.5, size: 13)
                .foregroundStyle(TravelStyle.sub)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { TravelHairline() }
                .accessibilityIdentifier("trip.pack.\(item.id)")
                .travelRow()
        } else {
            countedRow(item)
        }
    }

    private func countedRow(_ item: TripPackSummary.Item) -> some View {
        let isDone = vm.state(for: item.id)?.isDone == true
        let isSolids = item.id == "pack-solids"
        return HStack(alignment: .top, spacing: 12) {
            check(item.id, isDone: isDone)
            VStack(alignment: .leading, spacing: isSolids ? 6 : 3) {
                title(item.title, isDone: isDone)
                Text(TravelText.keepNumbersWithUnits(item.detail))
                    .travelFont(13)
                    .travelLineHeight(1.5, size: 13)
                    .monospacedDigit()
                    .foregroundStyle(TravelStyle.sub)
                if isSolids && vm.trip.isJapan {
                    solidsRuleChip
                }
            }
            Spacer(minLength: 8)
            if let count = item.count {
                Text(count)
                    .travelFont(15, .bold)
                    .monospacedDigit()
                    .foregroundStyle(isDone ? TravelStyle.sub : TravelStyle.ink)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { TravelHairline() }
        .accessibilityIdentifier("trip.pack.\(item.id)")
        .travelRow()
    }

    /// 「고기 든 이유식은 일본 반입 제한 ›」 — 규칙 카드를 연다(보이는 높이 32 · 누르는 곳 44).
    private var solidsRuleChip: some View {
        Button {
            sheets.wrappedValue.ruleCard = TripRuleCatalog.card(.solidsQuarantine)
        } label: {
            HStack(spacing: 4) {
                Text("고기 든 이유식은 일본 반입 제한")
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .travelFont(13, .semibold)
            .foregroundStyle(TravelStyle.redInk)
            .padding(.horizontal, 8)
            .frame(minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 4).fill(TravelStyle.redChip))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .padding(.vertical, -6)
        .accessibilityIdentifier("trip.pack.solidsRule")
    }

    private func check(_ id: String, isDone: Bool) -> some View {
        Button {
            Task { await vm.toggleDone(id) }
        } label: {
            TravelCheckCircle(isOn: isDone)
                .padding(.top, 1)
                .travelHitPadding(horizontal: 11, vertical: 11)
        }
        .buttonStyle(.borderless)
        .travelHitArea(horizontal: 11, vertical: 11)
        .accessibilityLabel(isDone ? "완료 취소" : "완료로 표시")
    }

    private func title(_ text: String, isDone: Bool) -> some View {
        Text(text)
            .travelFont(15)
            .travelLineHeight(1.35, size: 15)
            .strikethrough(isDone)
            .foregroundStyle(isDone ? TravelStyle.sub : TravelStyle.ink)
    }
}

/// 여행자 보험 연락처 — 칸 하나(설계 판단 2). 비우고 저장하면 지운다.
struct TripInsuranceContactSheet: View {
    let onSave: (String) -> Void
    private let initial: String
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    init(contact: String?, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        initial = contact ?? ""
        _text = State(initialValue: contact ?? "")
    }

    var body: some View {
        TripEntryScaffold(title: "여행자 보험", actionTitle: "저장", canSubmit: true, isDirty: text != initial) {
            onSave(text)
            dismiss()
        } content: {
            TripEntrySection(title: "보험 연락처") {
                TextField("보험사 이름과 전화번호", text: $text)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .tripEntryField()
                    .accessibilityIdentifier("trip.insurance.field")
            }
        }
        .onAppear { focused = true }
    }
}
