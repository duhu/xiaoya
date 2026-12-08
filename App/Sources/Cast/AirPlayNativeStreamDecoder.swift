import AVFoundation
import AppKit
import AudioToolbox
import CoreImage
import CoreMedia
import Foundation
import SwiftUI
import VideoToolbox
import os

// MARK: - XiaoyaAirPlayHelper Binary IPC Protocol

enum XiaoyaAirPlayPacketType: UInt8 {
    case eventJSON   = 1
    case videoFrame  = 2
    case audioPacket = 3
    case volume      = 4
    case videoFlush  = 5
    case audioFlush  = 6
    case videoReset  = 7
}

struct XiaoyaAirPlayPacketHeader {
    static let magic: UInt32 = 0x5041_5958 // 'X','Y','A','P' little-endian
    static let byteSize = 24
    static let maxPayloadLength: UInt32 = 16 * 1024 * 1024

    let type: XiaoyaAirPlayPacketType
    let codec: UInt8
    let flags: UInt16
    let ptsMicros: UInt64
    let meta1: UInt32
    let payloadLength: UInt32

    init?(bytes: UnsafeRawBufferPointer) {
        guard bytes.count >= Self.byteSize else { return nil }
        let magic = Self.readUInt32LE(bytes, offset: 0)
        guard magic == Self.magic else { return nil }
        guard let type = XiaoyaAirPlayPacketType(rawValue: bytes[4]) else { return nil }
        let payloadLen = Self.readUInt32LE(bytes, offset: 20)
        guard payloadLen <= Self.maxPayloadLength else { return nil }

        self.type = type
        self.codec = bytes[5]
        self.flags = Self.readUInt16LE(bytes, offset: 6)
        self.ptsMicros = Self.readUInt64LE(bytes, offset: 8)
        self.meta1 = Self.readUInt32LE(bytes, offset: 16)
        self.payloadLength = payloadLen
    }

    private static func readUInt16LE(_ buf: UnsafeRawBufferPointer, offset: Int) -> UInt16 {
        UInt16(buf[offset]) | (UInt16(buf[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ buf: UnsafeRawBufferPointer, offset: Int) -> UInt32 {
        UInt32(buf[offset])
            | (UInt32(buf[offset + 1]) << 8)
            | (UInt32(buf[offset + 2]) << 16)
            | (UInt32(buf[offset + 3]) << 24)
    }

    private static func readUInt64LE(_ buf: UnsafeRawBufferPointer, offset: Int) -> UInt64 {
        UInt64(readUInt32LE(buf, offset: offset))
            | (UInt64(readUInt32LE(buf, offset: offset + 4)) << 32)
    }
}

// MARK: - Native VideoToolbox Decoder & Display Surface Controller

/// 将 `XiaoyaAirPlayHelper` 推送的 Annex-B H.264 / H.265 裸流通过 macOS 原生 VideoToolbox（NV12 `420v`）硬解，
/// 直接喂入 `AVSampleBufferDisplayLayer` 零拷贝渲染，并保留最新帧 `CVPixelBuffer` 以支持一键旋正截屏与试卷切图。
final class AirPlayNativeVideoController: @unchecked Sendable {
    private let decodeQueue = DispatchQueue(label: "cn.pang.xiaoya.airplay.video", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let stateLock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?
    private weak var displayRenderer: AVSampleBufferVideoRenderer?

    // Accessed strictly on MainActor
    @MainActor private weak var displayLayer: AVSampleBufferDisplayLayer?

    // Accessed strictly on `decodeQueue`
    private var activeCodec: UInt8 = 0
    private var h264SPS: Data?
    private var h264PPS: Data?
    private var hevcVPS: Data?
    private var hevcSPS: Data?
    private var hevcPPS: Data?
    private var formatDescription: CMVideoFormatDescription?
    private var decompressionSession: VTDecompressionSession?

    // Cached uncompressed format description (rebuilt only when dimensions change)
    private var cachedOutputFormatDesc: CMVideoFormatDescription?
    private var cachedOutputWidth: Int = 0
    private var cachedOutputHeight: Int = 0

    // Throttled telemetry (computed on decodeQueue so MainActor wakes at most 1 Hz)
    private var hasReportedFirstFrame = false
    private var frameCounter = 0
    private var lastFpsTimestamp: CFAbsoluteTime = 0

    /// Called at most ~1 Hz (plus immediately on first frame / dimension change) with (width, height, fps).
    var onTelemetryUpdate: ((Int, Int, Int) -> Void)?

    init() {}

    deinit {
        if let session = decompressionSession {
            VTDecompressionSessionInvalidate(session)
        }
    }

    @MainActor
    func attachDisplayLayer(_ layer: AVSampleBufferDisplayLayer, aspectMode: CastAspectMode) {
        displayLayer = layer
        layer.videoGravity = (aspectMode == .fit) ? .resizeAspect : .resizeAspectFill
        layer.backgroundColor = NSColor.black.cgColor

        let renderer = layer.sampleBufferRenderer
        stateLock.lock()
        displayRenderer = renderer
        let hasLatest = (latestPixelBuffer != nil)
        stateLock.unlock()

        if hasLatest {
            decodeQueue.async { [weak self] in
                guard let self,
                      let latest = self.currentLatestPixelBuffer(),
                      let currentRenderer = self.currentDisplayRenderer()
                else { return }
                self.enqueuePixelBufferOnQueue(latest, to: currentRenderer)
            }
        }
    }

    @MainActor
    func updateAspectMode(_ mode: CastAspectMode) {
        displayLayer?.videoGravity = (mode == .fit) ? .resizeAspect : .resizeAspectFill
    }

    func enqueueAnnexBFrame(_ data: Data, codec: UInt8) {
        decodeQueue.async { [weak self] in
            self?.decodeAnnexBOnQueue(data, codec: codec)
        }
    }

    func flush(clearLatestFrame: Bool) {
        if clearLatestFrame {
            stateLock.lock()
            latestPixelBuffer = nil
            stateLock.unlock()
        }
        decodeQueue.async { [weak self] in
            guard let self else { return }
            if let session = self.decompressionSession {
                VTDecompressionSessionWaitForAsynchronousFrames(session)
            }
            if clearLatestFrame {
                self.teardownDecoderOnQueue(clearParameterSets: true)
                self.cachedOutputFormatDesc = nil
                self.cachedOutputWidth = 0
                self.cachedOutputHeight = 0
                self.hasReportedFirstFrame = false
                self.frameCounter = 0
                self.lastFpsTimestamp = 0
            }
            let renderer = self.currentDisplayRenderer()
            if let renderer {
                if clearLatestFrame {
                    renderer.flush(removingDisplayedImage: true, completionHandler: nil)
                } else {
                    renderer.flush()
                }
            }
        }
    }

    func captureSnapshotNSImage(rotationDegrees: Double = 0) -> NSImage? {
        guard let pixelBuffer = currentLatestPixelBuffer() else { return nil }
        var ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let normalizedRotation = (Int(round(rotationDegrees)) % 360 + 360) % 360
        switch normalizedRotation {
        case 90:
            ciImage = ciImage.oriented(.right)
        case 180:
            ciImage = ciImage.oriented(.down)
        case 270:
            ciImage = ciImage.oriented(.left)
        default:
            break
        }
        let extent = ciImage.extent.integral
        guard extent.width > 0, extent.height > 0,
              let cgImage = ciContext.createCGImage(ciImage, from: extent)
        else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: extent.width, height: extent.height))
    }

    private func currentLatestPixelBuffer() -> CVPixelBuffer? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return latestPixelBuffer
    }

    private func currentDisplayRenderer() -> AVSampleBufferVideoRenderer? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return displayRenderer
    }

    // MARK: - VideoToolbox Decode Pipeline (decodeQueue)

    private func decodeAnnexBOnQueue(_ data: Data, codec: UInt8) {
        if activeCodec != codec {
            teardownDecoderOnQueue(clearParameterSets: true)
            activeCodec = codec
        }

        let naluRanges = Self.splitAnnexBNALURanges(data)
        guard !naluRanges.isEmpty else { return }

        var vclRanges: [Range<Int>] = []
        vclRanges.reserveCapacity(naluRanges.count)
        var parameterSetsUpdated = false

        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            if codec == 2 { // H.265 / HEVC
                for range in naluRanges where !range.isEmpty {
                    let naluType = (base[range.lowerBound] >> 1) & 0x3F
                    switch naluType {
                    case 32: // VPS
                        let slice = Data(bytes: base.advanced(by: range.lowerBound), count: range.count)
                        if hevcVPS != slice { hevcVPS = slice; parameterSetsUpdated = true }
                    case 33: // SPS
                        let slice = Data(bytes: base.advanced(by: range.lowerBound), count: range.count)
                        if hevcSPS != slice { hevcSPS = slice; parameterSetsUpdated = true }
                    case 34: // PPS
                        let slice = Data(bytes: base.advanced(by: range.lowerBound), count: range.count)
                        if hevcPPS != slice { hevcPPS = slice; parameterSetsUpdated = true }
                    case 39, 40: // SEI
                        continue
                    default:
                        vclRanges.append(range)
                    }
                }
            } else { // H.264
                for range in naluRanges where !range.isEmpty {
                    let naluType = base[range.lowerBound] & 0x1F
                    switch naluType {
                    case 7: // SPS
                        let slice = Data(bytes: base.advanced(by: range.lowerBound), count: range.count)
                        if h264SPS != slice { h264SPS = slice; parameterSetsUpdated = true }
                    case 8: // PPS
                        let slice = Data(bytes: base.advanced(by: range.lowerBound), count: range.count)
                        if h264PPS != slice { h264PPS = slice; parameterSetsUpdated = true }
                    case 6, 9: // SEI / AUD
                        continue
                    default:
                        vclRanges.append(range)
                    }
                }
            }
        }

        if parameterSetsUpdated || formatDescription == nil || decompressionSession == nil {
            if codec == 2 {
                rebuildHEVCDecoderIfReady()
            } else {
                rebuildH264DecoderIfReady()
            }
        }

        guard !vclRanges.isEmpty,
              let formatDescription,
              let decompressionSession
        else { return }

        // Compute total AVCC/HVCC size and write directly into CMBlockBuffer (single copy)
        var totalBytes = 0
        for range in vclRanges {
            totalBytes += 4 + range.count
        }

        var blockBuffer: CMBlockBuffer?
        let createBlockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: totalBytes,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: totalBytes,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        )
        guard createBlockStatus == kCMBlockBufferNoErr, let blockBuffer else { return }

        var dataPtr: UnsafeMutablePointer<CChar>?
        var lengthAtOffset = 0
        let ptrStatus = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: &lengthAtOffset,
            totalLengthOut: nil,
            dataPointerOut: &dataPtr
        )
        guard ptrStatus == kCMBlockBufferNoErr, let dstBase = dataPtr, lengthAtOffset >= totalBytes else { return }

        data.withUnsafeBytes { raw in
            guard let srcBase = raw.baseAddress else { return }
            var writeOffset = 0
            for range in vclRanges {
                var lengthBE = UInt32(range.count).bigEndian
                memcpy(dstBase.advanced(by: writeOffset), &lengthBE, 4)
                writeOffset += 4
                memcpy(dstBase.advanced(by: writeOffset), srcBase.advanced(by: range.lowerBound), range.count)
                writeOffset += range.count
            }
        }

        var sampleBuffer: CMSampleBuffer?
        var sampleSize = totalBytes
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 0,
            sampleTimingArray: nil,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else { return }

        var infoFlags = VTDecodeInfoFlags()
        let decodeStatus = VTDecompressionSessionDecodeFrame(
            decompressionSession,
            sampleBuffer: sampleBuffer,
            flags: [],
            infoFlagsOut: &infoFlags
        ) { [weak self] status, _, imageBuffer, _, _ in
            guard let self, status == noErr, let pixelBuffer = imageBuffer else { return }
            self.handleDecodedPixelBufferOnQueue(pixelBuffer)
        }

        if decodeStatus == kVTInvalidSessionErr || decodeStatus == kVTVideoDecoderMalfunctionErr {
            // Keep SPS/PPS/VPS cached so the session rebuilds immediately on the next frame
            teardownDecoderOnQueue(clearParameterSets: false)
        }
    }

    private func handleDecodedPixelBufferOnQueue(_ pixelBuffer: CVPixelBuffer) {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        stateLock.lock()
        latestPixelBuffer = pixelBuffer
        let renderer = displayRenderer
        stateLock.unlock()

        if let renderer {
            enqueuePixelBufferOnQueue(pixelBuffer, to: renderer)
        }

        // Throttled telemetry (~1 Hz, plus immediate on first frame or dimension change)
        let now = CFAbsoluteTimeGetCurrent()
        let dimensionsChanged = (width != cachedOutputWidth || height != cachedOutputHeight)
        if !hasReportedFirstFrame {
            hasReportedFirstFrame = true
            frameCounter = 1
            lastFpsTimestamp = now
            onTelemetryUpdate?(width, height, 60)
        } else {
            frameCounter += 1
            let elapsed = now - lastFpsTimestamp
            if elapsed >= 1.0 || dimensionsChanged {
                let fps = elapsed >= 0.25 ? max(1, Int(round(Double(frameCounter) / elapsed))) : 60
                if elapsed >= 1.0 {
                    frameCounter = 0
                    lastFpsTimestamp = now
                }
                onTelemetryUpdate?(width, height, fps)
            }
        }
    }

    private func enqueuePixelBufferOnQueue(_ pixelBuffer: CVPixelBuffer, to renderer: AVSampleBufferVideoRenderer) {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        let formatDesc: CMVideoFormatDescription
        if let cached = cachedOutputFormatDesc, cachedOutputWidth == width, cachedOutputHeight == height {
            formatDesc = cached
        } else {
            var newDesc: CMVideoFormatDescription?
            let fmtStatus = CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescriptionOut: &newDesc
            )
            guard fmtStatus == noErr, let newDesc else { return }
            cachedOutputFormatDesc = newDesc
            cachedOutputWidth = width
            cachedOutputHeight = height
            formatDesc = newDesc
        }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: .zero,
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        let sbStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let sampleBuffer else { return }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }

        if renderer.status == .failed {
            renderer.flush()
        }
        if !renderer.isReadyForMoreMediaData {
            renderer.flush()
        }
        renderer.enqueue(sampleBuffer)
    }

    private func rebuildH264DecoderIfReady() {
        guard let sps = h264SPS, let pps = h264PPS else { return }
        var newDesc: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsBuf in
            pps.withUnsafeBytes { ppsBuf in
                guard let spsPtr = spsBuf.bindMemory(to: UInt8.self).baseAddress,
                      let ppsPtr = ppsBuf.bindMemory(to: UInt8.self).baseAddress
                else { return -1 }
                let pointers: [UnsafePointer<UInt8>] = [spsPtr, ppsPtr]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: pointers,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &newDesc
                )
            }
        }
        guard status == noErr, let newDesc else { return }
        installFormatDescription(newDesc)
    }

    private func rebuildHEVCDecoderIfReady() {
        guard let vps = hevcVPS, let sps = hevcSPS, let pps = hevcPPS else { return }
        var newDesc: CMVideoFormatDescription?
        let status: OSStatus = vps.withUnsafeBytes { vpsBuf in
            sps.withUnsafeBytes { spsBuf in
                pps.withUnsafeBytes { ppsBuf in
                    guard let vpsPtr = vpsBuf.bindMemory(to: UInt8.self).baseAddress,
                          let spsPtr = spsBuf.bindMemory(to: UInt8.self).baseAddress,
                          let ppsPtr = ppsBuf.bindMemory(to: UInt8.self).baseAddress
                    else { return -1 }
                    let pointers: [UnsafePointer<UInt8>] = [vpsPtr, spsPtr, ppsPtr]
                    let sizes: [Int] = [vps.count, sps.count, pps.count]
                    return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                        allocator: kCFAllocatorDefault,
                        parameterSetCount: 3,
                        parameterSetPointers: pointers,
                        parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4,
                        extensions: nil,
                        formatDescriptionOut: &newDesc
                    )
                }
            }
        }
        guard status == noErr, let newDesc else { return }
        installFormatDescription(newDesc)
    }

    private func installFormatDescription(_ newDesc: CMVideoFormatDescription) {
        if let existing = formatDescription, CMFormatDescriptionEqual(existing, otherFormatDescription: newDesc), decompressionSession != nil {
            return
        }
        if let oldSession = decompressionSession {
            VTDecompressionSessionInvalidate(oldSession)
            decompressionSession = nil
        }
        formatDescription = newDesc

        // Native 420v (NV12) uses 62% less GPU memory bandwidth than 32BGRA and avoids YUV->RGB blit
        let destinationAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey: [:],
            kCVPixelBufferMetalCompatibilityKey: true
        ]
        var session: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: newDesc,
            decoderSpecification: nil,
            imageBufferAttributes: destinationAttrs as CFDictionary,
            outputCallback: nil,
            decompressionSessionOut: &session
        )
        if status == noErr, let session {
            VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            decompressionSession = session
        } else {
            NSLog("[XiaoyaCast][Video] VTDecompressionSessionCreate failed: %d", status)
        }
    }

    private func teardownDecoderOnQueue(clearParameterSets: Bool) {
        if let session = decompressionSession {
            VTDecompressionSessionInvalidate(session)
            decompressionSession = nil
        }
        formatDescription = nil
        if clearParameterSets {
            h264SPS = nil
            h264PPS = nil
            hevcVPS = nil
            hevcSPS = nil
            hevcPPS = nil
            activeCodec = 0
        }
    }

    static func splitAnnexBNALURanges(_ data: Data) -> [Range<Int>] {
        var result: [Range<Int>] = []
        result.reserveCapacity(4)
        data.withUnsafeBytes { raw in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            let count = raw.count
            var i = 0
            var currentStart: Int? = nil

            while i < count {
                var startCodeLen = 0
                if i + 3 < count, bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 0, bytes[i + 3] == 1 {
                    startCodeLen = 4
                } else if i + 2 < count, bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 {
                    startCodeLen = 3
                }

                if startCodeLen > 0 {
                    if let start = currentStart, start < i {
                        result.append(start..<i)
                    }
                    i += startCodeLen
                    currentStart = i
                } else {
                    i += 1
                }
            }

            if let start = currentStart, start < count {
                result.append(start..<count)
            }
        }
        return result
    }
}

// MARK: - SwiftUI Embedded AirPlay Video View

struct AirPlayNativeVideoView: NSViewRepresentable {
    let controller: AirPlayNativeVideoController
    let aspectMode: CastAspectMode

    final class VideoHostNSView: NSView {
        let displayLayer = AVSampleBufferDisplayLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer = CALayer()
            layer?.backgroundColor = NSColor.black.cgColor
            displayLayer.backgroundColor = NSColor.black.cgColor
            displayLayer.videoGravity = .resizeAspect
            layer?.addSublayer(displayLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) not supported")
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            displayLayer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> VideoHostNSView {
        let view = VideoHostNSView(frame: .zero)
        controller.attachDisplayLayer(view.displayLayer, aspectMode: aspectMode)
        return view
    }

    func updateNSView(_ nsView: VideoHostNSView, context: Context) {
        controller.updateAspectMode(aspectMode)
    }
}

// MARK: - Native AudioToolbox Decoder & Zero-Alloc Low-Latency AVAudioEngine Player

/// 原生解码 AirPlay 音频包（AAC-ELD / AAC-LC / ALAC / PCM 44.1kHz Stereo）并通过零分配低延迟环形缓冲区播放。
final class AirPlayNativeAudioPlayer: @unchecked Sendable {
    private let decodeQueue = DispatchQueue(label: "cn.pang.xiaoya.airplay.audio", qos: .userInteractive)
    private let ringBuffer = StereoFloatRingBuffer(capacityFrames: 44100 / 2) // 500ms capacity
    private let maxBufferedFrames = 8820  // ~200ms ceiling to avoid drift behind video
    private let targetTrimFrames = 2646   // ~60ms after trim

    // Strictly accessed on `decodeQueue`
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var configChangeObserver: NSObjectProtocol?
    private var engineRunning = false
    private var currentVolume: Float = 1.0
    private var activeCodec: UInt8 = 0
    private var audioConverter: AudioConverterRef?
    private var outputFramesPerPacket: Int = 480
    private var interleavedScratch = [Float](repeating: 0, count: 2048 * 2)

    private struct ConverterInputState {
        var dataPtr: UnsafeMutableRawPointer?
        var dataLen: UInt32 = 0
        var consumed = false
        var packetDesc = AudioStreamPacketDescription()
    }
    private var inputState = ConverterInputState()

    deinit {
        if let observer = configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let converter = audioConverter {
            AudioConverterDispose(converter)
        }
        if let engine = audioEngine, engine.isRunning {
            engine.stop()
        }
    }

    func enqueueAudioPacket(_ data: Data, codec: UInt8) {
        decodeQueue.async { [weak self] in
            self?.processPacketOnQueue(data, codec: codec)
        }
    }

    func setVolumeDb(_ volumeDb: Float) {
        let linear: Float
        if volumeDb <= -144.0 || volumeDb <= -30.0 {
            linear = 0.0
        } else if volumeDb >= 0.0 {
            linear = 1.0
        } else {
            linear = max(0.0, min(1.0, Float(pow(10.0, Double(volumeDb) / 20.0))))
        }
        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.currentVolume = linear
            self.audioEngine?.mainMixerNode.outputVolume = linear
        }
    }

    func flush() {
        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.ringBuffer.clear()
            if let converter = self.audioConverter {
                AudioConverterReset(converter)
            }
        }
    }

    func stop() {
        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.ringBuffer.clear()
            self.teardownConverterOnQueue()
            self.teardownEngineOnQueue()
        }
    }

    // MARK: - Decode & Output Engine (decodeQueue)

    private func processPacketOnQueue(_ data: Data, codec: UInt8) {
        guard !data.isEmpty else { return }
        ensureEngineRunningOnQueue()

        if codec == 1 { // Linear PCM 44100/16/2 S16LE interleaved (zero allocations)
            let frameCount = data.count / 4
            guard frameCount > 0 else { return }
            data.withUnsafeBytes { raw in
                let samples = raw.bindMemory(to: Int16.self)
                guard let base = samples.baseAddress else { return }
                ringBuffer.writeInterleavedInt16LE(
                    base,
                    frameCount: frameCount,
                    maxFrames: maxBufferedFrames,
                    trimTo: targetTrimFrames
                )
            }
            return
        }

        if activeCodec != codec || audioConverter == nil {
            setupConverterOnQueue(for: codec)
        }
        guard let converter = audioConverter else { return }

        let outFramesCap = max(outputFramesPerPacket, 1024)
        if interleavedScratch.count < outFramesCap * 2 {
            interleavedScratch = [Float](repeating: 0, count: outFramesCap * 2)
        }
        var ioOutputPackets = UInt32(outFramesCap)

        let status: OSStatus = data.withUnsafeBytes { inRaw in
            guard let inBase = inRaw.baseAddress else { return -50 }
            inputState.dataPtr = UnsafeMutableRawPointer(mutating: inBase)
            inputState.dataLen = UInt32(inRaw.count)
            inputState.consumed = false
            inputState.packetDesc = AudioStreamPacketDescription(
                mStartOffset: 0,
                mVariableFramesInPacket: 0,
                mDataByteSize: UInt32(inRaw.count)
            )

            return interleavedScratch.withUnsafeMutableBytes { outBytes in
                var outBufferList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(outFramesCap * 2 * MemoryLayout<Float>.size),
                        mData: outBytes.baseAddress
                    )
                )
                return withUnsafeMutablePointer(to: &inputState) { statePtr in
                    AudioConverterFillComplexBuffer(
                        converter,
                        { _, ioNumberDataPackets, ioData, outDataPacketDescription, inUserData -> OSStatus in
                            guard let inUserData else {
                                ioNumberDataPackets.pointee = 0
                                return -50
                            }
                            let ptr = inUserData.assumingMemoryBound(to: ConverterInputState.self)
                            if ptr.pointee.consumed {
                                ioNumberDataPackets.pointee = 0
                                return 1 // End of single input packet
                            }
                            ptr.pointee.consumed = true
                            ioNumberDataPackets.pointee = 1
                            ioData.pointee.mNumberBuffers = 1
                            ioData.pointee.mBuffers.mNumberChannels = 2
                            ioData.pointee.mBuffers.mDataByteSize = ptr.pointee.dataLen
                            ioData.pointee.mBuffers.mData = ptr.pointee.dataPtr
                            if let outDescPtr = outDataPacketDescription,
                               let offset = MemoryLayout<ConverterInputState>.offset(of: \.packetDesc) {
                                outDescPtr.pointee = UnsafeMutableRawPointer(ptr)
                                    .advanced(by: offset)
                                    .assumingMemoryBound(to: AudioStreamPacketDescription.self)
                            }
                            return noErr
                        },
                        statePtr,
                        &ioOutputPackets,
                        &outBufferList,
                        nil
                    )
                }
            }
        }
        inputState.dataPtr = nil

        let decodedFrames = Int(ioOutputPackets)
        guard (status == noErr || status == 1), decodedFrames > 0 else { return }

        interleavedScratch.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            ringBuffer.writeInterleavedFloat(
                base,
                frameCount: decodedFrames,
                maxFrames: maxBufferedFrames,
                trimTo: targetTrimFrames
            )
        }
    }

    private func setupConverterOnQueue(for codec: UInt8) {
        teardownConverterOnQueue()

        var inDesc = AudioStreamBasicDescription()
        inDesc.mSampleRate = 44100.0
        inDesc.mChannelsPerFrame = 2
        var magicCookie: [UInt8] = []
        var fallbackCookie: [UInt8]? = nil

        switch codec {
        case 8: // AAC-ELD (screen mirroring audio)
            inDesc.mFormatID = kAudioFormatMPEG4AAC_ELD
            inDesc.mFramesPerPacket = 480
            outputFramesPerPacket = 480
            magicCookie = Self.buildESDSMagicCookie(audioSpecificConfig: [0xF8, 0xE8, 0x50, 0x00])
        case 4: // AAC-LC
            inDesc.mFormatID = kAudioFormatMPEG4AAC
            inDesc.mFramesPerPacket = 1024
            outputFramesPerPacket = 1024
            magicCookie = Self.buildESDSMagicCookie(audioSpecificConfig: [0x12, 0x10])
        case 2: // ALAC (44100/16/2 spf=352)
            inDesc.mFormatID = kAudioFormatAppleLossless
            inDesc.mFramesPerPacket = 352
            outputFramesPerPacket = 352
            magicCookie = [
                0x00, 0x00, 0x01, 0x60, 0x00, 0x10, 0x28, 0x0A,
                0x0E, 0x02, 0x00, 0xFF, 0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xAC, 0x44
            ]
            fallbackCookie = [
                0x00, 0x00, 0x00, 0x24, 0x61, 0x6C, 0x61, 0x63, 0x00, 0x00, 0x00, 0x00
            ] + magicCookie
        default:
            return
        }

        var outDesc = AudioStreamBasicDescription(
            mSampleRate: 44100.0,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )

        var converter: AudioConverterRef?
        let createStatus = AudioConverterNew(&inDesc, &outDesc, &converter)
        guard createStatus == noErr, let converter else {
            NSLog("[XiaoyaCast][Audio] AudioConverterNew failed for ct=%u: %d", codec, createStatus)
            return
        }

        if !magicCookie.isEmpty {
            var cookieStatus = magicCookie.withUnsafeBytes { raw -> OSStatus in
                guard let ptr = raw.baseAddress else { return -1 }
                return AudioConverterSetProperty(
                    converter,
                    kAudioConverterDecompressionMagicCookie,
                    UInt32(raw.count),
                    ptr
                )
            }
            if cookieStatus != noErr, let fallbackCookie {
                cookieStatus = fallbackCookie.withUnsafeBytes { raw -> OSStatus in
                    guard let ptr = raw.baseAddress else { return -1 }
                    return AudioConverterSetProperty(
                        converter,
                        kAudioConverterDecompressionMagicCookie,
                        UInt32(raw.count),
                        ptr
                    )
                }
            }
            if cookieStatus != noErr {
                NSLog("[XiaoyaCast][Audio] Set magic cookie warning for ct=%u: %d", codec, cookieStatus)
            }
        }

        audioConverter = converter
        activeCodec = codec
    }

    private func teardownConverterOnQueue() {
        if let converter = audioConverter {
            AudioConverterDispose(converter)
            audioConverter = nil
        }
        activeCodec = 0
    }

    private func teardownEngineOnQueue() {
        if let observer = configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            configChangeObserver = nil
        }
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            if let node = sourceNode {
                engine.detach(node)
            }
        }
        sourceNode = nil
        audioEngine = nil
        engineRunning = false
    }

    private func ensureEngineRunningOnQueue() {
        if engineRunning, let engine = audioEngine, engine.isRunning {
            return
        }
        let engine = audioEngine ?? AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100.0, channels: 2) else { return }

        if sourceNode == nil {
            let buffer = ringBuffer
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                guard abl.count >= 2,
                      let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
                      let rightPtr = abl[1].mData?.assumingMemoryBound(to: Float.self)
                else { return noErr }

                buffer.read(intoLeft: leftPtr, right: rightPtr, count: Int(frameCount))
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            sourceNode = node
            audioEngine = engine

            // Seamlessly recover if user plugs/unplugs headphones or Bluetooth speakers mid-cast
            configChangeObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                self?.decodeQueue.async { [weak self] in
                    guard let self, self.engineRunning else { return }
                    self.teardownEngineOnQueue()
                    self.ensureEngineRunningOnQueue()
                }
            }
        }

        engine.mainMixerNode.outputVolume = currentVolume
        do {
            try engine.start()
            engineRunning = true
        } catch {
            NSLog("[XiaoyaCast][Audio] AVAudioEngine start failed: %@", error.localizedDescription)
            teardownEngineOnQueue()
        }
    }

    /// ISO 14496-1 ESDS descriptor wrapping an MPEG-4 AudioSpecificConfig for CoreAudio AudioConverter.
    static func buildESDSMagicCookie(audioSpecificConfig asc: [UInt8]) -> [UInt8] {
        let decConfigLen = UInt8(13 + 2 + asc.count)
        let esDescrLen = UInt8(3 + 2 + Int(decConfigLen) + 3)
        var esds: [UInt8] = [
            0x03, esDescrLen,
            0x00, 0x00, 0x00,
            0x04, decConfigLen,
            0x40,       // MPEG-4 Audio
            0x15,       // AudioStream
            0x00, 0x00, 0x00,
            0x00, 0x02, 0x00, 0x00,
            0x00, 0x02, 0x00, 0x00,
            0x05, UInt8(asc.count)
        ]
        esds.append(contentsOf: asc)
        esds.append(contentsOf: [0x06, 0x01, 0x02])
        return esds
    }
}

private final class StereoFloatRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private var lock = os_unfair_lock()
    private var left: [Float]
    private var right: [Float]
    private var readIndex = 0
    private var writeIndex = 0
    private var count = 0

    init(capacityFrames: Int) {
        self.capacity = max(4096, capacityFrames)
        self.left = [Float](repeating: 0, count: self.capacity)
        self.right = [Float](repeating: 0, count: self.capacity)
    }

    func writeInterleavedFloat(_ src: UnsafePointer<Float>, frameCount: Int, maxFrames: Int, trimTo: Int) {
        guard frameCount > 0 else { return }
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        for i in 0..<frameCount {
            left[writeIndex] = src[i * 2]
            right[writeIndex] = src[i * 2 + 1]
            writeIndex = (writeIndex + 1) % capacity
            if count < capacity {
                count += 1
            } else {
                readIndex = (readIndex + 1) % capacity
            }
        }
        trimLocked(maxFrames: maxFrames, trimTo: trimTo)
    }

    func writeInterleavedInt16LE(_ src: UnsafePointer<Int16>, frameCount: Int, maxFrames: Int, trimTo: Int) {
        guard frameCount > 0 else { return }
        let scale: Float = 1.0 / 32768.0
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        for i in 0..<frameCount {
            left[writeIndex] = Float(Int16(littleEndian: src[i * 2])) * scale
            right[writeIndex] = Float(Int16(littleEndian: src[i * 2 + 1])) * scale
            writeIndex = (writeIndex + 1) % capacity
            if count < capacity {
                count += 1
            } else {
                readIndex = (readIndex + 1) % capacity
            }
        }
        trimLocked(maxFrames: maxFrames, trimTo: trimTo)
    }

    private func trimLocked(maxFrames: Int, trimTo: Int) {
        if count > maxFrames {
            let drop = count - trimTo
            readIndex = (readIndex + drop) % capacity
            count -= drop
        }
    }

    func read(intoLeft dstL: UnsafeMutablePointer<Float>, right dstR: UnsafeMutablePointer<Float>, count requested: Int) {
        os_unfair_lock_lock(&lock)
        let avail = min(requested, count)
        for i in 0..<avail {
            dstL[i] = left[readIndex]
            dstR[i] = right[readIndex]
            readIndex = (readIndex + 1) % capacity
        }
        count -= avail
        os_unfair_lock_unlock(&lock)

        if avail < requested {
            for i in avail..<requested {
                dstL[i] = 0
                dstR[i] = 0
            }
        }
    }

    func clear() {
        os_unfair_lock_lock(&lock)
        readIndex = 0
        writeIndex = 0
        count = 0
        os_unfair_lock_unlock(&lock)
    }
}
