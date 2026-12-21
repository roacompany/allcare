import Foundation

// MARK: - 하루 섭취량 (PO 2026-11-16 「합쳐야지. 지금 사용성이 너무 불편해」 · 2026-12-21 시안 V3 결정 ④)
// 분유 ml + 모유(병) ml + 이유식 g 를 한 숫자로 더한다(「섭취량 320ml·g」).
// 모유 직수는 양을 몰라 빠진다. 유축은 짜낸 양이라 먹은 것이 아니다. 간식은 g 이 없다.
// 홈 · 위젯 · 캘린더 · 통계 · 리포트가 이것 하나로 센다 — 화면마다 따로 더하면 답이 갈라진다.

struct IntakeTotal: Equatable, Sendable {
    var formulaMl: Double = 0
    var breastMilkMl: Double = 0
    var solidGrams: Double = 0

    var milkMl: Double { formulaMl + breastMilkMl }
    var total: Double { formulaMl + breastMilkMl + solidGrams }

    /// 받은 기록을 그대로 더한다 — 하루치를 넘길 때는 `of(_:startedOn:)` 를 쓴다.
    static func of(_ activities: [Activity]) -> IntakeTotal {
        var sum = IntakeTotal()
        for activity in activities {
            switch activity.type {
            case .feedingBottle:
                guard let ml = activity.amount, ml > 0 else { continue }
                if activity.isBreastMilkBottle { sum.breastMilkMl += ml } else { sum.formulaMl += ml }
            case .feedingSolid:
                sum.solidGrams += activity.solidEatenGrams ?? 0
            case .feedingBreast, .feedingSnack, .feedingPumping, .sleep, .diaperWet, .diaperDirty, .diaperBoth,
                 .bath, .temperature, .medication, .unknown:
                continue
            }
        }
        return sum
    }

    /// 그날 시작한 기록만 — 하루 조회는 「그날 끝난」 어젯밤 기록도 싣는다(day-attribution).
    static func of(_ activities: [Activity], startedOn day: Date, calendar: Calendar = .current) -> IntakeTotal {
        of(ActivityDayAttribution.startedOn(activities, day: day, calendar: calendar))
    }

    /// 하루 평균 — 기간 합을 날 수로 나눈다(통계 · 리포트).
    func perDay(_ days: Int) -> IntakeTotal {
        let d = Double(max(days, 1))
        return IntakeTotal(formulaMl: formulaMl / d, breastMilkMl: breastMilkMl / d, solidGrams: solidGrams / d)
    }

    /// 「320」 — 큰 숫자.
    var totalText: String { "\(Int(total.rounded()))" }

    /// 「분유 160ml + 이유식 160g」 — 0 인 것은 뺀다. 더한 것이 없으면 nil.
    var partsText: String? {
        var parts: [String] = []
        if formulaMl > 0 { parts.append("분유 \(Int(formulaMl.rounded()))ml") }
        if breastMilkMl > 0 { parts.append("모유(병) \(Int(breastMilkMl.rounded()))ml") }
        if solidGrams > 0 { parts.append("이유식 \(Int(solidGrams.rounded()))g") }
        return parts.isEmpty ? nil : parts.joined(separator: " + ")
    }

    /// 「ml·g」 — 이유식 g 이 들었을 때만. 분유 · 모유(병)만이면 「ml」.
    var unitText: String { solidGrams > 0 ? "ml·g" : "ml" }

    /// 「320ml·g」 — 더한 것이 없으면 nil.
    var displayText: String? { total > 0 ? totalText + unitText : nil }
}
