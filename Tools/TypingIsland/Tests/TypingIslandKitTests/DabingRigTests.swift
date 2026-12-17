import SceneKit
import Testing
@testable import TypingIslandKit

@MainActor
@Suite("大饼三维模型")
struct DabingRigTests {
    private func node(_ name: String, in rig: DabingRig) throws -> SCNNode {
        try #require(rig.scene.rootNode.childNode(withName: name, recursively: true))
    }

    @Test("模型和两张针织贴图随独立框架加载，保留三维曲面及顶点颜色")
    func assets() throws {
        let rig = DabingRig()
        #expect(DabingRig.modelAvailable)
        let face = try node("HeadWool", in: rig)
        let mesh = try #require(face.geometry)
        #expect(mesh.boundingBox.max.z - mesh.boundingBox.min.z > 1)
        #expect(mesh.elements.first?.primitiveType == .triangles)
        #expect(mesh.sources(for: .vertex).first?.vectorCount == mesh.sources(for: .color).first?.vectorCount)
        for semantic in [SCNGeometrySource.Semantic.normal, .vertex, .texcoord, .color] {
            #expect(!mesh.sources(for: semantic).isEmpty)
        }
        let wool = try #require(mesh.firstMaterial)
        #expect(wool.diffuse.contents != nil && wool.normal.contents != nil)
        #expect(wool.diffuse.wrapS == .repeat && wool.normal.wrapT == .repeat)
    }

    @Test("转头时眼睛、耳朵和围巾分开运动，抬爪绕肩，结算大饼与练习大饼互不干扰")
    func articulation() throws {
        let game = DabingRig(), result = DabingRig()
        let pupil = try node("GazeR", in: game)
        let ear = try node("EarR", in: game)
        let ribbon = try node("Ribbon0", in: game)
        let hand = try node("HandR", in: game)
        let foot = try node("FootR", in: game)
        let other = try node("HandR", in: result)
        let before = hand.simdWorldPosition
        let anchored = foot.simdWorldPosition
        let ribbonAngle = ribbon.simdEulerAngles.z
        game.pose(.init(gazeX: 1, headYaw: 0.35, earSwingR: 0.2, scarfSwing: -0.1, armR: 1))
        #expect(pupil.simdPosition.x > 0.02)
        #expect(ear.simdEulerAngles.z > 0.15)
        #expect(ribbon.simdEulerAngles.z < ribbonAngle)
        #expect(hand.simdWorldPosition.y > before.y + 0.8)
        #expect(foot.simdWorldPosition == anchored)
        #expect(other.simdWorldPosition == before)
        let first = try node("HeadWool", in: game)
        let second = try node("HeadWool", in: result)
        #expect(first.geometry === second.geometry)
    }

    @Test("睡觉时闭眼俯身，醒来后恢复，庆祝时脚也离开云朵")
    func restAndJump() throws {
        let rig = DabingRig()
        let eye = try node("EyeL", in: rig)
        let lash = try node("LashL", in: rig)
        let face = try node("Face", in: rig)
        let foot = try node("FootL", in: rig)
        let headHeight = face.simdWorldPosition.y
        let footHeight = foot.simdWorldPosition.y
        var motion = DabingMotion()
        rig.pose(motion.update(time: 0, input: .init(idle: 30)))
        #expect(eye.isHidden && !lash.isHidden)
        #expect(face.simdWorldPosition.y < headHeight - 0.35)
        rig.pose(motion.update(time: 1, input: .init(celebrating: true)))
        rig.pose(motion.update(time: 1.39, input: .init(celebrating: true)))
        #expect(!eye.isHidden && lash.isHidden)
        #expect(foot.simdWorldPosition.y > footHeight + 0.15)
    }
}
