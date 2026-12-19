//
//  AlarmSettingView.swift
//  T8-NoFrank
//
//  Created by 나현흠 on 8/8/25.
//

import AVFoundation
import SwiftUI

struct AlarmSettingView: View {

    struct DayItem: Identifiable {
        let weekday: Weekday
        var isSelected: Bool
        var id: Int { weekday.rawValue }
        var labelKey: String { weekday.labelKey }
    }
    @State private var time: Date
    @State private var days: [DayItem]
    @State private var volume: Double
    @State private var previewPlayer: AVAudioPlayer?
    @State private var previewStopTask: Task<Void, Never>?
    private let onSave: (Date, [DayItem], Double) -> Void
    @Environment(\.dismiss) var dismiss

    init(
        initialTime: Date,
        initialDays: [DayItem],
        initialVolume: Double,
        onSave: @escaping (Date, [DayItem], Double) -> Void
    ) {
        self.onSave = onSave
        _time = State(initialValue: initialTime)
        _days = State(initialValue: initialDays)
        _volume = State(initialValue: initialVolume)
    }
    
    private var hasSelectedDays: Bool {
        days.contains { $0.isSelected }
    }

    var body: some View {
        VStack {
            ZStack(alignment: .top) {
                Color(hex: "151515").ignoresSafeArea()
                // 큰 글씨에서는 내용이 시트보다 길어져 볼륨이 화면 끝에 붙었다. 스크롤로 끝까지 볼 수 있게 한다.
                ScrollView {
                    VStack {
                        DatePicker(
                            "",
                            selection: $time,
                            displayedComponents: [.hourAndMinute]
                        )
                        .padding(.horizontal, 0)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .environment(
                            \.locale,
                            Locale(
                                identifier: Locale.preferredLanguages.first ?? "ko"
                            )
                        )
                        .colorScheme(.dark)

                        VStack {
                            Text(NSLocalizedString("alarm_days", comment: "요일"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(Color.white)
                                .font(.custom("Pretendard", size: 19))
                                .padding(.leading, 30)
                                .padding(.bottom, 17)
                            HStack(spacing: 9) {
                                ForEach($days, id: \.weekday) { $day in
                                    WeekdayToggleButton(
                                        title: NSLocalizedString(day.labelKey, comment: "요일"),
                                        isSelected: $day.isSelected
                                    )
                                }
                            }
                        }
                        .padding(.bottom, 30)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(NSLocalizedString("alarm_volume", comment: "볼륨"))
                                    .foregroundStyle(Color.white)
                                    .font(.custom("Pretendard", size: 19))
                                Spacer()
                                // 검정 위 진회색이라 거의 안 보이던 볼륨 값(약 1:1)을 밝힌다
                                Text("\(Int(volume * 100))%")
                                    .foregroundStyle(Color(white: 0.75))
                                    .font(.custom(Pretendard.semiBold.rawValue, size: 16))
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 30)

                            Slider(value: $volume, in: 0.0...1.0, step: 0.1)
                                .accentColor(Color(hex: "#BE5F1B"))
                                .padding(.horizontal, 30)
                                .onChange(of: volume) { _, newValue in
                                    playVolumePreview(newValue)
                                }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if #available(iOS 26, *) {
                    Button(
                        action: {
                            dismiss()
                        },
                        label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(Color(hex: "#FFFFFF"))
                        }
                    )
                    // iOS 26 툴바는 버튼마다 동그란 유리 배경을 이미 깔아 준다.
                    // 여기에 .glassEffect()를 또 얹으면 동그라미 안에 세로 알약 모양 유리가 겹쳐 보였다.
                } else {
                    Button(
                        action: {
                            dismiss()
                        },
                        label: {
                            Text(NSLocalizedString("alarm_cancel", comment: "취소"))
                                .foregroundStyle(Color(hex: "#BE5F1B"))
                        }
                    )
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if #available(iOS 26, *) {
                    Button(
                        action: save,
                        label: {
                            Image(systemName: "checkmark")
                                .foregroundStyle(
                                    hasSelectedDays
                                    ? Color(hex: "#FFFFFF")
                                    : Color.gray
                                )
                        }
                    )
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: "#BE5F1B"))
                    .disabled(!hasSelectedDays)
                } else {
                    Button(
                        action: save,
                        label: {
                            Text(NSLocalizedString("alarm_save", comment: "저장"))
                                .foregroundStyle(
                                    hasSelectedDays
                                    ? Color(hex: "#BE5F1B")
                                    : Color.gray
                                )
                        }
                    )
                    .disabled(!hasSelectedDays)
                }
            }
        }
        .onDisappear {
            previewStopTask?.cancel()
            previewPlayer?.stop()
        }
    }

    private func playVolumePreview(_ volume: Double) {
        previewStopTask?.cancel()
        previewPlayer?.stop()
        guard let url = Bundle.main.url(
            forResource: "NotiSound28sec",
            withExtension: "caf"
        ) else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = Float(volume)
            player.numberOfLoops = 0
            player.prepareToPlay()
            player.play()
            previewPlayer = player
            previewStopTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                player.stop()
            }
        } catch {
            print("볼륨 미리듣기 재생 실패: \(error)")
        }
    }

    /// 편집한 값을 홈으로 넘기고 닫는다.
    /// 저장과 알람 재시작은 HomeView.persistAlarm()이 한 번에 처리한다.
    private func save() {
        onSave(time, days, volume)
        dismiss()
    }
}

#Preview {
    HomeView()
}
