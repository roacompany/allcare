import Foundation

/// 규칙의 근거 — 화면에 출처와 확인일을 같이 보여 준다(확인 안 된 건 안내하지 않는다).
struct TripRuleSource: Hashable, Sendable {
    let title: String
    let url: URL
    /// 마지막으로 원문을 연 날 — "yyyy.MM.dd".
    let checkedOn: String
    /// 원문을 직접 못 열었을 때 어떻게 확인했는지 등.
    let note: String?
}

/// 규칙 키 — 할 일 id 의 앞부분이라 바꾸면 저장된 완료 체크가 풀린다(영구 계약).
enum TripRuleKey: String, Hashable, Sendable, CaseIterable {
    case bassinet
    case infantMeal = "infant_meal"
    case solidsQuarantine = "solids_quarantine"
    case liquidsOnboard = "liquids_onboard"
    case carSeat = "car_seat"
    case hotelCrib = "hotel_crib"
    case airlineInfant = "airline_infant"
}

/// 규칙 카드 한 장 — 문구는 출처 원문에서 옮긴 것만.
struct TripRuleCard: Hashable, Sendable {
    let key: TripRuleKey
    let title: String
    let summary: String
    let exception: String?
    let penalty: String?
    let sources: [TripRuleSource]
}

/// 규칙 카탈로그 v1 — 설계서 §5. 숫자를 바꾸려면 출처를 다시 열고 checkedOn 을 같이 고친다.
/// 출처는 그날 직접 열어 문장을 확인한 쪽만 단다(2026-12-21 다시 확인 · 열지 못한 대한항공 서비스 안내는 달지 않는다 · 53).
/// note 는 고객에게 보이지 않는 칸이다 — 작업 메모를 적지 말 것.
enum TripRuleCatalog {
    static let koreanAir = "KE"
    static let bassinetMaxHeightCm: Double = 75
    static let bassinetMaxWeightKg: Double = 11
    static let bassinetDeadlineHours = 48
    static let infantMealDeadlineHours = 24

    private static func url(_ s: String) -> URL {
        guard let u = URL(string: s) else { preconditionFailure("규칙 출처 주소가 잘못됐다: \(s)") }
        return u
    }

    private static let checkedOn = "2026.12.21"

    /// 대한항공 뉴스룸(2023-07-31 · 2025-03-10 고침) — 「비행기 출발 48시간 전」 · 「몸무게 11㎏이하, 키 75㎝ 이하」 · 「출발 24시간 전까지」 · 국제선.
    private static let koreanAirInfantNews = TripRuleSource(
        title: "대한항공 뉴스룸: 만 24개월 미만 아기와 여행할 때",
        url: url("https://news.koreanair.com/%EB%A7%8C-24%EA%B0%9C%EC%9B%94-%EB%AF%B8%EB%A7%8C-%EC%95%84%EA%B8%B0%EB%9E%91-%EC%97%AC%ED%96%89%EA%B0%88-%EB%95%8C-%EC%95%8C%EC%95%84%EB%91%90%EB%A9%B4-%EC%A2%8B%EC%9D%80-%EB%8C%80%ED%95%9C%ED%95%AD/"),
        checkedOn: checkedOn, note: nil)
    /// 대한항공 뉴스룸(2019-08-08 · 2025-03-10 고침) — 「이유식 및 유아용 주스」 · 「출발 24시간 전까지」.
    private static let koreanAirMealNews = TripRuleSource(
        title: "대한항공 뉴스룸: 유아 동반 해외여행",
        url: url("https://news.koreanair.com/%EC%97%AC%ED%96%89%EC%A0%84%EC%B2%B4%ED%81%AC-%E2%91%A4-%EC%9C%A0%EC%95%84%EB%8F%99%EB%B0%98-%EC%96%B4%EB%A5%B4%EC%8B%A0-%ED%95%B4%EC%99%B8%EC%97%AC%ED%96%89%EB%8F%84-%EA%B1%B1%EC%A0%95%EC%97%86/"),
        checkedOn: checkedOn, note: nil)

    static func card(_ key: TripRuleKey) -> TripRuleCard {
        switch key {
        case .bassinet:
            return TripRuleCard(
                key: key, title: "배시넷(기내 요람) 신청",
                summary: "대한항공 국제선은 출발 48시간 전까지 신청해요. 체중 11kg 이하, 키 75cm 이하 아기만 쓸 수 있어요.",
                exception: nil, penalty: nil, sources: [koreanAirInfantNews])
        case .infantMeal:
            return TripRuleCard(
                key: key, title: "유아식 신청",
                summary: "대한항공 국제선은 출발 24시간 전까지 유아식(이유식·유아용 주스)을 신청해요.",
                exception: nil, penalty: nil, sources: [koreanAirInfantNews, koreanAirMealNews])
        case .solidsQuarantine:
            return TripRuleCard(
                key: key, title: "고기 든 이유식은 일본 반입 제한",
                summary: "고기가 든 식품은 수출국 정부의 검사증명서가 없으면 일본에 가져갈 수 없어요.",
                // 지정외 기준 3(가압 가열 살균)과 4(액체 · 상온 12개월)는 둘 중 하나만 맞으면 된다.
                exception: "일본 지정외 기준 둘 중 하나에 맞는 공장 제품만 돼요. 밀봉 용기에 담아 속까지 고온·고압으로 살균한 것, 또는 액체가 든 밀봉 용기를 뜯지 않고 상온에서 12개월 이상 둘 수 있는 것이에요. 지퍼나 집게로 여닫는 봉지는 밀봉 용기가 아니에요. 검역소가 요구하면 서류를 보여 줘요.",
                penalty: "300만 엔 이하 벌금 또는 3년 이하 구금형",
                sources: [
                    TripRuleSource(title: "일본 동물검역소: 육류 제품 반입",
                                   url: url("https://www.maff.go.jp/aqs/tetuzuki/product/aq2.html"),
                                   checkedOn: checkedOn, note: nil),
                    TripRuleSource(title: "일본 동물검역소: 지정외 기준",
                                   url: url("https://www.maff.go.jp/aqs/tetuzuki/product/shiteigai.html"),
                                   checkedOn: checkedOn, note: nil)
                ])
        case .liquidsOnboard:
            return TripRuleCard(
                key: key, title: "유아식·분유 기내 반입",
                // 「단, 유아가 함께 여행하는 경우에 한함」(인천공항) · 고시 제6조② · 국제선 규칙(국내선은 제한 없음).
                summary: "아이와 함께 타면 유아식·분유는 100ml를 넘어도 비행에 필요한 양만큼 가져갈 수 있어요. 보안검색 때 검색요원에게 따로 보여 줘요.",
                exception: nil, penalty: nil,
                sources: [
                    TripRuleSource(title: "인천국제공항: 액체 및 젤류 예외 범위",
                                   url: url("https://www.airport.kr/ap_ko/949/subview.do"),
                                   checkedOn: checkedOn, note: nil),
                    TripRuleSource(title: "국토교통부 고시: 항공기 내 액체류 반입 운영 기준",
                                   url: url("https://www.law.go.kr/LSW/admRulInfoP.do?admRulSeq=2100000202075&chrClsCd=010201"),
                                   checkedOn: checkedOn, note: nil)
                ])
        case .carSeat:
            return TripRuleCard(
                key: key, title: "일본 렌터카 카시트",
                summary: "일본은 6세 미만 아이에게 카시트를 써야 해요(택시·버스에 탈 때는 면제). 렌터카 카시트는 미리 요청해요.",
                exception: nil, penalty: nil,
                sources: [
                    TripRuleSource(title: "JAF: 카시트 사용 기간",
                                   url: url("https://jaf.or.jp/common/kuruma-qa/category-accident/subcategory-rule/faq051"),
                                   checkedOn: checkedOn, note: nil),
                    // 26조의3의2 제3항 6호 「一般旅客自動車運送事業」 = 버스 · 택시(도로운송법 3조) — 렌터카는 면제가 아니다.
                    TripRuleSource(title: "e-Gov 법령: 도로교통법 시행령 26조의3의2",
                                   url: url("https://laws.e-gov.go.jp/law/335CO0000000270"),
                                   checkedOn: checkedOn, note: nil)
                ])
        case .hotelCrib:
            // 규칙이 아니라 챙기면 좋은 일 — 출처를 지어내지 않는다.
            return TripRuleCard(
                key: key, title: "숙소에 아기침대 요청",
                summary: "숙소마다 아기침대, 전자레인지·전기포트를 따로 요청하고 확인해요.",
                exception: nil, penalty: nil, sources: [])
        case .airlineInfant:
            // 다른 항공사 규칙 자료는 없다 — 대한항공 숫자를 옮겨 적지 않고, 물어보게만 한다(257).
            return TripRuleCard(
                key: key, title: "항공사에 배시넷과 유아식 신청 기한 묻기",
                summary: "대한항공이 아닌 편은 배시넷(기내 요람)과 유아식을 언제까지 신청하는지 항공사에 물어봐요.",
                exception: nil, penalty: nil, sources: [])
        }
    }
}
