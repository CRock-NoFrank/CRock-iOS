//
//  BreakingStoneView.swift
//  T8-NoFrank
//
//  Created by 문창재 on 8/9/25.
//

import SwiftUI

struct BreakingStoneView: View {
    /// 돌 깨기 진행도(0…1). 돌 장면이 흔들 때마다 알려 준다.
    @State private var breakProgress: Double = 0

    var body: some View {
        ZStack {
            Image("Home_Background")
                .resizable()
                .scaledToFill()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            Color.black
                .opacity(0.7)
                .ignoresSafeArea()

            MovingRockSpriteView(
                isBreakable: true,
                weekday: .today,
                onBreakProgress: { breakProgress = $0 }
            )
            .accessibilityHidden(true)

            // 예전에는 알람 시각을 검은 막 아래에 흐리게(약 1.5:1) 깔고 고정 여백(아래 500)으로 띄웠다.
            // 지금 시각을 밝게 보여 주고, 무엇을 해야 하는지와 얼마나 남았는지를 바로 아래에 둔다.
            VStack(spacing: 0) {
                TimelineView(.everyMinute) { context in
                    RingClock(date: context.date)
                }
                .padding(.top, 64)

                VStack(spacing: 14) {
                    Text(NSLocalizedString("ring_shake_title", comment: "세게 흔들어서 돌을 깨요"))
                        .font(.custom(Pretendard.semiBold.rawValue, size: 20))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)

                    BreakProgressBar(progress: breakProgress)
                }
                .padding(.top, 10)

                Spacer()
            }
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
        }
    }
}

/// 울림 화면의 지금 시각. 홈 카드와 같은 12시간제("오전 7:03")로 보여 준다.
private struct RingClock: View {
    let date: Date

    var body: some View {
        let hour = Calendar.current.component(.hour, from: date)
        let minute = Calendar.current.component(.minute, from: date)
        let amPm = hour < 12
            ? NSLocalizedString("alarm_am", comment: "오전")
            : NSLocalizedString("alarm_pm", comment: "오후")
        let hour12 = hour % 12 == 0 ? 12 : hour % 12

        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(amPm)
                .font(.custom(Pretendard.medium.rawValue, size: 26))
            Text(String(format: "%d:%02d", hour12, minute))
                .font(.alarmTime)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .combine)
    }
}

/// 돌 깨기 진행 막대. 금 가는 단계마다 한 칸씩, 지금 단계는 흔든 만큼 차오른다.
private struct BreakProgressBar: View {
    let progress: Double
    private let segments = 5

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<segments, id: \.self) { index in
                let fill = min(1, max(0, progress * Double(segments) - Double(index)))
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule()
                                .fill(Color.orange2)
                                .frame(width: geo.size.width * fill)
                        }
                    }
                    .frame(width: 40, height: 6)
            }
        }
        .animation(.easeOut(duration: 0.2), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NSLocalizedString("ring_progress_label", comment: "돌 깨기"))
        .accessibilityValue("\(Int(progress * 100))%")
    }
}

#Preview {
    BreakingStoneView()
}
