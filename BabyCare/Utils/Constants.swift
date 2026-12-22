import SwiftUI

enum AppColors {
    // MARK: - Activity Colors (Asset Catalog, 다크 모드 대응)
    static let feedingColor = Color("feedingColor")
    static let sleepColor = Color("sleepColor")
    static let diaperColor = Color("diaperColor")           // 소변 — 앰버
    static let diaperDirtyColor = Color("diaperDirtyColor") // 대변 — 브라운 (D4 2026-07-12)
    static let solidColor = Color("solidColor")
    static let bathColor = Color("bathColor")
    static let temperatureColor = Color("temperatureColor")
    static let medicationColor = Color("medicationColor")
    static let pumpingColor = Color("pumpingColor")        // 유축 — 보라/자두 (mint/teal palette collision 회피, spec §8)
    static let neutralGray = Color("neutralGrayColor")     // .unknown(forward-compat 센티넬) 중립 회색

    // MARK: - Activity Emphasis Colors (기록 UX 재작업 2026-08-20 — 선택 상태·저장 버튼 등 흰 글자용 진한 톤)
    // 파스텔 자산과 1:1 같은 계열. 매핑의 단일 소스는 Activity.ActivityType/Category.emphasisColor —
    // 뷰에서는 Color(type.emphasisColor)를 쓰고, 이 statics는 타입 문맥이 없는 자리(배지 등) 전용.
    static let feedingEmphasis = Color("feedingEmphasisColor")
    static let solidEmphasis = Color("solidEmphasisColor")
    static let sleepEmphasis = Color("sleepEmphasisColor")
    static let diaperEmphasis = Color("diaperEmphasisColor")
    static let diaperDirtyEmphasis = Color("diaperDirtyEmphasisColor")
    static let bathEmphasis = Color("bathEmphasisColor")
    static let temperatureEmphasis = Color("temperatureEmphasisColor")
    static let medicationEmphasis = Color("medicationEmphasisColor")
    static let pumpingEmphasis = Color("pumpingEmphasisColor")

    // MARK: - 디자인 개선 2판 (PO 2026-12-22 확정) — 상태 색 · 그림 색
    // 빨강 = 위험, 주황 = 살펴볼 것, 나머지는 회색(초록 0곳). 옅은 바탕은 어두운 화면에서 20% 로 자산이 낮춘다.
    static let urgent = Color("urgentColor")
    static let urgentSoft = Color("urgentSoftColor")
    static let watch = Color("watchColor")
    static let watchSoft = Color("watchSoftColor")
    static let accentSoft = Color("accentSoftColor")
    /// 보조 글 — 흰 판 위 5.2:1(시스템 secondary 는 3.5:1 이라 그보다 진하다).
    static let ink2 = Color("ink2Color")

    // MARK: - Semantic Colors (Asset Catalog, 다크 모드 대응)
    static let background = Color("backgroundColor")
    static let cardBackground = Color("cardBackground")
    static let primaryAccent = Color("primaryAccent")
    static let successColor = Color("successColor")       // #4CAF50
    static let healthColor = Color("healthColor")          // #9FDFBF
    static let coralColor = Color("coralColor")            // #F4845F
    static let indigoColor = Color("indigoColor")          // #7B9FE8
    static let sageColor = Color("sageColor")              // #85C1A3
    static let warmOrangeColor = Color("warmOrangeColor")  // #F4A261
    static let skyBlueColor = Color("skyBlueColor")        // #5CB8E4
    static let softPurpleColor = Color("softPurpleColor")  // #A078D4

    // MARK: - Pastel Colors (다크 모드에서 opacity로 자동 대응)
    static let pastelPink = Color(hex: "FFB5C2")
    static let pastelBlue = Color(hex: "B5D5FF")
    static let pastelMint = Color(hex: "B5FFD9")
    static let pastelYellow = Color(hex: "FFF3B5")
    static let pastelPurple = Color(hex: "D9B5FF")
    static let pastelOrange = Color(hex: "FFDAB5")

    // MARK: - Default Activity Colors (시맨틱 별칭)
    static let feedingDefault = feedingColor
    static let sleepDefault = sleepColor
    static let diaperDefault = diaperColor
    static let solidDefault = solidColor
    static let bathDefault = bathColor
    static let temperatureDefault = temperatureColor
    static let medicationDefault = medicationColor
}

enum AppConstants {
    static let defaultFeedingIntervalHours: Double = 3
    static let maxPhotoSizeBytes: Int = 1_048_576 // 1MB
    static let photoCompressionQuality: CGFloat = 0.7
    static let maxPhotoDimension: CGFloat = 1024
    static let firestoreBatchLimit = 500

    // MARK: - Time
    static let secondsPerHour: TimeInterval = 3_600
    static let secondsPerDay: TimeInterval = 86_400

    // MARK: - Domain Limits
    /// 태동 세션 최대 길이 (2시간). 초과 시 자동 정지.
    static let kickSessionMaxSeconds: TimeInterval = 2 * secondsPerHour
    /// 수유 타이머 최대 길이 (8시간). Live Activity 종료 임계.
    static let feedingTimerMaxSeconds: TimeInterval = 8 * secondsPerHour
    /// 주간 하이라이트 AI 캐시 TTL (7일).
    static let highlightCacheTTLSeconds: TimeInterval = 7 * secondsPerDay

    // MARK: - Medical Thresholds
    /// 발열 임계 온도 (°C). AAP/대한소아과학회 기준.
    /// 별칭: Services/Analysis/ReferenceTable.feverThreshold 와 동일 값 — 통계 분석 파이프라인은 ReferenceTable 사용.
    static let feverThresholdCelsius: Double = 38.0

    /// 월령별 적정 수유 간격 (시간) — AAP/대한소아과학회 기준
    static func feedingIntervalHours(ageInMonths: Int) -> Double {
        switch ageInMonths {
        case 0:       return 2.0   // 신생아: 1.5~2.5시간
        case 1:       return 2.5   // 1개월: 2~3시간
        case 2...3:   return 3.0   // 2~3개월: 2.5~3.5시간
        case 4...5:   return 3.5   // 4~5개월: 3~4시간
        case 6...8:   return 4.0   // 6~8개월: 이유식 병행
        case 9...11:  return 4.5   // 9~11개월
        default:      return 5.0   // 12개월+: 식사 위주
        }
    }
}

enum FirestoreCollections {
    /// 아기 하위 컬렉션의 Firestore 경로 — 오프라인 큐 적재 경로가 온라인 save 경로와 동일함을 한곳에서 보장.
    static func babyChildPath(userId: String, babyId: String, collection: String) -> String {
        "\(users)/\(userId)/\(babies)/\(babyId)/\(collection)"
    }

    static let users = "users"
    static let babies = "babies"
    static let activities = "activities"
    static let growth = "growth"
    static let diary = "diary"
    static let todos = "todos"
    static let routines = "routines"
    static let dayPlans = "dayPlans"
    static let dayRuns = "dayRuns"
    static let products = "products"
    static let vaccinations = "vaccinations"
    static let milestones = "milestones"
    static let invites = "invites"
    static let sharedAccess = "sharedAccess"
    static let fcmTokens = "fcmTokens"
    static let announcements = "announcements"
    static let hospitalVisits = "hospitalVisits"
    static let purchases = "purchases"
    static let productCatalog = "productCatalog"
    static let allergies = "allergies"
    static let cryRecords = "cryRecords"
    static let sounds = "sounds"
    static let hospitalReports = "hospitalReports"
    static let familySharing = "familySharing"
    static let badges = "badges"
    static let stats = "stats"
    // MARK: - Pregnancy Mode
    static let pregnancies = "pregnancies"
    static let kickSessions = "kickSessions"
    static let prenatalVisits = "prenatalVisits"
    static let pregnancyChecklists = "pregnancyChecklists"
    static let pregnancyWeights = "pregnancyWeights"
    static let pregnancySymptoms = "pregnancySymptoms"
    static let pregnancyVitals = "pregnancyVitals"
    static let contractionSessions = "contractionSessions"
    static let pregnancyMoods = "pregnancyMoods"
    // MARK: - Insights ML
    /// 주간 metric 스냅샷. 경로: users/{uid}/babies/{bid}/weeklyMetrics/{weekKey}
    /// Phase 1 통계적 이상치 탐지의 history input. Phase 2 ML 학습 입력.
    static let weeklyMetrics = "weeklyMetrics"
    // MARK: - Weekly Highlights
    /// AI 주간 하이라이트 캐시. 경로: users/{uid}/babies/{bid}/highlightCache/{weekKey}
    /// HighlightAISummaryService 생성 결과 영속. TTL 7일.
    static let highlightCache = "highlightCache"
    // MARK: - Travel
    /// 여행 준비. 경로: users/{uid}/babies/{bid}/trips/{tripId} — 여행 하나 = 문서 하나(예약·할 일 상태·이동은 배열).
    /// 아기 아래 한 단계라 지금 firestore.rules 가 소유자·공유 보호자 둘 다 허용한다. ⛔하위 컬렉션 금지(규칙에 안 걸린다).
    static let trips = "trips"

    // MARK: - 지우기 범위 — 아기 삭제·계정 삭제가 이 목록만 본다(한 곳)
    // 앱이 `.collection(FirestoreCollections.X)` 로 쓰는 X 는 아래 목록 중 하나에 있어야 한다 —
    // `scripts/data_layout_check.py` 가 코드와 대조한다(빠진 이름의 기록은 지워도 서버에 남는다).

    /// 최상위 컬렉션(사용자 아래가 아님). 계정 삭제는 사용자 아래만 지운다(내가 만든 초대는 따로).
    static let topLevel: [String] = [users, invites, announcements, productCatalog, sounds]

    /// 사용자 아래의 부모 — 그 아래 하위 컬렉션(babyChildren · pregnancyChildren)부터 지우고 부모를 지운다.
    static let scopeParents: [String] = [babies, pregnancies]

    /// 앱이 읽지도 지우지도 못하는 옛 자리(firestore.rules 에 규칙이 없다) — 남아 있다면 서버(관리자)에서 지운다.
    static let unreachableLegacy: [String] = [familySharing]

    /// 아기 문서(users/{uid}/babies/{babyId}) 아래 하위 컬렉션 전부.
    /// ⚠️ 아기 밑에 새 컬렉션을 쓰면 여기에 더한다 — 안 더하면 아기·계정을 지워도 그 기록이 서버에 남는다
    /// (2.8.13 여행 `trips` 가 빠져 있었다 · 2026-11-14). Firestore 는 문서를 지워도 그 아래를 지우지 않는다.
    static let babyChildren: [String] = [
        activities, growth, diary, vaccinations, milestones, hospitalVisits, purchases,
        hospitalReports, allergies, cryRecords, weeklyMetrics, highlightCache, trips,
    ]

    /// 임신 문서(users/{uid}/pregnancies/{id}) 아래 하위 컬렉션 전부(v3 의 vitals·contractions·moods 포함).
    static let pregnancyChildren: [String] = [
        kickSessions, prenatalVisits, pregnancyChecklists, pregnancyWeights, pregnancySymptoms,
        pregnancyVitals, contractionSessions, pregnancyMoods,
    ]

    /// 옛 판(2026-03 이전)의 프리미엄 상태 자리 — 지금 쓰는 코드는 없고 규칙만 남아 있다. 계정 삭제가 지운다.
    static let premiumStatus = "premiumStatus"

    /// 사용자 문서(users/{uid}) 바로 아래 하위 컬렉션 — 아기·임신은 따로(그 아래가 또 있다).
    /// ⚠️ 규칙이 없는 옛 이름(activities·diaryEntries·purchaseRecords·familySharing 을 사용자 바로 아래에 쓰던 자리)은
    /// 앱이 읽지도 지우지도 못한다 — 남아 있다면 서버(관리자)에서 지워야 한다.
    static let userChildren: [String] = [
        todos, routines, dayPlans, dayRuns, products, purchases, hospitalVisits, vaccinations, milestones, diary,
        premiumStatus, sharedAccess, fcmTokens, badges, stats,
    ]
}

enum CoupangConfig {
    private static let affiliateCode = "AF5256637"
    private static let subId = "babycareapp"
    private static let baseURL = "https://link.coupang.com/re/AFFSRP"

    static func searchURL(keyword: String) -> URL? {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        return URL(string: "\(baseURL)?lptag=\(affiliateCode)&subid=\(subId)&pageKey=\(encoded)")
    }

    static func defaultKeyword(for category: BabyProduct.ProductCategory) -> String {
        switch category {
        case .diaper: "아기 기저귀"
        case .formula: "분유"
        case .babyFood: "이유식"
        case .skincare: "아기 로션"
        case .medicine: "아기 상비약"
        case .clothes: "아기 옷"
        case .toy: "아기 장난감"
        case .feeding: "아기 젖병"
        case .bath: "아기 목욕용품"
        case .bedding: "아기 침구"
        case .gear: "유모차"
        case .other: "아기 용품"
        }
    }
}
