//
//  BlowDetectorTests.swift
//  T8-NoFrankTests
//
//  입김 단계(BlowDetector.feed) 단위 테스트: 길게 불면 조각이 잇달아 날아가는지.
//

import Testing
@testable import T8_NoFrank

@Suite("입김 단계 (BlowDetector)")
struct BlowDetectorTests {

    /// 마이크 한 토막 길이: 44.1kHz에서 2048 샘플
    private let frame = 2048.0 / 44_100.0

    private func blow(_ detector: BlowDetector, seconds: Double, isBlow: Bool = true) {
        var elapsed = 0.0
        while elapsed + frame / 2 < seconds {
            detector.feed(isBlow: isBlow, duration: frame)
            elapsed += frame
        }
    }

    @Test("한 번 길게(1.3초) 불면 세 조각이 다 날아간다")
    func oneLongBlowClearsAllPieces() {
        let detector = BlowDetector()
        blow(detector, seconds: 1.3)
        #expect(detector.blowStage == 3)
    }

    @Test("0.4초마다 한 조각씩 차례로 날아간다")
    func piecesFallOneByOne() {
        let detector = BlowDetector()
        var stages: [Int] = []
        for _ in 0..<26 { // 약 1.2초
            detector.feed(isBlow: true, duration: frame)
            if stages.last != detector.blowStage { stages.append(detector.blowStage) }
        }
        #expect(stages == [0, 1, 2, 3])
    }

    @Test("숨이 잠깐 끊겨도 처음부터 다시 세지 않는다")
    func shortGapKeepsProgress() {
        let detector = BlowDetector()
        blow(detector, seconds: 0.3)
        blow(detector, seconds: 0.05, isBlow: false)
        blow(detector, seconds: 0.25)
        #expect(detector.blowStage == 1)
    }

    @Test("오래 쉬면 모아 둔 입김은 사라진다")
    func longPauseDrainsProgress() {
        let detector = BlowDetector()
        blow(detector, seconds: 0.3)
        blow(detector, seconds: 0.5, isBlow: false)
        blow(detector, seconds: 0.3)
        #expect(detector.blowStage == 0)
    }

    @Test("다 날린 뒤에는 더 올라가지 않는다")
    func stopsAtThree() {
        let detector = BlowDetector()
        blow(detector, seconds: 3)
        #expect(detector.blowStage == 3)
    }
}
