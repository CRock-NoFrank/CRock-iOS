//
//  MovingRockScene.swift
//  T8-NoFrank
//
//  Created by SeanCho on 8/8/25.
//

import SpriteKit
import SwiftUI

/// 건초 화면(알람 켜짐)의 돌 자리를 사슬 화면(알람 꺼짐)에 넘겨주는 곳.
/// 알람을 끄면 사슬이 날아와 돌이 있던 그 자리에서 돌을 잡아 가운데로 끌고 간다.
@MainActor
enum RockHandoff {
    /// 돌 그림 한가운데(화면 비율, SpriteKit처럼 아래가 0)와 기울기, 남긴 때
    private static var center01: CGPoint?
    private static var rotation: CGFloat = 0
    private static var recordedAt: TimeInterval = 0
    /// 사슬 화면이 돌을 넘겨받았는지. 그러면 사라지는 중인 건초 화면은 제 돌을 숨긴다(돌이 둘로 보이지 않게).
    private(set) static var isHandedOff = false

    static func record(center01: CGPoint, rotation: CGFloat) {
        self.center01 = center01
        self.rotation = rotation
        recordedAt = CACurrentMediaTime()
    }

    /// 방금(0.5초 안) 남긴 자리만 한 번 꺼내 쓴다. 앱을 알람 꺼진 채로 열면 없다.
    static func take(maxAge: TimeInterval = 0.5) -> (center01: CGPoint, rotation: CGFloat)? {
        defer { center01 = nil }
        guard let center01, CACurrentMediaTime() - recordedAt < maxAge else { return nil }
        isHandedOff = true
        return (center01, rotation)
    }

    /// 새 돌 화면이 뜰 때 처음 상태로
    static func reset() {
        center01 = nil
        isHandedOff = false
    }
}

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
    /// 켜면 테두리 건초더미 그림(RotationGrass)을 덩이별로 오려 화면 가장자리에 늘어놓고,
    /// 덩이마다 안 보이는 쿠션을 스프링으로 매단다. 돌이 쿠션을 밀면 그 덩이는 화면 끝(베젤) 쪽을 붙인 채
    /// 납작하게 눌렸다가 출렁이며 돌아온다.
    /// 폰처럼 그림과 화면 비율이 비슷하면 덩이 조각을 원본 그림 속 자리 그대로 둬서, 가만히 있을 때는 원본 그림과 똑같다.
    /// 듀오처럼 비율이 다른 화면은 덩이를 동그랗게 오려 화면 크기에 맞춰 빙 두른다.
    var isHayEnabled = false {
        didSet { if oldValue != isHayEnabled { rebuildHay() } }
    }
    private var hayBales: [HayBale] = []
    private var lastHayHapticTime: TimeInterval = 0
    private let hayHaptic = UIImpactFeedbackGenerator(style: .soft)
    /// 동그랗게 오려 낸 덩이 그림(듀오처럼 비율이 다른 화면용). 처음 쓸 때 한 번만 만든다.
    private lazy var baleTextures: [HaySide: [BaleTexture]] = Self.makeBaleTextures()
    /// 원본 그림을 덩이별로 나눈 조각(폰용, artBales와 같은 순서). 처음 쓸 때 한 번만 만든다.
    private lazy var artCellTextures: [SKTexture] = Self.makeArtCellTextures()

    /// 덩이가 붙는 가장자리
    private enum HaySide {
        case top, right, bottom, left, topLeft, topRight, bottomRight, bottomLeft

        /// 화면 안쪽 방향. 0인 축은 화면 끝에 붙지 않은 축이다.
        var inward: CGVector {
            switch self {
            case .top: CGVector(dx: 0, dy: -1)
            case .bottom: CGVector(dx: 0, dy: 1)
            case .left: CGVector(dx: 1, dy: 0)
            case .right: CGVector(dx: -1, dy: 0)
            case .topLeft: CGVector(dx: 1, dy: -1)
            case .topRight: CGVector(dx: -1, dy: -1)
            case .bottomRight: CGVector(dx: -1, dy: 1)
            case .bottomLeft: CGVector(dx: 1, dy: 1)
            }
        }
    }

    private struct BaleTexture {
        let texture: SKTexture
        /// 덩이 크기(평균 덩이 = 1)
        let size01: CGFloat
        /// 덩이 중심에서 화면 끝까지 거리(반지름 단위). 그림 밖으로 잘린 면이 화면 밖에 남도록 그림 속 자리 그대로 둔다.
        let inset: CGVector
    }

    private struct HayBale {
        let sprite: SKSpriteNode
        let cushion: SKNode
        let rest: CGPoint
        /// 쉬고 있을 때 덩이 그림 크기. 눌릴 때 바깥 끝을 그대로 두는 데 쓴다.
        let size: CGSize
        let inward: CGVector
    }

    /// 덩이 하나를 놓을 자리
    private struct HaySlot {
        let center: CGPoint
        let size: CGSize
        let radius: CGFloat
        let texture: SKTexture
        let side: HaySide
    }

    /// RotationGrass 그림(1291×2800 기준, 위쪽이 0) 속 덩이 중심과 반지름, 붙어 있는 가장자리.
    /// 그림 끝에 걸쳐 잘린 덩이가 많아서, 오려 낸 덩이는 원래 붙어 있던 가장자리에만 다시 놓는다.
    private static let artBales: [(x: CGFloat, y: CGFloat, r: CGFloat, side: HaySide)] = [
        (50, 250, 225, .topLeft), (320, 110, 220, .top), (550, 80, 190, .top), (870, 60, 200, .top),
        (1180, 90, 180, .topRight), (1200, 475, 225, .right), (1180, 910, 210, .right), (1180, 1330, 220, .right),
        (1180, 1770, 220, .right), (1180, 2210, 220, .right), (1160, 2660, 220, .bottomRight),
        (770, 2720, 200, .bottom), (380, 2720, 220, .bottom), (80, 2660, 200, .bottomLeft),
        (40, 2290, 210, .left), (30, 1890, 210, .left), (30, 1480, 200, .left), (40, 1070, 210, .left),
        (40, 650, 225, .left),
    ]
    /// 폰에서 원본 그림 그대로 놓을 때 덩이마다 오려 낼 상자(artBales와 같은 순서, 같은 그림 기준).
    /// 그림의 건초 픽셀을 가장 가까운 덩이(반지름을 감안한 거리)에 나눠 주고, 덩이마다 그 픽셀을 감싸는 상자를 잰 값.
    private static let artCellBoxes: [CGRect] = [
        CGRect(x: 0, y: 0, width: 267, height: 459), CGRect(x: 91, y: 0, width: 398, height: 323),
        CGRect(x: 445, y: 0, width: 276, height: 279), CGRect(x: 695, y: 0, width: 355, height: 305),
        CGRect(x: 1015, y: 0, width: 276, height: 271), CGRect(x: 1050, y: 249, width: 241, height: 461),
        CGRect(x: 1055, y: 697, width: 236, height: 423), CGRect(x: 1063, y: 1110, width: 228, height: 446),
        CGRect(x: 1078, y: 1545, width: 213, height: 451), CGRect(x: 1068, y: 1985, width: 223, height: 461),
        CGRect(x: 931, y: 2431, width: 360, height: 369), CGRect(x: 581, y: 2517, width: 396, height: 283),
        CGRect(x: 190, y: 2517, width: 401, height: 283), CGRect(x: 0, y: 2467, width: 248, height: 333),
        CGRect(x: 0, y: 2083, width: 211, height: 410), CGRect(x: 0, y: 1675, width: 193, height: 421),
        CGRect(x: 0, y: 1275, width: 191, height: 411), CGRect(x: 0, y: 863, width: 208, height: 424),
        CGRect(x: 0, y: 444, width: 233, height: 429),
    ]
    private static let haySourceSize = CGSize(width: 1291, height: 2800)
    private static let averageBaleRadius: CGFloat = 210

    #if DEBUG
    /// 시뮬레이터 확인용: -simulateTilt 인자를 주면 기울기와 흔들기를 흉내 낸다.
    private let isSimulatingTilt = CommandLine.arguments.contains("-simulateTilt")
    private var simulationStart: TimeInterval?
    private var nextSimulatedShake: TimeInterval = 1.2
    #endif

    override func didMove(to view: SKView) {
        RockHandoff.reset()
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
        let anchorY: CGFloat = 0.3
        rockNode.anchorPoint = CGPoint(x: 0.5, y: anchorY)

        // 텍스처로 만든 물리 몸체는 anchorPoint와 상관없이 노드 위치를 그림 한가운데로 잡는다.
        // 그대로 두면 몸체가 그림보다 높이의 20%만큼 아래에 있어서, 위쪽 건초·벽에는 그림이 더 파고들고
        // 아래쪽에는 닿기 전에 떠서 튕겼다. 그림을 위에 붙이고 아래를 투명하게 늘린 텍스처로 몸체를 만들어
        // 몸체 한가운데가 anchorPoint 높이에 오게 맞춘다.
        let bodySize = CGSize(width: rockNode.size.width, height: rockNode.size.height * 2 * (1 - anchorY))
        let body = SKPhysicsBody(texture: Self.anchoredTexture(texture, anchorY: anchorY), size: bodySize)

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

    /// 그림을 맨 위에 두고 아래를 투명하게 늘린 텍스처. 가운데가 그림의 anchorY 높이에 온다.
    private static func anchoredTexture(_ texture: SKTexture, anchorY: CGFloat) -> SKTexture {
        let image = texture.cgImage()
        let width = image.width, height = image.height
        let paddedHeight = Int((CGFloat(height) * 2 * (1 - anchorY)).rounded())
        guard paddedHeight > height,
              let context = CGContext(
                data: nil, width: width, height: paddedHeight, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return texture }
        // CGContext는 아래가 0이므로 위쪽 끝에 그린다
        context.draw(image, in: CGRect(x: 0, y: paddedHeight - height, width: width, height: height))
        guard let padded = context.makeImage() else { return texture }
        return SKTexture(cgImage: padded)
    }

    func applyShake(vector: CGVector) {
        guard let body = rockNode.physicsBody else { return }

        let speed: CGFloat = 2500.0
        body.velocity = CGVector(dx: vector.dx * speed, dy: vector.dy * speed)

        let randomSpin = CGFloat.random(in: -5...5)
        body.angularVelocity = randomSpin
    }

    override func update(_ currentTime: TimeInterval) {
        // 알람을 꺼서 사슬 화면이 돌을 넘겨받았으면, 건초가 사라지는 동안 이 화면의 돌은 숨기고 멈춘다
        if isHayEnabled && RockHandoff.isHandedOff {
            rockNode.isHidden = true
            return
        }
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
        recordRockForHandoff()
    }

    /// 홈 건초 화면에서 돌이 어디 있는지 남겨 둔다. 알람을 끄면 사슬 화면이 이 자리의 돌을 사슬로 잡아 간다.
    private func recordRockForHandoff() {
        guard isHayEnabled, size.width > 0, size.height > 0 else { return }
        // anchorPoint(0.3)는 그림 아래쪽이라, 그림 한가운데는 위로 높이의 20%만큼(기울기 반영) 올라간 자리
        let lift = rockNode.size.height * (0.5 - rockNode.anchorPoint.y)
        let angle = rockNode.zRotation
        let center = CGPoint(
            x: rockNode.position.x - sin(angle) * lift,
            y: rockNode.position.y + cos(angle) * lift
        )
        RockHandoff.record(
            center01: CGPoint(x: center.x / size.width, y: center.y / size.height),
            rotation: angle
        )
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

    /// 그림에서 덩이를 하나씩 동그랗게 오려 가장자리별로 모아 둔다.
    private static func makeBaleTextures() -> [HaySide: [BaleTexture]] {
        guard let art = UIImage(named: "RotationGrass"), art.size.width > 0 else { return [:] }
        let src = haySourceSize
        let k = art.size.width / src.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = art.scale
        var result: [HaySide: [BaleTexture]] = [:]
        for bale in artBales {
            let r = bale.r * k
            let side = CGSize(width: r * 2, height: r * 2)
            let image = UIGraphicsImageRenderer(size: side, format: format).image { _ in
                UIBezierPath(ovalIn: CGRect(origin: .zero, size: side)).addClip()
                art.draw(at: CGPoint(x: r - bale.x * k, y: r - bale.y * k))
            }
            let toLeft = bale.x / bale.r, toRight = (src.width - bale.x) / bale.r
            let toTop = bale.y / bale.r, toBottom = (src.height - bale.y) / bale.r
            let insetX: CGFloat, insetY: CGFloat
            switch bale.side {
            case .left, .topLeft, .bottomLeft: insetX = toLeft
            case .right, .topRight, .bottomRight: insetX = toRight
            case .top, .bottom: insetX = 0
            }
            switch bale.side {
            case .top, .topLeft, .topRight: insetY = toTop
            case .bottom, .bottomLeft, .bottomRight: insetY = toBottom
            case .left, .right: insetY = 0
            }
            result[bale.side, default: []].append(BaleTexture(
                texture: SKTexture(image: image),
                size01: bale.r / averageBaleRadius,
                inset: CGVector(dx: min(insetX, 0.6), dy: min(insetY, 0.6))
            ))
        }
        return result
    }

    /// 원본 그림을 덩이별 조각으로 나눈다. 조각 = 그 덩이에 가장 가까운 자리(반지름을 감안한 거리)를 5px 넓힌 칸.
    /// 조각을 원래 자리에 다시 놓으면 원본 그림과 같고(5px씩 겹쳐서 이음매가 안 보인다), 돌에 맞은 덩이만 따로 눌린다.
    private static func makeArtCellTextures() -> [SKTexture] {
        guard let art = UIImage(named: "RotationGrass"), art.size.width > 0,
              artCellBoxes.count == artBales.count else { return [] }
        let k = art.size.width / haySourceSize.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = art.scale
        let overlap: CGFloat = 5
        let canvas = CGRect(origin: .zero, size: haySourceSize)
        return artBales.indices.map { i in
            let bale = artBales[i]
            let box = artCellBoxes[i].insetBy(dx: -2, dy: -2).intersection(canvas)
            // 상자에서 시작해, 다른 덩이마다 "이 덩이 쪽" 반평면으로 잘라 나간다
            // (|p-c|²-r² ≤ |p-c'|²-r'² + 넓힌 만큼 → p·n ≤ limit)
            var cell = [
                CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY),
            ]
            for (j, other) in artBales.enumerated() where j != i {
                let n = CGVector(dx: 2 * (other.x - bale.x), dy: 2 * (other.y - bale.y))
                let limit = (other.x * other.x + other.y * other.y - other.r * other.r)
                    - (bale.x * bale.x + bale.y * bale.y - bale.r * bale.r)
                    + overlap * hypot(n.dx, n.dy)
                cell = clip(cell, normal: n, limit: limit)
            }
            let image = UIGraphicsImageRenderer(
                size: CGSize(width: box.width * k, height: box.height * k), format: format
            ).image { _ in
                let path = UIBezierPath()
                for (index, p) in cell.enumerated() {
                    let q = CGPoint(x: (p.x - box.minX) * k, y: (p.y - box.minY) * k)
                    if index == 0 { path.move(to: q) } else { path.addLine(to: q) }
                }
                path.close()
                path.addClip()
                art.draw(at: CGPoint(x: -box.minX * k, y: -box.minY * k))
            }
            return SKTexture(image: image)
        }
    }

    /// 볼록 다각형에서 p·n ≤ limit 인 쪽만 남긴다
    private static func clip(_ polygon: [CGPoint], normal n: CGVector, limit: CGFloat) -> [CGPoint] {
        guard !polygon.isEmpty else { return [] }
        func value(_ p: CGPoint) -> CGFloat { p.x * n.dx + p.y * n.dy - limit }
        var result: [CGPoint] = []
        for (index, current) in polygon.enumerated() {
            let next = polygon[(index + 1) % polygon.count]
            let a = value(current), b = value(next)
            if a <= 0 { result.append(current) }
            if (a <= 0) != (b <= 0) {
                let t = a / (a - b)
                result.append(CGPoint(
                    x: current.x + (next.x - current.x) * t,
                    y: current.y + (next.y - current.y) * t
                ))
            }
        }
        return result
    }

    /// 그림을 화면에 채울 때(가운데 맞춤 aspect fill) 4분의 3 넘게 보이면(폰) 원본 그림 그대로 놓는다.
    /// 듀오(접힘·펼침)처럼 비율이 많이 다르면 위·아래나 양옆 건초가 잘려 나가서 화면에 맞춰 다시 늘어놓는다.
    private var usesOriginalHayArt: Bool {
        let src = Self.haySourceSize
        let fill = max(size.width / src.width, size.height / src.height)
        let shown = min(size.width / (src.width * fill), size.height / (src.height * fill))
        return shown > 0.75
    }

    /// 원래 앱처럼 그림을 화면 가운데에 채웠을 때 덩이 조각이 있던 자리 그대로
    private func originalArtSlots() -> [HaySlot] {
        let textures = artCellTextures
        guard textures.count == Self.artBales.count else { return [] }
        let src = Self.haySourceSize
        let scale = max(size.width / src.width, size.height / src.height)
        let canvas = CGRect(origin: .zero, size: src)
        return Self.artBales.indices.map { i in
            let bale = Self.artBales[i]
            let box = Self.artCellBoxes[i].insetBy(dx: -2, dy: -2).intersection(canvas)
            // 그림은 위쪽이 0, SpriteKit은 아래쪽이 0
            return HaySlot(
                center: CGPoint(
                    x: size.width / 2 + (box.midX - src.width / 2) * scale,
                    y: size.height / 2 - (box.midY - src.height / 2) * scale
                ),
                size: CGSize(width: box.width * scale, height: box.height * scale),
                radius: bale.r * scale,
                texture: textures[i],
                side: bale.side
            )
        }
    }

    /// a와 b 사이를 spacing 간격 가까이로 고르게 나눈 안쪽 점들
    private static func evenlyBetween(_ a: CGFloat, _ b: CGFloat, spacing: CGFloat) -> [CGFloat] {
        let count = max(0, Int(((b - a) / spacing).rounded()) - 1)
        guard count > 0 else { return [] }
        let step = (b - a) / CGFloat(count + 1)
        return (1...count).map { a + step * CGFloat($0) }
    }

    /// 화면 크기에 맞춰 덩이 자리를 정한다: 모서리 넷, 그 사이 위·아래·양옆을 고르게.
    private func baleSlots(baseRadius r: CGFloat) -> [HaySlot] {
        let w = size.width, h = size.height
        var slots: [HaySlot] = []
        var used: [HaySide: Int] = [:]
        func place(_ side: HaySide, at t: CGFloat) {
            guard let list = baleTextures[side], !list.isEmpty else { return }
            let i = used[side, default: 0]
            used[side] = i + 1
            let tex = list[i % list.count]
            let radius = r * tex.size01
            let left = tex.inset.dx * radius, right = w - tex.inset.dx * radius
            let bottom = tex.inset.dy * radius, top = h - tex.inset.dy * radius
            let center: CGPoint
            switch side {
            case .top: center = CGPoint(x: t, y: top)
            case .bottom: center = CGPoint(x: t, y: bottom)
            case .left: center = CGPoint(x: left, y: t)
            case .right: center = CGPoint(x: right, y: t)
            case .topLeft: center = CGPoint(x: left, y: top)
            case .topRight: center = CGPoint(x: right, y: top)
            case .bottomRight: center = CGPoint(x: right, y: bottom)
            case .bottomLeft: center = CGPoint(x: left, y: bottom)
            }
            slots.append(HaySlot(
                center: center, size: CGSize(width: radius * 2, height: radius * 2),
                radius: radius, texture: tex.texture, side: side
            ))
        }
        for corner in [HaySide.topLeft, .topRight, .bottomRight, .bottomLeft] {
            place(corner, at: 0)
        }
        for x in Self.evenlyBetween(r * 0.5, w - r * 0.5, spacing: r * 1.45) {
            place(.top, at: x)
            place(.bottom, at: x)
        }
        for y in Self.evenlyBetween(r * 0.6, h - r * 0.6, spacing: r * 1.95) {
            place(.left, at: y)
            place(.right, at: y)
        }
        return slots
    }

    /// 화면에 맞춰 덩이를 늘어놓고, 덩이마다 쿠션 몸체와 스프링을 새로 만든다.
    private func rebuildHay() {
        for bale in hayBales {
            bale.sprite.removeFromParent()
            bale.cushion.removeFromParent()
        }
        hayBales = []
        physicsWorld.removeAllJoints()
        childNode(withName: "hayAnchors")?.removeFromParent()
        guard isHayEnabled, size.width > 10, size.height > 10 else { return }

        // 폰은 원본 그림 속 자리 그대로. 비율이 다른 화면(듀오)은 덩이 크기를 폰과 비슷하게(반지름 약 64pt) 두고 수를 맞춘다.
        let slots: [HaySlot]
        if usesOriginalHayArt {
            slots = originalArtSlots()
        } else {
            slots = baleSlots(baseRadius: min(max(min(size.width, size.height) * 0.165, 50), 68))
        }
        guard !slots.isEmpty else { return }

        let anchors = SKNode()
        anchors.name = "hayAnchors"
        addChild(anchors)
        for (index, slot) in slots.enumerated() {
            let rest = slot.center
            let radius = slot.radius

            let sprite = SKSpriteNode(texture: slot.texture, size: slot.size)
            sprite.position = rest
            sprite.zPosition = 10 + CGFloat(index % 3) * 0.01
            addChild(sprite)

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
            // 쿠션 모양은 보이는 덩이 그림 그대로: 동그라미로 어림하면 덩이보다 작고 덩이 사이가 비어서
            // 돌이 어디는 그림 속으로 파고들고 어디는 덜 닿았다
            let body = SKPhysicsBody(texture: slot.texture, alphaThreshold: 0.3, size: slot.size)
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
            spring.frequency = 3.0
            spring.damping = 0.14
            physicsWorld.add(spring)

            // 아무리 세게 밀어도 반지름의 절반까지만 눌린다(그 뒤로는 단단한 쿠션처럼 버팀)
            let limit = SKPhysicsJointLimit.joint(
                withBodyA: anchorBody, bodyB: body, anchorA: rest, anchorB: rest
            )
            limit.maxLength = radius * 0.5
            physicsWorld.add(limit)

            hayBales.append(HayBale(
                sprite: sprite, cushion: cushion, rest: rest, size: slot.size, inward: slot.side.inward
            ))
        }
    }

    /// 쿠션이 밀린 만큼 덩이를 누른다. 화면 끝에 붙은 축에서는 바깥 끝을 그대로 두고 안쪽 면만 움직여서,
    /// 덩이가 납작해지거나(눌림) 길어지며(출렁) 베젤에서 떨어지지 않는다. 눌린 만큼 옆으로 살짝 퍼진다.
    private func updateHay() {
        guard !hayBales.isEmpty else { return }
        // 기울이면 건초도 살짝 쏠린다
        let tiltForce = CGVector(dx: tiltAcceleration.dx * 90, dy: tiltAcceleration.dy * 90)
        for bale in hayBales {
            bale.cushion.physicsBody?.applyForce(tiltForce)

            let dx = bale.cushion.position.x - bale.rest.x
            let dy = bale.cushion.position.y - bale.rest.y
            let pinX = bale.inward.dx != 0, pinY = bale.inward.dy != 0
            var scaleX: CGFloat = 1, scaleY: CGFloat = 1
            if pinX { scaleX = Self.squash(dx * bale.inward.dx, extent: bale.size.width) }
            if pinY { scaleY = Self.squash(dy * bale.inward.dy, extent: bale.size.height) }
            if pinX && !pinY { scaleY = 1 + (1 - scaleX) * 0.5 }
            if pinY && !pinX { scaleX = 1 + (1 - scaleY) * 0.5 }

            // 붙은 축은 바깥 끝을 두고 반만 옮기고, 붙지 않은 축(가장자리를 따라)은 쿠션을 따라 미끄러진다
            bale.sprite.position = CGPoint(
                x: bale.rest.x + dx * (pinX ? 0.5 : 0.6),
                y: bale.rest.y + dy * (pinY ? 0.5 : 0.6)
            )
            bale.sprite.xScale = scaleX
            bale.sprite.yScale = scaleY
        }
    }

    /// 안쪽 면이 화면 안쪽으로 `inwardShift`만큼 움직였을 때, 바깥 끝을 둔 채 덩이 두께(extent)가 바뀌는 비율
    private static func squash(_ inwardShift: CGFloat, extent: CGFloat) -> CGFloat {
        min(max(1 + inwardShift / extent, 0.55), 1.4)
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
            // 금이 갈수록 화면 가장자리에 돌가루가 쌓인다. 세로 폰 그림(393×852)을 화면에 맞춰 늘리면
            // 듀오를 펼친 넓은 화면에서 가루가 몇 배로 커지고 위·아래가 잘리므로, 원래 크기 그대로 두고
            // 가장자리와 가운데를 이어 붙여 화면 끝까지 채운다(모서리 가루는 그대로).
            ZStack {
                Image("DustLayer1")
                    .resizable(
                        capInsets: EdgeInsets(top: 90, leading: 90, bottom: 80, trailing: 75),
                        resizingMode: .tile
                    )
                    .opacity(rockPhase > 0 ? 1 : 0)
                Image("DustLayer2")
                    .resizable(resizingMode: .tile)
                    .opacity(rockPhase > 2 ? 1 : 0)
                Image("DustLayer3")
                    .resizable(resizingMode: .tile)
                    .opacity(rockPhase > 4 ? 1 : 0)
            }
            // 상태 막대가 옆에 붙는 듀오에서도 가루가 화면 끝에 닿게
            .ignoresSafeArea()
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
