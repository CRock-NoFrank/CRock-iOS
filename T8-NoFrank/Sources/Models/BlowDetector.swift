//
//  BlowDetection.swift
//  T8-NoFrank
//
//  Created by JiJooMaeng on 8/8/25.
//

import AVFoundation
import Accelerate
import Foundation

@Observable
final class BlowDetector {
    private var audioEngine: AVAudioEngine?
    private var currentStageBlowTime: Double = 0.0

    var blowStage: Int = 0

    /// 조각 하나를 날리는 데 드는 입김 길이(초). 예전엔 1.5초씩 세 번, 한 번도 끊기지 않게 불어야 했다.
    /// 이제 "후우우" 한 번 길게 불면 0.4초마다 하나씩 잇달아 날아간다.
    static let secondsPerPiece: Double = 0.4
    /// 숨이 잠깐 흔들려도 처음부터 다시 세지 않고, 끊긴 시간의 두 배만큼만 깎는다.
    static let gapPenalty: Double = 2.0

    private let fftSize = 2048
    private var fftSetup: FFTSetup?
    /// 마이크 감지가 실제로 돌고 있는지. 시작하지 않았는데 stop()이 세션을 건드리지 않게 한다.
    private var isRunning = false

    init() {
        // log2(2048) = 11
        fftSetup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    func start() {
        stop()
        blowStage = 0
        currentStageBlowTime = 0.0

        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playAndRecord,
                mode: .default,
                options: []
            )
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("설정 실패: \(error)")
            return
        }

        let engine = AVAudioEngine()
        audioEngine = engine

        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        let sampleRate = format.sampleRate

        // 마이크 입력 형식이 비어 있으면(오디오 경로가 바뀌는 중 등) installTap이 예외로 앱을 죽인다.
        // 그럴 땐 입김 감지를 건너뛴다(건너뛰기 버튼으로 넘어갈 수 있다).
        guard sampleRate > 0, format.channelCount > 0 else {
            print("⚠️ 마이크 입력 형식이 올바르지 않아 입김 감지를 건너뜀")
            audioEngine = nil
            restoreBackgroundAudio()
            return
        }

        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(fftSize), format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let isBlow = self.isBlowSound(buffer: buffer, sampleRate: sampleRate)
            let frameDuration = Double(buffer.frameLength) / sampleRate

            DispatchQueue.main.async {
                self.feed(isBlow: isBlow, duration: frameDuration)
            }
        }

        do {
            try engine.start()
            isRunning = true
        } catch {
            print("오류: \(error.localizedDescription)")
            input.removeTap(onBus: 0)
            audioEngine = nil
            restoreBackgroundAudio()
        }
    }

    // 바람 vs 음성 구별 전략: Spectral Flatness Measure (SFM)
    // - 바람: 잡음성 → 스펙트럼이 평탄 → SFM 높음 (0.05~0.3)
    // - 음성("아~"): 기본음+배음이 특정 주파수에만 집중 → SFM 낮음 (0.001~0.01)
    private func isBlowSound(buffer: AVAudioPCMBuffer, sampleRate: Double) -> Bool {
        guard let channelData = buffer.floatChannelData?[0],
              let fftSetup else { return false }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return false }

        // RMS 진폭 체크 (조금 떨어져서 불어도 잡히게 0.01에서 낮춤)
        var rms: Float = 0
        vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))
        guard rms > 0.007 else { return false }

        // 샘플 복사 + Hann 윈도우
        var samples = [Float](repeating: 0, count: fftSize)
        let copyCount = min(frameCount, fftSize)
        for i in 0..<copyCount { samples[i] = channelData[i] }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        vDSP_vmul(samples, 1, window, 1, &samples, 1, vDSP_Length(fftSize))

        // FFT → 파워 스펙트럼
        var real = [Float](repeating: 0, count: fftSize / 2)
        var imag = [Float](repeating: 0, count: fftSize / 2)
        var magnitudes = [Float](repeating: 0, count: fftSize / 2)

        real.withUnsafeMutableBufferPointer { realBuf in
            imag.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                samples.withUnsafeBytes { rawPtr in
                    vDSP_ctoz(
                        rawPtr.baseAddress!.assumingMemoryBound(to: DSPComplex.self),
                        2, &split, 1, vDSP_Length(fftSize / 2)
                    )
                }
                vDSP_fft_zrip(fftSetup, &split, 1, vDSP_Length(11), FFTDirection(FFT_FORWARD))
                magnitudes.withUnsafeMutableBufferPointer { magBuf in
                    vDSP_zvmags(&split, 1, magBuf.baseAddress!, 1, vDSP_Length(fftSize / 2))
                }
            }
        }

        // SFM = 기하평균 / 산술평균
        // 평탄한 스펙트럼(바람) → 1에 가까움, 뾰족한 스펙트럼(음성) → 0에 가까움
        let binCount = fftSize / 2
        var arithMean: Float = 0
        vDSP_meanv(magnitudes, 1, &arithMean, vDSP_Length(binCount))
        guard arithMean > 0 else { return false }

        let eps = arithMean * 1e-3 // log(0) 방지용 상대적 epsilon
        var logSum: Float = 0
        for mag in magnitudes {
            logSum += log(mag + eps)
        }
        let sfm = exp(logSum / Float(binCount)) / arithMean

        // print("RMS: \(rms), SFM: \(sfm)") // 값 확인 시 주석 해제
        return sfm > 0.03
    }

    /// 마이크 한 토막(약 0.05초)마다 불린다. 입김이 이어진 시간을 모아 조각을 하나씩 날린다.
    /// 조각을 날리고 남은 시간은 다음 조각으로 넘겨서, 끊지 않고 불면 세 조각이 후두둑 이어서 떨어진다.
    func feed(isBlow: Bool, duration: Double) {
        guard blowStage < 3 else { return }
        if isBlow {
            currentStageBlowTime += duration
            if currentStageBlowTime >= Self.secondsPerPiece {
                blowStage += 1
                currentStageBlowTime -= Self.secondsPerPiece
            }
        } else {
            currentStageBlowTime = max(0, currentStageBlowTime - duration * Self.gapPenalty)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        restoreBackgroundAudio()
    }

    /// 마이크를 놓은 뒤 공유 오디오 세션을 끄지 않고, 알람 대기용 무음 재생 세션으로 되돌린다.
    /// (예전엔 세션을 꺼 버려서 무음 재생이 멈추고 앱이 잠들어, iOS 17·18에서 다음 알람을 놓칠 수 있었다.)
    private func restoreBackgroundAudio() {
        BackgroundAudioPlayer.shared.restoreAudioSession()
    }
}
