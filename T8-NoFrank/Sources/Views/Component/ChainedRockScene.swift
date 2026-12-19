//
//  ChainedRockScene.swift
//  T8-NoFrank
//
//  알람이 꺼져 있을 때 홈 화면에 표시되는 "사슬에 묶인 돌" 2D 물리 씬과 SwiftUI 래퍼.
//  움직임은 모두 SpriteKit 물리엔진(바디, 조인트, 중력, 충격량)이 만든다:
//  - 돌 복원: 정적 중심 앵커와 돌 사이의 SKPhysicsJointSpring
//  - 바깥 사슬: 정적 화면 끝 앵커 ↔ 고리(SKPhysicsJointPin) ↔ 돌 + SKPhysicsJointLimit 하드 스톱
//  - X자 사슬·모서리·캡 고리: 돌의 자식 노드로 계층 이동
//

import SpriteKit
import SwiftUI
import UIKit

final class ChainedRockScene: SKScene {
    static let referenceSize = CGSize(width: 393, height: 342)
    static let groupOpacity: Double = 0.6

    // MARK: - 393×342 기준 좌표 및 치수 (SpriteKit Y-up 기준)

    private static let refRockRestPosition = CGPoint(x: 204.51, y: 170.90)
    private static let refRockSize = CGSize(width: 189.85, height: 231.19)
    private static let refLinkSize = CGSize(width: 38.0524, height: 22.4571)
    private static let refLinkPitch: CGFloat = 35.5571

    private static let refDirUpperLeft = CGVector(dx: -175.90, dy: 23.50)
    private static let refDirUpperRight = CGVector(dx: 177.25, dy: 10.00)
    private static let refDirLowerLeft = CGVector(dx: -175.20, dy: -28.00)
    private static let refDirLowerRight = CGVector(dx: 176.90, dy: -15.00)

    /// 사슬 총길이를 정지 거리보다 길게 두는 여유량(이 길이만큼 밀리면 사슬이 일직선으로 팽팽해지며 멈춤)
    private static let refChainSlack: CGFloat = 18.0
    private static let refOffscreenAnchorMargin: CGFloat = 16.0
    private static let refWallAnchorLiftY: CGFloat = 13.0
    private static let refRotationSpringArmY: CGFloat = 85.0

    // MARK: - 물리엔진 튜닝 값

    private let baseGravityMagnitude: CGFloat = 9.0
    private let rockMass: CGFloat = 4.0
    private let linkMass: CGFloat = 0.04

    private let centerSpringFrequency: CGFloat = 0.68
    private let rotationSpringFrequency: CGFloat = 1.02
    private let springDamping: CGFloat = 0.78

    private let rockLinearDamping: CGFloat = 2.2
    private let rockAngularDamping: CGFloat = 8.0
    private let rockRestitution: CGFloat = 0.2
    private let linkLinearDamping: CGFloat = 4.2
    private let linkAngularDamping: CGFloat = 5.0

    private let baseRockShakeImpulse: CGFloat = 2900.0
    private let baseLinkRattleImpulse: CGFloat = 4.5

    // MARK: - 레이아웃 및 노드 상태

    private var appliedCanvasSize: CGSize = .zero
    private var appliedRockBoxTopDown: CGRect = .zero
    private var pendingCanvasSize: CGSize = .zero
    private var pendingRockBoxTopDown: CGRect = .zero

    private var layoutScale: CGFloat = 1.0
    private var boxOriginSK: CGPoint = .zero
    private var rockRestPosition = CGPoint(x: 204.51, y: 170.90)
    private var currentLinkSize = CGSize(width: 38.0524, height: 22.4571)
    private var currentLinkPitch: CGFloat = 35.5571

    private let rockNode = SKSpriteNode()
    private var managedSceneNodes: [SKNode] = []
    private var dynamicChainLinks: [[SKSpriteNode]] = []
    private var isSceneConfigured = false

    /// 사슬 장면을 다 짓고 첫 프레임을 처리한 뒤 한 번 알린다. SwiftUI는 그때 장면을 보이게 한다.
    var onFirstFrame: (() -> Void)?
    private var didReportFirstFrame = false

    // MARK: - 알람을 끌 때 연출 상태 (사슬이 날아와 돌을 잡아 가운데로)

    private struct IntroChain {
        let spec: OuterChainSpec
        var links: [SKSpriteNode] = []
    }

    /// 사슬 한 줄이 날아오는 시간과 줄마다 엇갈리는 간격. 네 줄이 다 닿은 뒤에 잡는다.
    private static let introFlyDuration: TimeInterval = 0.42
    private static let introStagger: TimeInterval = 0.05
    private static let introGrabTime: TimeInterval = 0.58
    /// 잡은 뒤 용수철처럼 끌려와 자리 잡는 시간
    private static let introYankDuration: TimeInterval = 0.75

    private var introChains: [IntroChain] = []
    private var introStart: CGPoint = .zero
    private var introStartRotation: CGFloat = 0
    private var introRest: CGPoint = .zero
    private var introBeganAt: TimeInterval?
    private var didGrab = false
    private var isRunningIntro = false
    /// 이 연출로 시작했는지. SwiftUI는 그때 서서히 나타나는 대신 바로 보이게 한다(돌이 끊기지 않게).
    private(set) var hasGrabIntro = false
    private lazy var grabHaptic = UIImpactFeedbackGenerator(style: .heavy)

    /// SpriteKit 좌표계(Y-up) 기준 중력 단위 벡터. 기본값 `(0, -1)`은 폰을 똑바로 세운 상태.
    var tiltGravity: CGVector = CGVector(dx: 0, dy: -1) {
        didSet { applyGravityToWorld() }
    }

    private var lastShakeTime: TimeInterval = -10

    #if DEBUG
    let isSimulatingTilt: Bool = CommandLine.arguments.contains("-simulateTilt")
    private var simulationStartTime: TimeInterval?
    private var nextSimulatedShakeTime: TimeInterval = 1.4
    private var simulatedShakeIndex: Int = 0
    #endif

    // MARK: - 캐시된 텍스처

    private lazy var rockTexture: SKTexture = {
        UIImage(named: "RockDefault").map { SKTexture(image: $0) } ?? SKTexture(imageNamed: "Mon/0Stage")
    }()
    private lazy var midLinkTexture: SKTexture = loadTexture(named: "ChainLink")
    private lazy var cleanEndTexture: SKTexture = loadTexture(named: "ChainLinkEnd")
    private lazy var cleanStartTexture: SKTexture = {
        makeHorizontallyFlippedTexture(named: "ChainLinkEnd") ?? cleanEndTexture
    }()
    private var cachedTextures: [String: SKTexture] = [:]

    // MARK: - 초기화

    override init(size: CGSize = ChainedRockScene.referenceSize) {
        super.init(size: size)
        scaleMode = .fill
        backgroundColor = .clear
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        scaleMode = .fill
        backgroundColor = .clear
    }

    override func didMove(to view: SKView) {
        super.didMove(to: view)
        backgroundColor = .clear
        view.allowsTransparency = true

        if !isSceneConfigured, pendingCanvasSize.width > 1, pendingRockBoxTopDown.width > 1 {
            rebuildScene(canvasSize: pendingCanvasSize, rockBoxTopDown: pendingRockBoxTopDown)
        }
    }

    // MARK: - 레이아웃 반영 및 리사이즈 재구성

    /// 돌을 그리는 기준 상자(393×342)를 화면 한가운데에 둔다.
    /// 넓은 화면(듀오 펼침)에서도 돌 크기는 폰과 같고 사슬만 화면 끝까지 길어진다. 393pt보다 좁은 화면에서만 그만큼 줄인다.
    static func centeredRockBox(in canvas: CGSize) -> CGRect {
        let s = min(1, canvas.width / referenceSize.width)
        let box = CGSize(width: referenceSize.width * s, height: referenceSize.height * s)
        return CGRect(
            x: (canvas.width - box.width) / 2, y: (canvas.height - box.height) / 2,
            width: box.width, height: box.height
        )
    }

    func updateLayout(canvasSize: CGSize, rockBoxTopDown: CGRect) {
        guard canvasSize.width > 1, canvasSize.height > 1,
              rockBoxTopDown.width > 1, rockBoxTopDown.height > 1 else { return }

        pendingCanvasSize = canvasSize
        pendingRockBoxTopDown = rockBoxTopDown

        let sameCanvas = abs(canvasSize.width - appliedCanvasSize.width) < 0.5 &&
            abs(canvasSize.height - appliedCanvasSize.height) < 0.5
        let sameBox = abs(rockBoxTopDown.minX - appliedRockBoxTopDown.minX) < 0.5 &&
            abs(rockBoxTopDown.minY - appliedRockBoxTopDown.minY) < 0.5 &&
            abs(rockBoxTopDown.width - appliedRockBoxTopDown.width) < 0.5 &&
            abs(rockBoxTopDown.height - appliedRockBoxTopDown.height) < 0.5
        if isSceneConfigured && sameCanvas && sameBox { return }

        rebuildScene(canvasSize: canvasSize, rockBoxTopDown: rockBoxTopDown)
    }

    private func rebuildScene(canvasSize: CGSize, rockBoxTopDown: CGRect) {
        // 사슬이 날아오는 중에 화면 크기가 바뀌면(듀오 접기 등) 연출을 끝내고 그대로 다시 짓는다
        if isRunningIntro { endIntro() }
        let isFirstBuild = !isSceneConfigured
        var normOffset: CGPoint = .zero
        var preservedRot: CGFloat = 0
        var normVel: CGVector = .zero
        var preservedOmega: CGFloat = 0

        if isSceneConfigured {
            let oldScale = max(0.01, layoutScale)
            let rawDx = (rockNode.position.x - rockRestPosition.x) / oldScale
            let rawDy = (rockNode.position.y - rockRestPosition.y) / oldScale
            let dist = hypot(rawDx, rawDy)
            let maxSafe = Self.refChainSlack * 0.9
            let clamp = dist > maxSafe ? (maxSafe / dist) : 1.0
            normOffset = CGPoint(x: rawDx * clamp, y: rawDy * clamp)
            preservedRot = rockNode.zRotation
            normVel = CGVector(
                dx: (rockNode.physicsBody?.velocity.dx ?? 0) / oldScale,
                dy: (rockNode.physicsBody?.velocity.dy ?? 0) / oldScale
            )
            preservedOmega = rockNode.physicsBody?.angularVelocity ?? 0
        }

        physicsWorld.removeAllJoints()
        managedSceneNodes.forEach { $0.removeFromParent() }
        managedSceneNodes.removeAll()
        dynamicChainLinks.removeAll()
        rockNode.removeAllChildren()

        if size != canvasSize { size = canvasSize }
        appliedCanvasSize = canvasSize
        appliedRockBoxTopDown = rockBoxTopDown

        let s = rockBoxTopDown.width / Self.referenceSize.width
        layoutScale = s
        boxOriginSK = CGPoint(x: rockBoxTopDown.minX, y: canvasSize.height - rockBoxTopDown.maxY)
        rockRestPosition = toScene(Self.refRockRestPosition)
        currentLinkSize = toSceneSize(Self.refLinkSize)
        currentLinkPitch = Self.refLinkPitch * s

        applyGravityToWorld()

        let outerSpecs = buildOuterSpecs(canvasWidth: canvasSize.width)
        let supportedLinks = 0.5 * CGFloat(outerSpecs.reduce(0) { $0 + $1.count })

        let currentRockPos = CGPoint(
            x: rockRestPosition.x + normOffset.x * s,
            y: rockRestPosition.y + normOffset.y * s
        )
        let rockBody = setupRockAndSprings(
            supportedLinkCount: supportedLinks,
            targetPosition: currentRockPos,
            targetRotation: preservedRot
        )

        attachRockDecorations()

        let cosR = cos(preservedRot)
        let sinR = sin(preservedRot)
        for spec in outerSpecs {
            let wallBody = makeStaticAnchor(at: spec.wallPoint)
            let attachNow = rockWorldPoint(forRef: spec.refAttach, rockPos: currentRockPos, cosR: cosR, sinR: sinR)

            if spec.isLeftSide {
                buildPinChain(
                    from: spec.wallPoint, startBody: wallBody,
                    to: attachNow, endBody: rockBody,
                    count: spec.count, zBase: spec.zBase,
                    lastTexture: spec.cleanRockEnd ? cleanEndTexture : midLinkTexture
                )
            } else {
                buildPinChain(
                    from: attachNow, startBody: rockBody,
                    to: spec.wallPoint, endBody: wallBody,
                    count: spec.count, zBase: spec.zBase,
                    lastTexture: midLinkTexture
                )
            }

            // 정적 벽 앵커와 돌 연결점 사이의 SKPhysicsJointLimit: 사슬 길이에 닿는 순간 엔진이 하드 스톱을 건다.
            let limit = SKPhysicsJointLimit.joint(
                withBodyA: wallBody,
                bodyB: rockBody,
                anchorA: spec.wallPoint,
                anchorB: attachNow
            )
            limit.maxLength = CGFloat(spec.count) * currentLinkPitch - 0.15 * s
            physicsWorld.add(limit)
        }

        rockBody.velocity = CGVector(dx: normVel.dx * s, dy: normVel.dy * s)
        rockBody.angularVelocity = preservedOmega
        isSceneConfigured = true

        // 알람을 방금 껐다면: 건초 화면의 돌 자리에서 사슬이 날아와 잡아 가운데로 끌고 간다
        // (동작 줄이기를 켠 사람에게는 연출 없이 서서히 바뀐다)
        if isFirstBuild, !UIAccessibility.isReduceMotionEnabled, let start = RockHandoff.take() {
            beginIntro(from: start, specs: outerSpecs, rest: currentRockPos)
        }
    }

    // MARK: - 바디 및 조인트 생성

    private struct OuterChainSpec {
        let refAttach: CGPoint
        let wallPoint: CGPoint
        let count: Int
        let zBase: CGFloat
        let isLeftSide: Bool
        let cleanRockEnd: Bool
    }

    private func buildOuterSpecs(canvasWidth: CGFloat) -> [OuterChainSpec] {
        let rawSpecs: [(CGPoint, CGVector, CGFloat, Bool)] = [
            (CGPoint(x: 104.30, y: 172.50), Self.refDirUpperLeft, 1.0, true),
            (CGPoint(x: 304.00, y: 203.00), Self.refDirUpperRight, 1.2, false),
            (CGPoint(x: 111.50, y: 111.50), Self.refDirLowerLeft, 2.0, true),
            (CGPoint(x: 291.50, y: 112.50), Self.refDirLowerRight, 2.1, false)
        ]

        let s = layoutScale
        let slack = Self.refChainSlack * s
        let margin = Self.refOffscreenAnchorMargin * s
        let liftY = Self.refWallAnchorLiftY * s

        return rawSpecs.map { refAttach, refDir, zBase, cleanEnd in
            let restAttach = toScene(refAttach)
            let mag = hypot(refDir.dx, refDir.dy)
            let ux = refDir.dx / mag
            let uy = refDir.dy / mag

            let horizToEdge = ux < 0 ? max(0, restAttach.x) : max(0, canvasWidth - restAttach.x)
            let minChainLen = (horizToEdge + margin) / max(0.2, abs(ux)) + slack
            let count = max(4, Int(ceil(minChainLen / currentLinkPitch)))
            let restChord = CGFloat(count) * currentLinkPitch - slack

            let rawWx = restAttach.x + ux * restChord
            let rawWy = restAttach.y + uy * restChord + liftY
            let rawDist = max(1e-4, hypot(rawWx - restAttach.x, rawWy - restAttach.y))
            let wallPoint = CGPoint(
                x: restAttach.x + (rawWx - restAttach.x) / rawDist * restChord,
                y: restAttach.y + (rawWy - restAttach.y) / rawDist * restChord
            )
            return OuterChainSpec(
                refAttach: refAttach, wallPoint: wallPoint, count: count,
                zBase: zBase, isLeftSide: ux < 0, cleanRockEnd: cleanEnd
            )
        }
    }

    private func setupRockAndSprings(
        supportedLinkCount: CGFloat,
        targetPosition: CGPoint,
        targetRotation: CGFloat
    ) -> SKPhysicsBody {
        if rockNode.parent == nil {
            rockNode.texture = rockTexture
            rockNode.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            rockNode.zPosition = 0
            addChild(rockNode)
        }

        let s = layoutScale
        let scaledRockSize = toSceneSize(Self.refRockSize)
        rockNode.size = scaledRockSize

        let body = SKPhysicsBody(circleOfRadius: scaledRockSize.width * 0.44)
        body.mass = rockMass
        body.affectedByGravity = true
        body.allowsRotation = true
        body.linearDamping = rockLinearDamping
        body.angularDamping = rockAngularDamping
        body.restitution = rockRestitution
        body.friction = 0
        body.collisionBitMask = 0
        body.contactTestBitMask = 0

        // 폰을 똑바로 세운 중력(0, -G)에서 돌이 rockRestPosition에 평형을 이루도록 프리텐션 오프셋 계산
        let omegaY2 = pow(2 * .pi * centerSpringFrequency, 2) + 2 * pow(2 * .pi * rotationSpringFrequency, 2)
        let totalMass = rockMass + supportedLinkCount * linkMass
        let preStretchY = (baseGravityMagnitude * s * 150.0 * (totalMass / rockMass)) / omegaY2

        let springOrigin = CGPoint(x: rockRestPosition.x, y: rockRestPosition.y + preStretchY)
        let homeBody = makeStaticAnchor(at: springOrigin)

        rockNode.position = springOrigin
        rockNode.zRotation = 0
        rockNode.physicsBody = body

        let armY = Self.refRotationSpringArmY * s
        for (dy, freq) in [(CGFloat(0), centerSpringFrequency), (armY, rotationSpringFrequency), (-armY, rotationSpringFrequency)] {
            let anchor = CGPoint(x: springOrigin.x, y: springOrigin.y + dy)
            let spring = SKPhysicsJointSpring.joint(withBodyA: homeBody, bodyB: body, anchorA: anchor, anchorB: anchor)
            spring.frequency = freq
            spring.damping = springDamping
            physicsWorld.add(spring)
        }

        rockNode.position = targetPosition
        rockNode.zRotation = targetRotation
        return body
    }

    private func makeStaticAnchor(at position: CGPoint) -> SKPhysicsBody {
        let node = SKNode()
        node.position = position
        let body = SKPhysicsBody(circleOfRadius: 4)
        body.isDynamic = false
        body.collisionBitMask = 0
        body.contactTestBitMask = 0
        node.physicsBody = body
        addChild(node)
        managedSceneNodes.append(node)
        return body
    }

    /// 모서리·캡 고리 5종과 돌 표면을 감싼 X자 사슬 2줄을 `rockNode`의 자식 노드로 부착한다.
    private func attachRockDecorations() {
        let cornerSpecs: [(String, CGPoint, CGSize, CGFloat)] = [
            ("ChainCornerUL", CGPoint(x: 115.20, y: 170.27), CGSize(width: 25.78, height: 29.94), 1.30),
            ("ChainCornerUR", CGPoint(x: 298.39, y: 200.63), CGSize(width: 32.02, height: 29.11), 1.35),
            ("ChainCornerLL", CGPoint(x: 122.06, y: 109.36), CGSize(width: 22.87, height: 42.83), 4.20),
            ("ChainCapTL", CGPoint(x: 124.35, y: 236.18), CGSize(width: 15.80, height: 20.37), 3.20),
            ("ChainCapTR", CGPoint(x: 255.97, y: 256.34), CGSize(width: 25.37, height: 21.62), 4.18)
        ]
        for (name, refCenter, refSize, zPos) in cornerSpecs {
            let sprite = SKSpriteNode(texture: cachedTexture(named: name), size: toSceneSize(refSize))
            sprite.position = rockLocalOffset(forRef: refCenter)
            sprite.zPosition = zPos
            rockNode.addChild(sprite)
        }

        let refX1: [CGPoint] = [
            CGPoint(x: 122.50, y: 232.50), CGPoint(x: 142.36, y: 203.01),
            CGPoint(x: 166.00, y: 176.44), CGPoint(x: 193.89, y: 154.39),
            CGPoint(x: 224.75, y: 136.72), CGPoint(x: 257.48, y: 122.83),
            CGPoint(x: 291.50, y: 112.50)
        ]
        addChildChainSprites(refJoints: refX1, zBase: 3.0, cleanStart: true, cleanEnd: false)

        let refX2: [CGPoint] = [
            CGPoint(x: 259.50, y: 251.50), CGPoint(x: 263.34, y: 216.15),
            CGPoint(x: 245.06, y: 185.65), CGPoint(x: 221.44, y: 159.07),
            CGPoint(x: 192.00, y: 139.13), CGPoint(x: 161.38, y: 121.06),
            CGPoint(x: 127.00, y: 112.00)
        ]
        addChildChainSprites(refJoints: refX2, zBase: 4.0, cleanStart: true, cleanEnd: true)

        // 돌 허리를 가로지르는 사슬: 원래 그림처럼 팽팽한 일직선.
        // (양 끝을 돌에 건 물리 사슬로 두면 V자로 처져 X자 사슬과 엉켜 보였다)
        let acrossStart = CGPoint(x: 121.0, y: 166.5)
        let acrossEnd = CGPoint(x: 286.0, y: 196.5)
        let acrossCount = 5
        let refAcross: [CGPoint] = (0...acrossCount).map { i in
            let t = CGFloat(i) / CGFloat(acrossCount)
            return CGPoint(
                x: acrossStart.x + (acrossEnd.x - acrossStart.x) * t,
                y: acrossStart.y + (acrossEnd.y - acrossStart.y) * t
            )
        }
        addChildChainSprites(refJoints: refAcross, zBase: 1.1, cleanStart: false, cleanEnd: false)
    }

    private func addChildChainSprites(refJoints: [CGPoint], zBase: CGFloat, cleanStart: Bool, cleanEnd: Bool) {
        let count = refJoints.count - 1
        guard count > 0 else { return }
        for i in 0..<count {
            let p0 = rockLocalOffset(forRef: refJoints[i])
            let p1 = rockLocalOffset(forRef: refJoints[i + 1])
            let tex = (i == 0 && cleanStart) ? cleanStartTexture
                : ((i == count - 1 && cleanEnd) ? cleanEndTexture : midLinkTexture)
            let link = SKSpriteNode(texture: tex, size: currentLinkSize)
            link.position = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
            link.zRotation = atan2(p1.y - p0.y, p1.x - p0.x)
            link.zPosition = zBase + CGFloat(i) * 0.001
            rockNode.addChild(link)
        }
    }

    private func buildPinChain(
        from start: CGPoint,
        startBody: SKPhysicsBody,
        to end: CGPoint,
        endBody: SKPhysicsBody,
        count: Int,
        zBase: CGFloat,
        lastTexture: SKTexture
    ) {
        let joints = makeExactPitchJoints(from: start, to: end, count: count, pitch: currentLinkPitch)
        var previousBody = startBody
        var links: [SKSpriteNode] = []

        for i in 0..<count {
            let p0 = joints[i]
            let p1 = joints[i + 1]
            let link = SKSpriteNode(
                texture: (i == count - 1) ? lastTexture : midLinkTexture,
                size: currentLinkSize
            )
            link.position = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
            link.zRotation = atan2(p1.y - p0.y, p1.x - p0.x)
            link.zPosition = zBase + CGFloat(i) * 0.001

            let body = SKPhysicsBody(
                rectangleOf: CGSize(width: currentLinkPitch, height: currentLinkSize.height * 0.45)
            )
            body.mass = linkMass
            body.affectedByGravity = true
            body.allowsRotation = true
            body.linearDamping = linkLinearDamping
            body.angularDamping = linkAngularDamping
            body.restitution = 0
            body.friction = 0
            body.collisionBitMask = 0
            body.contactTestBitMask = 0

            link.physicsBody = body
            addChild(link)
            managedSceneNodes.append(link)

            physicsWorld.add(SKPhysicsJointPin.joint(withBodyA: previousBody, bodyB: body, anchor: p0))
            previousBody = body
            links.append(link)
        }

        physicsWorld.add(SKPhysicsJointPin.joint(withBodyA: previousBody, bodyB: endBody, anchor: joints[count]))
        dynamicChainLinks.append(links)
    }

    /// 두 점 사이에 고리 `count`개를 놓을 핀 자리.
    /// 사슬 길이(count × pitch)가 두 점 거리보다 길면 아래로 부드럽게 처진 곡선 위에 고리 간격을 같게 놓고,
    /// 짧거나 같으면(팽팽하면) 일직선으로 놓는다.
    /// 예전엔 두 직선이 한 점에서 만나는 ㅅ자로 놓아서, 당겨진 사슬도 가운데가 꺾여 보였다.
    private func makeExactPitchJoints(
        from start: CGPoint,
        to end: CGPoint,
        count: Int,
        pitch: CGFloat
    ) -> [CGPoint] {
        guard count > 1 else { return [start, end] }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let chord = max(1e-4, hypot(dx, dy))
        let ux = dx / chord
        let uy = dy / chord
        // 항상 화면 아래쪽(-Y)으로 자연스럽게 처지도록 수직 방향 선택
        var px = uy, py = -ux
        if py > 0 { px = -px; py = -py }
        let length = CGFloat(count) * pitch

        /// 두 점을 잇는 선 위 x만큼 간 자리에서, 가운데가 depth만큼 처진 포물선 위의 점
        func curvePoint(_ x: CGFloat, depth: CGFloat) -> CGPoint {
            let sag = depth * 4 * x * (chord - x) / (chord * chord)
            return CGPoint(x: start.x + ux * x + px * sag, y: start.y + uy * x + py * sag)
        }

        guard length > chord + 0.5 else {
            return (0...count).map { i in curvePoint(chord * CGFloat(i) / CGFloat(count), depth: 0) }
        }

        // 곡선 길이가 사슬 길이와 같아지는 처짐 깊이를 이분법으로 찾는다
        func arcLength(_ depth: CGFloat, samples: Int = 64) -> CGFloat {
            var total: CGFloat = 0
            var previous = start
            for k in 1...samples {
                let p = curvePoint(chord * CGFloat(k) / CGFloat(samples), depth: depth)
                total += hypot(p.x - previous.x, p.y - previous.y)
                previous = p
            }
            return total
        }
        var low: CGFloat = 0
        var high: CGFloat = length
        for _ in 0..<28 {
            let mid = (low + high) / 2
            if arcLength(mid) < length { low = mid } else { high = mid }
        }
        let depth = (low + high) / 2

        // 곡선을 잘게 나눠 누적 길이를 구하고, 같은 길이마다 핀을 놓는다
        let fine = 200
        let points = (0...fine).map { k in curvePoint(chord * CGFloat(k) / CGFloat(fine), depth: depth) }
        var cumulative: [CGFloat] = [0]
        for k in 1...fine {
            cumulative.append(cumulative[k - 1] + hypot(points[k].x - points[k - 1].x, points[k].y - points[k - 1].y))
        }
        let step = cumulative[fine] / CGFloat(count)
        var joints: [CGPoint] = [start]
        var k = 1
        for i in 1..<count {
            let target = step * CGFloat(i)
            while k < fine && cumulative[k] < target { k += 1 }
            let t = (target - cumulative[k - 1]) / max(1e-6, cumulative[k] - cumulative[k - 1])
            joints.append(CGPoint(
                x: points[k - 1].x + (points[k].x - points[k - 1].x) * t,
                y: points[k - 1].y + (points[k].y - points[k - 1].y) * t
            ))
        }
        joints.append(end)
        return joints
    }

    // MARK: - 입력 → 물리엔진 (중력 및 충격량)

    private func applyGravityToWorld() {
        let planarMag = hypot(tiltGravity.dx, tiltGravity.dy)
        let flatBlend = max(0, 1 - planarMag / 0.45)
        let effGx = max(-1, min(1, tiltGravity.dx))
        let effGy = max(-1, min(1, tiltGravity.dy * (1 - flatBlend) + (-1.0) * flatBlend))
        let g = baseGravityMagnitude * layoutScale
        physicsWorld.gravity = CGVector(dx: effGx * g, dy: effGy * g)
    }

    func applyShake(vector: CGVector) {
        // 사슬이 날아와 잡는 동안(물리 멈춤)에는 흔들기를 받지 않는다
        guard !isRunningIntro else { return }
        guard isSceneConfigured, let rockBody = rockNode.physicsBody else { return }
        let now = CACurrentMediaTime()
        guard now - lastShakeTime >= 0.12 else { return }
        lastShakeTime = now

        let mag = hypot(vector.dx, vector.dy)
        let dir: CGVector
        if mag > 0.001 {
            dir = CGVector(dx: vector.dx / mag, dy: vector.dy / mag)
        } else {
            let a = CGFloat.random(in: 0...(2 * .pi))
            dir = CGVector(dx: cos(a), dy: sin(a))
        }

        let s = layoutScale
        let impulseMag = baseRockShakeImpulse * s
        rockBody.applyImpulse(CGVector(dx: dir.dx * impulseMag, dy: dir.dy * impulseMag))
        rockBody.applyAngularImpulse(CGFloat.random(in: -0.45...0.45) * s * s)

        let perp = CGVector(dx: -dir.dy, dy: dir.dx)
        let rattle = baseLinkRattleImpulse * s
        for links in dynamicChainLinks {
            for (index, link) in links.enumerated() {
                let sign: CGFloat = index.isMultiple(of: 2) ? 1.0 : -1.0
                link.physicsBody?.applyImpulse(
                    CGVector(dx: perp.dx * rattle * sign, dy: perp.dy * rattle * sign)
                )
            }
        }
    }

    override func didFinishUpdate() {
        super.didFinishUpdate()
        if isRunningIntro { stepIntro() }
        guard isSceneConfigured, !didReportFirstFrame else { return }
        didReportFirstFrame = true
        let callback = onFirstFrame
        DispatchQueue.main.async { callback?() }
    }

    // MARK: - 알람을 끌 때: 사슬이 날아와 돌을 잡아 가운데로

    private func beginIntro(from start: (center01: CGPoint, rotation: CGFloat), specs: [OuterChainSpec], rest: CGPoint) {
        isRunningIntro = true
        hasGrabIntro = true
        didGrab = false
        introBeganAt = nil
        introRest = rest
        introStart = CGPoint(x: start.center01.x * size.width, y: start.center01.y * size.height)
        introStartRotation = start.rotation
        introChains = specs.map { IntroChain(spec: $0) }

        // 진짜 사슬(물리)은 가운데 자리에 지어 둔 채 멈춰 숨기고, 돌만 건초 화면에 있던 자리로 옮긴다
        physicsWorld.speed = 0
        dynamicChainLinks.joined().forEach { $0.alpha = 0 }
        rockNode.children.forEach { $0.alpha = 0 }
        rockNode.position = introStart
        rockNode.zRotation = introStartRotation
        grabHaptic.prepare()
    }

    private func stepIntro() {
        let now = CACurrentMediaTime()
        if introBeganAt == nil { introBeganAt = now }
        let t = now - (introBeganAt ?? now)

        // 잡기 전엔 돌이 그 자리에 있고, 잡은 뒤엔 가운데로 팽(살짝 지나쳤다 돌아옴) 끌려온다
        var position = introStart
        var rotation = introStartRotation
        if t >= Self.introGrabTime {
            if !didGrab { grabRock() }
            let pull = Self.springProgress(t - Self.introGrabTime)
            position = CGPoint(
                x: introStart.x + (introRest.x - introStart.x) * pull,
                y: introStart.y + (introRest.y - introStart.y) * pull
            )
            rotation = introStartRotation * (1 - pull)
        }
        rockNode.position = position
        rockNode.zRotation = rotation

        // 네 사슬이 화면 끝에서 돌의 고리 자리로 조금씩 엇갈려 날아온다
        let cosR = cos(rotation), sinR = sin(rotation)
        for index in introChains.indices {
            let spec = introChains[index].spec
            let attach = rockWorldPoint(forRef: spec.refAttach, rockPos: position, cosR: cosR, sinR: sinR)
            let fly = CGFloat(min(1, max(0, (t - Double(index) * Self.introStagger) / Self.introFlyDuration)))
            let reach = Self.easeOutQuart(fly)
            let head = CGPoint(
                x: spec.wallPoint.x + (attach.x - spec.wallPoint.x) * reach,
                y: spec.wallPoint.y + (attach.y - spec.wallPoint.y) * reach
            )
            layIntroChain(index, head: head, attached: fly >= 1)
        }

        if t >= Self.introGrabTime + Self.introYankDuration { endIntro() }
    }

    /// 벽에서 head까지 고리를 늘어놓는다. 돌에 닿은 뒤로는 진짜 사슬과 같은 고리 수·모양에 맞춰 가서,
    /// 연출이 끝나 진짜 사슬로 바뀌는 순간이 보이지 않게 한다.
    private func layIntroChain(_ index: Int, head: CGPoint, attached: Bool) {
        let spec = introChains[index].spec
        let chord = hypot(head.x - spec.wallPoint.x, head.y - spec.wallPoint.y)
        let fitting = Int((chord / currentLinkPitch).rounded(.up))
        // 날아오는 동안엔 고리 하나만큼 여유를 줘 살짝 처지고, 잡은 뒤엔 팽팽하다가 진짜 사슬 모양으로 간다
        let count = attached ? max(spec.count, fitting) : max(1, fitting + 1)
        // 진짜 사슬과 같은 방향으로 짓는다(왼쪽은 벽→돌, 오른쪽은 돌→벽)
        let joints = spec.isLeftSide
            ? makeExactPitchJoints(from: spec.wallPoint, to: head, count: count, pitch: currentLinkPitch)
            : makeExactPitchJoints(from: head, to: spec.wallPoint, count: count, pitch: currentLinkPitch)
        let lastTexture = (spec.isLeftSide && spec.cleanRockEnd) ? cleanEndTexture : midLinkTexture

        var links = introChains[index].links
        while links.count < count {
            let link = SKSpriteNode(texture: midLinkTexture, size: currentLinkSize)
            addChild(link)
            links.append(link)
        }
        while links.count > count { links.removeLast().removeFromParent() }
        for i in 0..<count {
            let p0 = joints[i], p1 = joints[i + 1]
            let link = links[i]
            link.texture = (i == count - 1) ? lastTexture : midLinkTexture
            link.position = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
            link.zRotation = atan2(p1.y - p0.y, p1.x - p0.x)
            link.zPosition = spec.zBase + CGFloat(i) * 0.001
        }
        introChains[index].links = links
    }

    /// 사슬이 돌에 감기는 순간: X자 사슬·고리가 나타나고 돌이 움찔하며 묵직하게 진동
    private func grabRock() {
        didGrab = true
        for child in rockNode.children { child.run(.fadeIn(withDuration: 0.15)) }
        let squeeze = SKAction.scale(to: 1.04, duration: 0.06)
        squeeze.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.16)
        settle.timingMode = .easeInEaseOut
        rockNode.run(.sequence([squeeze, settle]))
        grabHaptic.impactOccurred(intensity: 0.9)
    }

    /// 돌을 가운데로 돌려놓고 날아온 고리를 지운 뒤, 숨겨 둔 진짜 사슬을 보이며 물리엔진을 다시 돌린다
    private func endIntro() {
        guard isRunningIntro else { return }
        isRunningIntro = false
        rockNode.removeAllActions()
        rockNode.setScale(1)
        rockNode.position = introRest
        rockNode.zRotation = 0
        rockNode.physicsBody?.velocity = .zero
        rockNode.physicsBody?.angularVelocity = 0
        introChains.forEach { chain in chain.links.forEach { $0.removeFromParent() } }
        introChains = []
        dynamicChainLinks.joined().forEach { $0.alpha = 1 }
        rockNode.children.forEach { $0.removeAllActions(); $0.alpha = 1 }
        physicsWorld.speed = 1
    }

    /// 던진 사슬이 끝에서 사뿐히 닿도록 끝으로 갈수록 느려지는 곡선
    private static func easeOutQuart(_ x: CGFloat) -> CGFloat {
        1 - pow(1 - x, 4)
    }

    /// 용수철에 끌려오는 진행도(0→1): 한 번 살짝(약 9%) 지나쳤다가 자리 잡는다. t는 잡은 뒤 지난 초.
    private static func springProgress(_ t: TimeInterval) -> CGFloat {
        let damping = 0.6, omega = 11.0
        let omegaD = omega * (1 - damping * damping).squareRoot()
        let envelope = exp(-damping * omega * t)
        return CGFloat(1 - envelope * (cos(omegaD * t) + damping * omega / omegaD * sin(omegaD * t)))
    }

    #if DEBUG
    override func update(_ currentTime: TimeInterval) {
        guard isSimulatingTilt, isSceneConfigured else { return }

        let start = simulationStartTime ?? currentTime
        if simulationStartTime == nil { simulationStartTime = currentTime }
        let elapsed = currentTime - start

        let ramp = min(1.0, CGFloat(elapsed / 0.5))
        let swayAngle = sin(CGFloat(elapsed) * 1.25) * 0.78 * ramp
        let pitchWave = sin(CGFloat(elapsed) * 0.75) * 0.15 * ramp
        tiltGravity = CGVector(
            dx: sin(swayAngle),
            dy: max(-1.0, min(1.0, -cos(swayAngle) + pitchWave))
        )

        if elapsed >= nextSimulatedShakeTime {
            let directions: [CGVector] = [
                CGVector(dx: 1.0, dy: 0.08),
                CGVector(dx: -1.0, dy: -0.06),
                CGVector(dx: 0.92, dy: -0.35),
                CGVector(dx: -0.92, dy: 0.35)
            ]
            applyShake(vector: directions[simulatedShakeIndex % directions.count])
            simulatedShakeIndex += 1
            nextSimulatedShakeTime = elapsed + 2.2
        }
    }
    #endif

    // MARK: - 좌표 및 텍스처 도우미

    private func toScene(_ refPoint: CGPoint) -> CGPoint {
        CGPoint(x: boxOriginSK.x + refPoint.x * layoutScale, y: boxOriginSK.y + refPoint.y * layoutScale)
    }

    private func toSceneSize(_ refSize: CGSize) -> CGSize {
        CGSize(width: refSize.width * layoutScale, height: refSize.height * layoutScale)
    }

    private func rockLocalOffset(forRef refPoint: CGPoint) -> CGPoint {
        CGPoint(
            x: (refPoint.x - Self.refRockRestPosition.x) * layoutScale,
            y: (refPoint.y - Self.refRockRestPosition.y) * layoutScale
        )
    }

    private func rockWorldPoint(forRef refPoint: CGPoint, rockPos: CGPoint, cosR: CGFloat, sinR: CGFloat) -> CGPoint {
        let local = rockLocalOffset(forRef: refPoint)
        return CGPoint(
            x: rockPos.x + local.x * cosR - local.y * sinR,
            y: rockPos.y + local.x * sinR + local.y * cosR
        )
    }

    private func loadTexture(named name: String) -> SKTexture {
        UIImage(named: name).map { SKTexture(image: $0) } ?? SKTexture(imageNamed: name)
    }

    private func cachedTexture(named name: String) -> SKTexture {
        if let cached = cachedTextures[name] { return cached }
        let tex = loadTexture(named: name)
        cachedTextures[name] = tex
        return tex
    }

    private func makeHorizontallyFlippedTexture(named name: String) -> SKTexture? {
        guard let uiImage = UIImage(named: name), uiImage.size.width > 0, uiImage.size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = uiImage.scale
        format.opaque = false
        let flippedImage = UIGraphicsImageRenderer(size: uiImage.size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: uiImage.size.width, y: 0)
            cg.scaleBy(x: -1, y: 1)
            uiImage.draw(in: CGRect(origin: .zero, size: uiImage.size))
        }
        return SKTexture(image: flippedImage)
    }
}

// MARK: - SwiftUI 레이아웃 측정용 PreferenceKey (UIKit 윈도우 상태 미참조)

private struct ChainedRockCanvasSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

// MARK: - SwiftUI 래퍼

struct ChainedRockSpriteView: View {
    @StateObject private var sceneWrapper = SceneWrapper()
    @StateObject private var motionManager = MotionManager()

    @State private var shakeTask: Task<Void, Never>?
    @State private var tiltTask: Task<Void, Never>?
    /// 새 SKView는 장면을 처음 그리기 전에 한 프레임을 하얗게 띄운다(알람을 끌 때 화면이 번쩍이던 원인).
    /// 사슬 장면이 첫 프레임을 그린 뒤에 보이게 한다.
    @State private var sceneOpacity: Double = 0

    final class SceneWrapper: ObservableObject {
        let scene = ChainedRockScene(size: ChainedRockScene.referenceSize)
        let hapticGenerator = UIImpactFeedbackGenerator(style: .medium)
    }

    var body: some View {
        // 사슬 장면은 화면 전체(안전 영역 포함)를 쓰고, 돌은 폰과 같은 크기로 그 한가운데에 둔다.
        // 예전엔 393:342 상자를 안전 영역에 꽉 맞춰서, 듀오를 펼친 넓은 화면에서는 돌이 화면 높이만큼 커졌다.
        GeometryReader { fullGeo in
            SpriteView(scene: sceneWrapper.scene, options: [.allowsTransparency])
                .background(Color.clear)
                .opacity(sceneOpacity)
                .preference(key: ChainedRockCanvasSizeKey.self, value: fullGeo.size)
        }
        .ignoresSafeArea()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onAppear {
            let scene = sceneWrapper.scene
            scene.onFirstFrame = {
                if scene.hasGrabIntro {
                    // 알람을 끈 순간: 건초 화면의 돌이 끊기지 않게 바로 보이고, 사슬에 묶이며 흐려진다
                    sceneOpacity = 1
                    withAnimation(.easeInOut(duration: 1.3)) { sceneOpacity = ChainedRockScene.groupOpacity }
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { sceneOpacity = ChainedRockScene.groupOpacity }
                }
            }
            // 첫 프레임 알림이 늦어도 잠깐 뒤에는 보이게
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard sceneOpacity == 0 else { return }
                withAnimation(.easeOut(duration: 0.2)) { sceneOpacity = ChainedRockScene.groupOpacity }
            }
        }
        .onPreferenceChange(ChainedRockCanvasSizeKey.self) { canvas in
            guard canvas.width > 1, canvas.height > 1 else { return }
            sceneWrapper.scene.updateLayout(
                canvasSize: canvas,
                rockBoxTopDown: ChainedRockScene.centeredRockBox(in: canvas)
            )
        }
        .task {
            sceneWrapper.hapticGenerator.prepare()
            #if DEBUG
            if sceneWrapper.scene.isSimulatingTilt { return }
            #endif

            motionManager.start(shakeCooldown: 0.12)
            shakeTask = Task {
                for await deg in motionManager.shakeDegreesStream {
                    await handleShakeDegree(deg)
                }
            }
            tiltTask = Task {
                for await vec in motionManager.tiltUnitStream {
                    await handleTiltVector(vec)
                }
            }
        }
        .onDisappear {
            motionManager.stopAll()
            shakeTask?.cancel()
            tiltTask?.cancel()
        }
    }

    private func handleShakeDegree(_ deg: Int) async {
        let theta = CGFloat(Double(deg) * .pi / 180.0)
        let vector = CGVector(dx: sin(theta), dy: cos(theta))
        sceneWrapper.scene.applyShake(vector: vector)
        sceneWrapper.hapticGenerator.impactOccurred(intensity: 0.85)
    }

    private func handleTiltVector(_ vec: CGVector) async {
        let deadzone: CGFloat = 0.02
        let targetGx = abs(vec.dx) < deadzone ? 0 : vec.dx
        let targetGy = -(abs(vec.dy) < deadzone ? 0 : vec.dy)

        let smoothing: CGFloat = 0.18
        let current = sceneWrapper.scene.tiltGravity
        sceneWrapper.scene.tiltGravity = CGVector(
            dx: current.dx * (1 - smoothing) + targetGx * smoothing,
            dy: current.dy * (1 - smoothing) + targetGy * smoothing
        )
    }
}
