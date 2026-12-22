import Foundation
import Security

@MainActor @Observable
final class AIAdviceViewModel: UserScoped {
    var messages: [ChatMessage] = []
    var inputText = ""
    var isLoading = false
    var errorMessage: String?

    private static let apiKeyKey = "ai_api_key"
    private let ask: AIService.Ask

    init(ask: @escaping AIService.Ask = AIService.ask) {
        self.ask = ask
    }

    var apiKey: String {
        get {
            // Keychain에서 먼저 읽고, 없으면 UserDefaults 마이그레이션 시도
            if let keychainValue = Self.loadFromKeychain(key: Self.apiKeyKey) {
                return keychainValue
            }
            // UserDefaults에 구 버전 키가 있으면 Keychain으로 마이그레이션
            if let legacyValue = UserDefaults.standard.string(forKey: Self.apiKeyKey),
               !legacyValue.isEmpty {
                Self.saveToKeychain(key: Self.apiKeyKey, value: legacyValue)
                UserDefaults.standard.removeObject(forKey: Self.apiKeyKey)
                return legacyValue
            }
            return ""
        }
        set {
            if newValue.isEmpty {
                Self.deleteFromKeychain(key: Self.apiKeyKey)
            } else {
                Self.saveToKeychain(key: Self.apiKeyKey, value: newValue)
            }
            // 혹시 남아있는 UserDefaults 잔여값 제거
            UserDefaults.standard.removeObject(forKey: Self.apiKeyKey)
        }
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Keychain Helpers

    private static func saveToKeychain(key: String, value: String) {
        let data = value.data(using: .utf8)!
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                     kSecAttrAccount as String: key,
                                     kSecValueData as String: data]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func loadFromKeychain(key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                     kSecAttrAccount as String: key,
                                     kSecMatchLimit as String: kSecMatchLimitOne,
                                     kSecReturnData as String: true]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteFromKeychain(key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                     kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }

    struct ChatMessage: Identifiable {
        let id = UUID()
        let role: Role
        let content: String
        let timestamp = Date()

        enum Role {
            case user, assistant
        }
    }

    // MARK: - Topics

    static let topics: [(icon: String, title: String, prompt: String)] = [
        (Activity.ActivityCategory.feeding.icon, "수유 조언", "신생아 수유에 대해 조언해주세요. 모유수유와 분유수유 팁을 알려주세요."),
        ("moon.zzz.fill", "수면 가이드", "아기 수면 교육과 수면 패턴에 대해 조언해주세요."),
        ("figure.2.and.child.holdinghands", "발달 상담", "아기 발달 이정표와 자극 놀이에 대해 알려주세요."),
        ("heart.text.clipboard.fill", "건강 정보", "아기 건강 관리와 일반적인 증상 대처법을 알려주세요."),
    ]

    private let baseSystemPrompt = """
    당신은 경험 많은 소아과 전문의이자 육아 상담가입니다.
    한국어로 답변하며, 아기를 키우는 부모에게 실용적이고 따뜻한 조언을 제공합니다.
    - 의학적으로 정확한 정보를 제공하세요.
    - 심각한 증상이 의심되면 반드시 병원 방문을 권유하세요.
    - 답변은 간결하고 읽기 쉽게 작성하세요.
    - 이모지를 적절히 사용해서 친근하게 답변하세요.
    """

    // MARK: - System Prompt Builder

    func buildSystemPrompt(baby: Baby?) -> String {
        guard let baby else { return baseSystemPrompt }
        let ageMonths = baby.ageInMonths()
        var context = "현재 상담 중인 아기 정보:\n"
        context += "- 이름: \(baby.name)\n"
        context += "- 나이: \(ageMonths)개월\n"
        context += "- 성별: \(baby.gender.displayName)\n"
        return baseSystemPrompt + "\n\n" + context
    }

    // MARK: - Send

    var currentBaby: Baby?
    /// 대화를 비울 때마다 오른다 — 묻는 사이 비웠거나 로그아웃했으면 그 답은 버린다.
    private var conversation = 0

    func send(_ text: String? = nil) async {
        let content = text ?? inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        guard hasAPIKey else {
            errorMessage = "API 키를 먼저 설정해주세요."
            return
        }

        let userMessage = ChatMessage(role: .user, content: content)
        messages.append(userMessage)
        inputText = ""
        let mine = conversation
        isLoading = true
        defer { if conversation == mine { isLoading = false } }
        errorMessage = nil

        do {
            let apiMessages = messages.map {
                AIService.Message(
                    role: $0.role == .user ? "user" : "assistant",
                    content: $0.content
                )
            }

            let response = try await ask(apiMessages, buildSystemPrompt(baby: currentBaby), apiKey)

            guard conversation == mine else { return }
            let filtered = AIGuardrailService.filter(response)
            messages.append(ChatMessage(role: .assistant, content: filtered))
        } catch {
            logSilent("AI 조언 요청 실패", error: error, logger: AppLogger.ml)
            guard conversation == mine else { return }
            errorMessage = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    func reset() {
        clearChat()
        inputText = ""
        currentBaby = nil
    }

    func clearChat() {
        conversation += 1
        isLoading = false
        messages.removeAll()
        errorMessage = nil
    }
}
