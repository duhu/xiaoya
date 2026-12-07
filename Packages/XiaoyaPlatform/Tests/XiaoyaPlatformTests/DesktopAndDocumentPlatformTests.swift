import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("Phase 2 GRDBAppDocumentStore, FileDesktopStore & Wallpaper Scheme")
struct DesktopAndDocumentPlatformTests {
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

    @Test("GRDBAppDocumentStore persists isolated docs, commits doc+summary atomically, and rolls back on conflict")
    func grdbAppDocumentTransactionsAndIsolation() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-appdoc-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("xiaoya.sqlite")
        let clock = PlatformTestClock()

        let db1 = try XiaoyaDatabase.openPersistent(at: dbURL)
        let store1 = GRDBAppDocumentStore(database: db1, clock: clock)

        let anchorMs = Int64(clock.now().addingTimeInterval(900).timeIntervalSince1970 * 1000)
        let save1 = try await store1.saveDocumentAtomically(
            appId: "focus-app",
            document: ["goal": .string("英语朗读"), "minutes": .number(15)],
            expectedRevision: 0,
            summaryUpdate: .upsert(
                AppSummaryInput(
                    title: "英语朗读",
                    subtitle: "专注中 · 15 分钟",
                    badge: "进行中",
                    tone: .accent,
                    clockAnchor: SummaryClockAnchor(mode: .countdown, targetEpochMs: anchorMs, label: "剩余")
                )
            )
        )
        #expect(save1.savedRevision == 1)
        #expect(save1.summary?.clockAnchor?.targetEpochMs == anchorMs)

        // Conflict must roll back both document and summary changes
        await #expect(throws: AppDocumentError.revisionConflict(expected: 0, actual: 1)) {
            _ = try await store1.saveDocumentAtomically(
                appId: "focus-app",
                document: ["goal": .string("冲突写入")],
                expectedRevision: 0,
                summaryUpdate: .clear
            )
        }

        // Write second app independently
        _ = try await store1.saveDocumentAtomically(
            appId: "demo-reader",
            document: ["bookId": .string("autumn-rain"), "page": .number(4)],
            expectedRevision: nil,
            summaryUpdate: .upsert(
                AppSummaryInput(
                    title: "《秋天的雨》",
                    subtitle: "第 4 / 12 页",
                    badge: "上次阅读",
                    tone: .success,
                    progress: SummaryProgress(current: 4, total: 12)
                )
            )
        )

        // Reopen database to verify WAL persistence
        let db2 = try XiaoyaDatabase.openPersistent(at: dbURL)
        let store2 = GRDBAppDocumentStore(database: db2, clock: clock)
        let focusSnap = try await store2.loadDocumentAndSummary(appId: "focus-app")
        #expect(focusSnap.document?.revision == 1)
        #expect(focusSnap.document?.document["goal"] == .string("英语朗读"))
        #expect(focusSnap.summary?.badge == "进行中")

        let summaries = try await store2.loadSummaries(forAppIds: ["focus-app", "demo-reader"])
        #expect(summaries.count == 2)
        #expect(summaries["demo-reader"]?.progress == SummaryProgress(current: 4, total: 12))

        // Clearing summary removes only that app's summary
        let cleared = try await store2.publishSummary(appId: "focus-app", summary: nil)
        #expect(cleared.summary == nil)
        let remaining = try await store2.loadSummaries(forAppIds: ["focus-app", "demo-reader"])
        #expect(remaining.keys.sorted() == ["demo-reader"])
    }

    @Test("FileDesktopStore validates wallpapers, promotes on save, GCs old files, and recovers corrupt configs")
    func fileDesktopStoreLifecycleAndRecovery() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-desktop-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let storeDir = dir.appendingPathComponent("store", isDirectory: true)
        let store = try FileDesktopStore(rootDirectory: storeDir)

        // 1. Fake PNG disguised as .png must be rejected
        let fakePNG = dir.appendingPathComponent("fake.png")
        try Data("not really a png".utf8).write(to: fakePNG)
        await #expect(throws: DesktopLayoutValidationError.self) {
            _ = try await store.stageWallpaper(from: fakePNG)
        }

        // 2. Valid PNG stages cleanly, cancel discards it
        let png1 = dir.appendingPathComponent("bg1.png")
        let png2 = dir.appendingPathComponent("bg2.png")
        try makeTestPNG(at: png1, width: 16, height: 16)
        try makeTestPNG(at: png2, width: 32, height: 24)

        let staged1 = try await store.stageWallpaper(from: png1)
        #expect(staged1.width == 16 && staged1.height == 16 && staged1.ext == "png")
        #expect(staged1.url.hasPrefix("xiaoya-launcher://home/__wallpapers/staged/"))
        let discarded = await store.discardStagedWallpapers(assetIds: [staged1.id])
        #expect(discarded == 1)

        // 3. Stage & commit bg1, then replace with bg2 -> bg1 is garbage-collected
        let stagedCommit1 = try await store.stageWallpaper(from: png1)
        var layout = DesktopCatalog.defaultLayout(enabledAppIds: ["demo-hello"])
        layout = DesktopLayout(
            columns: layout.columns, rows: layout.rows,
            wallpaper: .custom(assetId: stagedCommit1.id, ext: stagedCommit1.ext),
            widgets: layout.widgets
        )
        let saved1 = try await store.saveDesktop(layout)
        guard case let .custom(id1, ext1, url1) = saved1.wallpaper else {
            Issue.record("Expected committed custom wallpaper")
            return
        }
        #expect(url1 == "xiaoya-launcher://home/__wallpapers/\(id1).\(ext1)")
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

        // 4. Missing custom wallpaper file falls back to preset while preserving widgets
        try fm.removeItem(at: store.wallpapersDirectory.appendingPathComponent("\(stagedCommit2.id).png"))
        let missingWallpaperLoad = await store.loadDesktop(enabledAppIds: ["demo-hello"])
        #expect(missingWallpaperLoad.recoveredFromCorruption == true)
        #expect(missingWallpaperLoad.layout.wallpaper == .preset(id: DesktopCatalog.defaultPresetId))
        #expect(missingWallpaperLoad.layout.widgets == layout2.widgets)

        // 5. Corrupt desktop-layout.json creates backup and returns default layout
        try Data("{corrupt json".utf8).write(to: store.layoutFileURL)
        let recovered = await store.loadDesktop(enabledAppIds: ["demo-hello", "demo-reader"])
        #expect(recovered.recoveredFromCorruption == true)
        #expect(recovered.layout.widgets.contains(where: { $0.type == "clock" }))
        let rootFiles = try fm.contentsOfDirectory(atPath: storeDir.path)
        #expect(rootFiles.contains(where: { $0.hasPrefix("desktop-layout.corrupt.") }))

        // Old coordinates load for reflow, but cannot be written back as a new layout.
        let legacy = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "legacy-clock", type: "clock", col: 0, row: 8, colSpan: 4, rowSpan: 2)
        ])
        try JSONEncoder().encode(legacy).write(to: store.layoutFileURL)
        let legacyLoad = await store.loadDesktop(enabledAppIds: [])
        #expect(legacyLoad.layout == legacy)
        #expect(!legacyLoad.recoveredFromCorruption)
        await #expect(throws: DesktopLayoutValidationError.invalidWidgetBounds("legacy-clock")) {
            _ = try await store.saveDesktop(legacy)
        }
    }

    @Test("SchemeAssetServer serves __wallpapers only to launcher home and blocks traversal/non-images")
    func wallpaperSchemeIsolation() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-wp-scheme-\(UUID().uuidString)", isDirectory: true)
        let homeDir = dir.appendingPathComponent("home", isDirectory: true)
        let appDir = dir.appendingPathComponent("demo-hello", isDirectory: true)
        let storeDir = dir.appendingPathComponent("store", isDirectory: true)
        try fm.createDirectory(at: homeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let store = try FileDesktopStore(rootDirectory: storeDir)
        let png = dir.appendingPathComponent("sample.png")
        try makeTestPNG(at: png)
        let staged = try await store.stageWallpaper(from: png)
        try Data("secret".utf8).write(to: store.wallpapersDirectory.appendingPathComponent("note.json"))

        let tracker = ActiveAppTracker()
        tracker.setActiveAppId("demo-hello")
        let resolver = StaticAssetRootResolver(
            homeRoot: homeDir,
            appRootsById: ["demo-hello": appDir],
            activeAppIdProvider: { tracker.currentAppId() }
        )
        let server = SchemeAssetServer(
            resolver: resolver,
            iconRootsById: ["demo-hello": appDir],
            wallpapersRoot: store.wallpapersDirectory
        )

        // Launcher home can fetch staged PNG
        let ok = server.serve(url: URL(string: staged.url)!)
        #expect(ok.statusCode == 200)
        #expect(ok.headers["Content-Type"] == "image/png")

        // Non-image extension inside wallpapers rejected
        let badExt = server.serve(url: URL(string: "xiaoya-launcher://home/__wallpapers/note.json")!)
        #expect(badExt.statusCode == 403)

        // Traversal rejected
        let escape = server.serve(url: URL(string: "xiaoya-launcher://home/__wallpapers/../desktop-layout.json")!)
        #expect(escape.statusCode == 403)

        // Controlled app cannot access __wallpapers
        let appDenied = server.serve(url: URL(string: "xiaoya-app://demo-hello/__wallpapers/staged/\(staged.id).png")!)
        #expect(appDenied.statusCode == 404 || appDenied.statusCode == 403)
    }

    @Test("SchemeAssetServer supports multi-app embedded tracker and per-app connect-src CSP whitelist")
    func multiAppEmbeddedAssetsAndConnectCSP() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-multi-app-\(UUID().uuidString)", isDirectory: true)
        let homeDir = dir.appendingPathComponent("home", isDirectory: true)
        let focusDir = dir.appendingPathComponent("focus", isDirectory: true)
        let readerDir = dir.appendingPathComponent("reader", isDirectory: true)
        let idleDir = dir.appendingPathComponent("idle", isDirectory: true)
        try fm.createDirectory(at: homeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: focusDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: readerDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: idleDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        try "<h1>home</h1>".write(to: homeDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "<h1>focus</h1>".write(to: focusDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "<h1>reader</h1>".write(to: readerDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "<h1>idle</h1>".write(to: idleDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)

        let tracker = ActiveAppTracker()
        tracker.setEmbeddedAppIds(["focus", "reader"])
        let resolver = StaticAssetRootResolver(
            homeRoot: homeDir,
            appRootsById: ["focus": focusDir, "reader": readerDir, "idle": idleDir],
            isAppAllowed: { tracker.isAppAllowed($0) }
        )
        let server = SchemeAssetServer(
            resolver: resolver,
            connectOriginsByAppId: ["focus": ["https://hub.local", "wss://hub.local"]]
        )

        let focusResp = server.serve(url: URL(string: "xiaoya-app://focus/index.html")!)
        #expect(focusResp.statusCode == 200)
        #expect(focusResp.headers["Content-Security-Policy"]?.contains("connect-src 'self' https://hub.local wss://hub.local;") == true)

        let readerResp = server.serve(url: URL(string: "xiaoya-app://reader/index.html")!)
        #expect(readerResp.statusCode == 200)
        #expect(readerResp.headers["Content-Security-Policy"]?.contains("connect-src 'self';") == true)

        // Inactive app still blocked with 403
        let idleResp = server.serve(url: URL(string: "xiaoya-app://idle/index.html")!)
        #expect(idleResp.statusCode == 403)
    }

    @Test("LauncherBridgeService exposes focus-timer dabingSync as petSync in launcher status")
    func launcherStatusExposesPetSync() async throws {
        let db = try XiaoyaDatabase.openInMemory()
        let progressStore = GRDBProgressStore(database: db)
        let documentStore = GRDBAppDocumentStore(database: db)
        let backend = MockLearningBackend(health: .online, tasks: [])
        let service = LauncherBridgeService(
            registry: AppRegistry(),
            store: progressStore,
            backend: backend,
            documentStore: documentStore
        )

        let before = await service.launcherStatusPayload()
        #expect(before.objectValue?["petSync"] == nil)

        _ = try await documentStore.saveDocumentAtomically(
            appId: "focus-timer",
            document: [
                "schema": .string("xiaoai-growth.v1"),
                "dabingSync": .object([
                    "scarfId": .string("peach"),
                    "unlockedScarves": .array([.string("classic"), .string("peach")]),
                    "completedSessionsCount": .number(3)
                ])
            ],
            expectedRevision: 0,
            summaryUpdate: .unchanged
        )

        let after = await service.launcherStatusPayload()
        let petSync = after.objectValue?["petSync"]?.objectValue
        #expect(petSync?["scarfId"] == .string("peach"))
        #expect(petSync?["completedSessionsCount"] == .number(3))
        if case let .array(unlocked)? = petSync?["unlockedScarves"] {
            #expect(unlocked == [.string("classic"), .string("peach")])
        } else {
            Issue.record("Expected unlockedScarves array in petSync")
        }
    }

    @Test("LauncherBridgeService routes nativeDock commands and defaults to unavailable")
    func launcherBridgeServiceRoutesNativeDockCommands() async throws {
        let db = try XiaoyaDatabase.openInMemory()
        let progressStore = GRDBProgressStore(database: db)
        let documentStore = GRDBAppDocumentStore(database: db)
        let backend = MockLearningBackend(health: .online, tasks: [])

        let defaultService = LauncherBridgeService(
            registry: AppRegistry(),
            store: progressStore,
            backend: backend,
            documentStore: documentStore
        )
        let defaultResult = try await defaultService.performNativeDockCommand(.list)
        #expect(defaultResult == .object(["available": .bool(false)]))
        #expect(await defaultService.allowsDesktopEditing())

        actor CommandRecorder {
            private(set) var commands: [NativeDockCommand] = []
            func record(_ command: NativeDockCommand) { commands.append(command) }
        }
        let recorder = CommandRecorder()
        let service = LauncherBridgeService(
            registry: AppRegistry(),
            store: progressStore,
            backend: backend,
            documentStore: documentStore,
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
