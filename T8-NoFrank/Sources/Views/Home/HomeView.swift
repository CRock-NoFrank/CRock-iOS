//
//  HomeView.swift
//  T8-NoFrank
//
//  Created by 나현흠 on 8/8/25.
//

import SwiftUI
import WidgetKit

struct HomeView: View {
    @AppStorage(
        "isAlarmEnabled",
        store: AppConstants.sharedDefaults
    ) private var isEnabled: Bool = false
    @State private var isModal: Bool = false
    /// 알람 편집 시트를 열 때마다 새 값으로 바꾼다.
    /// 시트 안의 @State는 한 번 만들어지면 다시 열어도 유지되기 때문에,
    /// id를 바꿔야 매번 지금 저장된 시간·요일·볼륨으로 새로 시작한다.
    @State private var alarmSettingSessionID = UUID()
    // 저장된 값을 초기값으로 바로 읽어서, 화면이 처음 그려질 때부터 저장된 알람이 보인다.
    // (onAppear에서 나중에 채우면 첫 프레임에 기본값이 보이고, iOS 27 SDK 빌드에서는 값이 아예 반영되지 않았음)
    @State private var alarmTime: Date = HomeView.savedAlarmTime()
    @State private var alarmVolume: Double = HomeView.savedAlarmVolume()
    @State private var alarmDays: [AlarmSettingView.DayItem] = HomeView.savedAlarmDays()

    /// 선택된 요일의 rawValue(일=1 … 토=7). 화면에 보이는 요일 순서를 따른다.
    private var selectedWeekdayValues: [Int] {
        alarmDays.compactMap { $0.isSelected ? $0.weekday.rawValue : nil }
    }

    private var nextAlarmWeekday: Weekday? {
        let selectedWeekdays = Set(selectedWeekdayValues)
        guard !selectedWeekdays.isEmpty else { return nil }

        let calendar = Calendar.current
        let now = Date()
        let comps = calendar.dateComponents([.hour, .minute], from: alarmTime)
        let alarmHour = comps.hour ?? 0
        let alarmMinute = comps.minute ?? 0

        for dayOffset in 0..<7 {
            let checkDate = calendar.date(byAdding: .day, value: dayOffset, to: now)!
            let weekday = calendar.component(.weekday, from: checkDate)

            if selectedWeekdays.contains(weekday) {
                var candidate = calendar.dateComponents([.year, .month, .day], from: checkDate)
                candidate.hour = alarmHour
                candidate.minute = alarmMinute
                candidate.second = 0

                if let candidateDate = calendar.date(from: candidate),
                   candidateDate > now {
                    return Weekday(rawValue: weekday)
                }
            }
        }
        return nil
    }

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

            // Group은 animation을 자식마다 따로 붙여서 빠지는 화면의 transition이 안 움직이므로 ZStack으로 감싼다
            ZStack {
                if isEnabled {
                    // 테두리 건초더미(RotationGrass)는 돌 장면 안에서 말랑한 물리 쿠션으로 그린다
                    MovingRockSpriteView(isBreakable: false, weekday: nextAlarmWeekday)
                        .onAppear {
                            WidgetCenter.shared.reloadAllTimelines()
                        }
                        // 알람을 끄면 건초가 서서히 사라지는 게 보이게. 돌은 사슬 화면이 그 자리에서 이어받는다.
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                } else {
                    // 알람이 꺼지면 돌이 사슬에 묶여 있다. 흔들면 사슬이 팽팽해지며 돌을 붙잡는다.
                    ChainedRockSpriteView()
                        .onAppear {
                            WidgetCenter.shared.reloadAllTimelines()
                        }
                        // 알람을 켜면 사슬 화면은 서서히 사라진다
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.45), value: isEnabled)
            // 배경과 돌은 장식이라 VoiceOver가 에셋 이름("Home_Background", "RockChain")을 읽지 않게 숨긴다
            .accessibilityHidden(true)

            GeometryReader { proxy in
                // 듀오를 펼친 화면처럼 가로가 더 넓으면 돌이 화면 높이를 거의 다 차지한다.
                // 그때 카드를 위에 두면 돌 얼굴을 덮으므로 아래로 내린다.
                let isWide = proxy.size.width > proxy.size.height
                VStack {
                    if isWide { Spacer() }
                    AlarmCard(
                        isOn: $isEnabled,
                        timeText: timeTextFormatted,
                        selectedWeekdays: Set(selectedWeekdayValues),
                        date: alarmTime
                    ) {
                        alarmSettingSessionID = UUID()
                        isModal.toggle()
                    }
                    // 넓은 화면에서 카드가 화면 끝까지 늘어나지 않게 폭을 제한한다
                    .frame(maxWidth: 560)
                    .padding(.top, isWide ? 0 : 160)
                    .padding(.bottom, isWide ? 36 : 0)
                    .padding(.horizontal, 16)
                    if !isWide { Spacer() }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .ignoresSafeArea(edges: .vertical)
        .onAppear {
            restoreAlarmIfNeeded()
            requestPermissionsInOrder()
        }
        .sheet(isPresented: $isModal) {
            NavigationStack {
                AlarmSettingView(
                    initialTime: alarmTime,
                    initialDays: alarmDays,
                    initialVolume: alarmVolume,
                    onSave: { newTime, newDays, newVolume in
                        alarmTime = newTime
                        alarmDays = newDays
                        alarmVolume = newVolume
                        persistAlarm()
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                )
                .id(alarmSettingSessionID)
                .navigationTitle(NSLocalizedString("alarm_edit_title", comment: "알람 편집"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color(hex: "151515"), for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
            }
            // 큰 글씨에서는 끝까지 펼쳐 볼 수 있게 큰 높이도 둔다
            .presentationDetents([.fraction(0.7), .large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: isEnabled) { _, newValue in
            // 울리는 중에는 돌을 깨야만 끌 수 있다. 스위치를 꺼도 되돌리고 돌 깨기 화면으로 보낸다.
            if BackgroundAudioPlayer.shared.isAlarmMode {
                if newValue == false {
                    isEnabled = true
                    AppRouter.shared.navigate(.breakingStone)
                }
                return
            }
            let saved = saveAlarmSchedule()

            if newValue == false {
                NotificationService.cancelAllNotifications()
                BackgroundAudioPlayer.shared.stopAll()
                print("알람 꺼짐")
            } else {
                BackgroundAudioPlayer.shared.startSilentSound(
                    hour: saved.hour,
                    minute: saved.minute,
                    weekdays: Set(saved.weekdays)
                )
                print("알람 켜짐")
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            // 시간대가 바뀌면 저장된 시·분으로 다시 만든다. 화면이 들고 있던 Date에서 시·분을 다시 뽑으면
            // 새 시간대 기준으로 밀린 시각(예: 9:00 → 0:00)이 다음 저장 때 그대로 기록됐다.
            alarmTime = Self.savedAlarmTime()
        }
    }

    private var timeTextFormatted: String {
        let comps = Calendar.current.dateComponents(
            [.hour, .minute],
            from: alarmTime
        )
        var hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        if hour == 0 {
            hour = 12
        } else if hour > 12 {
            hour -= 12
        }
        return String(format: "%d:%02d", hour, minute)
    }

    /// 알람 시간·요일·볼륨을 App Group에 저장하고, 저장한 시·분·요일을 돌려준다.
    /// 스위치만 켜도 볼륨이 저장되게 여기서 함께 저장한다(저장 안 된 볼륨은 0으로 읽혀 무음 알람이 됐다).
    /// 시간을 읽지 못하면 hour·minute는 -1이고 시·분은 저장하지 않는다.
    private func saveAlarmSchedule() -> (hour: Int, minute: Int, weekdays: [Int]) {
        let defaults = AppConstants.sharedDefaults
        defaults.set(alarmTime, forKey: "alarmTime")
        let comps = Calendar.current.dateComponents(
            [.hour, .minute],
            from: alarmTime
        )
        let hour = comps.hour ?? -1
        let minute = comps.minute ?? -1
        if comps.hour != nil && comps.minute != nil {
            defaults.set(hour, forKey: "alarmHour")
            defaults.set(minute, forKey: "alarmMinute")
        }
        let selectedWeekdays = selectedWeekdayValues
        defaults.set(selectedWeekdays, forKey: "alarmSelectedWeekdays")
        defaults.set(alarmVolume, forKey: "alarmVolume")
        return (hour, minute, selectedWeekdays)
    }

    /// 알람 편집 화면에서 저장했을 때 호출된다.
    /// 설정을 저장하고, 기존 예약을 정리한 뒤 알람이 켜져 있으면 새 설정으로 다시 시작한다.
    private func persistAlarm() {
        // 울리는 중에 편집 시트에서 저장해도 알람을 끄지 않는다. 돌을 깨야만 꺼진다.
        guard !BackgroundAudioPlayer.shared.isAlarmMode else {
            AppRouter.shared.navigate(.breakingStone)
            return
        }
        let saved = saveAlarmSchedule()

        print(
            "[Alarm][persist] time=\(alarmTime) (hour=\(saved.hour), minute=\(saved.minute))"
        )
        print("[Alarm][persist] days=\(saved.weekdays)")

        // 이전 설정으로 잡혀 있던 무음 루프·burst 노티·AlarmKit 알람 정리
        BackgroundAudioPlayer.shared.stopAll()
        if isEnabled {
            // 새 설정으로 백그라운드 오디오 재시작
            BackgroundAudioPlayer.shared.startSilentSound(
                hour: saved.hour,
                minute: saved.minute,
                weekdays: Set(saved.weekdays)
            )
            print("알람 설정 완료")
        }
    }

    /// 알림 권한 → AlarmKit 권한 순서로 하나씩 요청한다(권한 창이 겹치지 않게).
    /// AlarmKit 권한을 받기 전에 켜 둔 알람은 시스템 알람 등록이 건너뛰어지므로, 권한을 받은 직후 다시 등록한다.
    /// (예전엔 다음에 앱을 열 때까지 등록되지 않아, 그 사이 앱이 종료되면 알람이 울리지 않았다.)
    private func requestPermissionsInOrder() {
        Task {
            await NotificationService.requestAuthorizationAndWait()
            guard #available(iOS 26.0, *) else { return }
            let granted = await AlarmKitManager.shared.requestAuthorization()
            // 권한이 없어 건너뛰었던 시스템 알람 등록을 권한을 받은 지금 다시 한다.
            guard granted, isEnabled, !BackgroundAudioPlayer.isAlarmRingingPersisted() else { return }
            let comps = Calendar.current.dateComponents([.hour, .minute], from: alarmTime)
            guard let hour = comps.hour, let minute = comps.minute else { return }
            await AlarmKitManager.shared.scheduleMainAlarm(
                hour: hour, minute: minute, weekdays: Set(selectedWeekdayValues)
            )
            AlarmKitManager.shared.startObserving()
        }
    }

    /// 화면이 나타날 때 호출된다. 시간·요일·볼륨은 @State 초기값으로 이미 저장된 값을 읽어 왔고,
    /// 여기서는 알람이 켜져 있으면 백그라운드 무음 재생을 다시 시작한다.
    private func restoreAlarmIfNeeded() {
        print(
            "[Alarm][load] time=\(alarmTime) days=\(selectedWeekdayValues) volume=\(Int(alarmVolume * 100))%"
        )

        // 앱 시작 시 백그라운드 오디오 복원
        // 알람이 울리는 중이면 silent sound 재시작하지 않음 (T8_NoFrankApp에서 breakingStone으로 이동)
        if isEnabled && !BackgroundAudioPlayer.isAlarmRingingPersisted() {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: alarmTime)
            let hour = comps.hour ?? 0
            let minute = comps.minute ?? 0

            let weekdays: Set<Int> = Set(selectedWeekdayValues)

            BackgroundAudioPlayer.shared.startSilentSound(
                hour: hour,
                minute: minute,
                weekdays: weekdays
            )
            print("앱 시작 시 백그라운드 오디오 복원 완료")
        }
    }
}

// MARK: - 저장된 알람 읽기 (@State 초기값용)

private extension HomeView {
    /// 저장된 알람 시각. 저장된 적이 없으면 처음 실행 기본값인 오전 9:41.
    static func savedAlarmTime() -> Date {
        let defaults = AppConstants.sharedDefaults
        if let hour = defaults.object(forKey: "alarmHour") as? Int,
           let minute = defaults.object(forKey: "alarmMinute") as? Int {
            return todayAt(hour: hour, minute: minute)
        }
        if let savedTime = defaults.object(forKey: "alarmTime") as? Date {
            return savedTime
        }
        return todayAt(hour: AppConstants.defaultAlarmHour, minute: AppConstants.defaultAlarmMinute)
    }

    /// 저장된 알람 요일. 저장된 적이 없으면 처음 실행 기본값인 월~금.
    static func savedAlarmDays() -> [AlarmSettingView.DayItem] {
        let defaults = AppConstants.sharedDefaults
        let selected: Set<Int>
        if let savedWeekdays = defaults.array(forKey: "alarmSelectedWeekdays") as? [Int] {
            selected = Set(savedWeekdays)
        } else if let legacyNames = defaults.stringArray(forKey: "alarmSelectedDays") {
            selected = Set(legacyNames.compactMap { Weekday.fromLegacyName($0)?.rawValue })
        } else {
            selected = Set([Weekday.mon, .tue, .wed, .thu, .fri].map(\.rawValue))
        }
        return Weekday.ordered.map {
            .init(weekday: $0, isSelected: selected.contains($0.rawValue))
        }
    }

    /// 저장된 알람 볼륨. 저장된 적이 없으면 100%.
    static func savedAlarmVolume() -> Double {
        AppConstants.sharedDefaults.object(forKey: "alarmVolume") as? Double ?? 1.0
    }

    static func todayAt(hour: Int, minute: Int) -> Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = hour
        comps.minute = minute
        return Calendar.current.date(from: comps) ?? Date()
    }
}

#Preview {
    HomeView()
}

struct AlarmCard: View {
    @Binding var isOn: Bool
    var timeText: String
    var selectedWeekdays: Set<Int>
    var date: Date
    var onTap: () -> Void

    private let days: [Weekday] = Weekday.ordered

    var amPm: String {
        let hour = Calendar.current.component(.hour, from: date)
        return hour < 12
            ? NSLocalizedString("alarm_am", comment: "오전")
            : NSLocalizedString("alarm_pm", comment: "오후")
    }

    /// VoiceOver가 읽는 반복 요일. 요일 글자 7개를 따로 읽지 않고 한 문장으로 읽는다.
    private var repeatDescription: String {
        let names = days
            .filter { selectedWeekdays.contains($0.rawValue) }
            .map { NSLocalizedString($0.labelKey, comment: "요일") }
        guard !names.isEmpty else {
            return NSLocalizedString("alarm_repeat_none", comment: "반복 요일 없음")
        }
        return String(
            format: NSLocalizedString("alarm_repeat_format", comment: "반복: 월, 화"),
            names.joined(separator: ", ")
        )
    }

    /// 요일 글자 색. 고른 요일은 켜짐이면 주황, 꺼짐이면 밝은 회색이고,
    /// 안 고른 요일은 어두운 회색이지만 카드 배경과 3:1 이상 차이 나게 한다(예전 Gray2는 약 1.9:1).
    private func dayColor(selected: Bool) -> Color {
        if selected { return isOn ? .orange1 : Color(white: 0.75) }
        return Color(white: 0.42)
    }

    var body: some View {
        HStack(alignment: .center) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 4) {
                        ForEach(days.indices, id: \.self) { idx in
                            let weekday = days[idx]
                            let selected = selectedWeekdays.contains(weekday.rawValue)
                            Text(NSLocalizedString(weekday.labelKey, comment: "요일"))
                                .font(selected ? .caption1SemiBold : .caption1Medium)
                                .foregroundStyle(dayColor(selected: selected))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                    HStack(alignment: .firstTextBaseline, spacing: 13) {
                        Text(amPm)
                            .font(.custom(Pretendard.regular.rawValue, size: 20))
                        Text(timeText.isEmpty ? "7:00" : timeText)
                            .font(.custom(Pretendard.semiBold.rawValue, size: 30))
                        // 눌러서 편집할 수 있다는 단서
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.35))
                    }
                    // 꺼짐일 때도 시각이 배경에 묻히지 않게 밝은 회색을 쓴다
                    .foregroundStyle(isOn ? .white : Color(white: 0.75))
                    // 큰 글씨에서도 시각이 "0…"으로 잘리지 않게, 한 줄 안에서 글자를 줄인다
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(amPm) \(timeText)")
            .accessibilityValue(repeatDescription)
            .accessibilityHint(NSLocalizedString("alarm_card_hint", comment: "알람을 편집합니다"))
            .accessibilityAddTraits(.isButton)

            Spacer(minLength: 16)

            CustomToggle(isOn: $isOn)
        }
        .padding(24)
        .background {
            if #available(iOS 26.0, *) {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color(hex: "#070604").opacity(0.5))
                    .glassEffect(
                        .clear,
                        in: RoundedRectangle(
                            cornerRadius: 30,
                            style: .continuous
                        )
                    )
            } else {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(.black160)
            }
        }
        .frame(maxWidth: .infinity)
        // 높이를 109로 고정하면 큰 글씨에서 내용이 잘렸다. 최소 높이만 두고 글씨가 크면 카드가 늘어난다.
        .frame(minHeight: 109)
        .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .onTapGesture { onTap() }
        // 가장 큰 접근성 글씨에서는 카드가 화면을 넘지 않게 상한을 둔다
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
