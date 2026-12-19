//
//  WeekdayToggleButton.swift
//  T8-NoFrank
//
//  Created by 나현흠 on 8/9/25.
//

import SwiftUI

struct WeekdayToggleButton: View {
    let title: String
    @Binding var isSelected: Bool

    var body: some View {
        Button(action: {
            isSelected.toggle()
        }) {
            Text(title)
                .font(.custom("Pretendard", size: 15))
                .foregroundStyle(Color.white)
                // 큰 글씨에서 글자가 동그라미 밖으로 넘치지 않게 줄인다(동그라미 7개가 한 줄에 들어가야 해서 크기는 고정)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(4)
        }
        .frame(width: 40, height: 40)
        // 고른 요일: 흰 글씨 대비가 약 2.6:1이던 Orange2 대신 Orange1(약 4.3:1)
        .background(Circle().fill(isSelected ? .orange1 : .gray2))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
