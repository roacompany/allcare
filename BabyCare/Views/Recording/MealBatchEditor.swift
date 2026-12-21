import SwiftUI

// MARK: - 새로 만든 이유식 (2026-12-21 시안 V3)
// 만든 날 한 번 — 넣은 재료와 무게(날것 · 쌀은 불리기 전), 몇 통으로 나눴나, 1통에 담은 양.
// 끼니마다는 「몇 통 먹였나」만 고른다.

struct MealBatchEditor: View {
    @Environment(\.dismiss) private var dismiss

    let history: MealHistory
    let allergyFoods: Set<String>
    let onAdd: (FoodBatch) -> Void

    @State private var items: [FoodIngredient] = []
    @State private var portions: Int?
    @State private var portionGrams: Double?
    @State private var group: String?
    @State private var isTypingName = false
    @State private var typedName = ""
    /// 무게를 직접 넣는 재료(이름) — 「직접」을 누른 줄.
    @State private var typingGramsFor: String?
    @State private var typedGrams = ""
    @State private var isTypingPortion = false
    @State private var typedPortion = ""
    @State private var isAskingToClose = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, grams, portion }

    private let accent = MealStyle.accent
    private static let gramChoices: [Double] = [10, 20, 30, 40, 50]
    private static let portionChoices = [1, 2, 3, 4, 5, 6, 8]

    private var unit: FoodPortionUnit { FoodBatch.unit(for: items) }

    private var groups: [(name: String, foods: [String])] {
        let used = history.usedIngredients
        return (used.isEmpty ? [] : [("넣었던 재료", used)]) + FoodNutrients.groups
    }

    private var batch: FoodBatch? {
        guard !items.isEmpty, let portions else { return nil }
        return FoodBatch(id: UUID().uuidString, name: FoodBatch.name(for: items), ingredients: items,
                         portions: portions, unit: unit, portionGrams: portionGrams, madeAt: Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if items.isEmpty, let last = history.latestBatch {
                        Button {
                            items = last.ingredients
                            portions = last.portions
                            portionGrams = last.portionGrams
                        } label: {
                            MealCard(title: "지난번 재료로 시작", detail: last.name + ", " + MealText.ingredientsLine(last.ingredients))
                        }
                        .buttonStyle(.plain)
                    }
                    ingredientsSection
                    pickerSection
                    portionsSection
                    portionWeightSection
                    if let summary { MealHint(text: summary) }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                SaveBar(isSaving: false, isEnabled: batch != nil, title: "담기", icon: "plus.circle.fill", color: accent) {
                    guard let batch else { return }
                    onAdd(batch)
                    dismiss()
                }
            }
            .navigationTitle("새로 만든 이유식")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("뒤로") { if hasInput { isAskingToClose = true } else { dismiss() } }.foregroundStyle(.secondary)
                }
            }
        }
        .interactiveDismissDisabled(hasInput)
        .confirmationDialog("넣은 것을 버리고 닫을까요?", isPresented: $isAskingToClose, titleVisibility: .visible) {
            Button("닫기", role: .destructive) { dismiss() }
            Button("취소", role: .cancel) {}
        }
    }

    /// 넣던 것이 있다 — 「뒤로」 · 끌어 닫기 전에 묻는다(고치기 창과 같은 물음 · 기록 창 규칙).
    private var hasInput: Bool { !items.isEmpty || portions != nil || portionGrams != nil }

    // MARK: 넣은 재료와 무게

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MealSectionTitle(title: "넣은 재료와 무게", note: "날것 g, 쌀은 불리기 전")
            if items.isEmpty { MealHint(text: "아래에서 넣은 재료를 고르세요") }
            ForEach(items, id: \.name) { item in ingredientRow(item) }
        }
    }

    private func ingredientRow(_ item: FoodIngredient) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.name).font(.subheadline.weight(.semibold))
                if let grams = item.grams { Text(NutrientText.grams(grams)).font(.subheadline).foregroundStyle(accent) }
                Spacer()
                Button { items.removeAll { $0.name == item.name } } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.name) 빼기")
            }
            if typingGramsFor == item.name {
                HStack(spacing: 8) {
                    TextField("g", text: $typedGrams)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .grams)
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    Button("확인") { setTypedGrams(for: item.name) }
                        .font(.subheadline.weight(.semibold))
                        .disabled(Self.number(typedGrams, max: 1_999) == nil)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Self.gramChoices, id: \.self) { grams in
                            MealChip(text: "\(Int(grams))g", isSelected: item.grams == grams, color: accent) {
                                setGrams(item.grams == grams ? nil : grams, for: item.name)
                            }
                        }
                        MealChip(text: "직접", isSelected: item.grams.map { !Self.gramChoices.contains($0) } ?? false, color: accent) {
                            typedGrams = ""
                            typingGramsFor = item.name
                            focus = .grams
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func setGrams(_ grams: Double?, for name: String) {
        guard let i = items.firstIndex(where: { $0.name == name }) else { return }
        items[i].grams = grams
    }

    private func setTypedGrams(for name: String) {
        guard let grams = Self.number(typedGrams, max: 1_999) else { return }
        setGrams(grams, for: name)
        typingGramsFor = nil
        focus = nil
    }

    // MARK: 재료 고르기

    private var pickerSection: some View {
        let selectedGroup = group ?? groups.first?.name
        return VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(groups, id: \.name) { g in
                        MealTab(text: g.name, isSelected: selectedGroup == g.name, color: accent) { group = g.name }
                    }
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(groups.first { $0.name == selectedGroup }?.foods ?? [], id: \.self) { food in
                    MealChip(text: food, isSelected: items.contains { $0.name == food }, color: accent,
                             badge: MealHistory.isAllergyFood(food, among: allergyFoods) ? "알레르기" : nil) { toggle(food) }
                }
                MealChip(text: "직접 적기", isSelected: isTypingName, color: accent) {
                    isTypingName = true
                    focus = .name
                }
            }
            if isTypingName {
                HStack(spacing: 8) {
                    TextField("재료 한 가지", text: $typedName)
                        .focused($focus, equals: .name)
                        .submitLabel(.done)
                        .onSubmit(addTyped)
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    Button("담기", action: addTyped)
                        .font(.subheadline.weight(.semibold))
                        .disabled(typedName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func toggle(_ food: String) {
        if items.contains(where: { $0.name == food }) {
            items.removeAll { $0.name == food }
        } else {
            items.append(FoodIngredient(name: food, grams: nil))
        }
    }

    private func addTyped() {
        let name = typedName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !items.contains(where: { FoodNutrients.canonicalName($0.name) == FoodNutrients.canonicalName(name) }) {
            items.append(FoodIngredient(name: name, grams: nil))
        }
        typedName = ""
        isTypingName = false
        focus = nil
    }

    // MARK: 나눈 수 · 담은 양

    private var portionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MealSectionTitle(title: unit == .tub ? "몇 통으로 나눴나요" : "몇 개로 나눴나요")
            HStack(spacing: 6) {
                ForEach(Self.portionChoices, id: \.self) { n in
                    MealChip(text: "\(n)", isSelected: portions == n, color: accent, isWide: true) {
                        portions = portions == n ? nil : n
                    }
                }
            }
        }
    }

    private var portionWeightSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MealSectionTitle(title: "1\(unit.label)에 담은 양", note: "g, 섭취량에 더해짐")
            if isTypingPortion {
                HStack(spacing: 8) {
                    TextField("g", text: $typedPortion)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .portion)
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    Button("확인") {
                        portionGrams = Self.number(typedPortion, max: 999)
                        isTypingPortion = false
                        focus = nil
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(Self.number(typedPortion, max: 999) == nil)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(unit.portionChoices, id: \.self) { grams in
                            MealChip(text: "\(Int(grams))g", isSelected: portionGrams == grams, color: accent) {
                                portionGrams = portionGrams == grams ? nil : grams
                            }
                        }
                        MealChip(text: "직접", isSelected: portionGrams.map { !unit.portionChoices.contains($0) } ?? false,
                                 color: accent) {
                            typedPortion = ""
                            isTypingPortion = true
                            focus = .portion
                        }
                    }
                }
            }
        }
    }

    // MARK: 요약

    /// 「1통 80g에 쌀 10g, 소고기 8g, 애호박 6g, 철분 0.26mg」 — 담은 양을 모르면 그렇다고 적는다.
    private var summary: String? {
        guard let batch else { return nil }
        let iron = MealMath.nutrients(batch.perPortion).iron
        var text = MealText.portionLine(batch) + ", 철분 " + NutrientText.iron(iron)
        if batch.portionGrams == nil { text += ". 담은 양을 고르면 섭취량에 더해집니다" }
        let unknown = items.filter { FoodNutrients.per100g($0.name) == nil }.map(\.name)
        if !unknown.isEmpty { text += "\n영양표에 없는 재료는 셈에서 뺍니다: " + unknown.joined(separator: ", ") }
        return text
    }

    /// 넣은 숫자 — 1 이상 `max` 이하만.
    static func number(_ text: String, max: Double) -> Double? {
        guard let value = Double(text.trimmingCharacters(in: .whitespaces)), value >= 1, value <= max else { return nil }
        return value
    }
}
