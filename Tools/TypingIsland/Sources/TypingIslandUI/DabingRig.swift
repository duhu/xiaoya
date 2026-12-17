import AppKit
import SceneKit
import simd

/// 导出的网格只在首次打开时解码。关卡和结算页共用几何与材质，各自持有关节树。
@MainActor
final class DabingRig {
    let scene = SCNScene()
    let camera = SCNNode()
    private static let template = Doll.load()
    private var bones: [String: SCNNode] = [:]
    static var modelAvailable: Bool { template != nil }

    init() {
        scene.background.contents = NSColor.clear
        if let root = Self.template?.clone() {
            scene.rootNode.addChildNode(root)
            bones["Root"] = root
            root.enumerateChildNodes { [self] node, _ in
                if let name = node.name { bones[name] = node }
            }
        }
        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.orthographicScale = 1.9
        lens.zNear = 0.1
        lens.zFar = 24
        camera.camera = lens
        camera.simdPosition = [0, 1.82, 8.5]
        camera.simdLook(at: [0, 1.74, 0])
        scene.rootNode.addChildNode(camera)
        light(.ambient, 510, .white)
        light(.directional, 1030, NSColor(srgbRed: 1, green: 0.96, blue: 0.92, alpha: 1), [-0.60, -0.50, 0])
        light(.directional, 240, NSColor(srgbRed: 0.80, green: 0.92, blue: 1, alpha: 1), [-0.1, 1.1, 0])
        light(.directional, 900, .white, [-0.33, 2.55, 0])
        pose(.init())
    }

    private func light(_ type: SCNLight.LightType, _ intensity: CGFloat, _ color: NSColor,
                       _ orientation: SIMD3<Float> = .zero) {
        let light = SCNLight()
        light.type = type
        light.color = color
        light.intensity = intensity
        let node = SCNNode()
        node.light = light
        node.simdEulerAngles = orientation
        scene.rootNode.addChildNode(node)
    }

    /// 姿态由物理控制器采样，禁止 SceneKit 在两次采样之间再做一次缓动。
    func pose(_ f: DabingMotion.Frame) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        defer { SCNTransaction.commit() }
        func xyz(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Float> {
            SIMD3(Float(x), Float(y), Float(z))
        }

        bones["Root"]?.simdPosition = xyz(0, 0.19 * f.jump, 0)
        bones["Chest"]?.simdPosition = xyz(0, 0.46 + 0.024 * f.breath - 0.23 * f.sleep, -0.02)
        bones["Chest"]?.simdEulerAngles = xyz(f.bodyPitch, f.headYaw * 0.13, f.bodyRoll)
        bones["Head"]?.simdPosition = xyz(0, 1.20 - 0.11 * f.sleep, 0.06 + 0.09 * f.sleep)
        bones["Head"]?.simdEulerAngles = xyz(-f.headPitch, f.headYaw, f.headRoll)
        bones["Tail"]?.simdEulerAngles = xyz(0.10, 0.44 * f.tail, 0.38 * f.tail + 0.28 * f.sleep)
        bones["Ribbon0"]?.simdEulerAngles = xyz(-0.12, f.scarfSwing, -1.21 + f.scarfSwing)
        bones["Ribbon1"]?.simdEulerAngles = xyz(-0.20, f.scarfSwing * 0.5, -0.37 + 0.66 * f.scarfSwing)
        bones["Mouth"]?.simdScale = xyz(0.92 + 0.22 * f.smile, 0.38 + 0.72 * f.smile + 0.43 * f.mouth, 1)
        bones["Mouth"]?.isHidden = f.sleep > 0.8
        for (side, sign) in [("L", -1.0), ("R", 1.0)] {
            let ear = side == "L" ? f.earSwingL : f.earSwingR
            bones["Ear" + side]?.simdEulerAngles = xyz(-0.52 * f.bodyPitch, -sign * 0.12, sign * ear)
            bones["Brow" + side]?.simdPosition = xyz(0, 0.036 * (f.smile - f.blink), 0)
            bones["Gaze" + side]?.simdPosition = xyz(0.036 * f.gazeX, 0.030 * f.gazeY, 0.085)
            bones["Eye" + side]?.simdScale = xyz(1, max(0.055, 1 - f.blink), 1)
            bones["Eye" + side]?.isHidden = f.blink > 0.80
            bones["Lash" + side]?.isHidden = f.blink <= 0.80
            // 从肩关节指向手掌。挥手时沿圆弧抬臂，腕部保留独立的侧摆。
            let lift = side == "L" ? f.armL : f.armR
            let sway = f.wave * lift * (side == "L" ? 0.10 : 0.23)
            let direction = xyz(sign * (-0.25 + 1.09 * lift), -1.16 + 1.7 * lift + sway,
                                0.73 - 0.28 * lift + 0.31 * f.sleep)
            bones["Arm" + side]?.simdOrientation = simd_quatf(from: [0, -1, 0], to: simd_normalize(direction))
            bones["Hand" + side]?.simdEulerAngles = xyz(-0.26, 0, sign * sway)
            bones["Leg" + side]?.simdEulerAngles = xyz(-0.18 * f.jump, sign * 0.035, 0)
        }
    }
}

private struct Doll: Decodable {
    struct Part: Decodable {
        let name: String
        let parent: String
        let origin: [Double]
        let material: String?
        let vertices: Data?
        let indices: Data?
    }

    let version: Int
    let colors: [String: String]
    let parts: [Part]

    @MainActor
    static func load() -> SCNNode? {
        guard let path = Bundle(for: DabingRig.self).url(forResource: "Dabing", withExtension: "doll"),
              let data = try? Data(contentsOf: path),
              let doll = try? PropertyListDecoder().decode(Self.self, from: data), doll.version == 1,
              let wool = IslandArt.image(named: "Knit"), let normal = IslandArt.image(named: "KnitNormal")
        else { return nil }
        var materials: [String: SCNMaterial] = [:]
        for (key, hex) in doll.colors {
            guard let rgb = Int(hex, radix: 16) else { return nil }
            let dye = NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                              blue: CGFloat(rgb & 255) / 255, alpha: 1)
            let material = SCNMaterial()
            material.name = key
            material.lightingModel = key == "shine" ? .constant : .lambert
            if ["wool", "cream", "aqua", "scarf", "nose"].contains(key) {
                material.diffuse.contents = wool
                material.multiply.contents = dye
                material.normal.contents = normal
                material.normal.intensity = 0.78
                for map in [material.normal, material.diffuse] {
                    map.wrapS = .repeat
                    map.wrapT = .repeat
                    map.mipFilter = .linear
                    map.magnificationFilter = .linear
                    map.minificationFilter = .linear
                }
            } else {
                material.diffuse.contents = dye
            }
            materials[key] = material
        }
        var joints: [String: SCNNode] = [:]
        for part in doll.parts {
            guard part.origin.count == 3, part.parent.isEmpty || joints[part.parent] != nil else { return nil }
            let node = SCNNode()
            node.name = part.name
            node.simdPosition = SIMD3(part.origin.map(Float.init))
            if let key = part.material {
                guard let material = materials[key], let vertices = part.vertices, let indices = part.indices,
                      !vertices.isEmpty, !indices.isEmpty, vertices.count % 48 == 0, indices.count % 6 == 0
                else { return nil }
                // 与 Model/dabing.py 一致，每个顶点存储 12 个小端 Float32，三角形索引为 UInt16。
                func source(_ semantic: SCNGeometrySource.Semantic, _ count: Int, _ offset: Int) -> SCNGeometrySource {
                    SCNGeometrySource(data: vertices, semantic: semantic, vectorCount: vertices.count / 48,
                                      usesFloatComponents: true, componentsPerVector: count,
                                      bytesPerComponent: 4, dataOffset: offset, dataStride: 48)
                }
                let triangles = SCNGeometryElement(data: indices, primitiveType: .triangles,
                                                   primitiveCount: indices.count / 6, bytesPerIndex: 2)
                let geometry = SCNGeometry(sources: [source(.vertex, 3, 0), source(.normal, 3, 12),
                                                     source(.texcoord, 2, 24), source(.color, 4, 32)],
                                           elements: [triangles])
                geometry.materials = [material]
                node.geometry = geometry
            }
            joints[part.name] = node
            joints[part.parent]?.addChildNode(node)
        }
        guard joints["HeadWool"]?.geometry != nil, joints["Body"]?.geometry != nil else { return nil }
        return joints["Root"]
    }
}
