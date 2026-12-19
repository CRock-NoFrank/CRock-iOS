//
//  BreakingStoneView.swift
//  T8-NoFrank
//
//  Created by 문창재 on 8/9/25.
//

import SwiftUI

struct BreakingStoneView: View {
    /// 울리는 알람의 시각 "HH:mm". 화면이 처음 그려질 때부터 보이도록 만들 때 바로 읽는다.
    private let alarmTimeText = BreakingStoneView.savedAlarmTimeText()

    var body: some View {
        ZStack {
            Image("Home_Background")
                .resizable()
                .scaledToFill()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .ignoresSafeArea()

            Text(alarmTimeText)
                .font(.alarmTime)
                .foregroundColor(.white)
                .padding(.bottom, 500)

            Color.black
                .opacity(0.7)
                .ignoresSafeArea()
            MovingRockSpriteView(isBreakable: true, weekday: .today)
        }
    }

    /// 저장된 알람 시·분. 저장돼 있지 않으면 홈 화면과 같은 기본 시각(9:41).
    /// (예전엔 "00:00"을 보여 줘서, 위젯으로만 켠 알람이 자정 알람처럼 보였다.)
    private static func savedAlarmTimeText() -> String {
        let defaults = AppConstants.sharedDefaults
        guard let hour = defaults.object(forKey: "alarmHour") as? Int,
              let minute = defaults.object(forKey: "alarmMinute") as? Int else {
            return String(format: "%02d:%02d", AppConstants.defaultAlarmHour, AppConstants.defaultAlarmMinute)
        }
        return String(format: "%02d:%02d", hour, minute)
    }
}

#Preview {
    BreakingStoneView()
}
