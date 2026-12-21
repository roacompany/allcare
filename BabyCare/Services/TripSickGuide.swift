import Foundation

/// 아이가 아플 때(6 가 · 시안 TB-Sick-Ga) — 구급 번호 · 가까운 소아과 · 여행자 보험 · 면책. 순수.
struct TripSickGuide: Equatable, Sendable {
    /// 「오사카·교토 여행 중, 일본」.
    let subtitle: String
    let emergency: TripEmergencyNumber?
    /// 「오늘 밤 교토 숙소 근처 소아과를 지도에서 찾아요」.
    let clinicLine: String
    let clinicURL: URL?
    /// 짐 칸 「여행자 보험」에 적은 연락처.
    let insurance: String?
    let disclaimer: String
    /// 「119는 2026.12.21에 … 안내로 확인했어요.」
    let sourceLine: String?

    static let insuranceEmpty = "기본 준비에 보험 연락처를 적어 두면 여기 나와요"
    /// 구급 번호를 확인하지 않은 나라(공항 수유실 「이 공항은 아직 정보가 없어요」와 같은 꼴) — 번호를 지어내지 않는다.
    static let emergencyEmpty = "이 나라의 구급 번호는 아직 정보가 없어요"

    /// tonight = 오늘 밤 숙소 · staying = 체크아웃 전인 어젯밤 숙소(새벽 · 오전) — 있으면 지금 있는 그 숙소 근처를 찾는다.
    static func build(trip: Trip, tonight: TripBooking?, staying: TripBooking? = nil, today: Date, calendar: Calendar) -> TripSickGuide {
        let country = Self.country(of: trip)
        let emergency = country.flatMap(TripEmergencyCatalog.number(for:))
        let day = Trip.dayKey(today, calendar: calendar)
        let traveling = trip.startDay <= day && day <= trip.endDay
        let subtitle = "\(trip.city) 여행\(traveling ? " 중" : "")" + (emergency.map { ", \($0.countryName)" } ?? "")
        // 숙소 이름 대신 주소가 있으면 주소로 찾는다(같은 이름이 다른 지역에도 있다).
        let stay = staying ?? tonight
        let hotelName = stay?.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let near = [stay?.address, hotelName, trip.city].lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? trip.city
        let clinicLine: String
        if let name = hotelName, !name.isEmpty {
            // 체크아웃 전인 숙소는 「오늘 밤」이 아니다(새벽 · 오전)
            clinicLine = staying == nil ? "오늘 밤 \(name) 근처 소아과를 지도에서 찾아요" : "\(name) 근처 소아과를 지도에서 찾아요"
        } else {
            clinicLine = "\(trip.city) 근처 소아과를 지도에서 찾아요"
        }
        let word = country == "JP" ? "小児科" : "pediatric clinic"
        let contact = trip.insuranceContact?.trimmingCharacters(in: .whitespacesAndNewlines)
        let disclaimer = "이 안내는 진료를 대신하지 않아요." + (emergency.map { " 급하면 먼저 \($0.number)에 전화하세요." } ?? "")
        let checked = emergency?.sources.first?.checkedOn
        let sourceLine = emergency.flatMap { e in checked.map { "\(e.number)는 \($0)에 \(e.sourceNames) 안내로 확인했어요." } }
        return TripSickGuide(subtitle: subtitle, emergency: emergency, clinicLine: clinicLine,
                             clinicURL: GoogleMapsLink.place("\(word) \(near)"),
                             insurance: (contact?.isEmpty ?? true) ? nil : contact,
                             disclaimer: disclaimer, sourceLine: sourceLine)
    }

    /// 구급 번호를 낼 나라. 여행은 모두 「JP」로 만들어진다(7 가 전에 만든 일본 밖 여행도) — 그래서 「JP」는 증거가 있을 때만 믿는다:
    /// 일본 공항에 닿거나 떠나는 편이 있거나, 도시가 모두 자주 가는 일본 도시다. 다른 나라 코드는 그대로(검토 2026-12-22).
    static func country(of trip: Trip) -> String? {
        let code = trip.countryCode.uppercased()
        guard code == "JP" else { return code }
        let flown = trip.bookings.contains { booking in
            booking.kind == .flight && [booking.fromAirport, booking.toAirport].contains { AirportFacilityCatalog.country(of: $0) == "JP" }
        }
        let cities = TripCityList.split(trip.city)
        let known = !cities.isEmpty && cities.allSatisfy(TripCityList.common.contains)
        return flown || known ? "JP" : nil
    }
}
