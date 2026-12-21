import Foundation

/// 그 나라 구급 번호(6 가 · 시안 TB-Sick-Ga). 번호를 바꾸려면 출처를 다시 열고 checkedOn 을 같이 고친다.
/// ⛔ 확인하지 않은 나라는 넣지 않는다 — 없는 나라는 번호를 지어내지 않고 면책만 보인다.
struct TripEmergencyNumber: Hashable, Sendable {
    let countryCode: String
    /// 「일본」.
    let countryName: String
    let number: String
    /// 「일본에서 구급차와 소방은 119예요」.
    let line: String
    /// 「일본정부관광국과 총무성 소방청」 — 확인한 곳.
    let sourceNames: String
    let sources: [TripRuleSource]
}

enum TripEmergencyCatalog {
    /// 일본정부관광국 한국어 안내(긴급 시 연락처 · 소방서 119)와 총무성 소방청 구급차 이용 가이드 한국어판(「구급차를 부르는 전화번호는 '119' 입니다」).
    static let japan = TripEmergencyNumber(
        countryCode: "JP", countryName: "일본", number: "119", line: "일본에서 구급차와 소방은 119예요",
        sourceNames: "일본정부관광국과 총무성 소방청",
        sources: [
            TripRuleSource(title: "일본정부관광국: 몸이 좋지 않을 때 도움이 되는 가이드",
                           url: url("https://www.jnto.go.jp/emergency/kor/mi_guide.html"),
                           checkedOn: "2026.12.21", note: nil),
            TripRuleSource(title: "총무성 소방청: 구급차 이용 가이드(한국어판)",
                           url: url("https://www.fdma.go.jp/publication/portal/items/portal001_fryer_korean.pdf"),
                           checkedOn: "2026.12.21", note: nil)
        ])

    static func number(for countryCode: String) -> TripEmergencyNumber? {
        countryCode.uppercased() == japan.countryCode ? japan : nil
    }

    private static func url(_ s: String) -> URL {
        guard let u = URL(string: s) else { preconditionFailure("구급 번호 출처 주소가 잘못됐다: \(s)") }
        return u
    }
}
