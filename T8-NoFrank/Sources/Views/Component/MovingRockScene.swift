//
//  MovingRockScene.swift
//  T8-NoFrank
//
//  Created by SeanCho on 8/8/25.
//

import SpriteKit
import SwiftUI

class RockScene: SKScene, SKPhysicsContactDelegate {
    var rockPhase: Int = 0 {
        didSet { updateRockTexture(updatePhysics: true) }
    }
    var isRockPain: Bool = false {
        didSet { updateRockTexture(updatePhysics: false) }
    }
    var weekdayPrefix: String? = nil {
        didSet { updateRockTexture(updatePhysics: true) }
    }

    private let rockNode = SKSpriteNode()

    var tiltAcceleration: CGVector = .zero
    var isShaking: Bool = false

    // 벽 슬라이딩 햅틱 (드르르륵 진동)
    private var lastWallHapticTime: TimeInterval = 0
    private let wallHapticInterval: TimeInterval = 0.06
    private let wallHapticGenerator = UIImpactFeedbackGenerator(style: .soft)
    private var isContactingWall: Bool = false

    // 물리 충돌 카테고리
    private let rockCategory: UInt32 = 0x1 << 0
    private let wallCategory: UInt32 = 0x1 << 1
    private let hayCategory: UInt32 = 0x1 << 2

    // MARK: 말랑한 건초더미 (홈 알람 켜짐 화면 전용)
    /// 켜면 테두리 건초더미 그림(RotationGrass)을 장면 안에 그리고, 덩이마다 안 보이는 쿠션을 스프링으로 매단다.
    /// 돌이 쿠션을 밀면 그림은 한 장 그대로 두고 와프 격자로 그 부분만 움푹 눌렸다가 출렁이며 돌아온다.
    var isHayEnabled = false {
        didSet { if oldValue != isHayEnabled { rebuildHay() } }
    }
    private var hayNode: SKSpriteNode?
    private var hayCushions: [HayCushion] = []
    private var hayArtSize: CGSize = .zero
    private var hayIsResting = true
    private var lastHayHapticTime: TimeInterval = 0
    private let hayHaptic = UIImpactFeedbackGenerator(style: .soft)
    private let hayWarpColumns = 12
    private let hayWarpRows = 26

    private struct HayCushion {
        let node: SKNode
        let rest: CGPoint
        let radius: CGFloat
        /// 그림 안 위치(0~1, 왼쪽 아래가 0)
        let center01: SIMD2<Float>
    }

    /// RotationGrass 그림 속 건초더미 중심과 반지름(그림을 1291×2800 픽셀로 그렸을 때, 위쪽이 0).
    private static let hayBales: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
        (50, 250, 220), (320, 110, 220), (550, 80, 190), (870, 60, 200), (1180, 90, 180),
        (1200, 475, 225), (1180, 910, 210), (1180, 1330, 220), (1180, 1770, 220), (1180, 2210, 220),
        (1160, 2660, 220), (770, 2720, 200), (380, 2720, 220), (80, 2660, 200),
        (40, 2290, 210), (30, 1890, 210), (30, 1480, 200), (40, 1070, 210), (40, 650, 225),
    ]
    private static let haySourceSize = CGSize(width: 1291, height: 2800)

    #if DEBUG
    /// 시뮬레이터 확인용: -simulateTilt 인자를 주면 기울기와 흔들기를 흉내 낸다.
    private let isSimulatingTilt = CommandLine.arguments.contains("-simulateTilt")
    private var simulationStart: TimeInterval?
    private var nextSimulatedShake: TimeInterval = 1.2
    #endif

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        physicsWorld.gravity = .zero
        physicsWorld.contactDelegate = self
        wallHapticGenerator.prepare()

        // Setup Rock
        updateRockTexture(updatePhysics: true)
        rockNode.position = CGPoint(x: size.width / 2, y: size.height / 2)
        addChild(rockNode)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        physicsBody = SKPhysicsBody(edgeLoopFrom: frame)
        physicsBody?.friction = 0
        physicsBody?.restitution = 0.35
        physicsBody?.categoryBitMask = wallCategory
        physicsBody?.contactTestBitMask = rockCategory

        if !frame.contains(rockNode.position) {
            rockNode.position = CGPoint(x: size.width / 2, y: size.height / 2)
        }
        rebuildHay()
    }

    func updateRockTexture(updatePhysics: Bool) {
        let imageName: String
        if let prefix = weekdayPrefix {
            imageName = "\(prefix)/\(rockPhase)Stage\(isRockPain ? "_Bright" : "")"
        } else {
            imageName = "Rock\(rockPhase)\(isRockPain ? "pain" : "")"
        }
        let texture = SKTexture(imageNamed: imageName)
        rockNode.texture = texture

        if updatePhysics {
            rockNode.size = texture.size()

            setupPhysicsBody()
        }
    }

    private func setupPhysicsBody() {
        guard let texture = rockNode.texture else { return }

        // 오뚜기 효과: anchorPoint를 아래쪽으로 이동 (회전 중심이 아래로 내려감)
        rockNode.anchorPoint = CGPoint(x: 0.5, y: 0.3)
        
        let body = SKPhysicsBody(texture: texture, size: rockNode.size)

        body.allowsRotation = true
        body.linearDamping = 3.0
        body.angularDamping = 2.0
        body.restitution = 0.35
        body.friction = 0.2
        body.mass = 1.0
        body.categoryBitMask = rockCategory
        body.contactTestBitMask = wallCategory | hayCategory
        
        rockNode.physicsBody = body
    }

    func applyShake(vector: CGVector) {
        guard let body = rockNode.physicsBody else { return }

        let speed: CGFloat = 2500.0
        body.velocity = CGVector(dx: vector.dx * speed, dy: vector.dy * speed)

        let randomSpin = CGFloat.random(in: -5...5)
        body.angularVelocity = randomSpin
    }

    override func update(_ currentTime: TimeInterval) {
        #if DEBUG
        if isSimulatingTilt { simulateTilt(currentTime) }
        #endif
        if !isShaking, let body = rockNode.physicsBody {
            let accelPerG: CGFloat = 2000.0
            let force = CGVector(
                dx: tiltAcceleration.dx * accelPerG,
                dy: tiltAcceleration.dy * accelPerG
            )
            body.applyForce(force)
            
            // 오뚜기 효과: 회전 복원력 추가
            // 현재 회전 각도를 0도로 되돌리려는 토크
            let currentAngle = rockNode.zRotation
            let restoreTorque: CGFloat = -currentAngle * 10.0 // 복원력 강도
            let dampingTorque: CGFloat = -body.angularVelocity * 3.0 // 감쇠력
            body.applyTorque(restoreTorque + dampingTorque)
        }

        // 벽에 닿으면서 움직일 때 드르르륵 햅틱
        checkWallSliding(currentTime)
        updateHay()
    }

    // MARK: - SKPhysicsContactDelegate

    func didBegin(_ contact: SKPhysicsContact) {
        let masks = contact.bodyA.categoryBitMask | contact.bodyB.categoryBitMask
        if masks == (rockCategory | wallCategory) {
            isContactingWall = true
        }
        if masks == (rockCategory | hayCategory) {
            // 쿠션에 폭 파묻히는 느낌: 부딪힌 세기만큼 부드러운 진동
            let now = CACurrentMediaTime()
            if contact.collisionImpulse > 20, now - lastHayHapticTime > 0.08 {
                lastHayHapticTime = now
                hayHaptic.impactOccurred(intensity: min(contact.collisionImpulse / 400, 1))
            }
        }
    }

    func didEnd(_ contact: SKPhysicsContact) {
        let masks = contact.bodyA.categoryBitMask | contact.bodyB.categoryBitMask
        if masks == (rockCategory | wallCategory) {
            isContactingWall = false
        }
    }

    /// 돌이 벽에 닿아 있으면서 속도가 있으면 약한 햅틱 반복 발생
    private func checkWallSliding(_ currentTime: TimeInterval) {
        guard isContactingWall else { return }
        guard let body = rockNode.physicsBody else { return }

        let speed = hypot(body.velocity.dx, body.velocity.dy)
        guard speed > 5 else { return } // 너무 느리면 무시
        guard currentTime - lastWallHapticTime >= wallHapticInterval else { return }

        lastWallHapticTime = currentTime
        let intensity = min(speed / 400.0, 1.0)
        wallHapticGenerator.impactOccurred(intensity: intensity)
    }

    // MARK: - 건초더미

    /// 그림을 화면 크기에 맞춰(scaledToFill과 같게) 놓고, 덩이마다 쿠션 몸체와 스프링을 새로 만든다.
    private func rebuildHay() {
        hayNode?.removeFromParent()
        hayNode = nil
        for cushion in hayCushions {
            cushion.node.removeFromParent()
        }
        hayCushions = []
        physicsWorld.removeAllJoints()
        childNode(withName: "hayAnchors")?.removeFromParent()
        guard isHayEnabled, size.width > 10, size.height > 10 else { return }

        let texture = SKTexture(imageNamed: "RotationGrass")
        let tex = texture.size()
        guard tex.width > 0, tex.height > 0 else { return }
        let scale = max(size.width / tex.width, size.height / tex.height)
        let art = CGSize(width: tex.width * scale, height: tex.height * scale)
        hayArtSize = art
        let origin = CGPoint(x: (size.width - art.width) / 2, y: (size.height - art.height) / 2)

        let node = SKSpriteNode(texture: texture, size: art)
        node.position = CGPoint(x: size.width / 2, y: size.height / 2)
        node.zPosition = 10
        addChild(node)
        hayNode = node

        let anchors = SKNode()
        anchors.name = "hayAnchors"
        addChild(anchors)
        let src = Self.haySourceSize
        for bale in Self.hayBales {
            let u = bale.x / src.width
            let v = 1 - bale.y / src.height
            let rest = CGPoint(x: origin.x + u * art.width, y: origin.y + v * art.height)
            let radius = bale.r / src.width * art.width

            let anchor = SKNode()
            anchor.position = rest
            let anchorBody = SKPhysicsBody(circleOfRadius: 1)
            anchorBody.isDynamic = false
            anchorBody.categoryBitMask = 0
            anchorBody.collisionBitMask = 0
            anchor.physicsBody = anchorBody
            anchors.addChild(anchor)

            let cushion = SKNode()
            cushion.position = rest
            let body = SKPhysicsBody(circleOfRadius: radius * 0.86)
            body.mass = 2.5
            body.linearDamping = 2.0
            body.allowsRotation = false
            body.friction = 0.5
            body.restitution = 0.1
            body.categoryBitMask = hayCategory
            body.collisionBitMask = rockCategory
            body.contactTestBitMask = rockCategory
            cushion.physicsBody = body
            addChild(cushion)

            // 쉬는 자리에 매단 스프링: 눌렸다가 몇 번 출렁이며 돌아온다
            let spring = SKPhysicsJointSpring.joint(
                withBodyA: anchorBody, bodyB: body, anchorA: rest, anchorB: rest
            )
            spring.frequency = 3.5
            spring.damping = 0.16
            physicsWorld.add(spring)

            // 아무리 세게 밀어도 반지름의 45%까지만 눌린다(그 뒤로는 단단한 쿠션처럼 버팀)
            let limit = SKPhysicsJointLimit.joint(
                withBodyA: anchorBody, bodyB: body, anchorA: rest, anchorB: rest
            )
            limit.maxLength = radius * 0.45
            physicsWorld.add(limit)

            hayCushions.append(HayCushion(
                node: cushion, rest: rest, radius: radius,
                center01: SIMD2(Float(u), Float(v))
            ))
        }
        hayIsResting = true
    }

    /// 쿠션이 밀린 만큼 그림 격자를 옮긴다. 쿠션 중심 가까운 곳은 많이, 멀어질수록 덜 움직여 움푹 들어간다.
    private func updateHay() {
        guard let hayNode, !hayCushions.isEmpty else { return }
        // 기울이면 건초도 살짝 쏠린다
        for cushion in hayCushions {
            cushion.node.physicsBody?.applyForce(
                CGVector(dx: tiltAcceleration.dx * 90, dy: tiltAcceleration.dy * 90)
            )
        }
        let art = hayArtSize
        var moved: [(c: SIMD2<Float>, d: SIMD2<Float>, reach: Float)] = []
        for cushion in hayCushions {
            let dx = cushion.node.position.x - cushion.rest.x
            let dy = cushion.node.position.y - cushion.rest.y
            guard abs(dx) + abs(dy) > 0.3 else { continue }
            moved.append((
                cushion.center01,
                SIMD2(Float(dx / art.width), Float(dy / art.height)),
                Float(cushion.radius * 1.5)
            ))
        }
        if moved.isEmpty {
            if !hayIsResting {
                hayNode.warpGeometry = nil
                hayIsResting = true
            }
            return
        }
        hayIsResting = false
        let cols = hayWarpColumns, rows = hayWarpRows
        var source: [SIMD2<Float>] = []
        var destination: [SIMD2<Float>] = []
        source.reserveCapacity((cols + 1) * (rows + 1))
        destination.reserveCapacity((cols + 1) * (rows + 1))
        let w = Float(art.width), h = Float(art.height)
        for row in 0...rows {
            for col in 0...cols {
                let p = SIMD2(Float(col) / Float(cols), Float(row) / Float(rows))
                var offset = SIMD2<Float>(0, 0)
                for m in moved {
                    let dist = ((p.x - m.c.x) * w * (p.x - m.c.x) * w + (p.y - m.c.y) * h * (p.y - m.c.y) * h).squareRoot()
                    let t = dist / m.reach
                    guard t < 1 else { continue }
                    let falloff = (1 - t * t) * (1 - t * t)
                    offset += m.d * falloff
                }
                source.append(p)
                destination.append(p + offset)
            }
        }
        hayNode.warpGeometry = SKWarpGeometryGrid(
            columns: cols, rows: rows,
            sourcePositions: source, destinationPositions: destination
        )
    }

    #if DEBUG
    private func simulateTilt(_ currentTime: TimeInterval) {
        if simulationStart == nil { simulationStart = currentTime }
        let t = currentTime - (simulationStart ?? currentTime)
        tiltAcceleration = CGVector(dx: sin(t * 1.1) * 0.9, dy: cos(t * 0.8) * 0.9)
        if t > nextSimulatedShake {
            nextSimulatedShake = t + 1.6
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            applyShake(vector: CGVector(dx: cos(angle), dy: sin(angle)))
        }
    }
    #endif
}

struct MovingRockSpriteView: View {
    let isBreakable: Bool
    var weekday: Weekday? = nil
    /// 돌 깨기 진행도(0…1). 울림 화면이 안내 아래 진행 막대를 그리는 데 쓴다.
    var onBreakProgress: ((Double) -> Void)? = nil

    /// 금 가는 단계 수(0~4단계 다음에 깨짐)와 한 단계에 필요한 흔들기 횟수
    private static let phaseCount = 5
    private static let shakesPerPhase = 21

    @StateObject private var sceneWrapper = SceneWrapper()

    // 일반 let이면 부모가 다시 그릴 때마다 새 MotionManager(CMMotionManager)가 만들어지고,
    // .task에서 start한 인스턴스와 onDisappear에서 stopAll하는 인스턴스가 달라진다.
    @StateObject private var shakeManager = MotionManager()

    @State private var rockPhase: Int = 0
    @State private var rockPhaseCount: Int = 0
    @State private var isRockPain: Bool = false
    @State private var isShaking: Bool = false
    @State private var isSceneReady: Bool = false

    @State private var shakeTask: Task<Void, Never>? = nil
    @State private var tiltTask: Task<Void, Never>? = nil

    class SceneWrapper: ObservableObject {
        let scene: RockScene

        init() {
            let scene = RockScene()
            scene.scaleMode = .resizeFill
            self.scene = scene
        }
    }

    var body: some View {
        ZStack {
            SpriteView(
                scene: sceneWrapper.scene,
                options: [.allowsTransparency]
            )
            .background(Color.clear)
            // 홈에서는 테두리 건초더미가 장면 안에서 쿠션이 되므로 화면 끝까지 채운다
            .ignoresSafeArea()
            .opacity(isSceneReady ? 1 : 0)
            .onAppear {
                sceneWrapper.scene.isHayEnabled = !isBreakable
                sceneWrapper.scene.weekdayPrefix = weekday?.assetPrefix
                sceneWrapper.scene.rockPhase = rockPhase
                sceneWrapper.scene.isRockPain = isRockPain

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    withAnimation {
                        isSceneReady = true
                    }
                }
            }
            .onChange(of: weekday) { _, newValue in
                sceneWrapper.scene.weekdayPrefix = newValue?.assetPrefix
            }
            .onChange(of: rockPhase) { _, newValue in
                sceneWrapper.scene.rockPhase = newValue
            }
            .onChange(of: isRockPain) { _, newValue in
                sceneWrapper.scene.isRockPain = newValue
            }
            .onChange(of: isShaking) { _, newValue in
                sceneWrapper.scene.isShaking = newValue
            }
        }
        .overlay {
            ZStack {
                Image("DustLayer1").resizable().scaledToFill().opacity(
                    rockPhase > 0 ? 1 : 0
                )
                Image("DustLayer2").resizable().scaledToFill().opacity(
                    rockPhase > 2 ? 1 : 0
                )
                Image("DustLayer3").resizable().scaledToFill().opacity(
                    rockPhase > 4 ? 1 : 0
                )
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            shakeManager.start()

            shakeTask = Task {
                for await deg in shakeManager.shakeDegreesStream {
                    await handleShakeDegree(deg)
                }
            }

            tiltTask = Task {
                for await vec in shakeManager.tiltUnitStream {
                    await handleTiltVector(vec)
                }
            }
        }
        .onDisappear {
            shakeManager.stopAll()
            shakeTask?.cancel()
            tiltTask?.cancel()
        }
    }

    private func handleShakeDegree(_ deg: Int) async {
        if isBreakable { isRockPain = true }

        Task {
            try? await Task.sleep(for: .seconds(0.1))
            isRockPain = false
        }

        isShaking = true

        let theta = CGFloat(Double(deg) * .pi / 180)
        let ux = sin(theta)
        let uy = -cos(theta)
        let vector = CGVector(dx: ux, dy: -uy)

        sceneWrapper.scene.applyShake(vector: vector)

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        try? await Task.sleep(for: .seconds(0.1))

        if isBreakable {
            rockPhaseCount += 1
            if rockPhaseCount >= Self.shakesPerPhase {
                if rockPhase == Self.phaseCount - 1 {
                    onBreakProgress?(1)
                    handleBreakComplete()
                } else {
                    rockPhase += 1
                    rockPhaseCount = 0
                }
            }
            if rockPhase > 0 || rockPhaseCount > 0 {
                let done = Double(rockPhase * Self.shakesPerPhase + rockPhaseCount)
                onBreakProgress?(min(1, done / Double(Self.phaseCount * Self.shakesPerPhase)))
            }
        }

        isShaking = false
    }

    private func handleTiltVector(_ vec: CGVector) async {
        let deadzone: CGFloat = 0.02
        let ux = abs(vec.dx) < deadzone ? 0 : CGFloat(vec.dx)
        let uy = abs(vec.dy) < deadzone ? 0 : CGFloat(vec.dy)

        let targetUy = -uy

        let smoothing: CGFloat = 0.15
        let current = sceneWrapper.scene.tiltAcceleration
        let newX = current.dx * (1 - smoothing) + ux * smoothing
        let newY = current.dy * (1 - smoothing) + targetUy * smoothing

        sceneWrapper.scene.tiltAcceleration = CGVector(dx: newX, dy: newY)
    }

    private func handleBreakComplete() {
        rockPhase = 0
        rockPhaseCount = 0

        // 알람을 멈추면 울린 시각 기록이 지워지므로, 그 전에 몇 초 만에 깼는지와 연속 일수를 남긴다
        BreakRecord.recordBreak(ringStartedAt: BackgroundAudioPlayer.alarmRingingStartedAt())
        BackgroundAudioPlayer.shared.stopAlarmAndBackToSilent()

        AppRouter.shared.navigate(.blowAwayStone)
    }
}
