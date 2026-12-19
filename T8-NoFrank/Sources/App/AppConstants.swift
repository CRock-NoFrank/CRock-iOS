//
//  AppConstants.swift
//  T8-NoFrank
//

import Foundation

enum AppConstants {
    /// 앱과 위젯이 알람 설정을 나눠 쓰는 App Group.
    /// 위젯 타깃의 `CRockWidget/CRockWidget.swift`에 있는 값과 같아야 한다.
    static let appGroupID = "group.CRockWidget"

    /// App Group으로 공유하는 UserDefaults.
    /// suiteName이 앱 번들 ID나 전역 도메인이 아니면 nil이 되지 않으므로 여기서 한 번만 꺼낸다.
    static let sharedDefaults = UserDefaults(suiteName: appGroupID)!

    /// 알람을 한 번도 저장하지 않았을 때 쓰는 기본 시각(오전 9:41).
    /// 홈 화면과 돌 깨기 화면이 같은 값을 보여 주도록 한곳에 둔다. 위젯도 같은 값을 쓴다.
    static let defaultAlarmHour = 9
    static let defaultAlarmMinute = 41
}
