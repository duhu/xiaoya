import AppKit
import ExamCropKit
import Foundation
import SwiftUI

@main
struct ExamCropPrototypeApp: App {
    @NSApplicationDelegateAdaptor(ExamCropAppDelegate.self) private var delegate
    private let initialFile: URL?

    init() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "--scan" { Self.scan(arguments) }
        initialFile = arguments.first(where: { !$0.hasPrefix("-") }).map { URL(fileURLWithPath: $0) }
    }

    var body: some Scene {
        Window("小芽作业台", id: "exam-crop") {
            ExamStudioView(initialFile: initialFile, revealExportsInFinder: !delegate.isKiosk)
                .windowMinimizeBehavior(delegate.isKiosk ? .disabled : .automatic)
                .windowFullScreenBehavior(delegate.isKiosk ? .disabled : .automatic)
        }
        .defaultSize(width: 1360, height: 820)
    }

    private static func scan(_ arguments: [String]) -> Never {
        do {
            guard arguments.count == 3 else {
                FileHandle.standardError.write(Data("Usage: ExamCropPrototype --scan image output-folder\n".utf8))
                exit(2)
            }
            let file = URL(fileURLWithPath: arguments[1])
            let page = try ExamCropDetector.scan(file)
            let folder = URL(fileURLWithPath: arguments[2], isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let output = try page.export(page.regions, to: folder, basename: "exam")
            print("image=\(Int(page.imageSize.width))x\(Int(page.imageSize.height)) elapsed=\(page.elapsed)")
            for region in page.regions {
                let continuation = region.continuationBounds.map { " continuation=\($0)" } ?? ""
                print("question=\(region.number) review=\(region.needsReview) rect=\(region.bounds)\(continuation)")
            }
            print(output.path)
            exit(page.regions.isEmpty ? 1 : 0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}

@MainActor
final class ExamCropAppDelegate: NSObject, NSApplicationDelegate {
    let isKiosk = CommandLine.arguments.contains("--xiaoya-kiosk")
    private var owner: NSRunningApplication?
    private var ownerTermination: NSKeyValueObservation?

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard isKiosk else { return }
        // Apply the same presentation restrictions before the helper takes focus.
        NSApp.presentationOptions = [
            .hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit, .disableHideApplication
        ]
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let prefix = "--xiaoya-host-pid="
        guard let argument = CommandLine.arguments.first(where: { $0.hasPrefix(prefix) }) else { return }
        guard let pid = pid_t(argument.dropFirst(prefix.count)), pid > 0,
              let host = NSRunningApplication(processIdentifier: pid),
              let hostBundleURL = host.bundleURL,
              hostBundleURL.appending(path: "Contents/Helpers/XiaoyaExamCrop.app", directoryHint: .isDirectory)
                .resolvingSymlinksInPath() == Bundle.main.bundleURL.resolvingSymlinksInPath() else {
            NSApp.terminate(nil)
            return
        }

        owner = host
        ownerTermination = host.observe(\.isTerminated, options: [.initial, .new]) { runningApp, _ in
            guard runningApp.isTerminated else { return }
            Task { @MainActor in
                NotificationCenter.default.post(name: .examCropOwnerDidExit, object: nil)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        ExamExternalFileInbox.shared.enqueue(urls)
    }

    func applicationWillTerminate(_ notification: Notification) {
        ownerTermination?.invalidate()
        ownerTermination = nil
        owner = nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
