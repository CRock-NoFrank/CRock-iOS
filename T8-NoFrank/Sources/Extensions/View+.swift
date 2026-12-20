//
//  View+.swift
//  T8-NoFrank
//
//  Created by Sean Cho on 8/15/25.
//

import SwiftUI

extension View {
    /// 디바이스의 스크린 너비
    @available(*, deprecated, message: "창 크기를 따라가지 않습니다(iPhone Duo 접기·펼치기). 부모가 준 크기를 채우려면 frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)이나 GeometryReader를 쓰세요.")
    var screenWidth: CGFloat {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .screen
            .bounds.width) ?? 0
    }

    /// 디바이스의 스크린 높이
    @available(*, deprecated, message: "창 크기를 따라가지 않습니다(iPhone Duo 접기·펼치기). 부모가 준 크기를 채우려면 frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)이나 GeometryReader를 쓰세요.")
    var screenHeight: CGFloat {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .screen
            .bounds.height) ?? 0
    }
}
