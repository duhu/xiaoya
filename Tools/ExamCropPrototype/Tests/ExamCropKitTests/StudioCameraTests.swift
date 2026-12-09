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
