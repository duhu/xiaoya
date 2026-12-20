import XCTest
@testable import XiaoyaCore

final class XiaoyaWindowKernelTests: XCTestCase {
    func testPrimarySwitchSuspendsPreviousWithTTLAndRestoresCleanly() {
        var kernel = XiaoyaWindowKernel()

        let e1 = kernel.launch(appId: XiaoyaBuiltInAppID.chineseStudy, route: "dictation", nowMs: 1_000)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.chineseStudy)
        XCTAssertTrue(e1.contains(.activate(appId: XiaoyaBuiltInAppID.chineseStudy, route: "dictation", restoredFromBackground: false)))
        XCTAssertTrue(kernel.desktopCoordination.hasForegroundPrimaryWindow)
        XCTAssertTrue(kernel.desktopCoordination.blocksHomeworkTower)

        // Switching to Learning Resources backgrounds Chinese Study and releases its hardware claims.
        let e2 = kernel.launch(appId: XiaoyaBuiltInAppID.learningResources, nowMs: 5_000)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.learningResources)
        XCTAssertTrue(e2.contains(.releaseResources(
            appId: XiaoyaBuiltInAppID.chineseStudy,
            resources: [.camera, .microphone, .audioPlayback]
        )))
        XCTAssertTrue(e2.contains(.enterBackground(
            appId: XiaoyaBuiltInAppID.chineseStudy,
            reason: .switchedToOtherApp
        )))
        XCTAssertTrue(e2.contains(.scheduleTTLCheck(deadlineMs: 305_000)))
        XCTAssertTrue(kernel.desktopCoordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.chineseStudy))

        // Switching back restores Chinese Study from background.
        let e3 = kernel.launch(appId: XiaoyaBuiltInAppID.chineseStudy, nowMs: 10_000)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.chineseStudy)
        XCTAssertTrue(e3.contains(.activate(
            appId: XiaoyaBuiltInAppID.chineseStudy,
            route: nil,
            restoredFromBackground: true
        )))
        XCTAssertTrue(kernel.desktopCoordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.learningResources))
    }

    func testTerminateImmediatelyPolicyEvictsOnSwitch() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.littleForest, nowMs: 1_000)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.littleForest)

        let e2 = kernel.launch(appId: XiaoyaBuiltInAppID.chineseStudy, nowMs: 2_000)
        XCTAssertTrue(e2.contains(.terminate(appId: XiaoyaBuiltInAppID.littleForest, reason: .switchedAwayPolicy)))
        XCTAssertNil(kernel.sessions[XiaoyaBuiltInAppID.littleForest])
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.chineseStudy)
    }

    func testUtilityOverlayStacksAbovePrimaryAndArbitratesResources() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.chineseStudy, nowMs: 1_000)

        // Open 问生字 (utilityOverlay) on top of 小芽语文 without closing 小芽语文.
        let e2 = kernel.launch(appId: XiaoyaBuiltInAppID.hanziHelper, nowMs: 2_000)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.chineseStudy)
        XCTAssertEqual(kernel.activeUtilityAppId, XiaoyaBuiltInAppID.hanziHelper)
        XCTAssertTrue(e2.contains(.releaseResources(
            appId: XiaoyaBuiltInAppID.chineseStudy,
            resources: [.microphone, .audioPlayback]
        )))
        XCTAssertTrue(e2.contains(.activate(
            appId: XiaoyaBuiltInAppID.hanziHelper,
            route: nil,
            restoredFromBackground: false
        )))

        // Closing 问生字 leaves 小芽语文 untouched in foreground.
        let e3 = kernel.close(appId: XiaoyaBuiltInAppID.hanziHelper)
        XCTAssertTrue(e3.contains(.terminate(appId: XiaoyaBuiltInAppID.hanziHelper, reason: .userClosed)))
        XCTAssertNil(kernel.activeUtilityAppId)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.chineseStudy)
    }

    func testEnglishWordHelperStacksAbovePrimaryAndReplacesHanziUtility() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.englishStudy, nowMs: 1_000)

        let eWord = kernel.launch(appId: XiaoyaBuiltInAppID.englishWordHelper, nowMs: 2_000)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.englishStudy)
        XCTAssertEqual(kernel.activeUtilityAppId, XiaoyaBuiltInAppID.englishWordHelper)
        XCTAssertTrue(eWord.contains(.releaseResources(
            appId: XiaoyaBuiltInAppID.englishStudy,
            resources: [.audioPlayback]
        )))
        XCTAssertTrue(eWord.contains(.activate(
            appId: XiaoyaBuiltInAppID.englishWordHelper,
            route: nil,
            restoredFromBackground: false
        )))

        // Opening 问生字 cleanly replaces 查单词 while keeping 小芽英语 active.
        let eHanzi = kernel.launch(appId: XiaoyaBuiltInAppID.hanziHelper, nowMs: 3_000)
        XCTAssertTrue(eHanzi.contains(.terminate(appId: XiaoyaBuiltInAppID.englishWordHelper, reason: .switchedAwayPolicy)))
        XCTAssertEqual(kernel.activeUtilityAppId, XiaoyaBuiltInAppID.hanziHelper)
        XCTAssertEqual(kernel.activePrimaryAppId, XiaoyaBuiltInAppID.englishStudy)
    }

    func testMinimizeAndIdleTTLSweep() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.chineseStudy, nowMs: 10_000)

        let eMin = kernel.minimize(appId: XiaoyaBuiltInAppID.chineseStudy, nowMs: 20_000)
        XCTAssertNil(kernel.activePrimaryAppId)
        XCTAssertFalse(kernel.desktopCoordination.hasForegroundPrimaryWindow)
        XCTAssertTrue(kernel.desktopCoordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.chineseStudy))
        XCTAssertTrue(eMin.contains(.scheduleTTLCheck(deadlineMs: 320_000)))

        // Before TTL deadline: stays backgrounded.
        let earlySweep = kernel.sweepExpiredBackgroundSessions(nowMs: 319_999)
        XCTAssertEqual(earlySweep, [.scheduleTTLCheck(deadlineMs: 320_000)])
        XCTAssertNotNil(kernel.sessions[XiaoyaBuiltInAppID.chineseStudy])

        // At TTL deadline: automatically terminated.
        let expiredSweep = kernel.sweepExpiredBackgroundSessions(nowMs: 320_000)
        XCTAssertTrue(expiredSweep.contains(.terminate(appId: XiaoyaBuiltInAppID.chineseStudy, reason: .idleTTLExpired)))
        XCTAssertTrue(expiredSweep.contains(.cancelTTLCheck))
        XCTAssertNil(kernel.sessions[XiaoyaBuiltInAppID.chineseStudy])
    }

    func testStreamingExemptionProtectsBackgroundCastUntilIdle() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.castReceiver, nowMs: 1_000)
        _ = kernel.minimize(appId: XiaoyaBuiltInAppID.castReceiver, nowMs: 2_000)

        // Mark actively streaming -> exempt from TTL and memory pressure.
        let eStream = kernel.setStreamingActive(appId: XiaoyaBuiltInAppID.castReceiver, isStreaming: true, nowMs: 3_000)
        XCTAssertEqual(eStream, [.cancelTTLCheck])
        XCTAssertTrue(kernel.desktopCoordination.streamingBackgroundAppIds.contains(XiaoyaBuiltInAppID.castReceiver))

        _ = kernel.handleSystemEvent(.memoryPressure, nowMs: 100_000)
        XCTAssertNotNil(kernel.sessions[XiaoyaBuiltInAppID.castReceiver])

        // Streaming ends -> idle TTL (120s) begins.
        let eStop = kernel.setStreamingActive(appId: XiaoyaBuiltInAppID.castReceiver, isStreaming: false, nowMs: 200_000)
        XCTAssertEqual(eStop, [.scheduleTTLCheck(deadlineMs: 320_000)])

        let eEvict = kernel.sweepExpiredBackgroundSessions(nowMs: 320_000)
        XCTAssertTrue(eEvict.contains(.terminate(appId: XiaoyaBuiltInAppID.castReceiver, reason: .idleTTLExpired)))
        XCTAssertNil(kernel.sessions[XiaoyaBuiltInAppID.castReceiver])
    }

    func testForegroundStreamingRemainsExemptImmediatelyUponMinimize() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.castReceiver, nowMs: 1_000)
        // Stream starts BEFORE minimizing (typical AirPlay/Android live cast flow).
        _ = kernel.setStreamingActive(appId: XiaoyaBuiltInAppID.castReceiver, isStreaming: true, nowMs: 2_000)

        let eMin = kernel.minimize(appId: XiaoyaBuiltInAppID.castReceiver, nowMs: 3_000)
        XCTAssertTrue(eMin.contains(.cancelTTLCheck))
        XCTAssertTrue(kernel.desktopCoordination.streamingBackgroundAppIds.contains(XiaoyaBuiltInAppID.castReceiver))

        // Sweeping far in the future must NOT evict while streaming is active.
        _ = kernel.sweepExpiredBackgroundSessions(nowMs: 999_000)
        XCTAssertNotNil(kernel.sessions[XiaoyaBuiltInAppID.castReceiver])

        // Once streaming stops in background, 120s TTL begins and evicts cleanly.
        let eStop = kernel.setStreamingActive(appId: XiaoyaBuiltInAppID.castReceiver, isStreaming: false, nowMs: 1_000_000)
        XCTAssertEqual(eStop, [.scheduleTTLCheck(deadlineMs: 1_120_000)])
        let eEvict = kernel.sweepExpiredBackgroundSessions(nowMs: 1_120_000)
        XCTAssertTrue(eEvict.contains(.terminate(appId: XiaoyaBuiltInAppID.castReceiver, reason: .idleTTLExpired)))
    }

    func testSystemEventsReleaseHardwareAndEvictSessions() {
        var kernel = XiaoyaWindowKernel()
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.chineseStudy, nowMs: 1_000)
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.learningResources, nowMs: 2_000)
        _ = kernel.launch(appId: XiaoyaBuiltInAppID.hanziHelper, nowMs: 3_000)

        // Screen lock closes utility, backgrounds active primary, and releases all claims.
        let lockEffects = kernel.handleSystemEvent(.screenLocked, nowMs: 4_000)
        XCTAssertNil(kernel.activePrimaryAppId)
        XCTAssertNil(kernel.activeUtilityAppId)
        XCTAssertTrue(lockEffects.contains(.terminate(appId: XiaoyaBuiltInAppID.hanziHelper, reason: .systemEvent)))
        XCTAssertTrue(lockEffects.contains(.enterBackground(appId: XiaoyaBuiltInAppID.learningResources, reason: .systemSuspended)))

        // Exit learning mode terminates everything.
        let exitEffects = kernel.handleSystemEvent(.learningModeExited, nowMs: 5_000)
        XCTAssertTrue(exitEffects.contains(.terminate(appId: XiaoyaBuiltInAppID.chineseStudy, reason: .systemEvent)))
        XCTAssertTrue(exitEffects.contains(.terminate(appId: XiaoyaBuiltInAppID.learningResources, reason: .systemEvent)))
        XCTAssertTrue(kernel.sessions.isEmpty)
    }

    func testGeometryEngineSafeStageDragAndResizeClamping() {
        let stage = XiaoyaWindowGeometryEngine.safeStageBounds(
            containerSize: XiaoyaWindowSize(width: 1440, height: 900)
        )
        XCTAssertEqual(stage, XiaoyaWindowRect(x: 16, y: 58, width: 1408, height: 754))

        let spec = XiaoyaWindowGeometrySpec(
            defaultWidth: 1120,
            defaultHeight: 680,
            minWidth: 680,
            minHeight: 460
        )
        let centered = XiaoyaWindowGeometryEngine.defaultCenteredRect(spec: spec, stageBounds: stage)
        XCTAssertEqual(centered.width, 1120)
        XCTAssertEqual(centered.height, 680)
        XCTAssertGreaterThanOrEqual(centered.x, stage.x)
        XCTAssertGreaterThanOrEqual(centered.y, stage.y)

        // Drag way outside top-left -> clamped safely inside stage.
        let dragged = XiaoyaWindowGeometryEngine.applyDrag(
            originRect: centered,
            deltaX: -999,
            deltaY: -999,
            spec: spec,
            stageBounds: stage
        )
        XCTAssertEqual(dragged.x, stage.x + XiaoyaWindowGeometryEngine.defaultMarginInsideStage)
        XCTAssertEqual(dragged.y, stage.y + XiaoyaWindowGeometryEngine.defaultMarginInsideStage)

        // Resize smaller than minSize -> clamped to minSize.
        let shrunk = XiaoyaWindowGeometryEngine.applyResize(
            originRect: dragged,
            deltaWidth: -900,
            deltaHeight: -900,
            spec: spec,
            stageBounds: stage
        )
        XCTAssertEqual(shrunk.width, 680)
        XCTAssertEqual(shrunk.height, 460)

        // Resize beyond bottom-right -> clamped within stage bounds.
        let expanded = XiaoyaWindowGeometryEngine.applyResize(
            originRect: dragged,
            deltaWidth: 2000,
            deltaHeight: 2000,
            spec: spec,
            stageBounds: stage
        )
        XCTAssertLessThanOrEqual(expanded.maxX, stage.maxX - XiaoyaWindowGeometryEngine.defaultMarginInsideStage)
        XCTAssertLessThanOrEqual(expanded.maxY, stage.maxY - XiaoyaWindowGeometryEngine.defaultMarginInsideStage)
    }

    func testWebAppDescriptorMapping() {
        let manifest = LearningAppManifest(
            id: "demo-reader",
            name: "示范阅读器",
            version: "1.0.0",
            type: .web,
            category: .textbook,
            icon: "icon.png",
            entry: .bundled(path: "index.html"),
            capabilities: [.mediaCameraCapture, .mediaAudioOutput],
            offline: .bundled,
            window: AppWindowSpec(defaultSize: .compact, minWidth: 560, minHeight: 440, resizable: false)
        )
        let desc = XiaoyaBuiltInAppCatalog.makeWebAppDescriptor(from: manifest)
        XCTAssertEqual(desc.id, "web.demo-reader")
        XCTAssertEqual(desc.runtimeKind, .webInStage)
        XCTAssertEqual(desc.entrySurface, .dockDynamic)
        XCTAssertTrue(desc.resourceClaims.contains(.camera))
        XCTAssertTrue(desc.resourceClaims.contains(.audioPlayback))
        XCTAssertFalse(desc.geometry.allowsResize)
        XCTAssertEqual(desc.geometry.minWidth, 560)
    }
}
