//
//  BlowAwayStoneView.swift
//  T8-NoFrank
//
//  Created by JiJooMaeng on 8/8/25.
//

import SwiftUI

struct BlowAwayStoneView: View {
    @State private var blowDetector = BlowDetector()
    @State private var blowAwayTask: Task<Void, Never>?
    @State private var micPermissionTask: Task<Void, Never>?

    @State private var triggerActivated = false
    @State private var dustOffset: CGFloat = 0
    @State private var newStoneOffset: CGFloat = 400
    @State private var newStoneOpacity: Double = 0
    @State private var a2Offset: CGFloat = 0
    @State private var b2Offset: CGFloat = 0

    /// 마이크 권한: nil이면 아직 묻기 전, true면 입김을 듣는 중
    @State private var micGranted: Bool?
    /// 다 날리거나 건너뛰면 기록 카드를 보여 주고 잠시 뒤 홈으로 간다
    @State private var showRecord = false
    @State private var record = BreakRecord.latest()

    private var weekdayPrefix: String? {
        Weekday.today?.assetPrefix
    }

    /// 오늘 알람은 이미 깼으므로, 지금 이후 가장 가까운 알람
    private var nextAlarm: (date: Date, weekday: Weekday)? {
        let defaults = AppConstants.sharedDefaults
        guard let hour = defaults.object(forKey: "alarmHour") as? Int,
              let minute = defaults.object(forKey: "alarmMinute") as? Int,
              let weekdays = defaults.array(forKey: "alarmSelectedWeekdays") as? [Int],
              !weekdays.isEmpty,
              let date = BackgroundAudioPlayer.nextAlarmDate(
                after: Date(), hour: hour, minute: minute, weekdays: Set(weekdays)
              ),
              let weekday = Weekday(rawValue: Calendar.current.component(.weekday, from: date))
        else { return nil }
        return (date, weekday)
    }

    private var nextAlarmWeekdayPrefix: String? {
        nextAlarm?.weekday.assetPrefix
    }

    /// 남은 돌 더미 그림: 조각을 날린 만큼 작은 더미
    private var pileImageName: String {
        switch blowDetector.blowStage {
        case 0: return weekdayPrefix.map { "\($0)/Pebble1" } ?? "stoneDust"
        case 1: return weekdayPrefix.map { "\($0)/Pebble2" } ?? "stoneDustA1"
        default: return weekdayPrefix.map { "\($0)/Pebble3" } ?? "stoneDustB1"
        }
    }

    /// 다 불었거나 건너뛰어서 더미가 통째로 날아가는 중
    private var isBlowingAway: Bool {
        triggerActivated || blowDetector.blowStage >= 3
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

            // 무엇을 하면 되는지: 입김 안내, 마이크 상태, 날린 조각 수
            if !showRecord {
                VStack(spacing: 0) {
                    BlowGuide(stage: blowDetector.blowStage, micGranted: micGranted)
                        .padding(.top, 96)
                    Spacer()
                    // 건너뛰기는 이 버튼으로만 한다. 불다가 화면을 잘못 건드려 넘어가지 않게.
                    Button {
                        triggerBlowAwayAndNavigate()
                    } label: {
                        Text(NSLocalizedString("blow_skip", comment: "건너뛰기"))
                            .font(.custom(Pretendard.semiBold.rawValue, size: 16))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.vertical, 12)
                            .padding(.horizontal, 28)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 46)
                }
                .padding(.horizontal, 24)
                .transition(.opacity)
            }

            ZStack {
                VStack {
                    // 남은 돌 더미: 조각이 날아갈 때마다 작아지고, 다 불거나 건너뛰면 통째로 날아간다
                    Image(pileImageName)
                        .offset(x: isBlowingAway ? dustOffset : 0)
                        .opacity(isBlowingAway ? 1.0 - min(1.0, Double(abs(dustOffset / 300))) : 1)
                    // 날아가는 조각은 다음 조각이 떨어져도 끝까지 날아간다(길게 불면 후두둑)
                    ZStack(alignment: .top) {
                        if blowDetector.blowStage >= 1 {
                            Image(weekdayPrefix.map { "\($0)/Fallen_Pebble2" } ?? "stoneDustA2")
                                .rotationEffect(.degrees(Double(a2Offset) * 0.9))
                                .offset(
                                    x: a2Offset * 2 - 20,
                                    y: a2Offset * 2 - 100
                                )
                                .opacity(
                                    1.0 - min(1.0, Double(abs(a2Offset / 100)))
                                )
                        }
                        if blowDetector.blowStage >= 2 {
                            Image(weekdayPrefix.map { "\($0)/Fallen_Pebble3" } ?? "stoneDustB2")
                                .rotationEffect(.degrees(Double(-b2Offset) * 0.9))
                                .offset(
                                    x: -b2Offset * 2 - 60,
                                    y: b2Offset * 2 - 100
                                )
                                .opacity(
                                    1.0 - min(1.0, Double(abs(b2Offset / 100)))
                                )
                        }
                    }
                    Spacer()
                }
                .padding(.top, 426)
                VStack {
                    Image(nextAlarmWeekdayPrefix.map { "\($0)/0Stage" } ?? "RockDefault")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 189, height: 230)
                        .rotationEffect(.degrees(newStoneOffset == 0 ? 0 : 720))
                        .offset(x: newStoneOffset)
                        .opacity(newStoneOpacity)
                    Spacer()
                }
                .padding(.top, 359)
            }
            .accessibilityHidden(true)

            // 다 날리면: 몇 초 만에·며칠 연속 깼는지와 다음 알람
            if showRecord {
                VStack {
                    Spacer()
                    BreakRecordCard(record: record, nextAlarm: nextAlarm)
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 48)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: blowDetector.blowStage) { _, stage in
            switch stage {
            case 1:
                withAnimation(.easeOut(duration: 0.9)) {
                    a2Offset = -200
                }
            case 2:
                withAnimation(.easeOut(duration: 0.9)) {
                    b2Offset = -300
                }
            case 3:
                triggerBlowAwayAndNavigate()
            default:
                break
            }
        }
        // 조각이 하나씩 떨어질 때마다 톡톡
        .sensoryFeedback(.impact(weight: .light), trigger: blowDetector.blowStage)
        .onDisappear {
            blowDetector.stop()
            blowAwayTask?.cancel()
            micPermissionTask?.cancel()
        }
        .onAppear {
            triggerActivated = false
            dustOffset = 0
            newStoneOffset = 400
            newStoneOpacity = 0
            a2Offset = 0
            b2Offset = 0
            showRecord = false
            record = BreakRecord.latest()
            blowAwayTask = nil
            // 예전엔 화면이 뜨자마자 마이크 권한 창이 떠서, 왜 필요한지 모른 채 답해야 했다.
            // 입김 안내를 먼저 보여 준 뒤에 묻는다(처음 한 번만 시스템 창이 뜬다).
            micPermissionTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled, blowAwayTask == nil else { return }
                NotificationService.requestMicrophonePermission { granted in
                    micGranted = granted
                    if granted, blowAwayTask == nil {
                        blowDetector.start()
                    }
                }
            }
        }
    }

    private func triggerBlowAwayAndNavigate() {
        guard blowAwayTask == nil else { return }

        blowDetector.stop()
        micPermissionTask?.cancel()

        blowAwayTask = Task { @MainActor in
            withAnimation(.easeOut(duration: 1.6)) {
                dustOffset = -400
                newStoneOffset = 0
                newStoneOpacity = 1
                triggerActivated = true
            }
            withAnimation(.spring(duration: 0.45).delay(0.4)) {
                showRecord = true
            }

            // 다음 돌이 굴러오는 동안 기록 카드를 읽을 시간을 두고 홈으로 간다
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            // 알람 정지 + burst 노티 정리 + 퍼시스턴스 초기화
            BackgroundAudioPlayer.shared.stopAlarmAndBackToSilent()
            AppRouter.shared.navigate(.home)
        }
    }
}

/// 입김 단계 안내: 제목, 설명, 마이크 표시, 날린 조각 점 3개
private struct BlowGuide: View {
    let stage: Int
    let micGranted: Bool?

    private var isListening: Bool { micGranted == true }

    var body: some View {
        VStack(spacing: 8) {
            Text(NSLocalizedString(stage == 0 ? "blow_title" : "blow_more", comment: "후~ 불어서 날려요"))
                .font(.custom(Pretendard.bold.rawValue, size: 26))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)

            Text(subtitle)
                .font(.custom(Pretendard.medium.rawValue, size: 16))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)

            ZStack {
                Circle()
                    .stroke(Color.orange2.opacity(isListening ? 0.55 : 0.25), lineWidth: 2)
                    .frame(width: 92, height: 92)
                Circle()
                    .stroke(Color.orange2.opacity(isListening ? 0.3 : 0.12), lineWidth: 2)
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(isListening ? Color.orange1 : Color.white.opacity(0.12))
                    .frame(width: 64, height: 64)
                Image(systemName: micGranted == false ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(height: 128)
            .padding(.top, 6)
            .accessibilityHidden(true)

            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(index < stage ? Color.orange2 : Color.clear)
                        .overlay(Circle().stroke(Color.orange2, lineWidth: 1.5))
                        .frame(width: 11, height: 11)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(NSLocalizedString("blow_progress_label", comment: "날린 조각"))
            .accessibilityValue("\(min(stage, 3))/3")
        }
        .animation(.easeOut(duration: 0.25), value: stage)
        .animation(.easeOut(duration: 0.25), value: micGranted)
    }

    private var subtitle: String {
        if micGranted == false {
            return NSLocalizedString("blow_mic_off", comment: "마이크를 허용하면 불어서 날릴 수 있어요")
        }
        return NSLocalizedString(stage == 0 ? "blow_subtitle" : "blow_more_subtitle", comment: "마이크는 바람 소리만 들어요")
    }
}

/// 돌을 깬 기록과 다음 알람
private struct BreakRecordCard: View {
    let record: BreakRecord.Summary
    let nextAlarm: (date: Date, weekday: Weekday)?

    private var statsLine: String {
        var parts: [String] = []
        if let seconds = record.seconds {
            parts.append(String(format: NSLocalizedString("record_seconds_format", comment: "%d초 만에"), seconds))
        }
        parts.append(String(format: NSLocalizedString("record_streak_format", comment: "%d일 연속"), record.streak))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(NSLocalizedString("broke_rock_title", comment: "돌이 깨졌어요"))
                    .font(.custom(Pretendard.bold.rawValue, size: 24))
                    .foregroundStyle(.white)
                Text(statsLine)
                    .font(.custom(Pretendard.medium.rawValue, size: 16))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .accessibilityElement(children: .combine)

            if let nextAlarm {
                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(height: 1)
                HStack(spacing: 12) {
                    Image("\(nextAlarm.weekday.assetPrefix)/0Stage")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 48)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.whenText(nextAlarm.date))
                            .font(.custom(Pretendard.semiBold.rawValue, size: 17))
                            .foregroundStyle(.white)
                        Text(String(
                            format: NSLocalizedString("record_next_rock_format", comment: "%@ 돌이 기다려요"),
                            NSLocalizedString(nextAlarm.weekday.rockNameKey, comment: "요일 돌 이름")
                        ))
                        .font(.custom(Pretendard.regular.rawValue, size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if #available(iOS 26.0, *) {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(hex: "#070604").opacity(0.5))
                    .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.black160)
            }
        }
    }

    /// "내일 일요일 오전 9:41"처럼 다음 알람 때를 홈 카드와 같은 12시간제로
    static func whenText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.locale = Locale.current
        weekdayFormatter.setLocalizedDateFormatFromTemplate("EEEE")
        let weekdayName = weekdayFormatter.string(from: date)

        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let amPm = hour < 12
            ? NSLocalizedString("alarm_am", comment: "오전")
            : NSLocalizedString("alarm_pm", comment: "오후")
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        let time = "\(amPm) \(String(format: "%d:%02d", hour12, minute))"

        if calendar.isDate(date, inSameDayAs: now) {
            return "\(NSLocalizedString("record_today", comment: "오늘")) \(time)"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "\(NSLocalizedString("record_tomorrow", comment: "내일")) \(weekdayName) \(time)"
        }
        return "\(weekdayName) \(time)"
    }
}

private extension Weekday {
    /// 요일 돌 이름 키(일=태양, 월=달, 화=화성 …)
    var rockNameKey: String { "rock_\(assetPrefix.lowercased())" }
}

#Preview {
    BlowAwayStoneView()
}
