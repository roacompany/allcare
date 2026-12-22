import Foundation

struct Activity: Identifiable, Codable, Hashable {
    var id: String
    var babyId: String
    var type: ActivityType
    var startTime: Date
    var endTime: Date?
    var duration: TimeInterval?
    /// feeding류 = 섭취 mL / feedingPumping = 생산(짜낸) mL.
    /// 합산 시 반드시 type/category 필터 필요 (섭취 ≠ 생산, 의료 정합 — spec §2/§4).
    var amount: Double?
    var side: BreastSide?
    var feedingContent: FeedingContent?   // 병수유 내용물(분유/유축한 모유). nil=분유(하위호환). feedingBottle에서만 의미.
    var note: String?
    var photoURL: String?
    var temperature: Double?
    var medicationName: String?
    var createdAt: Date

    // 기록 UX 강화 필드 (모두 optional — Firestore 호환, 마이그레이션 불필요)
    var foodName: String?
    var foodAmount: String?
    var foodReaction: FoodReaction?
    var stoolColor: StoolColor?
    var stoolConsistency: StoolConsistency?
    var hasRash: Bool?
    var sleepQuality: SleepQualityType?
    var sleepMethod: SleepMethodType?
    var medicationDosage: String?
    /// 활동을 기록한 보호자의 Firebase UID. nil = 과거 기록(소급 없음, 하위호환 optional).
    var createdBy: String?
    /// 유축(짜기) 배치 보관 방식 — 유통기한 산정 (feedingPumping 전용, 신규 optional). nil = 구 기록/미지정→냉장 가정.
    var pumpStorage: PumpStorage?
    /// 유축 배치 폐기 표시 — 재고 계산서 제외 (feedingPumping 전용, 신규 optional).
    var pumpDiscarded: Bool?
    /// 이 기록이 **어디서** 만들어졌나 — 앱 화면인지 시리인지.
    /// nil = 출처를 남기기 전(v2.8.9 이하) 기록. **소급하지 않는다** —
    /// "없는 것"과 "앱에서 온 것"은 다르고, 섞으면 채택률이 거짓이 된다.
    var source: RecordSource?

    // 이유식 — 재료마다 g · 영양 · 섭취량 (2026-12-21 시안 V3 · 모두 optional · 옛 판은 모르는 칸을 무시한다)
    /// 차린 것 — 만든 이유식(재료와 무게까지) 몇 통. 가족 휴대폰 · 「최근」 목록이 여기서 꺼낸다.
    var foodServings: [FoodServing]?
    /// 얼마나 먹었나 — 다 먹음 1 · 조금 남김 0.75 · 반 0.5 · 조금 0.25.
    var foodEatenShare: Double?
    /// 알레르기 반응과 함께 고른 먹은 모습(잘 먹음 · 보통 · 안 먹음). 알레르기면 `foodReaction` 이 `.allergy` 다(옛 판도 알레르기로 본다).
    var foodAppetite: FoodReaction?
    /// 어느 재료 때문인 것 같나 — 빈 배열은 「모르겠어요」.
    var foodAllergyIngredients: [String]?
    /// 이 끼니에 처음 먹은 재료 — 저장할 때 정한다(뒤에 먹은 끼니는 보지 않는다).
    var foodNewIngredients: [String]?

    /// 유축한 모유 병수유 — 섭취(.feeding)지만 'formula' 아님. 분유재고·분유량 집계서 제외용.
    var isBreastMilkBottle: Bool { type == .feedingBottle && feedingContent == .breastMilk }
    /// 진짜 분유(formula) 병수유 — 분유재고 차감·병원리포트 '분유량' 집계 대상(nil=분유).
    var isFormulaBottle: Bool { type == .feedingBottle && feedingContent != .breastMilk }
    /// 화면 라벨 — 유축한 모유 병수유(섭취)는 '모유(병)'. 유축(feedingPumping)은 생산.
    /// PO 지시(2026-07-12): '짜기'라는 말은 쓰지 않는다.
    var displayLabel: String { isBreastMilkBottle ? "모유(병)" : type.displayName }

    enum ActivityType: String, Codable, CaseIterable, Identifiable {
        var id: String { rawValue }
        case feedingBreast = "feeding_breast"
        case feedingBottle = "feeding_bottle"
        case feedingSolid = "feeding_solid"
        case feedingSnack = "feeding_snack"
        case sleep = "sleep"
        case diaperWet = "diaper_wet"
        case diaperDirty = "diaper_dirty"
        case diaperBoth = "diaper_both"
        case bath = "bath"
        case temperature = "temperature"
        case medication = "medication"
        case feedingPumping = "feeding_pumping"
        /// 신버전이 추가한 미지의 type rawValue를 디코드한 read-only 센티넬 (forward-compat, 2026-06-09 spec).
        /// 구버전 가족기기가 모르는 종류를 만나도 문서 drop을 막기 위함. 절대 영속/picker/타이머/집계 노출 금지.
        case unknown = "unknown"

        /// init?(rawValue:)를 우회하는 raw-String 재구성 경로용 — 센티넬/미지 raw를 거부(드롭).
        /// (커스텀 init(from:)은 Decoder 경로만 관할하므로 rawValue 부활을 별도 차단)
        static func known(rawValue: String) -> ActivityType? {
            guard let type = ActivityType(rawValue: rawValue), type != .unknown else { return nil }
            return type
        }

        /// 미지의 rawValue를 .unknown으로 폴백 (throw 대신) → decodeDocuments compactMap이 문서를 살린다.
        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = ActivityType(rawValue: raw) ?? .unknown
        }

        /// .unknown 은 read-only 센티넬 — 인코딩(=영속) 시 fail-loud. 실제 rawValue 덮어쓰기(데이터 손실) 봉쇄.
        /// 정상 type은 기존 synthesized와 동일하게 rawValue 단일값 인코딩.
        func encode(to encoder: Encoder) throws {
            guard self != .unknown else {
                throw EncodingError.invalidValue(self, EncodingError.Context(
                    codingPath: encoder.codingPath,
                    debugDescription: "ActivityType.unknown은 read-only 센티넬이라 영속될 수 없다."
                ))
            }
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        var displayName: String {
            switch self {
            case .feedingBreast: "모유"
            case .feedingBottle: "분유"
            case .feedingSolid: "이유식"
            case .feedingSnack: "간식"
            case .sleep: "수면"
            case .diaperWet: "소변"
            case .diaperDirty: "대변"
            case .diaperBoth: "소변+대변"
            case .bath: "목욕"
            case .temperature: "체온"
            case .medication: "투약"
            case .feedingPumping: "유축"   // PO 지시: '짜기' 금지 — 짜는 행위 = 유축
            case .unknown: "앱 업데이트가 필요한 기록"
            }
        }

        var icon: String {
            switch self {
            case .feedingBreast: "figure.and.child.holdinghands"
            case .feedingBottle: "waterbottle.fill"          // 병(진단3: 커피잔→병) · 유축과는 색으로 구분
            case .feedingSolid: "fork.knife"
            case .feedingSnack: "carrot.fill"
            case .sleep: "moon.zzz.fill"
            case .diaperWet: "drop.fill"                      // 소변 = 물방울
            case .diaperDirty, .diaperBoth: "humidity.fill"  // 대변(+소변대변) = 습기 · 색이 주 변별자(SF Symbols 대변 심볼 부재)
            case .bath: "bathtub.fill"
            case .temperature: "thermometer.medium"
            case .medication: "pills.fill"
            case .feedingPumping: "refrigerator.fill"           // 유축 = 냉장고(105 · 소변 물방울과 갈라 본다)
            case .unknown: "questionmark.circle"
            }
        }

        var color: String {
            switch self {
            case .feedingBreast, .feedingBottle: "feedingColor"
            case .feedingSolid, .feedingSnack: "solidColor"
            case .sleep: "sleepColor"
            case .diaperWet: "diaperColor"                       // 소변 = 앰버(현행)
            case .diaperDirty, .diaperBoth: "diaperDirtyColor"   // 대변(+소변대변) = 브라운(신규 · D4)
            case .bath: "bathColor"
            case .temperature: "temperatureColor"
            case .medication: "medicationColor"
            case .feedingPumping: "pumpingColor"
            case .unknown: "neutralGrayColor"
            }
        }

        /// 강조색 자산 이름 — 선택 상태·저장 버튼 등 흰 글자를 얹는 자리 전용 (기록 UX 재작업 2026-08-20).
        /// "한 활동 = 한 색": 표면은 `color`(파스텔), 강조는 같은 계열의 진한 톤. 폼별 색 하드코딩 금지 — 여기만 고친다.
        var emphasisColor: String {
            switch self {
            case .feedingBreast, .feedingBottle: "feedingEmphasisColor"
            case .feedingSolid, .feedingSnack: "solidEmphasisColor"
            case .sleep: "sleepEmphasisColor"
            case .diaperWet: "diaperEmphasisColor"
            case .diaperDirty, .diaperBoth: "diaperDirtyEmphasisColor"
            case .bath: "bathEmphasisColor"
            case .temperature: "temperatureEmphasisColor"
            case .medication: "medicationEmphasisColor"
            case .feedingPumping: "pumpingEmphasisColor"
            case .unknown: "neutralGrayColor"
            }
        }

        /// 그림 색 자산 이름 — 동그라미 안 그림(바탕은 이 색 10%). 디자인 개선 2판(2026-12-22).
        var inkColor: String {
            switch self {
            case .feedingBreast, .feedingBottle: "feedingInkColor"
            case .feedingSolid, .feedingSnack: "solidInkColor"
            case .sleep: "sleepInkColor"
            case .diaperWet: "diaperInkColor"
            case .diaperDirty, .diaperBoth: "diaperDirtyInkColor"
            case .bath: "bathInkColor"
            case .temperature: "temperatureInkColor"
            case .medication: "medicationInkColor"
            case .feedingPumping: "pumpingInkColor"
            case .unknown: "neutralGrayColor"
            }
        }

        var category: ActivityCategory {
            switch self {
            case .feedingBreast, .feedingBottle:
                return .feeding
            case .feedingSolid, .feedingSnack:
                // 이유식 · 간식은 수유가 아니다 — 수유 횟수 · 마지막 수유 · 다음 수유 예상에서 빠진다(2026-12-21 시안 V3 결정 ④).
                // 하루 섭취량에는 `IntakeTotal` 이 따로 더한다.
                return .solid
            case .sleep:
                return .sleep
            case .diaperWet, .diaperDirty, .diaperBoth:
                return .diaper
            case .bath, .temperature, .medication:
                return .health
            case .feedingPumping:
                return .pumping
            case .unknown:
                return .unknown
            }
        }

        // default: 없이 exhaustive 유지 (spec §4.1).
        // default:를 두면 신규 ActivityType이 silent false로 떨어져 입력 UX가 조용히 깨진다.
        // (needsAmount·needsQuickInput 은 프로덕션 호출이 0 이라 제거했다 —
        //  '무엇을 물어야 하나'는 RecordEntryRule[화면]·SiriPromptPolicy[시리]가 답한다.)
        var needsTimer: Bool {
            switch self {
            case .feedingBreast, .feedingBottle, .sleep:
                return true
            case .feedingSolid, .feedingSnack, .feedingPumping,
                 .diaperWet, .diaperDirty, .diaperBoth,
                 .bath, .temperature, .medication, .unknown:
                return false
            }
        }
    }

    enum FeedingContent: String, Codable, CaseIterable {
        case formula = "formula"          // 분유 (rawValue = Firestore 영구계약)
        case breastMilk = "breast_milk"   // 유축한 모유
        /// 병수유 내용물 세그먼트의 단일 라벨 소스 — 짜둔 모유 먹인 "기록"의 이름은 어디서나 '모유(병)'.
        /// (2026-08-20 용어 한 벌: '유축'/'유축한 모유' 혼용 제거. '유축'은 생산 기록 전용.)
        var displayName: String {
            switch self {
            case .formula: "분유"
            case .breastMilk: "모유(병)"
            }
        }
    }

    /// 기록 진입점. rawValue = **Firestore 영구계약** (바꾸면 이미 쌓인 기록의 출처가 어긋난다).
    /// 새 진입점(위젯·워치 등)을 추가하면 여기에 case 를 더하고, **그 진입점이 스스로 선언**하게 한다.
    enum RecordSource: String, Codable, CaseIterable, Sendable {
        case app = "app"     // 앱 화면(폼·빠른기록·미니시트)
        case siri = "siri"   // 시리 / 단축어 (App Intents)
    }

    enum BreastSide: String, Codable, CaseIterable {
        case left = "L"
        case right = "R"
        case both = "B"

        var displayName: String {
            switch self {
            case .left: "왼쪽"
            case .right: "오른쪽"
            case .both: "양쪽"
            }
        }
    }

    enum ActivityCategory: String, CaseIterable {
        /// 수유 = 모유 · 분유(모유(병) 포함). 이유식 · 간식은 `.solid` 다.
        case feeding
        /// 이유식 · 간식 — 「기록하기」의 「이유식」 칸(2026-12-21). 저장하지 않는 값이다(기록에는 종류만 적힌다).
        case solid
        case sleep, diaper, health, pumping
        /// .unknown ActivityType의 중립 버킷 — 모든 집계(category == .feeding 등)에서 자동 배제.
        case unknown

        var displayName: String {
            switch self {
            case .feeding: "수유"
            case .solid: "이유식"
            case .sleep: "수면"
            case .diaper: "기저귀"
            case .health: "건강"
            case .pumping: "유축"
            case .unknown: "앱 업데이트가 필요한 기록"
            }
        }

        /// 묶음 그림 — 앱 화면은 이것만 쓴다(105: 수유는 어디서나 병, 유축은 냉장고).
        var icon: String {
            switch self {
            case .feeding: "waterbottle.fill"
            case .solid: "fork.knife"
            case .sleep: "moon.zzz.fill"
            case .diaper: "humidity.fill"
            case .health: "heart.fill"
            case .pumping: "refrigerator.fill"
            case .unknown: "questionmark.circle"
            }
        }

        /// 묶음 그림 색 자산 이름(동그라미 안 그림).
        var inkColor: String {
            switch self {
            case .feeding: "feedingInkColor"
            case .solid: "solidInkColor"
            case .sleep: "sleepInkColor"
            case .diaper: "diaperInkColor"
            case .health: "healthInkColor"
            case .pumping: "pumpingInkColor"
            case .unknown: "neutralGrayColor"
            }
        }

        /// 카테고리 강조색 — 기록 폼 탭바의 선택 상태 전용 (타입 강조색과 같은 단일 소스 원칙).
        /// 기저귀=앰버(자산 diaperColor 계열), 건강=체온 계열(코랄 톤 대표).
        var emphasisColor: String {
            switch self {
            case .feeding: "feedingEmphasisColor"
            case .solid: "solidEmphasisColor"
            case .sleep: "sleepEmphasisColor"
            case .diaper: "diaperEmphasisColor"
            case .health: "temperatureEmphasisColor"
            case .pumping: "pumpingEmphasisColor"
            case .unknown: "neutralGrayColor"
            }
        }
    }

    // MARK: - 이유식 반응

    init(
        id: String = UUID().uuidString,
        babyId: String,
        type: ActivityType,
        startTime: Date = Date(),
        endTime: Date? = nil,
        duration: TimeInterval? = nil,
        amount: Double? = nil,
        side: BreastSide? = nil,
        feedingContent: FeedingContent? = nil,
        note: String? = nil,
        photoURL: String? = nil,
        temperature: Double? = nil,
        medicationName: String? = nil,
        createdAt: Date = Date(),
        foodName: String? = nil,
        foodAmount: String? = nil,
        foodReaction: FoodReaction? = nil,
        stoolColor: StoolColor? = nil,
        stoolConsistency: StoolConsistency? = nil,
        hasRash: Bool? = nil,
        sleepQuality: SleepQualityType? = nil,
        sleepMethod: SleepMethodType? = nil,
        medicationDosage: String? = nil
    ) {
        self.id = id
        self.babyId = babyId
        self.type = type
        self.startTime = startTime
        self.endTime = endTime
        self.duration = duration
        self.amount = amount
        self.side = side
        self.feedingContent = feedingContent
        self.note = note
        self.photoURL = photoURL
        self.temperature = temperature
        self.medicationName = medicationName
        self.createdAt = createdAt
        self.foodName = foodName
        self.foodAmount = foodAmount
        self.foodReaction = foodReaction
        self.stoolColor = stoolColor
        self.stoolConsistency = stoolConsistency
        self.hasRash = hasRash
        self.sleepQuality = sleepQuality
        self.sleepMethod = sleepMethod
        self.medicationDosage = medicationDosage
    }

    enum FoodReaction: String, Codable, CaseIterable {
        case good, normal, refused, allergy

        var displayName: String {
            switch self {
            case .good: "잘 먹음"
            case .normal: "보통"
            case .refused: "안 먹음"
            case .allergy: "알레르기 반응"
            }
        }

        var icon: String {
            switch self {
            case .good: "hand.thumbsup.fill"
            case .normal: "minus.circle.fill"
            case .refused: "hand.thumbsdown.fill"
            case .allergy: "exclamationmark.triangle.fill"
            }
        }

        var needsAttention: Bool { self == .allergy }
    }
}
