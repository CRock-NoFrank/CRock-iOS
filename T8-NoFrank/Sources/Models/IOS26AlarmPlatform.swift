//
//  IOS26AlarmPlatform.swift
//  T8-NoFrank
//
//  iOS 26 이상의 알람 깨우기 방식. AlarmKit에 위임하고 Ringtone 채널 볼륨을 제어한다.
//

import Foundation

@available(iOS 26.0, *)
final class IOS26AlarmPlatform: AlarmPlatform {

    private static let appGroupID = AppConstants.appGroupID
    private static let originalRingerVolumeKey = "originalRingerVolume"

    private var originalRingerVolume: Float = 1.0

    /// 알람이 켜진 상태인지. 등록을 기다리는 사이 알람을 끄면(cancelAll) 방금 등록한 알람을 되돌리는 데 쓴다.
    private var isArmed = false

    func clearStaleAlarms() {}

    func scheduleAlarm(hour: Int, minute: Int, weekdays: Set<Int>) {
        isArmed = true
        Task { @MainActor [weak self] in
            await AlarmKitManager.shared.scheduleMainAlarm(
                hour: hour, minute: minute, weekdays: weekdays
            )
            // 등록을 기다리는 사이 알람을 껐다면, 방금 등록한 알람이 살아남지 않게 다시 지운다.
            guard self?.isArmed == true else {
                AlarmKitManager.shared.cancelMainAlarm()
                return
            }
            AlarmKitManager.shared.startObserving()
        }
    }

    func handleAlarmFired() {
        AlarmKitManager.markAlarmFired()
    }

    func applyAlarmVolume(target: Float) {
        // 이미 울리던 알람을 복원하는 중이면 처음 저장한 원래 벨소리 볼륨을 그대로 둔다.
        if let saved = UserDefaults(suiteName: Self.appGroupID)?
            .object(forKey: Self.originalRingerVolumeKey) as? Double, saved > 0 {
            originalRingerVolume = Float(saved)
        } else if let currentRinger = RingerVolumeController.shared.getVolume(for: .ringtone) {
            originalRingerVolume = currentRinger
            UserDefaults(suiteName: Self.appGroupID)?
                .set(Double(currentRinger), forKey: Self.originalRingerVolumeKey)
            print("💾 Original Ringtone volume: \(Int(currentRinger * 100))%")
        }
        let ok = RingerVolumeController.shared.setVolume(target, for: .ringtone)
        print("📢 Ringtone volume set to \(Int(target * 100))% — success=\(ok)")
    }

    func reinforceAlarmVolume(target: Float) {
        _ = RingerVolumeController.shared.setVolume(target, for: .ringtone)
    }

    func restoreAlarmVolume() {
        _ = RingerVolumeController.shared.setVolume(originalRingerVolume, for: .ringtone)
        UserDefaults(suiteName: Self.appGroupID)?.removeObject(forKey: Self.originalRingerVolumeKey)
        print("🔄 Ringtone volume restored to: \(Int(originalRingerVolume * 100))%")
    }

    func loadPersistedAlarmVolume() {
        if let savedRinger = UserDefaults(suiteName: Self.appGroupID)?
            .double(forKey: Self.originalRingerVolumeKey), savedRinger > 0 {
            originalRingerVolume = Float(savedRinger)
        } else if let currentRinger = RingerVolumeController.shared.getVolume(for: .ringtone) {
            originalRingerVolume = currentRinger
        }
    }

    func stopAlerting() {
        // 울리는 알람을 먼저 바로 멈추고, 그다음 backup을 지운다.
        // backup을 먼저 지우면 "main은 아직 울리는 중"이라는 상태가 관찰자에게 한 번 더 전달돼서,
        // 방금 돌을 깼는데도 다시 울리고 돌 깨기 화면으로 돌아갔다.
        AlarmKitManager.shared.stopAlertingAlarmsSync()
        AlarmKitManager.shared.cancelBackupAlarm()
        AlarmKitManager.clearAlarmFiredMark()
    }

    func cancelAll() {
        isArmed = false
        AlarmKitManager.shared.cancelAllAlarms()
        AlarmKitManager.shared.stopObserving()
        AlarmKitManager.clearAlarmFiredMark()
    }

    /// AlarmKit 권한이 있으면 앱이 종료돼도 시스템이 울려 주므로 경고가 필요 없다.
    /// 권한이 꺼져 있으면 앱이 종료될 때 알람이 없으니 iOS 18처럼 경고를 띄운다.
    var needsTerminationWarning: Bool { !AlarmKitManager.shared.isAuthorized }
}
