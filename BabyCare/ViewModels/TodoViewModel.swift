import Foundation

@MainActor @Observable
final class TodoViewModel: OptimisticReplaceable, UserScoped {
    var todos: [TodoItem] = []
    var completedTodosCache: [TodoItem] = []
    var isLoading = false
    var isLoadingCompleted = false
    var showCompleted = false
    var errorMessage: String?
    var showAddTodo = false
    var editingTodo: TodoItem?

    // Form
    var title = ""
    var description = ""
    var dueDate: Date? = nil
    var hasDueDate = false
    var category: TodoItem.TodoCategory = .other
    var isRecurring = false
    var recurringInterval: TodoItem.RecurringInterval = .daily
    var selectedBabyId: String?

    private let firestoreService: TodoFirestoreProviding

    init(firestoreService: TodoFirestoreProviding = FirestoreService.shared) {
        self.firestoreService = firestoreService
    }

    // MARK: - Computed (상태 중복 제거)

    var pendingTodos: [TodoItem] {
        todos.filter { !$0.isCompleted }.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    var completedTodos: [TodoItem] {
        showCompleted ? completedTodosCache : []
    }

    /// 「지연됨」(기한이 지난 안 끝난 할 일) · 「할 일」(기한 전이거나 기한 없는 것) 칸 — 화면은 그릴 때 한 번 받아
    /// 그 목록으로 그리고 지운다. 🩸 2026-11-14 검토: 지울 때 칸을 다시 나누면, 그린 뒤 기한이 지난 할 일 때문에
    /// 번호가 밀려 다른 할 일이 지워진다.
    func sections(now: Date) -> (overdue: [TodoItem], upcoming: [TodoItem]) {
        Self.partition(pendingTodos, now: now)
    }

    /// 안 끝난 할 일을 「지연됨」과 「할 일」로 나눈다 — 한 할 일은 한 칸에만(전엔 지연된 것이 두 칸에 다 나왔다).
    /// 칸 안 순서는 넣은 순서(기한 순) 그대로.
    nonisolated static func partition(_ pending: [TodoItem], now: Date) -> (overdue: [TodoItem], upcoming: [TodoItem]) {
        var overdue: [TodoItem] = []
        var upcoming: [TodoItem] = []
        for todo in pending {
            if let due = todo.dueDate, due < now {
                overdue.append(todo)
            } else {
                upcoming.append(todo)
            }
        }
        return (overdue, upcoming)
    }

    var isFormValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - Add

    /// 캘린더의 앞날에서 새 할 일을 연다 — 마감일이 그날로 켜져 있다.
    func startAdding(dueDate: Date) {
        resetForm()
        hasDueDate = true
        self.dueDate = dueDate
    }

    // MARK: - Edit

    func startEditing(_ todo: TodoItem) {
        editingTodo = todo
        title = todo.title
        description = todo.description ?? ""
        dueDate = todo.dueDate
        hasDueDate = todo.dueDate != nil
        category = todo.category
        isRecurring = todo.isRecurring
        recurringInterval = todo.recurringInterval ?? .daily
        selectedBabyId = todo.babyId
        showAddTodo = true
    }

    func updateTodo(_ todo: TodoItem, userId: String) async {
        guard isFormValid else {
            errorMessage = "제목을 입력해주세요."
            return
        }

        var updated = todo
        updated.title = title.trimmingCharacters(in: .whitespaces)
        updated.description = description.isEmpty ? nil : description
        updated.dueDate = hasDueDate ? dueDate : nil
        updated.category = category
        updated.isRecurring = isRecurring
        updated.recurringInterval = isRecurring ? recurringInterval : nil

        let backup = todos
        let backupCompleted = completedTodosCache
        if updated.isCompleted {
            if let idx = completedTodosCache.firstIndex(where: { $0.id == updated.id }) {
                completedTodosCache[idx] = updated
            }
        } else {
            if let idx = todos.firstIndex(where: { $0.id == updated.id }) {
                todos[idx] = updated
            }
        }

        do {
            try await firestoreService.saveTodo(updated, userId: userId)
            resetForm()
            showAddTodo = false
        } catch {
            todos = backup
            completedTodosCache = backupCompleted
            errorMessage = "수정에 실패했습니다."
        }
    }

    // MARK: - CRUD

    func loadTodos(userId: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            todos = try await firestoreService.fetchTodos(userId: userId)
        } catch {
            logSilent("할 일을 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            errorMessage = "할 일을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    func toggleShowCompleted(userId: String) async {
        showCompleted.toggle()
        guard showCompleted, completedTodosCache.isEmpty else { return }
        isLoadingCompleted = true
        defer { isLoadingCompleted = false }
        do {
            completedTodosCache = try await firestoreService.fetchCompletedTodos(userId: userId)
        } catch {
            logSilent("완료된 할 일을 불러오지 못했습니다", error: error, logger: AppLogger.firestore)
            errorMessage = "완료된 할 일을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요."
            showCompleted = false
        }
    }

    func addTodo(userId: String) async {
        guard isFormValid else {
            errorMessage = "제목을 입력해주세요."
            return
        }

        let todo = TodoItem(
            title: title.trimmingCharacters(in: .whitespaces),
            description: description.isEmpty ? nil : description,
            dueDate: hasDueDate ? dueDate : nil,
            category: category,
            babyId: selectedBabyId,
            isRecurring: isRecurring,
            recurringInterval: isRecurring ? recurringInterval : nil
        )

        do {
            try await firestoreService.saveTodo(todo, userId: userId)
            todos.insert(todo, at: 0)

            if todo.dueDate != nil {
                NotificationService.shared.scheduleTodoReminder(todo: todo)
            }

            resetForm()
            showAddTodo = false
        } catch {
            logSilent("할 일 추가에 실패했습니다", error: error, logger: AppLogger.firestore)
            errorMessage = "할 일 추가에 실패했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    func toggleComplete(_ todo: TodoItem, userId: String) async {
        var updated = todo
        updated.isCompleted.toggle()
        updated.completedAt = updated.isCompleted ? Date() : nil

        // Optimistic update: move item between active and completed collections
        if updated.isCompleted {
            todos.removeAll { $0.id == todo.id }
            completedTodosCache.insert(updated, at: 0)
        } else {
            completedTodosCache.removeAll { $0.id == todo.id }
            todos.insert(updated, at: 0)
        }

        do {
            try await firestoreService.saveTodo(updated, userId: userId)

            if updated.isCompleted, todo.isRecurring, let interval = todo.recurringInterval {
                let newTodo = TodoItem(
                    title: todo.title,
                    description: todo.description,
                    dueDate: TodoItem.nextDueDate(from: todo.dueDate, interval: interval),
                    isCompleted: false,
                    category: todo.category,
                    babyId: todo.babyId,
                    isRecurring: todo.isRecurring,
                    recurringInterval: todo.recurringInterval,
                    createdAt: Date(),
                    completedAt: nil
                )
                do {
                    try await firestoreService.saveTodo(newTodo, userId: userId)
                    todos.append(newTodo)
                } catch {
                    logSilent("반복 할일 다음 occurrence 생성 실패", error: error, logger: AppLogger.todo)
                }
            }
        } catch {
            // Rollback
            if updated.isCompleted {
                completedTodosCache.removeAll { $0.id == updated.id }
                todos.insert(todo, at: 0)
            } else {
                todos.removeAll { $0.id == updated.id }
                completedTodosCache.insert(todo, at: 0)
            }
            errorMessage = "업데이트에 실패했습니다."
        }
    }

    /// 고른 것만 지운다 — 한꺼번에 빠지고, 안 된 것만 돌아온다. 돌려주는 글 = 안 된 까닭(nil = 다 지워졌다).
    func deleteTodos(_ asked: [TodoItem], userId: String) async -> String? {
        await withTaskGroup(of: Bool.self) { group in
            for todo in asked {
                group.addTask { await self.deleteTodo(todo, userId: userId) }
            }
            var allDeleted = true
            for await deleted in group where !deleted { allDeleted = false }
            return allDeleted ? nil : "할 일을 지우지 못했습니다. 잠시 후 다시 시도해 주세요."
        }
    }

    private func deleteTodo(_ todo: TodoItem, userId: String) async -> Bool {
        let list: ReferenceWritableKeyPath<TodoViewModel, [TodoItem]> = todo.isCompleted ? \.completedTodosCache : \.todos
        NotificationService.shared.cancelNotification(identifier: "todo-\(todo.id)")
        let rejection = await optimisticDelete(todo.id, in: list) {
            try await firestoreService.deleteTodo(todo.id, userId: userId)
        }
        guard rejection != nil else { return true }
        if !todo.isCompleted { NotificationService.shared.scheduleTodoReminder(todo: todo) }
        return false
    }

    func reset() {
        todos = []
        completedTodosCache = []
        showCompleted = false
        showAddTodo = false
        resetForm()
    }

    func resetForm() {
        title = ""
        description = ""
        dueDate = nil
        hasDueDate = false
        category = .other
        isRecurring = false
        recurringInterval = .daily
        selectedBabyId = nil
        errorMessage = nil
        editingTodo = nil
    }
}
