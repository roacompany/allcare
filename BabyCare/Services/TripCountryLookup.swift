import Foundation
import MapKit

/// 도시가 있는 나라(ISO 3166-1 두 글자) — 모르면 nil(254 가 · 「지금은 일본 여행만 만들 수 있어요」).
protocol TripCountryLooking: Sendable {
    func countryCode(of city: String) async -> String?
}

enum TripCountryLookups {
    /// UI 시험은 지도를 묻지 않는다(망 없이 돌고, 모르면 막지 않는다).
    static func standard() -> TripCountryLooking {
        CommandLine.arguments.contains("UI_TESTING") ? NoCountryLookup() : AppleMapsCountryLookup()
    }
}

struct NoCountryLookup: TripCountryLooking {
    func countryCode(of city: String) async -> String? { nil }
}

/// 먼저 온 답 — 늦은 쪽은 기다리지 않는다. 작업 묶음(withTaskGroup)은 그만두게 한 일도 끝날 때까지 기다려서,
/// 지도가 그만두라는 말을 듣지 않으면 3초 상한이 서지 않았다(검토 2026-12-22).
enum FirstAnswer {
    static func within<T: Sendable>(seconds: Double, _ operation: @escaping @Sendable () async -> T?) async -> T? {
        let gate = FirstAnswerGate<T>()
        return await withCheckedContinuation { continuation in
            let timer = Task {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                await gate.finish(continuation, with: nil)
            }
            Task {
                let value = await operation()
                timer.cancel()
                await gate.finish(continuation, with: value)
            }
        }
    }
}

/// 답을 한 번만 돌려준다 — 늦게 온 답은 버린다(같은 continuation 을 두 번 부르면 앱이 멈춘다).
private actor FirstAnswerGate<T: Sendable> {
    private var done = false

    func finish(_ continuation: CheckedContinuation<T?, Never>, with value: T?) {
        guard !done else { return }
        done = true
        continuation.resume(returning: value)
    }
}

/// 애플 지도 — 키도 결제도 없다. 못 찾거나 3초 안에 답이 없으면 nil(막지 않는다).
struct AppleMapsCountryLookup: TripCountryLooking {
    func countryCode(of city: String) async -> String? {
        await FirstAnswer.within(seconds: 3) { await Self.search(city) }
    }

    @MainActor
    private static func search(_ city: String) async -> String? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = city
        request.resultTypes = .address
        do {
            guard let item = try await MKLocalSearch(request: request).start().mapItems.first else { return nil }
            if #available(iOS 26, *) {
                return item.addressRepresentations?.region?.identifier
            }
            return item.placemark.isoCountryCode
        } catch {
            logSilent("여행지 나라 찾기 실패", error: error, logger: AppLogger.travel)
            return nil
        }
    }
}

/// 여행지 칸의 도시마다 나라를 묻고 기억한다 — 여행 만들기 · 수정 창 하나에 하나.
/// 자주 가는 일본 도시(TripCityList.common)는 묻지 않고, 묻는 중인 도시는 다시 묻지 않는다.
@MainActor @Observable
final class TripCountryChecker {
    /// 도시 → 나라(대문자 두 글자) — 답을 못 받은 도시는 없다(= 막지 않는다).
    private(set) var countries: [String: String] = [:]
    @ObservationIgnored private var asking: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let lookup: TripCountryLooking

    init(lookup: TripCountryLooking = TripCountryLookups.standard()) {
        self.lookup = lookup
    }

    func check(_ cities: [String]) {
        for city in cities where countries[city] == nil && asking[city] == nil {
            if TripCityList.common.contains(city) {
                countries[city] = "JP"
                continue
            }
            asking[city] = Task { [lookup] in
                if let code = await lookup.countryCode(of: city) {
                    self.countries[city] = code.uppercased()
                }
                self.asking[city] = nil
            }
        }
    }

    /// 「만들기」 전에 — 묻는 중인 도시의 답을 기다린다(지도는 3초에 끊긴다).
    func settle(_ cities: [String]) async {
        for city in cities {
            await asking[city]?.value
        }
    }
}
