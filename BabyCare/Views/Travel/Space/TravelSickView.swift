import SwiftUI

/// 아이가 아플 때(6 가 · 시안 TB-Sick-Ga) — 홈 아이 칸에서 밀어 연다(뒤로 「‹ 홈」).
/// 구급 번호(공식 자료 · 확인한 날) · 오늘 밤 숙소 근처 소아과 지도 · 짐 칸에 적은 여행자 보험 · 면책.
struct TravelSickView: View {
    let vm: TripDetailViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        TravelList {
            if let guide = vm.sickGuide {
                content(guide)
            }
        }
    }

    @ViewBuilder
    private func content(_ guide: TripSickGuide) -> some View {
        // 머리(시안 22 굵게 · 13 회색)
        VStack(alignment: .leading, spacing: 4) {
            Text("아이가 아플 때")
                .travelFont(22, .bold, tracking: -0.02)
                .foregroundStyle(TravelStyle.ink)
            Text(guide.subtitle)
                .travelFont(13)
                .foregroundStyle(TravelStyle.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .travelRow(top: 4, bottom: 8)

        TravelSectionHeader(title: "구급차")
            .travelRow(top: 4)
        Group {
            if let emergency = guide.emergency {
                emergencyBox(emergency)
            } else {
                plainRow(TripSickGuide.emergencyEmpty, muted: true)
            }
        }
        .travelRow(bottom: 20)

        TravelBandRow()
        TravelSectionHeader(title: "가까운 소아과")
            .travelRow(top: 4)
        Button {
            if let url = guide.clinicURL { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                Text(guide.clinicLine)
                    .travelFont(15)
                    .travelLineHeight(1.45, size: 15)
                    .foregroundStyle(TravelStyle.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(TravelStyle.sub)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .overlay(alignment: .top) { TravelStyle.line.frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("travel.sick.clinic")
        .travelRow(bottom: 8)

        TravelBandRow()
        TravelSectionHeader(title: "여행자 보험")
            .travelRow(top: 4)
        plainRow(guide.insurance ?? TripSickGuide.insuranceEmpty, muted: guide.insurance == nil)
            .textSelection(.enabled)
            .travelRow(bottom: 8)

        // 면책 · 출처(시안 13 회색 두 줄)
        VStack(alignment: .leading, spacing: 4) {
            Text(guide.disclaimer)
            if let source = guide.sourceLine {
                Text(source)
            }
        }
        .travelFont(13)
        .travelLineHeight(1.5, size: 13)
        .foregroundStyle(TravelStyle.sub)
        .frame(maxWidth: .infinity, alignment: .leading)
        .travelRow(top: 12, bottom: 24)
    }

    /// 빨간 상자(시안 바탕 #FFF0F0 · 둥글기 12 · 번호 28 굵게 빨강 · 「119에 전화」 높이 52).
    private func emergencyBox(_ emergency: TripEmergencyNumber) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(emergency.number)
                    .travelFont(28, .bold)
                    .foregroundStyle(TravelStyle.red)
                    .monospacedDigit()
                Text(emergency.line)
                    .travelFont(15)
                    .travelLineHeight(1.45, size: 15)
                    .foregroundStyle(TravelStyle.body)
            }
            Button {
                if let url = URL(string: "tel:\(emergency.number)") { openURL(url) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "phone")
                        .font(.system(size: 17, weight: .semibold))
                    Text("\(emergency.number)에 전화")
                        .travelFont(16, .semibold)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 6).fill(TravelStyle.red))
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("travel.sick.call")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(TravelStyle.redChip))
    }

    /// 위 1px 선 · 높이 52 · 15(시안 보험 칸).
    private func plainRow(_ text: String, muted: Bool) -> some View {
        Text(text)
            .travelFont(15)
            .travelLineHeight(1.45, size: 15)
            .foregroundStyle(muted ? TravelStyle.sub : TravelStyle.ink)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .overlay(alignment: .top) { TravelStyle.line.frame(height: 1) }
    }
}
