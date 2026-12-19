//
//  BreakRecordTests.swift
//  T8-NoFrankTests
//
//  돌 깨기 기록(BreakRecord) 단위 테스트: 걸린 시간과 연속 일수.
//

import Foundation
import Testing
@testable import T8_NoFrank

@Suite("돌 깨기 기록 (BreakRecord)")
struct BreakRecordTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    /// 테스트마다 비어 있는 저장소
    private func freshDefaults() -> UserDefaults {
        let name = "BreakRecordTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// 2026-12-day hh:mm, 서울 시각
    private func date(day: Int, hour: Int = 7, minute: Int = 0, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    @Test("처음 깨면 연속 1일, 울린 시각부터 걸린 초를 센다")
    func firstBreak() {
        let defaults = freshDefaults()
        let summary = BreakRecord.recordBreak(
            now: date(day: 19, minute: 0, second: 18),
            ringStartedAt: date(day: 19),
            calendar: calendar,
            defaults: defaults
        )
        #expect(summary == .init(seconds: 18, streak: 1))
        #expect(BreakRecord.latest(defaults: defaults) == summary)
    }

    @Test("어제에 이어 깨면 연속 일수가 늘고, 같은 날 또 깨면 그대로다")
    func consecutiveDays() {
        let defaults = freshDefaults()
        BreakRecord.recordBreak(now: date(day: 18), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        let nextDay = BreakRecord.recordBreak(now: date(day: 19), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        #expect(nextDay.streak == 2)
        let sameDay = BreakRecord.recordBreak(now: date(day: 19, hour: 8), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        #expect(sameDay.streak == 2)
    }

    @Test("하루 이상 건너뛰면 1일부터 다시 센다")
    func streakResets() {
        let defaults = freshDefaults()
        BreakRecord.recordBreak(now: date(day: 15), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        BreakRecord.recordBreak(now: date(day: 16), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        let afterGap = BreakRecord.recordBreak(now: date(day: 19), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        #expect(afterGap.streak == 1)
    }

    @Test("울린 시각을 모르면 걸린 시간은 비우고, 예전 값도 남기지 않는다")
    func unknownRingStart() {
        let defaults = freshDefaults()
        BreakRecord.recordBreak(now: date(day: 18, second: 30), ringStartedAt: date(day: 18), calendar: calendar, defaults: defaults)
        let summary = BreakRecord.recordBreak(now: date(day: 19), ringStartedAt: nil, calendar: calendar, defaults: defaults)
        #expect(summary.seconds == nil)
        #expect(BreakRecord.latest(defaults: defaults).seconds == nil)
    }
}
