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
        Window("试卷拍切工作台", id: "exam-crop") {
            ExamCropRootView(initialFile: initialFile, revealExportsInFinder: !delegate.isKiosk)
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
            Task { @MainActor in NSApp.terminate(nil) }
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

private struct ExamCropRootView: View {
    let initialFile: URL?
    let revealExportsInFinder: Bool

    @State private var useLegacyPrototype = false

    var body: some View {
        if useLegacyPrototype {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Label("当前正在使用旧版测试原型界面", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        useLegacyPrototype = false
                    } label: {
                        Label("返回新版采集工作台", systemImage: "camera.viewfinder")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.08))
                Divider()
                ExamCropView(initialFile: initialFile, revealExportsInFinder: revealExportsInFinder)
            }
        } else {
            ExamStudioView(
                initialFile: initialFile,
                revealExportsInFinder: revealExportsInFinder,
                onSwitchToLegacyPrototype: {
                    useLegacyPrototype = true
                }
            )
        }
    }
}
