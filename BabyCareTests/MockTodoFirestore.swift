import Foundation
@testable import BabyCare

/// 할 일 저장소 대역 — 호출 기록 + 에러 주입.
final class MockTodoFirestore: TodoFirestoreProviding, @unchecked Sendable {
    var todosResponse: [TodoItem] = []
    var errorOnFetch: Error?
    var completedResponse: [TodoItem] = []
    /// 이 할 일을 지우면 던진다.
    var errorOnDelete: [String: Error] = [:]
    /// 지우기의 서버 답을 기다리는 사이 벌어지는 일.
    var whileWaiting: (@MainActor () -> Void)?

    /// 할 일을 누구의 자리에 물었나.
    private(set) var fetchUserIds: [String] = []
    private(set) var saveCalls: [TodoItem] = []
    private(set) var deleteCalls: [String] = []

    func saveTodo(_ todo: TodoItem, userId: String) async throws { saveCalls.append(todo) }
    func fetchTodos(userId: String) async throws -> [TodoItem] {
        fetchUserIds.append(userId)
        if let errorOnFetch { throw errorOnFetch }
        return todosResponse
    }
    func fetchCompletedTodos(userId: String) async throws -> [TodoItem] { completedResponse }

    func deleteTodo(_ todoId: String, userId: String) async throws {
        deleteCalls.append(todoId)
        await whileWaiting?()
        if let error = errorOnDelete[todoId] { throw error }
    }
}
