import Foundation

public extension Notification.Name {
    /// Posted when external image files or in-memory cast captures are delivered to ExamStudioView.
    static let examCropDidReceiveExternalFiles = Notification.Name("cn.pang.xiaoya.exam-crop.didReceiveExternalFiles")
    static let examCropOwnerDidExit = Notification.Name("cn.pang.xiaoya.exam-crop.ownerDidExit")
    /// Posted by in-process `XiaoyaWindowManager` when ExamStudio is backgrounded or hardware resources are preempted.
    static let examCropSuspendHardware = Notification.Name("cn.pang.xiaoya.exam-crop.suspendHardware")
    /// Posted by in-process `XiaoyaWindowManager` when ExamStudio is restored from background to foreground.
    static let examCropResumeFromBackground = Notification.Name("cn.pang.xiaoya.exam-crop.resumeFromBackground")
    /// Posted by in-process `XiaoyaWindowManager` when ExamStudio is terminated to clear transient sheets & caches.
    static let examCropTerminateResources = Notification.Name("cn.pang.xiaoya.exam-crop.terminateResources")
    /// Local in-process PTT notifications (zero cross-process DistributedNotificationCenter overhead).
    static let examCropLocalPTTDown = Notification.Name("cn.pang.xiaoya.exam-crop.localPTTDown")
    static let examCropLocalPTTUp = Notification.Name("cn.pang.xiaoya.exam-crop.localPTTUp")
    static let examCropLocalPTTCancel = Notification.Name("cn.pang.xiaoya.exam-crop.localPTTCancel")
}

/// Buffers incoming external file URLs and in-memory cast captures so cold-launch handoffs
/// before SwiftUI subscribes are never lost (zero temporary PNG disk writes in-process).
@MainActor
public final class ExamExternalFileInbox {
    public struct InMemoryImagePayload: Sendable {
        public let data: Data
        public let title: String
        public let sourceLabel: String

        public init(data: Data, title: String, sourceLabel: String = "投屏传入") {
            self.data = data
            self.title = title
            self.sourceLabel = sourceLabel
        }
    }

    public static let shared = ExamExternalFileInbox()
    private var pending: [URL] = []
    private var pendingImages: [InMemoryImagePayload] = []
    private var pendingTutorQuestions: [ExamCompanionQuestionContext] = []

    public func enqueue(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pending.append(contentsOf: urls)
        NotificationCenter.default.post(name: .examCropDidReceiveExternalFiles, object: nil)
    }

    public func enqueueImageData(_ data: Data, title: String, sourceLabel: String = "投屏传入") {
        guard !data.isEmpty else { return }
        pendingImages.append(InMemoryImagePayload(data: data, title: title, sourceLabel: sourceLabel))
        NotificationCenter.default.post(name: .examCropDidReceiveExternalFiles, object: nil)
    }

    public func enqueueTutorQuestion(_ context: ExamCompanionQuestionContext) {
        pendingTutorQuestions.append(context)
        NotificationCenter.default.post(name: .examCropDidReceiveExternalFiles, object: nil)
    }

    public func drain() -> [URL] {
        let items = pending
        pending.removeAll()
        return items
    }

    public func drainImagePayloads() -> [InMemoryImagePayload] {
        let items = pendingImages
        pendingImages.removeAll()
        return items
    }

    public func drainTutorQuestions() -> [ExamCompanionQuestionContext] {
        let items = pendingTutorQuestions
        pendingTutorQuestions.removeAll()
        return items
    }
}
