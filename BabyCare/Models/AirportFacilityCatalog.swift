import Foundation

/// 공항 시설 안내 — 수유실·기저귀 교환대 위치. 장소 추천이 아니라 시설 안내다(설계서 §7).
struct AirportFacility: Hashable, Sendable {
    struct Room: Hashable, Sendable {
        let line: String
        let sub: String?
    }

    let airportCode: String
    /// 화면에 쓰는 이름(예: 인천공항).
    let airportName: String
    let terminal: String
    let rooms: [Room]
    let diaper: String
    let caution: String?
    let source: TripRuleSource
}

/// 그 편이 쓰는 터미널 하나 — 자료가 없으면 facility 가 nil(「이 공항은 아직 정보가 없어요」).
struct AirportTerminalInfo: Hashable, Sendable, Identifiable {
    let airportCode: String
    /// 「인천공항 제2여객터미널」.
    let title: String
    let facility: AirportFacility?
    var id: String { "\(airportCode)-\(title)" }
}

/// 한 공항의 안내 — 규칙 칸 상자 · 일정 칸 「… 수유실 보기」 창. 15곳 밖이면 terminals 가 빈 배열.
struct AirportGuide: Hashable, Sendable, Identifiable {
    let code: String
    let terminals: [AirportTerminalInfo]
    var id: String { ([code] + terminals.map(\.id)).joined(separator: "|") }
    /// 터미널 하나 · 자료 없음이면 공항째로 「이 공항은 아직 정보가 없어요」.
    var name: String { TripEntryChoices.airportName(code) ?? code }
}

/// 고를 수 있는 공항 15곳(TripFlightEntry.manualAirports)을 터미널마다(5 · 조사 2026-12-21).
/// 출처는 그날 연 공항 공식 안내 · 공항 사이트가 자동 접속을 막아 못 연 터미널은 자료를 비워 둔다(지어내지 않는다).
/// 간사이 제1터미널만 11.4 자료(2024년 1월 기준)를 그대로 둔다 — 12.21 에는 사이트가 막혀 다시 확인하지 못했다.
enum AirportFacilityCatalog {
    static let checkedOn = "2026.12.21"

    struct Terminal: Sendable {
        let name: String
        /// 이 터미널을 쓰는 국내선 항공사 — nil = 국내선을 받지 않는다 · [] = 받지만 항공사를 모른다.
        let domestic: Set<String>?
        /// 이 터미널을 쓰는 국제선 항공사 — nil · [] 는 위와 같다.
        let international: Set<String>?
        let facility: AirportFacility?
    }

    struct Airport: Sendable {
        let code: String
        let name: String
        /// 두 공항이 같은 나라면 국내선(「KR」 · 「JP」).
        let country: String
        let terminals: [Terminal]
    }

    private static func source(_ title: String, _ url: String, checkedOn: String = checkedOn) -> TripRuleSource {
        guard let u = URL(string: url) else { preconditionFailure("공항 안내 주소가 잘못됐다: \(url)") }
        return TripRuleSource(title: title, url: u, checkedOn: checkedOn, note: nil)
    }

    /// 11.4 자료(공항 운영사가 쓴 안내 · 2024년 1월 기준) — 12.21 에는 공식 사이트가 자동 접속을 막아(HTTP 403) 다시 열지 못했다.
    private static let kansaiT1 = AirportFacility(
        airportCode: "KIX", airportName: "간사이공항", terminal: "제1터미널",
        rooms: [
            .init(line: "입국장 1층", sub: nil),
            .init(line: "출국장 4층", sub: nil),
            .init(line: "면세구역 가운데·북쪽 윙·남쪽 윙", sub: nil)
        ],
        diaper: "화장실마다 기저귀 교환대가 있어요",
        caution: "위치는 2024년 1월 기준이에요. 2025년 3월 리뉴얼 뒤 바뀌었을 수 있어요.",
        source: source("간사이공항 운영사 안내: 수유실 위치", "https://locally.matcha-jp.com/en/20690", checkedOn: "2026.11.04"))

            static let airports: [Airport] = [
        Airport(code: "ICN", name: "인천공항", country: "KR", terminals: [
            Terminal(name: "제1여객터미널", domestic: ["7C", "TW", "ZE", "YP", "WE", "MM", "ZG"], international: ["7C", "TW", "ZE", "YP", "WE", "MM", "ZG"],
                     facility: AirportFacility(
                airportCode: "ICN", airportName: "인천공항", terminal: "제1여객터미널",
                rooms: [
                    .init(line: "출국장 3층, 체크인 카운터 근처", sub: "D · K 카운터 부근"),
                    .init(line: "면세구역 3층, 탑승구 근처", sub: "25 · 29 · 45번 게이트"),
                    .init(line: "면세구역 4층", sub: "25번 게이트 부근"),
                    .init(line: "면세구역 탑승동 3층", sub: "119번 게이트 부근"),
                    .init(line: "입국장 1층", sub: "B · E 입국장 부근")
                ],
                diaper: "유아 휴게실마다 기저귀 갈이대가 있어요",
                caution: "공동운항편은 실제 터미널이 다를 수 있어요. 전자항공권에서 꼭 확인하세요.",
                source: source("인천공항 공식 안내", "https://www.airport.kr/ap_ko/949/subview.do"))),
            Terminal(name: "제2여객터미널", domestic: ["KE", "OZ", "LJ", "BX", "RS", "DL"], international: ["KE", "OZ", "LJ", "BX", "RS", "DL"],
                     facility: AirportFacility(
                airportCode: "ICN", airportName: "인천공항", terminal: "제2여객터미널",
                rooms: [
                    .init(line: "출국장 3층 동편 · 서편", sub: nil),
                    .init(line: "면세구역 3층, 탑승구 근처", sub: "221 · 231 · 243 · 257 · 268 · 278번 게이트"),
                    .init(line: "입국장 1층 동편 · 서편", sub: "동편 2곳 · 서편 1곳"),
                    .init(line: "일반 구역 지하 1층", sub: "버스터미널 동편 · 서편")
                ],
                diaper: "유아 휴게실마다 기저귀 갈이대가 있어요",
                caution: "공동운항편은 실제 터미널이 다를 수 있어요. 전자항공권에서 꼭 확인하세요.",
                source: source("인천공항 공식 안내", "https://www.airport.kr/ap_ko/949/subview.do")))
        ]),
        Airport(code: "GMP", name: "김포공항", country: "KR", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "GMP", airportName: "김포공항", terminal: "국내선",
                rooms: [
                    .init(line: "도착 로비 1층", sub: "도착장"),
                    .init(line: "도착 로비 1층 동편", sub: "롯데리아 옆"),
                    .init(line: "탑승 대기 구역 3층", sub: "14번 게이트 옆"),
                    .init(line: "3층 동편", sub: nil)
                ],
                diaper: "수유실마다 기저귀 갈이대가 있어요",
                caution: nil,
                source: source("김포공항 공식 안내", "https://www.airport.co.kr/gimpo/cms/frCon/index.do?MENU_ID=1440&CONTENTS_NO=2"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: AirportFacility(
                airportCode: "GMP", airportName: "김포공항", terminal: "국제선",
                rooms: [
                    .init(line: "출국장 4층 동편", sub: "일반대합실"),
                    .init(line: "면세구역 3층, 탑승구 근처", sub: "38번 · R1 게이트 옆"),
                    .init(line: "입국장 1층 동편", sub: "일반대합실")
                ],
                diaper: "휴게실마다 기저귀 갈이대와 유아 침대가 있어요",
                caution: nil,
                source: source("김포공항 공식 안내", "https://www.airport.co.kr/gimpo/cms/frCon/index.do?MENU_ID=1440&CONTENTS_NO=1")))
        ]),
        Airport(code: "PUS", name: "김해공항", country: "KR", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "PUS", airportName: "김해공항", terminal: "국내선",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "1번 출입구(게이트) 근처"),
                    .init(line: "탑승 대기 구역 2층", sub: "36번 탑승구 근처")
                ],
                diaper: "휴게실에 기저귀 갈이대가 있어요",
                caution: nil,
                source: source("김해공항 공식 안내", "https://www.airport.co.kr/gimhae/cms/frCon/index.do?MENU_ID=270&CONTENTS_NO=1"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: AirportFacility(
                airportCode: "PUS", airportName: "김해공항", terminal: "국제선",
                rooms: [
                    .init(line: "출국장 3층", sub: "KT 로밍센터 근처"),
                    .init(line: "면세구역 2층", sub: "4번 탑승구 · 네일숍 근처")
                ],
                diaper: "국제선 휴게실 시설 목록에는 기저귀 갈이대가 없어요",
                caution: "입국장 쪽 휴게실은 안내가 없어요.",
                source: source("김해공항 공식 안내", "https://www.airport.co.kr/gimhae/cms/frCon/index.do?MENU_ID=270&CONTENTS_NO=2")))
        ]),
        Airport(code: "CJU", name: "제주공항", country: "KR", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "CJU", airportName: "제주공항", terminal: "국내선",
                rooms: [
                    .init(line: "출발 로비 3층", sub: "출발 B 입구 왼편"),
                    .init(line: "탑승 대기 구역 2층", sub: "9번 탑승구 근처(국수나무 앞)"),
                    .init(line: "탑승 대기 구역 2층", sub: "3번 탑승구 근처(JDC 동편 면세점 뒤)"),
                    .init(line: "도착 로비 1층", sub: "돌랑돌랑 카페 왼편")
                ],
                diaper: "휴게실마다 기저귀 갈이대와 전자레인지가 있어요",
                caution: "06:00~23:00에 열고, 36개월 이하 아기와 임산부가 써요.",
                source: source("제주공항 공식 안내", "https://www.airport.co.kr/jeju/cms/frCon/index.do?MENU_ID=210&CONTENTS_NO=1"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: AirportFacility(
                airportCode: "CJU", airportName: "제주공항", terminal: "국제선",
                rooms: [
                    .init(line: "출국장 3층", sub: "국내선 출발 B 입구 왼편"),
                    .init(line: "면세구역", sub: "신라면세점 근처"),
                    .init(line: "입국장 1층", sub: "돌랑돌랑 카페 왼편")
                ],
                diaper: "휴게실마다 기저귀 갈이대와 전자레인지가 있어요",
                caution: "보안검색 전 두 곳은 국내선과 같이 써요. 06:00~23:00에 열어요.",
                source: source("제주공항 공식 안내", "https://www.airport.co.kr/jeju/cms/frCon/index.do?MENU_ID=210&CONTENTS_NO=2")))
        ]),
        Airport(code: "TAE", name: "대구공항", country: "KR", terminals: [
            Terminal(name: "여객청사", domestic: [], international: [],
                     facility: AirportFacility(
                airportCode: "TAE", airportName: "대구공항", terminal: "여객청사",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "일반대합실, 미팅 포인트 건너편")
                ],
                diaper: "휴게실에 기저귀 갈이대와 유아 침대가 있어요",
                caution: "보안검색 뒤 · 도착 쪽 휴게실은 안내가 없어요.",
                source: source("대구공항 공식 안내", "https://www.airport.co.kr/daegu/cms/frCon/index.do?MENU_ID=530")))
        ]),
        Airport(code: "CJJ", name: "청주공항", country: "KR", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "CJJ", airportName: "청주공항", terminal: "국내선",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "보안검색장 옆"),
                    .init(line: "탑승 대기 구역 2층 동편", sub: "인터넷 라운지 근처"),
                    .init(line: "도착 로비 1층 동편", sub: "일반대합실 엘리베이터 옆")
                ],
                diaper: "유아휴게실에 기저귀 갈이대가 있어요. 1·2층 청사 화장실에는 없어요.",
                caution: "보안검색 뒤에서는 화장실 안 기저귀 갈이대를 쓰라는 안내도 함께 있어요.",
                source: source("청주공항 공식 안내", "https://www.airport.co.kr/cheongju/cms/frCon/index.do?MENU_ID=230"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: nil)
        ]),
        Airport(code: "KIX", name: "간사이공항", country: "JP", terminals: [
            Terminal(name: "제1터미널", domestic: [], international: ["KE"],
                     facility: kansaiT1),
            Terminal(name: "제2터미널", domestic: [], international: [],
                     facility: nil)
        ]),
        Airport(code: "ITM", name: "이타미공항", country: "JP", terminals: [
            Terminal(name: "여객터미널", domestic: [], international: [],
                     facility: nil)
        ]),
        Airport(code: "UKB", name: "고베공항", country: "JP", terminals: [
            Terminal(name: "제1터미널", domestic: [], international: nil,
                     facility: nil),
            Terminal(name: "제2터미널", domestic: nil, international: [],
                     facility: nil)
        ]),
        Airport(code: "NRT", name: "나리타공항", country: "JP", terminals: [
            Terminal(name: "제1터미널", domestic: ["KE", "LJ", "BX", "RS", "ZG", "NH", "MM"], international: ["KE", "LJ", "BX", "RS", "ZG", "NH", "MM"],
                     facility: AirportFacility(
                airportCode: "NRT", airportName: "나리타공항", terminal: "제1터미널",
                rooms: [
                    .init(line: "출국장 4층", sub: "남쪽 윙 체크인 카운터 J 근처"),
                    .init(line: "출국장 4층", sub: "중앙 빌딩 식당가 3곳"),
                    .init(line: "출국장 2층", sub: "중앙 빌딩 서포트 센터 옆"),
                    .init(line: "면세구역 3층, 탑승구 근처", sub: "11·12번, 21·22번, 35번, 41번, 51·52번"),
                    .init(line: "면세구역 3층", sub: "중앙 빌딩 환승 보안 검색대 옆, 남쪽 윙 키즈 파크 옆"),
                    .init(line: "면세구역 2층", sub: "버스 탑승구 59A~C 대기실"),
                    .init(line: "면세구역 4층", sub: "제5 새틀라이트 가는 통로(57·58번 쪽)"),
                    .init(line: "탑승 대기 구역 2층", sub: "국내선 출발 게이트 A~I"),
                    .init(line: "입국장 1층, 세관 검사 전", sub: "남쪽 윙 수하물 찾는 곳 2곳"),
                    .init(line: "입국장 1층", sub: "북쪽 출구 N1 근처, 남쪽 출구 S2 근처")
                ],
                diaper: "베이비룸에 기저귀 교환대가 있어요",
                caution: nil,
                source: source("나리타공항 공식 안내", "https://www.narita-airport.jp/files/4aa23b2cfcd619b657f923238ef2cb3bf5ad631e621b5a0bb15351512b45200d"))),
            Terminal(name: "제2터미널", domestic: ["JL", "TW", "YP"], international: ["JL", "TW", "YP"],
                     facility: AirportFacility(
                airportCode: "NRT", airportName: "나리타공항", terminal: "제2터미널",
                rooms: [
                    .init(line: "출국장 3층", sub: "체크인 카운터 G 근처"),
                    .init(line: "면세구역 3층, 탑승구 근처", sub: "66번, 67·68번, 81·82번, 92번(새틀라이트 입구)"),
                    .init(line: "면세구역 2층", sub: "키즈 파크 옆(본관과 새틀라이트 사이), JAPAN FOOD HALL 옆"),
                    .init(line: "탑승 대기 구역 3층", sub: "국내선, 63·64번 쪽 통로"),
                    .init(line: "탑승 대기 구역 2층", sub: "국내선, 키즈 파크 옆"),
                    .init(line: "탑승 대기 구역 1층", sub: "국내선 버스 탑승구 G~I, N·P·R·S 근처"),
                    .init(line: "일반 구역 4층", sub: "식당가, 3층 가는 에스컬레이터 옆")
                ],
                diaper: "베이비룸에 기저귀 교환대가 있어요",
                caution: nil,
                source: source("나리타공항 공식 안내", "https://www.narita-airport.jp/files/c671afdbb9b9bda79be14d28ba4641657a8484d6ab23561033801a60334ebff7"))),
            Terminal(name: "제3터미널", domestic: ["7C", "ZE", "RF", "GK", "IJ"], international: ["7C", "ZE", "RF", "GK", "IJ"],
                     facility: AirportFacility(
                airportCode: "NRT", airportName: "나리타공항", terminal: "제3터미널",
                rooms: [
                    .init(line: "면세구역 3층", sub: "버스 탑승구(150·160번대) 가는 길 옆"),
                    .init(line: "면세구역 2층", sub: "버스 탑승구 160A~D 대기실"),
                    .init(line: "탑승 대기 구역 3층", sub: "국내선, 새틀라이트 가는 연결 다리 입구"),
                    .init(line: "탑승 대기 구역, 새틀라이트", sub: "161·171번 탑승구 근처"),
                    .init(line: "입국장 2층, 입국 심사 전", sub: "검역 검사장 옆 도착 통로"),
                    .init(line: "입국장 1층, 세관 검사 전", sub: "국제선 수하물 찾는 곳(동식물 검역 옆)"),
                    .init(line: "입국장 1층", sub: "도착 로비 북쪽 출구 1 근처"),
                    .init(line: "도착 로비 1층", sub: "국내선 수하물 찾는 곳 옆")
                ],
                diaper: "베이비룸에 기저귀 교환대가 있어요",
                caution: "160A~D 대기실은 시간에 따라 국내선 구역으로 바뀌어요",
                source: source("나리타공항 공식 안내", "https://www.narita-airport.jp/files/d2982703e38bd9a48c2dc84797acac893bc0cd9b8ffa2ce60b1be3ce7961a65f")))
        ]),
        Airport(code: "HND", name: "하네다공항", country: "JP", terminals: [
            Terminal(name: "제1터미널", domestic: ["JL", "BC", "7G", "NU"], international: nil,
                     facility: AirportFacility(
                airportCode: "HND", airportName: "하네다공항", terminal: "제1터미널",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "4곳"),
                    .init(line: "탑승 대기 구역 2층", sub: "5곳(그중 3곳 여성 전용)"),
                    .init(line: "탑승 대기 구역 1층", sub: "버스 라운지 2곳(여성 전용)"),
                    .init(line: "도착 로비 1층", sub: "4곳"),
                    .init(line: "일반 구역 지하 1층", sub: "역 연결층 2곳")
                ],
                diaper: "베이비룸마다 기저귀 교환대가 있어요",
                caution: "여성 전용 베이비룸이 있어요. 다른 곳은 수유 부스만 여성 전용이에요",
                source: source("하네다공항 공식 안내", "https://tokyo-haneda.com/service/facilities/baby_nurseries.html"))),
            Terminal(name: "제2터미널", domestic: ["NH", "HD", "6J"], international: ["NH"],
                     facility: AirportFacility(
                airportCode: "HND", airportName: "하네다공항", terminal: "제2터미널",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "3곳(국제선 입국장도 이 층)"),
                    .init(line: "탑승 대기 구역 2층", sub: "9곳"),
                    .init(line: "탑승 대기 구역 1층", sub: "버스 라운지 1곳"),
                    .init(line: "도착 로비 1층", sub: "4곳"),
                    .init(line: "출국장 3층", sub: "국제선 1곳"),
                    .init(line: "일반 구역 4층", sub: "1곳")
                ],
                diaper: "베이비룸마다 기저귀 교환대가 있어요",
                caution: "수유 부스는 여성만 쓸 수 있어요",
                source: source("하네다공항 공식 안내", "https://tokyo-haneda.com/service/facilities/baby_nurseries.html"))),
            Terminal(name: "제3터미널", domestic: nil, international: ["KE", "OZ", "TW", "JL", "MM", "NH"],
                     facility: AirportFacility(
                airportCode: "HND", airportName: "하네다공항", terminal: "제3터미널",
                rooms: [
                    .init(line: "출국장 3층", sub: "2곳"),
                    .init(line: "면세구역 3층", sub: "3곳"),
                    .init(line: "면세구역 2층", sub: "7곳"),
                    .init(line: "면세구역 1층", sub: "버스 탑승구 1곳"),
                    .init(line: "탑승 대기 구역 1층", sub: "국내선 환승 로비 1곳"),
                    .init(line: "입국장 2층", sub: "도착 로비 1곳"),
                    .init(line: "입국장 2층, 도착 후 구역", sub: "2곳"),
                    .init(line: "일반 구역 1층", sub: "엔트런스 플라자 1곳"),
                    .init(line: "일반 구역 4·5층", sub: "3곳")
                ],
                diaper: "베이비룸마다 기저귀 교환대가 있어요",
                caution: "수유 부스는 여성만 쓸 수 있어요",
                source: source("하네다공항 공식 안내", "https://tokyo-haneda.com/service/facilities/baby_nurseries.html")))
        ]),
        Airport(code: "NGO", name: "주부공항", country: "JP", terminals: [
            Terminal(name: "제1터미널", domestic: [], international: [],
                     facility: nil),
            Terminal(name: "제2터미널", domestic: [], international: [],
                     facility: nil)
        ]),
        Airport(code: "FUK", name: "후쿠오카공항", country: "JP", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "FUK", airportName: "후쿠오카공항", terminal: "국내선",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "남쪽 출발구 옆, 久原本家 왼쪽, foodtimes 앞"),
                    .init(line: "탑승 대기 구역 2층", sub: "1·7번 탑승구 사이, 대기실 북쪽과 남쪽"),
                    .init(line: "탑승 대기 구역 1층", sub: "버스 라운지 안"),
                    .init(line: "도착 로비 1층", sub: "북쪽 엘리베이터 옆, 남쪽"),
                    .init(line: "일반 구역 3층", sub: "ラーメン滑走路 오른쪽, the foodtimes 옆"),
                    .init(line: "일반 구역 4층", sub: "情報ひろば 옆")
                ],
                diaper: "1~3층 화장실에 기저귀 교환대가 있어요(2층 북쪽 화장실 제외)",
                caution: nil,
                source: source("후쿠오카공항 공식 안내", "https://www.fukuoka-airport.jp/service/m-nursing-room.html"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: AirportFacility(
                airportCode: "FUK", airportName: "후쿠오카공항", terminal: "국제선",
                rooms: [
                    .init(line: "출국장 3층", sub: "유료 대기실 C·D 근처"),
                    .init(line: "면세구역 3층", sub: "51B·52A번 탑승구 근처 외 2곳"),
                    .init(line: "면세구역 1층", sub: "버스 탑승구(501~505번) 라운지"),
                    .init(line: "입국장 1층", sub: "도착구 동쪽")
                ],
                diaper: "1~4층 화장실에 기저귀 교환대가 있어요(보안 검색 전후 모두)",
                caution: nil,
                source: source("후쿠오카공항 공식 안내", "https://www.fukuoka-airport.jp/service/m-nursing-room.html")))
        ]),
        Airport(code: "CTS", name: "치토세공항", country: "JP", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "CTS", airportName: "치토세공항", terminal: "국내선",
                rooms: [
                    .init(line: "출발 로비 2층", sub: "출발구 B 오른쪽, 출발구 D 왼쪽(ATM 옆)"),
                    .init(line: "탑승 대기 구역 2층, 탑승구 근처", sub: "6번, 8번, 15번, 16·17번 사이"),
                    .init(line: "탑승 대기 구역 1층", sub: "버스 탑승구 101·102번, 201·202번"),
                    .init(line: "일반 구역 3층", sub: "北海道ラーメン道場 쪽 화장실 옆"),
                    .init(line: "일반 구역 2층", sub: "국제선 가는 연결 통로")
                ],
                diaper: "수유실에 아기 침대와 분유·손 씻는 설비가 있어요(일부 제외)",
                caution: nil,
                source: source("치토세공항 공식 안내", "https://www.hokkaido-airports.com/ja/new-chitose/service/person-with-child/nursingroom/"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: AirportFacility(
                airportCode: "CTS", airportName: "치토세공항", terminal: "국제선",
                rooms: [
                    .init(line: "출국장 3층", sub: "출발 카운터 A 쪽 화장실 옆, 출국 심사장 옆 탈의실 옆"),
                    .init(line: "면세구역 3층, 탑승구 근처", sub: "66번, 69번"),
                    .init(line: "입국장 2층, 세관 검사 전", sub: "세관 검사장 안 북쪽 화장실 옆"),
                    .init(line: "입국장 2층", sub: "도착 로비 탈의실 옆")
                ],
                diaper: "수유실에 아기 침대와 분유·손 씻는 설비가 있어요(일부 제외)",
                caution: nil,
                source: source("치토세공항 공식 안내", "https://www.hokkaido-airports.com/ja/new-chitose/service/person-with-child/nursingroom/")))
        ]),
        Airport(code: "OKA", name: "나하공항", country: "JP", terminals: [
            Terminal(name: "국내선", domestic: [], international: nil,
                     facility: AirportFacility(
                airportCode: "OKA", airportName: "나하공항", terminal: "국내선",
                rooms: [
                    .init(line: "출발 로비 3층", sub: "체크인 로비 가운데 양쪽 2곳"),
                    .init(line: "출발 로비 2층", sub: "출발구 C 옆"),
                    .init(line: "탑승 대기 구역 2층, 탑승구 근처", sub: "21번, 31번, 출발구 C와 37번 사이"),
                    .init(line: "탑승 대기 구역 1층", sub: "버스 탑승구 95~98번 대기실"),
                    .init(line: "도착 로비 1층", sub: "도착구 A 옆, 도착구 B 옆")
                ],
                diaper: "수유실마다 기저귀 교환대가 있어요(남녀 모두 이용)",
                caution: "수유 전용 방에는 남성이 들어갈 수 없어요",
                source: source("나하공항 공식 안내", "https://www.naha-airport.co.jp/service/family/nursing/"))),
            Terminal(name: "국제선", domestic: nil, international: [],
                     facility: AirportFacility(
                airportCode: "OKA", airportName: "나하공항", terminal: "국제선",
                rooms: [
                    .init(line: "출국장 3층", sub: "ふくぎホール 옆"),
                    .init(line: "출국장 2층", sub: "출발구 D 가는 길(YUINICHI STREET 끝)"),
                    .init(line: "면세구역 2층, 탑승구 근처", sub: "43번, 44번"),
                    .init(line: "면세구역 1층", sub: "버스 탑승구 46~48번 대기실"),
                    .init(line: "입국장 1층", sub: "비지터 서비스 센터 옆"),
                    .init(line: "일반 구역 4층", sub: "푸드코트")
                ],
                diaper: "수유실마다 기저귀 교환대가 있어요(남녀 모두 이용)",
                caution: "수유 전용 방에는 남성이 들어갈 수 없어요",
                source: source("나하공항 공식 안내", "https://www.naha-airport.co.jp/service/family/nursing/")))
        ])
        ]

    /// 그 편이 쓰는 이 공항의 터미널(설계서 「수유실 터미널」) — 두 공항이 같은 나라면 국내선, 아니면 국제선 ·
    /// 그 갈래에 터미널이 여럿이면 항공사로 고르고, 항공사를 모르면 그 갈래의 터미널을 모두. 15곳 밖이면 빈 배열.
    /// 상대 공항의 나라를 모르면 두 갈래를 다 본다.
    static func terminals(airport code: String, other: String?, airline: String?) -> [AirportTerminalInfo] {
        guard let a = airports.first(where: { $0.code == normalized(code) }) else { return [] }
        let domestic = country(of: other).map { $0 == a.country }
        func list(_ t: Terminal) -> [Set<String>] {
            switch domestic {
            case true?: return [t.domestic].compactMap { $0 }
            case false?: return [t.international].compactMap { $0 }
            case nil: return [t.domestic, t.international].compactMap { $0 }
            }
        }
        let candidates = a.terminals.filter { !list($0).isEmpty }
        let name = normalized(airline ?? "")
        let byAirline = name.isEmpty ? [] : candidates.filter { list($0).contains { $0.contains(name) } }
        return (byAirline.isEmpty ? candidates : byAirline).map { info(a, $0) }
    }

    /// 일정 줄 고리 글 — 떠날 때는 탑승구 쪽, 내린 뒤에는 입국장 · 도착 로비 쪽 방(시안 TB-Day-Move). 자료가 없으면 nil.
    /// 터미널이 여럿이면 공항 이름으로(창에 터미널마다 나온다).
    static func linkText(_ terminals: [AirportTerminalInfo], arriving: Bool) -> String? {
        guard let first = terminals.compactMap(\.facility).first else { return nil }
        let fallback = "\(first.airportName) 수유실 보기"
        guard terminals.count == 1 else { return fallback }
        if arriving {
            return first.rooms.first { ["입국장", "도착 로비"].contains(where: $0.line.hasPrefix) }.map { "\(place($0.line)) 수유실 보기" } ?? fallback
        }
        let airside = first.rooms.filter { ["면세구역", "탑승 대기 구역"].contains(where: $0.line.hasPrefix) }
        if airside.contains(where: { $0.line.contains("탑승구 근처") }) { return "탑승구 근처 수유실 보기" }
        return airside.first.map { "\(place($0.line)) 수유실 보기" } ?? fallback
    }

    /// 15곳의 모든 터미널(시험 · 세기).
    static var everyTerminal: [AirportTerminalInfo] {
        airports.flatMap { a in a.terminals.map { info(a, $0) } }
    }

    private static let zones = ["탑승 대기 구역", "면세구역", "입국장", "출국장", "도착 로비", "출발 로비", "일반 구역"]

    /// 「입국장 1층 동편 · 서편」 → 「입국장 1층」 · 「면세구역 가운데·북쪽 윙」 → 「면세구역」.
    private static func place(_ line: String) -> String {
        let head = line.components(separatedBy: ",").first ?? line
        if let floor = head.range(of: "층") { return String(head[..<floor.upperBound]) }
        return zones.first(where: head.hasPrefix) ?? head
    }

    private static func info(_ a: Airport, _ t: Terminal) -> AirportTerminalInfo {
        AirportTerminalInfo(airportCode: a.code, title: "\(a.name) \(t.name)", facility: t.facility)
    }

    private static func normalized(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 15곳은 목록의 나라 · 그 밖의 국내 공항은 「KR」 · 모르면 nil.
    /// 공항의 나라 — 목록에 없는 공항은 nil(국내선 · 일본 여행을 가릴 때 「모른다」로 둔다).
    static func country(of code: String?) -> String? {
        guard let c = code.map(normalized), !c.isEmpty else { return nil }
        if let a = airports.first(where: { $0.code == c }) { return a.country }
        return TripRoutePlace.homeAirports.contains(c) ? "KR" : nil
    }
}
