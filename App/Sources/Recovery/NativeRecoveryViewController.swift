import AppKit
import XiaoyaCore

/// Zero-WebKit native recovery screen shown when Launcher Home fails to boot or crashes repeatedly.
@MainActor
final class NativeRecoveryViewController: NSViewController {
    private let failure: RecoveryFailure
    private let onRetry: () -> Void
    private let onParentUnlock: () -> Void

    init(
        failure: RecoveryFailure,
        onRetry: @escaping () -> Void,
        onParentUnlock: @escaping () -> Void
    ) {
        self.failure = failure
        self.onRetry = onRetry
        self.onParentUnlock = onParentUnlock
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.93, alpha: 1).cgColor

        let card = NSStackView()
        card.orientation = .vertical
        card.alignment = .leading
        card.spacing = 14
        card.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "学习桌面暂时无法显示（原生恢复界面）")
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)

        let detailLabel = NSTextField(wrappingLabelWithString: "故障代码：\(failure.code)\n摘要：\(failure.summary)")
        detailLabel.font = .systemFont(ofSize: 14)
        detailLabel.textColor = .secondaryLabelColor

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 12

        let retryBtn = NSButton(title: "重新加载首页", target: self, action: #selector(handleRetry))
        retryBtn.bezelStyle = .rounded
        retryBtn.keyEquivalent = "\r"
        retryBtn.isEnabled = failure.canRetry

        let parentBtn = NSButton(title: "家长解锁", target: self, action: #selector(handleParentUnlock))
        parentBtn.bezelStyle = .rounded

        buttons.addArrangedSubview(retryBtn)
        buttons.addArrangedSubview(parentBtn)

        card.addArrangedSubview(titleLabel)
        card.addArrangedSubview(detailLabel)
        card.addArrangedSubview(buttons)

        root.addSubview(card)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 520)
        ])
        self.view = root
    }

    @objc private func handleRetry() {
        onRetry()
    }

    @objc private func handleParentUnlock() {
        onParentUnlock()
    }
}
