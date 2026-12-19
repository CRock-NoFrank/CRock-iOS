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

            // 지금 시각은 상태 막대에 이미 있으므로 따로 크게 두지 않는다.
            // 무엇을 해야 하는지와 얼마나 남았는지만 위에 둔다.
            VStack(spacing: 14) {
                Text(NSLocalizedString("ring_shake_title", comment: "세게 흔들어서 돌을 깨요"))
                    .font(.custom(Pretendard.semiBold.rawValue, size: 22))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                BreakProgressBar(progress: breakProgress)

                Spacer()
            }
            .padding(.top, 72)
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
        }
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
