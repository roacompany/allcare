import SwiftUI

struct AllergyListView: View {
    @Environment(AuthViewModel.self) private var authVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(HealthViewModel.self) private var healthVM

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showAddSheet = false
    @State private var editingRecord: AllergyRecord?
    @State private var savedMessage: String?
    /// 「삭제」를 눌렀다 — 지울지 묻는 중.
    @State private var deletingRecord: AllergyRecord?

    // Segmented view toggle: 0 = 알레르기 목록, 1 = 식품 안전
    @State private var selectedTab = 0

    private let tabs = [
        NSLocalizedString("allergy.list.tab.records", comment: ""),
        NSLocalizedString("allergy.list.tab.foodSafety", comment: "")
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Segmented Control
            Picker("", selection: $selectedTab) {
                ForEach(tabs.indices, id: \.self) { index in
                    Text(tabs[index]).tag(index)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if selectedTab == 0 {
                allergyRecordsTab
            } else {
                FoodSafetyDashboard()
                    .environment(healthVM)
            }
        }
        .navigationTitle(NSLocalizedString("allergy.list.nav.title", comment: ""))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if selectedTab == 0 {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddAllergyView { newRecord in
                withAnimation { savedMessage = "\(newRecord.allergenName) 기록 저장됨" }
            }
        }
        .sheet(item: $editingRecord) { record in
            AddAllergyView(editingRecord: record) { updatedRecord in
                withAnimation { savedMessage = "\(updatedRecord.allergenName) 기록 수정됨" }
            }
        }
        .overlay(alignment: .bottom) {
            if let msg = savedMessage {
                Text(msg)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation { savedMessage = nil }
                        }
                    }
            }
        }
        .animation(.easeInOut, value: savedMessage)
        .deleteQuestion($deletingRecord, text: DeleteQuestion.allergy, onDelete: delete)
        .failureAlert($errorMessage)
        .task {
            await loadRecords()
        }
    }

    // MARK: - Allergy Records Tab

    private var allergyRecordsTab: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if healthVM.allergyRecords.isEmpty {
                EmptyStateView(
                    icon: "leaf.circle.fill",
                    title: "알레르기 기록 없음",
                    message: "알레르기 반응이 있었다면 기록해보세요",
                    actionTitle: "기록 추가"
                ) {
                    showAddSheet = true
                }
            } else {
                allergyList
            }
        }
    }

    // MARK: - Allergy List

    private var allergyList: some View {
        List {
            allergySection(.severe, title: "중증", color: .red)
            allergySection(.moderate, title: "중등", color: .orange)
            allergySection(.mild, title: "경증", color: .green)
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private func allergySection(_ severity: AllergySeverity, title: String, color: Color) -> some View {
        let records = healthVM.allergyRecords.filter { $0.severity == severity }
        if !records.isEmpty {
            Section {
                ForEach(records) { record in
                    AllergyRow(record: record)
                        .contentShape(Rectangle())
                        .onTapGesture { editingRecord = record }
                        .swipeToDelete { deletingRecord = record }
                }
            } header: {
                SectionHeaderLabel(title: title, color: color)
            }
        }
    }

    // MARK: - Helpers

    private func loadRecords() async {
        guard let currentUserId = authVM.currentUserId,
              let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        isLoading = true
        await healthVM.loadAllergyRecords(userId: dataUserId, baby: baby)
        if let msg = healthVM.errorMessage { errorMessage = msg }
        isLoading = false
        // 「식품 안전」은 이유식 기록도 본다 — 이 화면을 연 채 아기를 바꾸면 비어 있다.
        if !healthVM.hasLoadedSolidFoods { await healthVM.loadRecentSolidFoods(userId: dataUserId, baby: baby) }
    }

    private func delete(_ record: AllergyRecord) {
        guard let userId = babyVM.resolvedUserId(auth: authVM), let baby = babyVM.selectedBaby else { return }
        Task {
            let reason = await healthVM.deleteAllergyRecord(userId: userId, babyId: baby.id, recordId: record.id)
            if let reason { errorMessage = reason }
        }
    }
}

// MARK: - Allergy Row

private struct AllergyRow: View {
    let record: AllergyRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.circle.fill")
                .foregroundStyle(severityColor)
                .font(.title3)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(record.allergenName)
                    .font(.subheadline.weight(.medium))

                HStack(spacing: 6) {
                    Text(record.reactionType.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if !record.symptoms.isEmpty {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(record.symptoms.prefix(2).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Text(DateFormatters.shortDate.string(from: record.date))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            SeverityBadge(severity: record.severity)
        }
        .padding(.vertical, 4)
    }

    private var severityColor: Color {
        switch record.severity {
        case .mild: return .green
        case .moderate: return .orange
        case .severe: return .red
        }
    }
}

// MARK: - Severity Badge

private struct SeverityBadge: View {
    let severity: AllergySeverity

    var body: some View {
        Text(severity.displayName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(badgeColor.opacity(0.15))
            .clipShape(Capsule())
    }

    private var badgeColor: Color {
        switch severity {
        case .mild: return .green
        case .moderate: return .orange
        case .severe: return .red
        }
    }
}

// MARK: - Section Header Label

private struct SectionHeaderLabel: View {
    let title: String
    let color: Color

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(color)
            .textCase(nil)
    }
}
