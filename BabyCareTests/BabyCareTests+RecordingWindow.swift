import XCTest
import SwiftUI
@testable import BabyCare

// MARK: - 기록 창은 다른 창에 밀려나지 않는다

/// 🩸 2026-12-21: 체온을 넣어 두고 투약을 저장하면, 뒤 화면이 「다음 투약 알림」을 묻느라 기록 창이 닫히고 체온이 말없이 사라졌다.
/// 화면 부품을 실제로 띄워 잰다 — 무엇이 떠 있나는 UIKit 에 묻는다.
@MainActor
final class RecordingWindowTests: XCTestCase {
    @Observable
    final class Screen {
        var isOpen = false
        var failure: String?
    }

    /// 앱과 같은 차례 — 알림 창을 띄우는 뒤 화면 위에 기록 창이 뜬다.
    private struct Behind: View {
        @Bindable var screen: Screen
        let vm: ActivityViewModel
        /// 기록하기의 건강 칸인가 — 넣던 것이 남아 창이 남을 때만 투약 칸이 스스로 묻는다.
        /// 빠른 기록 창과 넣던 것이 없는 기록하기는 저장하면 닫히므로 창에서 묻지 않는다(닫히며 물음이 사라진다).
        let holdsHealthForm: Bool

        var body: some View {
            Color.white
                .sheet(isPresented: $screen.isOpen) {
                    Group {
                        if holdsHealthForm {
                            HealthRecordView(selectedHealthType: .constant(.medication))
                                .environment(AppState.shared.baby)
                                .environment(AppState.shared.auth)
                                .environment(AppState.shared.product)
                        } else {
                            Color.white
                        }
                    }
                    .unsavedInputGuard(isAsking: .constant(false)) {}
                    .environment(vm)   // 맥(27.3)에서 뜨는 창은 뒤 화면의 것을 물려받지 못한다
                }
                .failureAlert($screen.failure)
                .medicationQuestion(vm, babyName: "하나", isOnTop: !vm.isRecordingWindowOpen)
                .environment(vm)
        }
    }

    private var window: UIWindow?
    private let screen = Screen()
    private let vm = ActivityViewModel(firestoreService: MockActivityFirestore(), badges: BadgeAwarder(
        makeEvaluator: { BadgeEvaluator(firestoreService: MockBadgeFirestore()) }, celebrate: { _ in }))
    private var wasPrompted: Any?

    override func setUp() async throws {
        wasPrompted = UserDefaults.standard.object(forKey: MedicationReminderPromptPolicy.promptedKey)
        UIView.setAnimationsEnabled(false)
    }

    override func tearDown() async throws {
        window?.rootViewController?.dismiss(animated: false)
        window?.isHidden = true
        window = nil
        UIView.setAnimationsEnabled(true)
        UserDefaults.standard.set(wasPrompted, forKey: MedicationReminderPromptPolicy.promptedKey)
    }

    private func openWindow(holdsHealthForm: Bool = true) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Behind(screen: screen, vm: vm, holdsHealthForm: holdsHealthForm))
        window.isHidden = false
        self.window = window
        screen.isOpen = true
        await waitUntil("기록 창이 뜬다") { self.shown.count == 1 && self.vm.isRecordingWindowOpen }
    }

    /// 지금 떠 있는 창 — 아래부터.
    private var shown: [UIViewController] {
        var found: [UIViewController] = []
        var top = window?.rootViewController
        while let next = top?.presentedViewController {
            found.append(next)
            top = next
        }
        return found
    }

    private var isAlertShown: Bool { shown.last is UIAlertController }

    private func waitUntil(_ what: String, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), what)
    }

    /// 뜰 것이 있으면 뜨고도 남을 동안.
    private func settle() async { try? await Task.sleep(for: .milliseconds(700)) }

    func testFailureBehind_waitsUntilTheWindowCloses() async throws {
        try await openWindow()
        screen.failure = "지우지 못했습니다"
        await settle()
        XCTAssertTrue(screen.isOpen, "뒤 화면의 알림 창이 기록 창을 닫았다")
        XCTAssertFalse(isAlertShown)

        screen.isOpen = false
        await waitUntil("창이 닫히면 까닭이 뜬다") { self.isAlertShown }
        XCTAssertEqual(screen.failure, "지우지 못했습니다")
    }

    /// 체온을 넣어 두고 투약을 저장했다 — 넣던 것이 남아 창이 남으므로 창 위에서 바로 묻는다.
    func testMedicationQuestion_isAskedOverTheWindowThatStays() async throws {
        try await openWindow()
        vm.temperatureInput = "38.5"
        vm.medicationPromptPending = true
        await waitUntil("창 위에서 묻는다") { self.shown.count == 2 && self.isAlertShown }
        await settle()
        XCTAssertTrue(screen.isOpen, "묻느라 기록 창이 닫혔다")
    }

    /// 넣던 것이 없으면 기록하기도 저장하면 닫힌다 — 창에서 물으면 닫히며 물음이 사라진다(한 번만 묻는 물음이 그대로 소비된다).
    func testMedicationQuestion_waitsWhenTheWindowWillClose() async throws {
        try await openWindow()
        vm.medicationPromptPending = true
        await settle()
        XCTAssertFalse(isAlertShown, "닫힐 창에서 물었다")

        screen.isOpen = false
        await waitUntil("닫힌 뒤에 묻는다") { self.isAlertShown }
    }

    func testMedicationQuestion_waitsForTheQuickWindow() async throws {
        try await openWindow(holdsHealthForm: false)
        vm.medicationPromptPending = true
        await settle()
        XCTAssertTrue(screen.isOpen)
        XCTAssertFalse(isAlertShown)

        screen.isOpen = false
        await waitUntil("닫힌 뒤에 묻는다") { self.isAlertShown }
    }

    /// 위젯의 기록 단추는 적던 창을 새 창으로 바꾸지 않는다.
    func testIsTypingInWindow_onlyWhileOpenWithInput() async throws {
        try await openWindow()
        XCTAssertFalse(vm.isTypingInWindow)
        vm.temperatureInput = "38.5"
        XCTAssertTrue(vm.isTypingInWindow)

        screen.isOpen = false
        await waitUntil("창이 닫힌다") { !self.vm.isRecordingWindowOpen }
        XCTAssertFalse(vm.isTypingInWindow)
    }

    /// 🩸 일기를 쓰다가 위젯의 수유 단추를 누르면 일기 창이 기록 창으로 바뀌고 쓰던 글이 사라졌다.
    func testIsTypingInWindow_countsTheDiaryBeingWritten() {
        let app = AppState.shared
        app.diary.startNewEntry()
        defer { app.diary.reset() }
        XCTAssertFalse(app.isTypingInWindow, "열기만 했다")
        app.diary.content = "오늘 처음으로 뒤집었다"
        XCTAssertTrue(app.isTypingInWindow)
    }

    func testIsTypingInWindow_countsTheRecordingWindow() {
        let app = AppState.shared
        let window = UUID()
        app.activity.openWindows.insert(window)
        defer {
            app.activity.openWindows.remove(window)
            app.activity.resetForm()
        }
        XCTAssertFalse(app.isTypingInWindow, "열기만 했다")
        app.activity.temperatureInput = "38.5"
        XCTAssertTrue(app.isTypingInWindow)
    }
}
