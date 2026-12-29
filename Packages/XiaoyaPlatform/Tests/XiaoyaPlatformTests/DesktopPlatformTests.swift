import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("FileDesktopStore & NativeDesktopService")
struct DesktopPlatformTests {
    private func makeTestPNG(at url: URL, width: Int = 8, height: Int = 8) throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = ctx.makeImage() else {
            throw DesktopLayoutValidationError.invalidWallpaper("Could not synthesize test PNG")
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw DesktopLayoutValidationError.invalidWallpaper("Could not create PNG destination")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw DesktopLayoutValidationError.invalidWallpaper("Could not finalize test PNG")
        }
    }

    @Test("FileDesktopStore validates wallpapers, promotes on save, GCs old files, and recovers corrupt configs")
    func fileDesktopStoreLifecycleAndRecovery() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-desktop-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let storeDir = dir.appendingPathComponent("store", isDirectory: true)
        let store = try FileDesktopStore(rootDirectory: storeDir)

        let fakePNG = dir.appendingPathComponent("fake.png")
        try Data("not really a png".utf8).write(to: fakePNG)
        await #expect(throws: DesktopLayoutValidationError.self) {
            _ = try await store.stageWallpaper(from: fakePNG)
        }

        let png1 = dir.appendingPathComponent("bg1.png")
        let png2 = dir.appendingPathComponent("bg2.png")
        try makeTestPNG(at: png1, width: 16, height: 16)
        try makeTestPNG(at: png2, width: 32, height: 24)

        let staged1 = try await store.stageWallpaper(from: png1)
        #expect(staged1.width == 16 && staged1.height == 16 && staged1.ext == "png")
        let discarded = await store.discardStagedWallpapers(assetIds: [staged1.id])
        #expect(discarded == 1)

        let stagedCommit1 = try await store.stageWallpaper(from: png1)
        var layout = DesktopCatalog.defaultLayout()
        layout = DesktopLayout(
            columns: layout.columns, rows: layout.rows,
            wallpaper: .custom(assetId: stagedCommit1.id, ext: stagedCommit1.ext),
            widgets: layout.widgets
        )
        let saved1 = try await store.saveDesktop(layout)
        guard case let .custom(id1, ext1, _) = saved1.wallpaper else {
            Issue.record("Expected committed custom wallpaper")
            return
        }
        #expect(fm.fileExists(atPath: store.wallpapersDirectory.appendingPathComponent("\(id1).\(ext1)").path))

        let stagedCommit2 = try await store.stageWallpaper(from: png2)
        let layout2 = DesktopLayout(
            columns: layout.columns, rows: layout.rows,
            wallpaper: .custom(assetId: stagedCommit2.id, ext: stagedCommit2.ext),
            widgets: layout.widgets
        )
        _ = try await store.saveDesktop(layout2)
        #expect(!fm.fileExists(atPath: store.wallpapersDirectory.appendingPathComponent("\(id1).\(ext1)").path))
        #expect(fm.fileExists(atPath: store.wallpapersDirectory.appendingPathComponent("\(stagedCommit2.id).png").path))

        try fm.removeItem(at: store.wallpapersDirectory.appendingPathComponent("\(stagedCommit2.id).png"))
        let missingWallpaperLoad = await store.loadDesktop()
        #expect(missingWallpaperLoad.recoveredFromCorruption == true)
        #expect(missingWallpaperLoad.layout.wallpaper == .preset(id: DesktopCatalog.defaultPresetId))
        #expect(missingWallpaperLoad.layout.widgets == layout2.widgets)

        try Data("{corrupt json".utf8).write(to: store.layoutFileURL)
        let recovered = await store.loadDesktop()
        #expect(recovered.recoveredFromCorruption == true)
        #expect(recovered.layout.widgets.contains(where: { $0.type == "clock" }))
        let rootFiles = try fm.contentsOfDirectory(atPath: storeDir.path)
        #expect(rootFiles.contains(where: { $0.hasPrefix("desktop-layout.corrupt.") }))

        let legacy = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "legacy-clock", type: "clock", col: 0, row: 8, colSpan: 4, rowSpan: 2)
        ])
        try JSONEncoder().encode(legacy).write(to: store.layoutFileURL)
        let legacyLoad = await store.loadDesktop()
        #expect(legacyLoad.layout == legacy)
        #expect(!legacyLoad.recoveredFromCorruption)
        await #expect(throws: DesktopLayoutValidationError.invalidWidgetBounds("legacy-clock")) {
            _ = try await store.saveDesktop(legacy)
        }
    }

    @Test("NativeDesktopService routes nativeDock commands and defaults to unavailable")
    func nativeDesktopServiceRoutesNativeDockCommands() async throws {
        let defaultService = NativeDesktopService()
        let defaultResult = try await defaultService.performNativeDockCommand(.list)
        #expect(defaultResult == .object(["available": .bool(false)]))
        #expect(await defaultService.allowsDesktopEditing())

        actor CommandRecorder {
            private(set) var commands: [NativeDockCommand] = []
            func record(_ command: NativeDockCommand) { commands.append(command) }
        }
        let recorder = CommandRecorder()
        let service = NativeDesktopService(
            nativeDockHandler: { command in
                await recorder.record(command)
                return .object(["available": .bool(true)])
            }
        )

        let id = UUID()
        let expected: [NativeDockCommand] = [.list, .add, .open(id), .remove(id), .enableWindowTracking]
        for cmd in expected {
            let reply = try await service.performNativeDockCommand(cmd)
            #expect(reply == .object(["available": .bool(true)]))
        }
        #expect(await recorder.commands == expected)
    }
}
