import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ExamCropKit

@Test func deskCameraCalibrationNormalizesClampsAndPersistsPerDevice() throws {
    let suiteName = "cn.pang.xiaoya.exam-studio.test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    var cal = ExamDeskCameraCalibration(
        rotationDegrees: 88,
        isMirrored: true,
        roiRect: CGRect(x: -0.2, y: 0.1, width: 0.05, height: 1.5)
    )
    #expect(cal.rotationDegrees == 90)
    #expect(cal.isMirrored == true)
    #expect(cal.roiRect.minX == 0)
    #expect(cal.roiRect.width >= 0.149)
    #expect(cal.roiRect.maxY <= 1.0001)
    #expect(cal.hasCustomROI == true)

    cal.rotateClockwise()
    #expect(cal.rotationDegrees == 180)
    cal.rotateClockwise()
    #expect(cal.rotationDegrees == 270)
    cal.rotateClockwise()
    #expect(cal.rotationDegrees == 0)
    cal.rotateCounterClockwise()
    #expect(cal.rotationDegrees == 270)

    cal.save(for: "usb-cam-A", defaults: defaults)
    let loadedA = ExamDeskCameraCalibration.load(for: "usb-cam-A", defaults: defaults)
    let loadedB = ExamDeskCameraCalibration.load(for: "usb-cam-B", defaults: defaults)
    #expect(loadedA == cal)
    #expect(loadedB == .default)
}

@Test func deskCameraImageTransformRotatesCropsROIAndEstimatesSharpness() throws {
    let cs = CGColorSpaceCreateDeviceRGB()

    // 1. Sharp high-contrast synthetic exam grid (400 x 200)
    let sharpCtx = try #require(CGContext(
        data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    sharpCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    sharpCtx.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
    sharpCtx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
    for row in stride(from: 10, to: 190, by: 14) {
        for col in stride(from: 10, to: 390, by: 18) {
            sharpCtx.fill(CGRect(x: col, y: row, width: 8, height: 6))
        }
    }
    let sharpImage = try #require(sharpCtx.makeImage())

    // 2. Flat blurry low-contrast image (400 x 200)
    let blurCtx = try #require(CGContext(
        data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    blurCtx.setFillColor(CGColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1))
    blurCtx.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
    let blurryImage = try #require(blurCtx.makeImage())

    let sharpScore = ExamDeskCameraAnalysis.computeSharpnessScore(for: sharpImage)
    let blurScore = ExamDeskCameraAnalysis.computeSharpnessScore(for: blurryImage)
    #expect(sharpScore > blurScore + 150)
    #expect(ExamDeskCameraAnalysis.classifySharpness(score: sharpScore) == .sharp)
    #expect(ExamDeskCameraAnalysis.classifySharpness(score: blurScore) == .unknown || ExamDeskCameraAnalysis.classifySharpness(score: blurScore) == .blurry)

    // 3. 90-degree rotation swaps dimensions
    let rotCal = ExamDeskCameraCalibration(rotationDegrees: 90, isMirrored: false)
    let rotated = try #require(ExamDeskCameraAnalysis.transform(cgImage: sharpImage, calibration: rotCal, applyROI: false))
    #expect(rotated.width == 200)
    #expect(rotated.height == 400)

    // 4. Half-size ROI crop produces exact 200 x 100 output
    let roiCal = ExamDeskCameraCalibration(
        rotationDegrees: 0,
        isMirrored: false,
        roiRect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
    )
    let cropped = try #require(ExamDeskCameraAnalysis.transform(cgImage: sharpImage, calibration: roiCal, applyROI: true))
    #expect(abs(cropped.width - 200) <= 2)
    #expect(abs(cropped.height - 100) <= 2)
}

@Test func deskCameraDuplicateGuardBlocksAccidentalDoublePressAndAllowsOverride() {
    var guardState = ExamCameraDuplicateGuard(maxHammingDistance: 6, cooldownSeconds: 15, overrideWindowSeconds: 4)
    let t0 = Date(timeIntervalSince1970: 1_000)
    let pageA: UInt64 = 0xAAAA_BBBB_CCCC_DDDD
    let pageAAlmostSame: UInt64 = pageA ^ 0b11 // Hamming distance = 2
    let pageB: UInt64 = ~pageA // Hamming distance = 64

    // First capture always proceeds
    #expect(guardState.evaluate(dHash: pageA, now: t0) == .proceed)

    // Accidental double press 1s later triggers duplicate warning
    let dup = guardState.evaluate(dHash: pageAAlmostSame, now: t0.addingTimeInterval(1.0))
    #expect(dup == .likelyDuplicate(hammingDistance: 2))

    // Explicit second press 1.5s later inside override window proceeds!
    #expect(guardState.evaluate(dHash: pageAAlmostSame, now: t0.addingTimeInterval(2.5)) == .proceed)

    // Flipping to a genuinely new page proceeds immediately without warning
    #expect(guardState.evaluate(dHash: pageB, now: t0.addingTimeInterval(3.5)) == .proceed)
}

@Test func studioBoundedSchedulerCapsConcurrencyAndDrainsInFIFOOrder() {
    var scheduler = ExamStudioBoundedScheduler(maxConcurrent: 2)
    let ids = (0..<5).map { _ in UUID() }
    for id in ids {
        scheduler.enqueue(id)
    }
    // Duplicate enqueue is ignored
    scheduler.enqueue(ids[0])

    let batch1 = scheduler.dequeueNextRunnable()
    #expect(batch1 == [ids[0], ids[1]])
    #expect(scheduler.runningIds.count == 2)
    #expect(scheduler.pendingIds == [ids[2], ids[3], ids[4]])

    // Calling dequeue while full launches nothing
    #expect(scheduler.dequeueNextRunnable().isEmpty)

    // Cancel ids[3] before it launches
    scheduler.cancel(ids[3])

    // Finish ids[0] -> launches ids[2]
    scheduler.markFinished(ids[0])
    #expect(scheduler.dequeueNextRunnable() == [ids[2]])

    // Finish ids[1] -> launches ids[4] (ids[3] was cancelled)
    scheduler.markFinished(ids[1])
    #expect(scheduler.dequeueNextRunnable() == [ids[4]])
    #expect(scheduler.pendingIds.isEmpty)
}

@Test @MainActor func usbAndroidDeskCameraFeedIntegratesCalibrationAndHighResCapture() async throws {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
        data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
    ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
    ctx.fill(CGRect(x: 40, y: 40, width: 240, height: 100))
    let rawImage = try #require(ctx.makeImage())

    let jpegData = NSMutableData()
    let dest = try #require(CGImageDestinationCreateWithData(jpegData as CFMutableData, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(dest, rawImage, nil)
    #expect(CGImageDestinationFinalize(dest))

    let engine = ExamDeskCameraEngine()
    let t0 = Date(timeIntervalSince1970: 2_000)
    engine.receiveUSBAndroidLiveFrame(rawImage, deviceName: "OPPO Find N5 (USB)", resolution: "3840x2160", now: t0)
    #expect(engine.isUsingUSBAndroidDesk == true)
    #expect(engine.isRunning == true)
    #expect(engine.selectedDeviceId == ExamDeskCameraEngine.usbAndroidDeviceId)
    #expect(engine.resolutionLabel == "3840x2160")
    // Allow brief background queue hop for preview transform
    try? await Task.sleep(nanoseconds: 120_000_000)
    #expect(engine.previewImage != nil)

    // Heartbeat stays healthy before timeout and while waiting for remote shutter
    #expect(engine.checkUSBHeartbeat(now: t0.addingTimeInterval(3.0), timeoutSeconds: 5.5) == false)
    engine.setWaitingForRemoteShutter(true)
    #expect(engine.checkUSBHeartbeat(now: t0.addingTimeInterval(10.0), timeoutSeconds: 5.5) == false)
    engine.setWaitingForRemoteShutter(false)

    // First full-res remote capture proceeds
    let first = engine.processUSBAndroidHighResCapture(jpegData: jpegData as Data, deviceName: "OPPO Find N5 (USB)")
    guard case .captured(let snap) = first else {
        Issue.record("Expected first USB high-res capture to succeed")
        return
    }
    #expect(snap.deviceName == "OPPO Find N5 (USB)")
    #expect(!snap.jpegData.isEmpty)

    // Immediate identical capture triggers duplicate guard warning
    let second = engine.processUSBAndroidHighResCapture(jpegData: jpegData as Data, deviceName: "OPPO Find N5 (USB)")
    guard case .duplicateWarning = second else {
        Issue.record("Expected immediate duplicate capture to trigger warning")
        return
    }

    // Stale USB heartbeat beyond timeout auto-disconnects gracefully
    #expect(engine.checkUSBHeartbeat(now: t0.addingTimeInterval(8.0), timeoutSeconds: 5.5) == true)
    #expect(engine.isUsingUSBAndroidDesk == false)
}

@Test func deskCameraViewportZoomStepsPanClampAndCoordinateRoundTrip() {
    #expect(ExamDeskCameraViewport.clampedScale(0.2) == 1.0)
    #expect(ExamDeskCameraViewport.clampedScale(9.5) == 4.0)
    #expect(ExamDeskCameraViewport.clampedScale(.nan) == 1.0)
    #expect(ExamDeskCameraViewport.zoomPercentageText(for: 1.5) == "150%")

    #expect(ExamDeskCameraViewport.stepZoomIn(from: 1.0) == 1.25)
    #expect(ExamDeskCameraViewport.stepZoomIn(from: 1.25) == 1.5)
    #expect(ExamDeskCameraViewport.stepZoomIn(from: 3.0) == 4.0)
    #expect(ExamDeskCameraViewport.stepZoomIn(from: 4.0) == 4.0)
    #expect(ExamDeskCameraViewport.stepZoomOut(from: 2.0) == 1.5)
    #expect(ExamDeskCameraViewport.stepZoomOut(from: 1.0) == 1.0)

    let container = CGSize(width: 800, height: 600)
    // Portrait page fitted into landscape container: 400 x 600 centered at x = 200
    let fitted = ExamDeskCameraViewport.fittedRect(imageSize: CGSize(width: 1000, height: 1500), in: container)
    #expect(abs(fitted.width - 400) < 0.01)
    #expect(abs(fitted.height - 600) < 0.01)

    // At 1.0x, pan is always zero
    #expect(ExamDeskCameraViewport.clampedOffset(CGSize(width: 120, height: -80), scale: 1.0, fitted: fitted, containerSize: container) == .zero)

    // At 1.5x: scaledW = 600 (< 800) so maxX = 0; scaledH = 900 (> 600) so maxY = 150
    let pan15 = ExamDeskCameraViewport.clampedOffset(CGSize(width: 200, height: -300), scale: 1.5, fitted: fitted, containerSize: container)
    #expect(abs(pan15.width) < 0.01)
    #expect(abs(pan15.height - (-150)) < 0.01)

    // At 3.0x: scaledW = 1200 (maxX = 200), scaledH = 1800 (maxY = 600)
    let pan30 = ExamDeskCameraViewport.clampedOffset(CGSize(width: 500, height: 900), scale: 3.0, fitted: fitted, containerSize: container)
    #expect(abs(pan30.width - 200) < 0.01)
    #expect(abs(pan30.height - 600) < 0.01)

    // Round-trip coordinate mapping at 3.5x with non-zero pan offset
    let targetNorm = CGPoint(x: 0.73, y: 0.28)
    let offset = CGSize(width: -140, height: 220)
    let screenPt = ExamDeskCameraViewport.screenPoint(forNormalized: targetNorm, fitted: fitted, scale: 3.5, offset: offset)
    let recovered = ExamDeskCameraViewport.normalizedPoint(from: screenPt, fitted: fitted, scale: 3.5, offset: offset)
    #expect(abs(recovered.x - targetNorm.x) < 0.0001)
    #expect(abs(recovered.y - targetNorm.y) < 0.0001)

    let normRect = CGRect(x: 0.2, y: 0.3, width: 0.25, height: 0.15)
    let screenRect = ExamDeskCameraViewport.screenRect(forNormalized: normRect, fitted: fitted, scale: 2.0, offset: CGSize(width: 40, height: -60))
    let tl = ExamDeskCameraViewport.normalizedPoint(from: CGPoint(x: screenRect.minX, y: screenRect.minY), fitted: fitted, scale: 2.0, offset: CGSize(width: 40, height: -60))
    let br = ExamDeskCameraViewport.normalizedPoint(from: CGPoint(x: screenRect.maxX, y: screenRect.maxY), fitted: fitted, scale: 2.0, offset: CGSize(width: 40, height: -60))
    #expect(abs(tl.x - normRect.minX) < 0.0001)
    #expect(abs(tl.y - normRect.minY) < 0.0001)
    #expect(abs(br.x - normRect.maxX) < 0.0001)
    #expect(abs(br.y - normRect.maxY) < 0.0001)
}

@Test func deskCameraCalibrationBackwardCompatibleDecodeAndExposureAdjust() throws {
    // 1. Legacy JSON without `exposureEV` decodes seamlessly with exposureEV == 0.0
    let legacyJSON = #"{"rotationDegrees":90,"isMirrored":true,"roiRect":[[0.1,0.1],[0.8,0.8]]}"#
    let decodedLegacy = try JSONDecoder().decode(ExamDeskCameraCalibration.self, from: Data(legacyJSON.utf8))
    #expect(decodedLegacy.rotationDegrees == 90)
    #expect(decodedLegacy.isMirrored == true)
    #expect(decodedLegacy.exposureEV == 0.0)
    #expect(decodedLegacy.hasCustomExposure == false)

    // 2. Clamping and persistence
    let suiteName = "cn.pang.xiaoya.exam-studio.exposure-test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    #expect(ExamDeskCameraCalibration.clampedExposureEV(-9.0) == ExamDeskCameraCalibration.minExposureEV)
    #expect(ExamDeskCameraCalibration.clampedExposureEV(9.0) == ExamDeskCameraCalibration.maxExposureEV)
    #expect(ExamDeskCameraCalibration.clampedExposureEV(.nan) == 0.0)

    let saved = ExamDeskCameraCalibration(rotationDegrees: 180, isMirrored: false, exposureEV: 0.6)
    saved.save(for: "cam-ev", defaults: defaults)
    let loaded = ExamDeskCameraCalibration.load(for: "cam-ev", defaults: defaults)
    #expect(loaded == saved)
    #expect(loaded.hasCustomExposure == true)

    // 3. GPU CIExposureAdjust visibly brightens (+0.8 EV) and darkens (-0.8 EV) a mid-gray frame
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
        data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    let midGray = try #require(ctx.makeImage())

    func averageLuma(_ img: CGImage) -> Double {
        var pixel = [UInt8](repeating: 0, count: 4)
        let g = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        g?.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Double(pixel[0])
    }

    let neutral = try #require(ExamDeskCameraAnalysis.transform(cgImage: midGray, calibration: ExamDeskCameraCalibration(exposureEV: 0.0), applyROI: false))
    let brighter = try #require(ExamDeskCameraAnalysis.transform(cgImage: midGray, calibration: ExamDeskCameraCalibration(exposureEV: 0.8), applyROI: false))
    let darker = try #require(ExamDeskCameraAnalysis.transform(cgImage: midGray, calibration: ExamDeskCameraCalibration(exposureEV: -0.8), applyROI: false))
    #expect(averageLuma(brighter) > averageLuma(neutral) + 20)
    #expect(averageLuma(darker) < averageLuma(neutral) - 20)
}

@Test @MainActor func deskCameraFreezeHoldsFrameWhileKeepingUSBAliveAndTransformsOnRotate() async throws {
    let cs = CGColorSpaceCreateDeviceRGB()

    func makeSolid(width: Int, height: Int, gray: CGFloat) throws -> CGImage {
        let ctx = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(ctx.makeImage())
    }

    let frameA = try makeSolid(width: 320, height: 180, gray: 0.25)
    let frameB = try makeSolid(width: 400, height: 260, gray: 0.85)

    let engine = ExamDeskCameraEngine()
    let t0 = Date(timeIntervalSince1970: 5_000)
    engine.receiveUSBAndroidLiveFrame(frameA, deviceName: "Test USB Phone", resolution: "1920x1080", now: t0)
    try? await Task.sleep(nanoseconds: 120_000_000)

    // Ensure clean 0-degree baseline calibration for deterministic dimension assertions
    while engine.calibration.rotationDegrees != 0 {
        engine.rotateClockwise()
    }
    #expect(engine.previewImage?.width == 320)
    #expect(engine.previewImage?.height == 180)

    // Freeze on Frame A
    engine.setFrozen(true)
    #expect(engine.isFrozen == true)

    // Incoming Frame B keeps USB heartbeat alive, but must NOT overwrite the frozen preview
    engine.receiveUSBAndroidLiveFrame(frameB, deviceName: "Test USB Phone", resolution: "1920x1080", now: t0.addingTimeInterval(4.0))
    try? await Task.sleep(nanoseconds: 120_000_000)
    #expect(engine.checkUSBHeartbeat(now: t0.addingTimeInterval(7.0), timeoutSeconds: 5.5) == false)
    #expect(engine.previewImage?.width == 320)
    #expect(engine.previewImage?.height == 180)

    // Rotating while frozen re-transforms the frozen frame immediately
    engine.rotateClockwise()
    #expect(engine.previewImage?.width == 180)
    #expect(engine.previewImage?.height == 320)

    // Capturing while frozen captures the frozen frame cleanly
    if case .captured(let snap) = engine.captureSnapshot(force: true) {
        #expect(snap.image.width == 180)
        #expect(snap.image.height == 320)
    } else {
        Issue.record("Expected frozen snapshot capture to succeed")
    }

    // Restore rotation to 0 and unfreeze -> switches back to latest live Frame B
    while engine.calibration.rotationDegrees != 0 {
        engine.rotateClockwise()
    }
    engine.setFrozen(false)
    #expect(engine.isFrozen == false)
    #expect(engine.previewImage?.width == 400)
    #expect(engine.previewImage?.height == 260)

    engine.disconnectUSBAndroidDesk()
}

@Test func castServerRemoteControlPayloadSerializesTorchZoomAndRefocus() throws {
    let server = ExamCastLANServer()
    let initial = try #require(
        JSONSerialization.jsonObject(with: Data(server.commandPayloadJSON().utf8)) as? [String: Any]
    )
    #expect((initial["ok"] as? Bool) == true)
    #expect((initial["seq"] as? Int) == 0)
    #expect((initial["controlSeq"] as? Int) == 0)
    #expect((initial["refocusSeq"] as? Int) == 0)
    #expect(initial["torch"] == nil)
    #expect(initial["zoom"] == nil)

    #expect(server.setRemoteTorch(true) == 1)
    #expect(server.setRemoteZoom(2.5) == 2)
    #expect(server.triggerRemoteRefocus() == 1)

    let updated = try #require(
        JSONSerialization.jsonObject(with: Data(server.commandPayloadJSON().utf8)) as? [String: Any]
    )
    // triggerRemoteRefocus bumps refocusSeq independently without bumping controlSeq
    #expect((updated["controlSeq"] as? Int) == 2)
    #expect((updated["refocusSeq"] as? Int) == 1)
    #expect((updated["torch"] as? Bool) == true)
    #expect((updated["zoom"] as? Double) == 2.5)

    // Out-of-range zoom is safely clamped to 4.0
    _ = server.setRemoteZoom(12.0)
    let clamped = try #require(
        JSONSerialization.jsonObject(with: Data(server.commandPayloadJSON().utf8)) as? [String: Any]
    )
    #expect((clamped["zoom"] as? Double) == 4.0)

    // Reset clears torch and zoom overrides
    server.resetRemoteControls()
    let cleared = try #require(
        JSONSerialization.jsonObject(with: Data(server.commandPayloadJSON().utf8)) as? [String: Any]
    )
    #expect(cleared["torch"] == nil)
    #expect(cleared["zoom"] == nil)
}

@Test func inverseCalibratedPointMatchesAllEightCoreImageOrientations() throws {
    // Draw a 4-quadrant asymmetric color marker image (80x60) so every orientation maps each quadrant uniquely:
    // Top-Left = Red, Top-Right = Green, Bottom-Left = Blue, Bottom-Right = Yellow
    let w = 80, h = 60
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    // CoreGraphics origin is bottom-left!
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)) // Bottom-Left = Blue
    ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h / 2))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 0, alpha: 1)) // Bottom-Right = Yellow
    ctx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h / 2))
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)) // Top-Left = Red
    ctx.fill(CGRect(x: 0, y: h / 2, width: w / 2, height: h / 2))
    ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1)) // Top-Right = Green
    ctx.fill(CGRect(x: w / 2, y: h / 2, width: w / 2, height: h / 2))
    let raw = try #require(ctx.makeImage())

    func sampleRGB(image: CGImage, topLeftNorm pt: CGPoint) throws -> (Int, Int, Int) {
        let px = max(0, min(image.width - 1, Int((pt.x * CGFloat(image.width)).rounded(.down))))
        let py = max(0, min(image.height - 1, Int((pt.y * CGFloat(image.height)).rounded(.down))))
        var buf = [UInt8](repeating: 0, count: 4)
        let g = try #require(CGContext(
            data: &buf, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Draw full image offset so (px, py) in top-left coords lands at (0, 0) in 1x1 context
        let cgY = image.height - 1 - py
        g.draw(image, in: CGRect(x: -px, y: -cgY, width: image.width, height: image.height))
        return (Int(buf[0]), Int(buf[1]), Int(buf[2]))
    }

    let testDisplayPoints = [
        CGPoint(x: 0.25, y: 0.25),
        CGPoint(x: 0.75, y: 0.25),
        CGPoint(x: 0.25, y: 0.75),
        CGPoint(x: 0.75, y: 0.75),
    ]

    for deg in [0, 90, 180, 270] {
        for mirrored in [false, true] {
            let cal = ExamDeskCameraCalibration(rotationDegrees: deg, isMirrored: mirrored)
            let transformed = try #require(ExamDeskCameraAnalysis.transform(cgImage: raw, calibration: cal, applyROI: false))
            for dp in testDisplayPoints {
                let rawPt = ExamDeskCameraEngine.inverseCalibratedPoint(dp, calibration: cal)
                let displayedColor = try sampleRGB(image: transformed, topLeftNorm: dp)
                let rawColor = try sampleRGB(image: raw, topLeftNorm: rawPt)
                #expect(abs(displayedColor.0 - rawColor.0) <= 5)
                #expect(abs(displayedColor.1 - rawColor.1) <= 5)
                #expect(abs(displayedColor.2 - rawColor.2) <= 5)
            }
        }
    }
}

@Test @MainActor
func deskCameraStopRejectsInFlightAndLateUSBFrames() async throws {
    let context = try #require(CGContext(
        data: nil, width: 48, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    let frame = try #require(context.makeImage())
    let camera = ExamDeskCameraEngine()
    camera.receiveUSBAndroidLiveFrame(frame, deviceName: "Mock USB", resolution: "48x32")
    #expect(camera.isRunning)
    camera.stop()
    camera.receiveUSBAndroidLiveFrame(frame, deviceName: "Late USB", resolution: "48x32")
    try await Task.sleep(for: .milliseconds(150))
    #expect(!camera.isRunning)
    #expect(!camera.isUsingUSBAndroidDesk)
    #expect(camera.previewImage == nil)
    #expect(camera.statusMessage == "摄像头已暂停")
    if case .unavailable = camera.captureSnapshot() {
        // No old frame can be captured after pause.
    } else {
        Issue.record("A paused camera must reject stale captures")
    }
}
