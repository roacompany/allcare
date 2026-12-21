import SwiftUI

// MARK: - 이유식 · 간식 기록 (2026-12-21 시안 V3)
// 이유식 = 만든 이유식 몇 통 + 먹은 몫 → 재료마다 g · 철분 · 단백질 · 열량. 먹은 g 은 하루 섭취량에 분유와 함께 더한다.
// 간식 = 이름과 양. 둘 다 먹은 모습과 알레르기를 함께 고른다. 고른 것이 없으면 「시각만 저장」.
// 새 끼니는 기록 창의 칸(`RecordForm`)에 적고, 고치기는 그 기록의 복사본에 적는다 — 화면은 `MealForm` 하나다.

/// 새 끼니 — 기록하기의 「이유식」 칸과 홈의 「이유식」 · 「간식」 단추가 같이 쓴다.
struct MealRecordView: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM
    @Environment(ProductViewModel.self) private var productVM

    @Binding var kind: Activity.ActivityType
    var onSaved: ((Activity) -> Void)? = nil

    @State private var saveFlow = RecordSaveFlow<Activity>()

    var body: some View {
        let fields = Binding(get: { activityVM.mealFields }, set: { activityVM.enterMeal($0) })
        MealForm(kind: $kind, fields: fields, editingId: nil, mealTime: activityVM.formStartTime(for: kind, babyId: babyVM.selectedBaby?.id)) {
            TimeAdjustmentSection(accentColor: MealStyle.accent, showEndTime: false, recordType: kind)
        }
        .safeAreaInset(edge: .bottom) {
            MealSaveBar(line: MealText.saveLine(fields.wrappedValue, kind: kind), isTimeOnly: fields.wrappedValue.isEmpty,
                        title: "저장", isSaving: saveFlow.isSaving) { save() }
        }
        .task(id: babyVM.selectedBaby?.id) { await loadHistory() }
        .duplicateQuestion(flow: $saveFlow, onSave: { save(confirmedDuplicate: true) })
        .productPicker(flow: $saveFlow, onSelect: { selected in
            Task {
                guard let userId = authVM.currentUserId else { return }
                await productVM.deductFromProduct(selected, userId: userId)
            }
        }, onFinished: { onSaved?($0) })
    }

    private func loadHistory() async {
        guard let currentUserId = authVM.currentUserId, let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        await activityVM.loadFoodHistory(userId: dataUserId, babyId: baby.id)
    }

    private func save(confirmedDuplicate: Bool = false) {
        guard let currentUserId = authVM.currentUserId, let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        let type = kind
        saveFlow.begin()
        Task {
            switch await activityVM.saveActivity(userId: dataUserId, currentUserId: currentUserId, babyId: baby.id,
                                                 type: type, confirmedDuplicate: confirmedDuplicate) {
            case .needsConfirm:
                saveFlow.askDuplicate()
            case .blocked:
                saveFlow.failed()
            case .saved(let saved):
                AnalyticsService.shared.trackEvent(AnalyticsEvents.feedRecordSave,
                                                   parameters: [AnalyticsParams.category: saved.type.rawValue])
                let candidates = await productVM.deductStockForActivity(type, userId: currentUserId)
                if let done = saveFlow.saved(saved, candidates: candidates) { onSaved?(done) }
            }
        }
    }
}

/// 홈의 「이유식」 · 「간식」 단추가 여는 창.
struct MealRecordSheet: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(\.dismiss) private var dismiss

    @State var kind: Activity.ActivityType
    var onSaved: (Activity) -> Void

    @State private var isAskingToClose = false

    var body: some View {
        NavigationStack {
            MealRecordView(kind: $kind, onSaved: { saved in
                onSaved(saved)
                dismiss()
            })
            .navigationTitle(kind.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") {
                        if activityVM.hasUnsavedInput { isAskingToClose = true } else { dismiss() }
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .interactiveDismissDisabled(activityVM.hasUnsavedInput)
        .unsavedInputGuard(isAsking: $isAskingToClose, close: { dismiss() })
        // 창이 뜰 때 시각을 「지금」부터 — 앞서 닫은 때의 시각이 남아 몇 시간 전으로 열리지 않게(기록하기와 같다)
        .onAppear { activityVM.refreshBaseTime() }
    }
}

/// 적은 끼니 고치기 — 같은 창에서 먹은 것 · 양 · 반응 · 시각을 모두 고친다(점검표 17 · 18).
struct MealEditSheet: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM
    @Environment(\.dismiss) private var dismiss

    let activity: Activity
    let onSave: (Activity) -> Void
    let onDelete: (Activity) -> Void

    @State private var kind: Activity.ActivityType
    @State private var fields: MealFields
    @State private var startTime: Date
    @State private var isAskingToClose = false
    @State private var deleting: Activity?

    init(activity: Activity, onSave: @escaping (Activity) -> Void, onDelete: @escaping (Activity) -> Void) {
        self.activity = activity
        self.onSave = onSave
        self.onDelete = onDelete
        _kind = State(initialValue: activity.type)
        _fields = State(initialValue: MealFields(record: activity))
        _startTime = State(initialValue: activity.startTime)
    }

    private var isChanged: Bool { fields != MealFields(record: activity) || startTime != activity.startTime }

    var body: some View {
        NavigationStack {
            MealForm(kind: $kind, fields: $fields, editingId: activity.id, mealTime: startTime, showsKindPicker: false) {
                DatePicker("먹인 시각", selection: $startTime, in: ...max(Date(), activity.startTime),
                           displayedComponents: [.date, .hourAndMinute])
                    .font(.subheadline)
                    .environment(\.locale, Locale(identifier: "ko_KR"))
            }
            .safeAreaInset(edge: .bottom) {
                MealSaveBar(line: MealText.saveLine(fields, kind: kind), isTimeOnly: fields.isEmpty,
                            title: "고치기", isSaving: false) { save() }
            }
            .navigationTitle("\(kind.displayName) 고치기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { if isChanged { isAskingToClose = true } else { dismiss() } }
                        .foregroundStyle(.secondary)
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("지우기", role: .destructive) { deleting = activity }
                        .foregroundStyle(.red)
                }
            }
        }
        .interactiveDismissDisabled(isChanged)
        .confirmationDialog("고친 것을 버리고 닫을까요?", isPresented: $isAskingToClose, titleVisibility: .visible) {
            Button("닫기", role: .destructive) { dismiss() }
            Button("취소", role: .cancel) {}
        }
        .deleteQuestion($deleting, text: DeleteQuestion.record) { record in
            dismiss()
            onDelete(record)
        }
        .task(id: activity.babyId) { await loadHistory() }
    }

    /// 고친 재료의 「처음」을 다시 세려고 — 지난 끼니를 받는다(새 끼니 창과 같다).
    private func loadHistory() async {
        guard let currentUserId = authVM.currentUserId, let baby = babyVM.selectedBaby, baby.id == activity.babyId else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        await activityVM.loadFoodHistory(userId: dataUserId, babyId: baby.id)
    }

    private func save() {
        var updated = activity
        updated.startTime = startTime
        // 지난 기록을 모르면 앞서 붙인 「처음」 중 지금도 먹은 것만 남긴다(바꾼 재료에 옛 「처음」이 남지 않게)
        let newFoods = activityVM.newFoods(of: fields, type: kind, at: startTime, editing: activity.id)
            ?? fields.keptNewFoods(activity.foodNewIngredients, for: kind)
        fields.write(into: &updated, newFoods: newFoods)
        onSave(updated)
        dismiss()
    }
}

// MARK: - 창의 몸통

enum MealStyle {
    static let accent = Color(Activity.ActivityType.feedingSolid.emphasisColor)
    static let snackAmounts = ["조금", "반 개", "1개", "한 줌"]
    static let snackGroups: [(name: String, foods: [String])] = [
        ("과일", ["바나나", "사과", "배", "딸기", "블루베리", "귤"]),
        ("그 밖에", ["떡뻥", "요거트", "치즈", "퓨레", "빵", "고구마말랭이", "쌀과자"])
    ]
}

/// 끼니 창의 몸통 — 새 끼니와 고치기가 같이 쓴다. 시각 줄은 부르는 쪽이 준다.
struct MealForm<TimeRow: View>: View {
    @Environment(ActivityViewModel.self) private var activityVM
    @Environment(HealthViewModel.self) private var healthVM
    @Environment(BabyViewModel.self) private var babyVM
    @Environment(AuthViewModel.self) private var authVM

    @Binding var kind: Activity.ActivityType
    @Binding var fields: MealFields
    /// 고치는 기록 — 「최근 먹인 것」을 띄우지 않는다.
    let editingId: String?
    let mealTime: Date
    var showsKindPicker = true
    @ViewBuilder let timeRow: TimeRow

    @State private var isPicking = false
    @State private var isMakingBatch = false
    @State private var snackGroup: String?
    @State private var isTypingSnack = false
    @State private var typedSnack = ""
    @FocusState private var isSnackFieldFocused: Bool
    @State private var suggestedAllergy: AllergyRecord?
    @State private var allergyFailure: String?

    private var accent: Color { MealStyle.accent }
    private var history: MealHistory { activityVM.mealHistory }
    private var isNew: Bool { editingId == nil }
    private var foods: [String] { fields.foods(for: kind) }

    /// 알레르기로 적어 둔 재료 — 건강 탭의 알레르기 기록과 지난 끼니에서 고른 재료.
    private var allergyFoods: Set<String> {
        var names = Set(healthVM.allergyRecords.flatMap { MealHistory.foods(in: $0.allergenName) }.map(FoodNutrients.canonicalName))
        names.formUnion(history.allergyFoods)
        return names
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if showsKindPicker {
                        Picker("종류", selection: $kind) {
                            Text("이유식").tag(Activity.ActivityType.feedingSolid)
                            Text("간식").tag(Activity.ActivityType.feedingSnack)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("meal.kind")
                    }
                    timeRow
                    if kind == .feedingSolid { solidSection } else { snackSection }
                    reactionSection
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: fields.allergy) { _, isOn in
                guard isOn else { return }
                if foods.count == 1, fields.allergyIngredients == nil { fields.allergyIngredients = foods }
                withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            // 먹은 것을 바꾸면 빠진 재료의 알레르기 고름을 지운다 — 보이지 않는 재료가 저장되지 않게
            .onChange(of: foods) { _, _ in
                let kept = fields.chosenAllergy(for: kind)
                if kept != fields.allergyIngredients { fields.allergyIngredients = kept }
            }
        }
        .sheet(isPresented: $isMakingBatch) {
            MealBatchEditor(history: history, allergyFoods: allergyFoods) { batch in
                fields.servings.append(FoodServing(batch: batch, count: 1))
                isPicking = false
            }
        }
        .sheet(item: $suggestedAllergy) { record in
            AllergyAutoSuggestSheet(suggestedRecord: record) { confirmed in await saveAllergy(confirmed) }
        }
        .failureAlert($allergyFailure)
    }

    private static var bottomID: String { "meal.bottom" }

    // MARK: 이유식

    @ViewBuilder
    private var solidSection: some View {
        let recent = isNew && fields.servings.isEmpty ? history.recentMeals() : []
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                MealSectionTitle(title: "최근 먹인 것", note: "누르면 그대로 채워집니다")
                ForEach(recent, id: \.recordId) { meal in
                    Button { fields.servings = meal.servings } label: {
                        MealCard(title: MealText.servingsLine(meal.servings), detail: MealText.whenLabel(meal.at))
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                MealSectionTitle(title: "차린 것")
                Spacer()
                Button(isPicking ? "접기" : "+ 만든 것") { withAnimation { isPicking.toggle() } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityIdentifier("meal.pickBatch")
            }
            if fields.servings.isEmpty, !isPicking {
                if fields.foodName.isEmpty {
                    MealHint(text: "만든 이유식을 고르면 재료와 양이 채워집니다")
                } else {
                    MealHint(text: "적어 둔 것: " + [fields.foodName, fields.foodAmount].filter { !$0.isEmpty }.joined(separator: ", "))
                }
            }
            ForEach(Array(fields.servings.enumerated()), id: \.offset) { index, serving in
                servingRow(serving, at: index)
            }
            let allergy = allergyFoods
            let warned = foods.filter { MealHistory.isAllergyFood($0, among: allergy) }
            if !warned.isEmpty {
                Label("\(warned.joined(separator: ", "))\(Self.subjectParticle(warned.last ?? "")) 알레르기로 적어 둔 재료예요",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.red)
            }
            if isPicking { batchList }
        }

        VStack(alignment: .leading, spacing: 8) {
            MealSectionTitle(title: "얼마나 먹었나요")
            HStack(spacing: 8) {
                ForEach(MealShare.choices, id: \.share) { choice in
                    MealChip(text: choice.label, isSelected: fields.share == choice.share, color: accent) {
                        fields.share = fields.share == choice.share ? nil : choice.share
                    }
                }
            }
        }
    }

    private func servingRow(_ serving: FoodServing, at index: Int) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(serving.batch.name).font(.subheadline.weight(.semibold))
                Text(MealText.portionLine(serving.batch)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Button {
                    if serving.count > 1 { fields.servings[index].count -= 1 } else { fields.servings.remove(at: index) }
                } label: { Image(systemName: "minus.circle.fill").font(.title3) }
                    .accessibilityLabel("\(serving.batch.name) 하나 빼기")
                Text("\(serving.count)\(serving.batch.unit.label)").font(.subheadline.monospacedDigit()).frame(minWidth: 34)
                Button { fields.servings[index].count += 1 } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                    .accessibilityLabel("\(serving.batch.name) 하나 더")
            }
            .foregroundStyle(accent)
        }
        .padding(12)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var batchList: some View {
        let batches = history.batches(now: Date())
        VStack(alignment: .leading, spacing: 6) {
            ForEach(batches) { batch in
                Button {
                    if let i = fields.servings.firstIndex(where: { $0.batch.id == batch.id }) {
                        fields.servings[i].count += 1
                    } else {
                        fields.servings.append(FoodServing(batch: batch, count: 1))
                    }
                    withAnimation { isPicking = false }
                } label: {
                    MealCard(title: batch.name, detail: MealText.batchLine(batch))
                }
                .buttonStyle(.plain)
            }
            Button { isMakingBatch = true } label: {
                Label("새로 만든 것", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            .foregroundStyle(accent)
            .accessibilityIdentifier("meal.newBatch")
        }
    }

    // MARK: 간식

    @ViewBuilder
    private var snackSection: some View {
        let recent = isNew && fields.foodName.isEmpty ? history.recentSnacks() : []
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                MealSectionTitle(title: "최근 먹인 것", note: "누르면 그대로 채워집니다")
                ForEach(recent, id: \.recordId) { snack in
                    Button {
                        fields.foodName = snack.foods.joined(separator: ", ")
                        fields.foodAmount = snack.amount ?? ""
                    } label: {
                        MealCard(title: ([snack.foods.joined(separator: ", ")] + [snack.amount].compactMap { $0 }).joined(separator: " "),
                                 detail: MealText.whenLabel(snack.at))
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        let groups = snackGroups
        let selectedGroup = snackGroup ?? groups.first?.name
        let allergy = allergyFoods
        VStack(alignment: .leading, spacing: 10) {
            MealSectionTitle(title: "간식")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(groups, id: \.name) { group in
                        MealTab(text: group.name, isSelected: selectedGroup == group.name, color: accent) { snackGroup = group.name }
                    }
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(groups.first { $0.name == selectedGroup }?.foods ?? [], id: \.self) { food in
                    MealChip(text: food, isSelected: foods.contains(food), color: accent,
                             badge: MealHistory.isAllergyFood(food, among: allergy) ? "알레르기" : nil) { toggleSnack(food) }
                }
                MealChip(text: "직접 적기", isSelected: isTypingSnack, color: accent) {
                    isTypingSnack = true
                    isSnackFieldFocused = true
                }
            }
            if isTypingSnack {
                HStack(spacing: 8) {
                    TextField("간식 한 가지", text: $typedSnack)
                        .focused($isSnackFieldFocused)
                        .submitLabel(.done)
                        .onSubmit(addTypedSnack)
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    Button("담기", action: addTypedSnack)
                        .font(.subheadline.weight(.semibold))
                        .disabled(typedSnack.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if !foods.isEmpty {
                Text("고른 것: " + foods.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
            }
        }

        VStack(alignment: .leading, spacing: 8) {
            MealSectionTitle(title: "먹은 양")
            HStack(spacing: 8) {
                ForEach(MealStyle.snackAmounts, id: \.self) { amount in
                    MealChip(text: amount, isSelected: fields.foodAmount == amount, color: accent) {
                        fields.foodAmount = fields.foodAmount == amount ? "" : amount
                    }
                }
            }
        }
    }

    /// 「먹은 간식」(먹인 적 있는 것)이 먼저 — 처음이면 과일부터.
    private var snackGroups: [(name: String, foods: [String])] {
        let eaten = history.eatenSnacks
        return (eaten.isEmpty ? [] : [("먹은 간식", eaten)]) + MealStyle.snackGroups
    }

    private func toggleSnack(_ food: String) {
        var list = foods
        if let i = list.firstIndex(of: food) { list.remove(at: i) } else { list.append(food) }
        fields.foodName = list.joined(separator: ", ")
    }

    private func addTypedSnack() {
        let name = typedSnack.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !foods.contains(name) { fields.foodName = (foods + [name]).joined(separator: ", ") }
        typedSnack = ""
        isTypingSnack = false
        isSnackFieldFocused = false
    }

    // MARK: 먹은 모습 · 알레르기

    private var reactionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MealSectionTitle(title: "먹은 모습")
            HStack(spacing: 8) {
                ForEach([Activity.FoodReaction.good, .normal, .refused], id: \.self) { reaction in
                    MealChip(text: reaction.displayName, isSelected: fields.appetite == reaction, color: accent, isWide: true) {
                        fields.appetite = fields.appetite == reaction ? nil : reaction
                    }
                }
            }
            MealChip(text: "알레르기 반응", isSelected: fields.allergy, color: .red, isWide: true) {
                withAnimation { fields.allergy.toggle() }
                if !fields.allergy { fields.allergyIngredients = nil }
            }
            .accessibilityIdentifier("meal.allergy")
            if fields.allergy { allergyBox }
        }
    }

    private var allergyBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("어느 재료 때문인 것 같나요?").font(.subheadline.weight(.semibold))
            FlowLayout(spacing: 8) {
                ForEach(foods, id: \.self) { food in
                    MealChip(text: food, isSelected: fields.allergyIngredients?.contains(food) == true, color: .red) {
                        var chosen = fields.allergyIngredients ?? []
                        if let i = chosen.firstIndex(of: food) { chosen.remove(at: i) } else { chosen.append(food) }
                        fields.allergyIngredients = chosen
                    }
                }
                MealChip(text: "모르겠어요", isSelected: fields.allergyIngredients == [], color: .red) {
                    fields.allergyIngredients = fields.allergyIngredients == [] ? nil : []
                }
            }
            Text("고른 재료만 「먹이지 않기」로 두고, 같이 먹은 다른 재료는 「주의」로 둡니다.")
                .font(.caption).foregroundStyle(.secondary)
            Button { suggestedAllergy = allergyRecord() } label: {
                Text("건강 탭에 알레르기 기록하기")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            .foregroundStyle(.red)
        }
        .padding(12)
        .background(Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func allergyRecord() -> AllergyRecord? {
        guard let baby = babyVM.selectedBaby else { return nil }
        let chosen = fields.chosenAllergy(for: kind).flatMap { $0.isEmpty ? nil : $0 } ?? foods
        return AllergyRecord(babyId: baby.id, allergenName: chosen.joined(separator: ", "), reactionType: .other,
                             severity: .mild, date: mealTime, symptoms: [], note: nil)
    }

    private func saveAllergy(_ record: AllergyRecord) async {
        guard let currentUserId = authVM.currentUserId, let baby = babyVM.selectedBaby else { return }
        let dataUserId = babyVM.dataUserId(currentUserId: currentUserId) ?? currentUserId
        do {
            try await healthVM.saveAllergyRecord(record, userId: dataUserId, babyId: baby.id)
        } catch {
            allergyFailure = "알레르기 기록을 저장하지 못했습니다. \(error.localizedDescription)"
        }
    }

    /// 「달걀은」 · 「소고기는」 — 받침이 있으면 「은」.
    static func subjectParticle(_ word: String) -> String {
        guard let last = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else { return "은" }
        return (last.value - 0xAC00) % 28 == 0 ? "는" : "은"
    }
}

// MARK: - 작은 부품

struct MealSectionTitle: View {
    let title: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
            if let note { Text(note).font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

struct MealHint: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct MealCard: View {
    let title: String
    let detail: String
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(minHeight: 44)
        .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct MealChip: View {
    let text: String
    let isSelected: Bool
    let color: Color
    var badge: String?
    var isWide = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(text)
                if let badge {
                    Text(badge).font(.caption2.weight(.bold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.red.opacity(isSelected ? 0.35 : 0.15), in: Capsule())
                        .foregroundStyle(isSelected ? .white : .red)
                }
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: 40)
            .background(isSelected ? color : color.opacity(0.1), in: Capsule())
            .foregroundStyle(isSelected ? .white : color)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct MealTab: View {
    let text: String
    let isSelected: Bool
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text).font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).frame(minHeight: 34)
                .background(isSelected ? Color.primary.opacity(0.85) : Color(.systemGray6), in: Capsule())
                .foregroundStyle(isSelected ? Color(.systemBackground) : .secondary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// 저장 막대 — 이번 끼니 영양 한 줄 + 단추. 고른 것이 없으면 「시각만 저장」.
struct MealSaveBar: View {
    let line: String
    let isTimeOnly: Bool
    let title: String
    let isSaving: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(line).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .accessibilityIdentifier("meal.saveLine")
            if isTimeOnly {
                Button(action: action) {
                    Text(title == "저장" ? "시각만 저장" : title)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(MealStyle.accent, lineWidth: 1.5))
                }
                .foregroundStyle(MealStyle.accent)
                .disabled(isSaving)
            } else {
                SaveButton(isSaving: isSaving, isEnabled: true, title: title, icon: "checkmark.circle.fill",
                           color: MealStyle.accent, action: action)
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(.thinMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}
