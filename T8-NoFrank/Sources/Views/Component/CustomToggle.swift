//
//  C.swift
//  T8-NoFrank
//
//  Created by 이주현 on 8/9/25.
//

import SwiftUI

struct CustomToggle: View {
    @Binding var isOn: Bool

    init(isOn: Binding<Bool>) {
        self._isOn = isOn
    }

    var body: some View {
        let switchSize = CGSize(width: 52, height: 32)

        ZStack(alignment: .top) {
            // 라벨은 화면에 안 보이지만 VoiceOver가 "알람, 스위치"로 읽는다(예전엔 이름 없는 스위치)
            Toggle(NSLocalizedString("alarm_toggle_label", comment: "알람"), isOn: $isOn)
                .labelsHidden()
                .tint(isOn ? .orange1 : .gray1)
                .frame(width: switchSize.width, height: switchSize.height)
        }
    }
}

#Preview {
    CustomToggle(isOn: .constant(false))
}
