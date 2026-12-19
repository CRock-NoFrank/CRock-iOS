//
//  BreakRecord.swift
//  T8-NoFrank
//
//  돌을 깬 기록: 알람이 울리고 몇 초 만에 깼는지, 며칠 연속으로 깼는지.
//  돌을 깬 뒤 기록 카드("18초 만에 · 3일 연속")에 쓴다.
//

import Foundation

enum BreakRecord {
    struct Summary: Equatable {
        /// 알람이 울리고 돌을 깨기까지 걸린 초. 울린 시각을 모르면 nil.
        let seconds: Int?
        /// 며칠 연속으로 돌을 깼는지(오늘 포함).
        let streak: Int
    }

    private static let secondsKey = "lastBreakSeconds"
    private static let streakKey = "breakStreak"
    private static let lastDayKey = "lastBreakDay"

    /// 돌이 깨진 순간 부른다. 울린 시각이 남아 있으면 걸린 시간을 저장하고,
    /// 어제도 깼으면 연속 일수를 하나 늘린다(같은 날 또 깨면 그대로, 하루 이상 건너뛰면 1부터).
    @discardableResult
    static func recordBreak(
        now: Date = Date(),
        ringStartedAt: Date?,
        calendar: Calendar = .current,
        defaults: UserDefaults = AppConstants.sharedDefaults
    ) -> Summary {
        let seconds = ringStartedAt.map { max(0, Int(now.timeIntervalSince($0).rounded())) }
        let today = calendar.startOfDay(for: now)

        var streak = 1
        if let last = defaults.object(forKey: lastDayKey) as? Date {
            let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: today).day ?? 0
            let previous = max(1, defaults.integer(forKey: streakKey))
            if gap == 0 {
                streak = previous
            } else if gap == 1 {
                streak = previous + 1
            }
        }

        defaults.set(streak, forKey: streakKey)
        defaults.set(today, forKey: lastDayKey)
        if let seconds {
            defaults.set(seconds, forKey: secondsKey)
        } else {
            defaults.removeObject(forKey: secondsKey)
        }
        return Summary(seconds: seconds, streak: streak)
    }

    /// 마지막으로 저장한 기록. 한 번도 깬 적이 없으면 연속 1일, 걸린 시간 없음.
    static func latest(defaults: UserDefaults = AppConstants.sharedDefaults) -> Summary {
        Summary(
            seconds: defaults.object(forKey: secondsKey) as? Int,
            streak: max(1, defaults.integer(forKey: streakKey))
        )
    }
}
