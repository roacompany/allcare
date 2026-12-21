import FirebaseFirestore
import Foundation

/// TodoViewModel 이 의존하는 할 일 R/W narrow protocol (ISP).
protocol TodoFirestoreProviding: Sendable {
    func saveTodo(_ todo: TodoItem, userId: String) async throws
    func fetchTodos(userId: String) async throws -> [TodoItem]
    func fetchCompletedTodos(userId: String) async throws -> [TodoItem]
    /// 서버 답을 기다린다(거부와 `.timedOut` 을 던진다).
    func deleteTodo(_ todoId: String, userId: String) async throws
}

extension FirestoreService: TodoFirestoreProviding {}

extension FirestoreService {
        // MARK: - Todo

    func saveTodo(_ todo: TodoItem, userId: String) async throws {
        let ref = db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.todos)
            .document(todo.id)
        try ref.setData(from: todo)
    }

    func fetchTodos(userId: String) async throws -> [TodoItem] {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.todos)
            .whereField("isCompleted", isEqualTo: false)
            .order(by: "createdAt", descending: true)
            .limit(to: 50)
            .getDocuments()
        return decodeDocuments(snapshot.documents, as: TodoItem.self)
    }

    func fetchCompletedTodos(userId: String) async throws -> [TodoItem] {
        let snapshot = try await db.collection(FirestoreCollections.users)
            .document(userId)
            .collection(FirestoreCollections.todos)
            .whereField("isCompleted", isEqualTo: true)
            .order(by: "createdAt", descending: true)
            .limit(to: 50)
            .getDocuments()
        return decodeDocuments(snapshot.documents, as: TodoItem.self)
    }

    func deleteTodo(_ todoId: String, userId: String) async throws {
        try await deleteConfirmed(
            db.collection(FirestoreCollections.users)
                .document(userId)
                .collection(FirestoreCollections.todos)
                .document(todoId)
        )
    }
}
