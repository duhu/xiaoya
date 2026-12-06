import Darwin
import Foundation

@MainActor
final class HanziAudioCapture {
    enum Failure: LocalizedError {
        case permission
        case unavailable
        case interrupted
        case timedOut

        var errorDescription: String? {
            switch self {
            case .permission: "请在系统设置的「隐私与安全性 → 麦克风」中允许小芽访问麦克风。"
            case .unavailable: "无法启动录音，请检查麦克风是否可用，也可以输入汉字查笔顺。"
            case .interrupted: "录音意外中断。请松开后重新按住说话，也可以输入汉字查笔顺。"
            case .timedOut: "录音未能及时结束。请重试，也可以输入汉字查笔顺。"
            }
        }
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let directory: URL
    private let recording: URL
    private var meters: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var completion: ((Result<Data, Failure>) -> Void)?
    private var stopping = false

    init(executable: URL? = Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "XiaoyaAudioCapture")) throws {
        guard let executable, FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw Failure.unavailable
        }
        directory = FileManager.default.temporaryDirectory.appending(path: "xiaoya-hanzi-\(UUID().uuidString)")
        recording = directory.appending(path: "recording.wav")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        process.executableURL = executable
        process.arguments = [recording.path]
        process.standardInput = input
        process.standardOutput = output
    }

    func start(onLevel: @escaping (Double) -> Void, completion: @escaping (Result<Data, Failure>) -> Void) throws {
        self.completion = completion
        let reader = output.fileHandleForReading
        let levels = AsyncStream<Data> { continuation in
            reader.readabilityHandler = { handle in
                var buffer = [UInt8](repeating: 0, count: 4096)
                let count = buffer.withUnsafeMutableBytes {
                    read(handle.fileDescriptor, $0.baseAddress, $0.count)
                }
                if count < 0 && errno == EINTR { return }
                guard count > 0 else {
                    handle.readabilityHandler = nil
                    continuation.finish()
                    return
                }
                continuation.yield(Data(buffer[..<count]))
            }
        }
        meters = Task { @MainActor in
            var pending = Data()
            for await data in levels {
                pending.append(data)
                while let newline = pending.firstIndex(of: 10) {
                    let line = String(decoding: pending[..<newline], as: UTF8.self)
                    if let level = Double(line), level.isFinite {
                        onLevel(min(1, max(0, level)))
                    }
                    pending.removeSubrange(...newline)
                }
                if pending.count > 64 { pending.removeAll() }
            }
        }
        process.terminationHandler = { [weak self] process in
            let exited = process.terminationReason == .exit
            let status = process.terminationStatus
            Task { @MainActor in
                self?.processEnded(exited: exited, status: status)
            }
        }
        do {
            try process.run()
        } catch {
            cleanUp()
            throw Failure.unavailable
        }
        startWatchdog(after: .seconds(17))
    }

    func stop() {
        guard !stopping, completion != nil else { return }
        stopping = true
        try? input.fileHandleForWriting.close()
        startWatchdog(after: .seconds(2))
    }

    private func processEnded(exited: Bool, status: Int32) {
        guard completion != nil else { return }
        switch (exited, status) {
        case (true, EXIT_SUCCESS):
            guard let data = try? Data(contentsOf: recording) else {
                finish(.failure(.interrupted))
                return
            }
            finish(.success(data))
        case (true, EX_NOPERM): finish(.failure(.permission))
        case (true, EX_UNAVAILABLE): finish(.failure(.unavailable))
        default: finish(.failure(.interrupted))
        }
    }

    private func startWatchdog(after duration: Duration) {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: duration)
            } catch {
                return
            }
            guard let self, self.completion != nil, self.process.isRunning else { return }
            self.process.terminate()
            self.finish(.failure(.timedOut))
        }
    }

    private func finish(_ result: Result<Data, Failure>) {
        let callback = completion
        cleanUp()
        callback?(result)
    }

    private func cleanUp() {
        completion = nil
        watchdog?.cancel()
        meters?.cancel()
        output.fileHandleForReading.readabilityHandler = nil
        try? input.fileHandleForWriting.close()
        try? FileManager.default.removeItem(at: directory)
    }
}
