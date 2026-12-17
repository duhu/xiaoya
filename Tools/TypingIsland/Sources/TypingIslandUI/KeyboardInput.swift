import SwiftUI

/// 限于练习窗口。先于输入法识别物理位置，按钮获得焦点后仍能用空格练习。
struct KeyboardInput: NSViewRepresentable {
    let session: IslandSession

    func makeNSView(context: Context) -> Receiver {
        Receiver(frame: .zero)
    }

    func updateNSView(_ view: Receiver, context: Context) {
        view.session = session
    }

    static func dismantleNSView(_ view: Receiver, coordinator: ()) {
        view.stopMonitoring()
        view.session = nil
    }

    // 组件嵌入其他窗口时，先让宿主的编辑器处理输入，包括取消输入的 Esc。
    static func shouldHandle(_ event: NSEvent, responder: NSResponder?) -> Bool {
        guard event.type == .keyDown else { return false }
        if responder is NSText || responder is NSTextField { return false }
        if let webView = NSClassFromString("WKWebView") {
            var next = responder
            while let node = next {
                if node.isKind(of: webView) { return false }
                next = node.nextResponder
            }
        }
        return true
    }

    final class Receiver: NSView {
        weak var session: IslandSession?
        private var monitor: Any?

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isKeyWindow, event.window === window,
                      !self.isHiddenOrHasHiddenAncestor,
                      KeyboardInput.shouldHandle(event, responder: window.firstResponder),
                      self.session?.handle(event) == true else { return event }
                return nil
            }
        }
    }
}
