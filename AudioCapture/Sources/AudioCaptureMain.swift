import AVFoundation
import Darwin
import Foundation

@main
@MainActor
struct AudioCaptureMain {
    static func main() async {
        guard CommandLine.arguments.count == 2 else { exit(EX_USAGE) }
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: false)
        guard !FileManager.default.fileExists(atPath: destination.path) else { exit(EX_CANTCREAT) }
        guard await microphoneAllowed() else { exit(EX_NOPERM) }

        do {
            exit(try record(to: destination))
        } catch {
            exit(EX_IOERR)
        }
    }

    private static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    private static func record(to destination: URL) throws -> Int32 {
        umask(0o077)
        let recorder = try AVAudioRecorder(url: destination, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
        ])
        recorder.isMeteringEnabled = true
        guard recorder.prepareToRecord(), recorder.record() else { return EX_UNAVAILABLE }
        defer { recorder.stop() }

        // Closing the input pipe ends capture, including when the launcher exits.
        let deadline = ContinuousClock.now + .seconds(12)
        var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        while ContinuousClock.now < deadline {
            guard recorder.isRecording else { return EX_IOERR }
            recorder.updateMeters()
            let level = min(1, max(0, (Double(recorder.averagePower(forChannel: 0)) + 50) / 40))
            try FileHandle.standardOutput.write(contentsOf: Data("\(level)\n".utf8))

            let result = poll(&input, 1, 50)
            if result > 0 { return EXIT_SUCCESS }
            if result < 0 && errno != EINTR { return EX_IOERR }
        }
        return EXIT_SUCCESS
    }
}
