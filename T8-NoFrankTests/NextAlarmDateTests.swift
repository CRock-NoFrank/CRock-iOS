//
//  NextAlarmDateTests.swift
//  T8-NoFrankTests
//
//  다음 알람 시각 계산(nextAlarmDate) 단위 테스트.
//  요일을 하나만 고른 알람이 한 번 울린 뒤 다음 주에 다시 잡히는지가 핵심이다
//  (예전엔 오늘부터 6일 뒤까지만 봐서 nil이 되고, iOS 17·18에서 다음 주에 울리지 않았다).
//

import Foundation
import Testing
@testable import T8_NoFrank

@Suite("다음 알람 시각 계산 (nextAlarmDate)")
struct NextAlarmDateTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    /// 2026-12-19(토) hh:mm, 서울 시각
    private func saturday(hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: hour, minute: minute))!
    }

    private let saturdayWeekday = 7
    private let mondayToFriday: Set<Int> = [2, 3, 4, 5, 6]

    @Test("한 요일(토)만 골랐고 오늘 시각이 지났으면 → 다음 주 토요일 같은 시각")
    func singleWeekdayAfterTimeGoesToNextWeek() {
        let now = saturday(hour: 9, minute: 42)
        let next = BackgroundAudioPlayer.nextAlarmDate(
            after: now, hour: 9, minute: 41, weekdays: [saturdayWeekday], calendar: calendar
        )
        let expected = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 9, minute: 41))!
        #expect(next == expected)
    }

    @Test("한 요일(토)만 골랐고 오늘 시각 전이면 → 오늘")
    func singleWeekdayBeforeTimeIsToday() {
        let now = saturday(hour: 9, minute: 0)
        let next = BackgroundAudioPlayer.nextAlarmDate(
            after: now, hour: 9, minute: 41, weekdays: [saturdayWeekday], calendar: calendar
        )
        #expect(next == saturday(hour: 9, minute: 41))
    }

    @Test("월~금 알람, 토요일이면 → 다음 월요일")
    func weekdaysSkipWeekend() {
        let now = saturday(hour: 10, minute: 0)
        let next = BackgroundAudioPlayer.nextAlarmDate(
            after: now, hour: 7, minute: 0, weekdays: mondayToFriday, calendar: calendar
        )
        let expected = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 7, minute: 0))!
        #expect(next == expected)
    }

    @Test("고른 요일이 없으면 → nil")
    func noWeekdaysIsNil() {
        let next = BackgroundAudioPlayer.nextAlarmDate(
            after: saturday(hour: 10, minute: 0), hour: 7, minute: 0, weekdays: [], calendar: calendar
        )
        #expect(next == nil)
    }
}
