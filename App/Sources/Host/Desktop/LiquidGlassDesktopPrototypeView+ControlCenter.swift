import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

extension LiquidGlassDesktopPrototypeView {
    var menuAccent: XiaoyaAccentContrast { XiaoyaAccentContrast(effectiveAccent) }

    @ViewBuilder
    var controlCenterPopoverContent: some View {
        switch controlCenterPage {
        case .main:
            controlCenterMainPage
        case .wallpaper:
            VStack(alignment: .leading, spacing: 0) {
                controlCenterSubpageHeader("主题与壁纸")
                Divider()
                wallpaperPopoverContent
            }
        case .addWidget:
            VStack(alignment: .leading, spacing: 0) {
                controlCenterSubpageHeader("添加桌面组件")
                Divider()
                addWidgetPopoverContent
            }
        }
    }

    func controlCenterSubpageHeader(_ title: String) -> some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(XiaoyaMotion.panel) {
                    controlCenterPage = .main
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text("控制中心")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(menuAccent.onMaterial)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
            Spacer()
            Text(title)
                .font(.system(size: 15, weight: .bold))
            Spacer()
            Color.clear.frame(width: 56, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private var controlCenterVersionHelpText: String {
        let edition = isDebugBuild ? "调试版 (Debug)" : "正式版 (Release)"
        let bundleID = Bundle.main.bundleIdentifier ?? "cn.pang.xiaoya.launcher"
        return "小芽学习桌面 v\(updateController.currentVersion) (Build \(updateController.currentBuild)) · \(edition)\n\(bundleID)"
    }

    var controlCenterMainPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            // System Connection & Build Info Strip
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(viewModel.isOnline ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(viewModel.isOnline ? "在线" : "离线")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)

                    Text("·")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.tertiary)

                    Text(updateController.currentVersion)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Text(isDebugBuild ? "调试" : "正式")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(isDebugBuild ? Color.orange : Color(nsColor: .systemGreen))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            (isDebugBuild ? Color.orange : Color.green).opacity(isDebugBuild ? 0.16 : 0.12),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    (isDebugBuild ? Color.orange : Color.green).opacity(isDebugBuild ? 0.35 : 0.24),
                                    lineWidth: 0.6
                                )
                        )
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    TimelineView(.periodic(from: .now, by: 60.0)) { timeline in
                        Text(FocusClockEngine.formatChineseDate(timeline.date, wideWeekday: false))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if viewModel.pendingSyncCount > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("待同步 \(viewModel.pendingSyncCount) 条学习记录")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .help(controlCenterVersionHelpText)

            // Row 1: Two macOS Control Center Style Tiles (Edit Desktop & Parent Portal)
            HStack(spacing: 8) {
                if viewModel.canEdit {
                    controlCenterTile(
                        title: "编辑桌面",
                        subtitle: "移动与缩放",
                        symbol: "slider.horizontal.3",
                        active: viewModel.isEditing
                    ) {
                        closeTopMenus()
                        toggleEditingMode()
                    }
                }

                controlCenterTile(
                    title: "家长控制中心",
                    subtitle: "设备与家长设置",
                    symbol: "gearshape.fill",
                    active: false
                ) {
                    closeTopMenus()
                    onOpenParent()
                }
            }

            // Row 2: Add Widget Quick Module
            if viewModel.canEdit {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        controlCenterPage = .addWidget
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.app.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(menuAccent.onMaterial)
                            .frame(width: 30, height: 30)
                            .background(effectiveAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("添加桌面组件")
                                .font(.system(size: 15, weight: .semibold))
                            Text("时钟 · 专注 · 小树 · 问生字 · 任务")
                                .font(.system(size: 13.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(9)
                }
                .buttonStyle(XiaoyaMenuRowButtonStyle(accent: effectiveAccent, cornerRadius: 13, baseFillOpacity: 0.055))
            }

            // Row 3: Theme & Wallpaper Quick Module
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        controlCenterPage = .wallpaper
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "paintpalette.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(menuAccent.onMaterial)
                        Text("主题与壁纸")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text("全部设置")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                }
                .buttonStyle(
                    XiaoyaChipButtonStyle(
                        accent: effectiveAccent,
                        shape: RoundedRectangle(cornerRadius: 8, style: .continuous),
                        showBackground: false,
                        hoverScale: 1.015
                    )
                )

                HStack(spacing: 8) {
                    ForEach(NativeDesktopWallpaperPalette.all, id: \.id) { item in
                        let isSelected: Bool = {
                            guard viewModel.themePrefs.localWallpaperPath == nil else { return false }
                            if case let .preset(id) = viewModel.layout.wallpaper { return id == item.id }
                            return false
                        }()
                        Button {
                            updateWallpaperPreset(item.id)
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(LinearGradient(colors: [item.colors[0], item.colors[2]], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 24, height: 24)
                                    .overlay(Circle().stroke(isSelected ? effectiveAccent : Color.white.opacity(0.75), lineWidth: isSelected ? 2.2 : 1))
                                Text(item.title)
                                    .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? menuAccent.onMaterial : .secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(
                            XiaoyaChipButtonStyle(
                                accent: effectiveAccent,
                                isSelected: isSelected,
                                shape: RoundedRectangle(cornerRadius: 9, style: .continuous),
                                showBackground: false,
                                hoverScale: 1.06
                            )
                        )
                    }
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            // Row 4: Immersive StandBy Dark Clock Quick Control
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(menuAccent.onMaterial)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("暗场待机时钟")
                            .font(.system(size: 15, weight: .semibold))
                        Text(focusService.standbyAutoEnabled ? "空闲 \(focusService.standbyIdleMinutes) 分钟自动进入" : "仅手动进入")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button {
                        closeTopMenus()
                        focusService.presentStandbyClock()
                    } label: {
                        Text("立即进入")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(menuAccent.onMaterial)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(effectiveAccent.opacity(0.13), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()

                    Toggle("", isOn: Binding(
                        get: { focusService.standbyAutoEnabled },
                        set: { focusService.standbyAutoEnabled = $0 }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                }

                if focusService.standbyAutoEnabled {
                    HStack(spacing: 5) {
                        ForEach(FocusSessionService.standbyIdlePresets, id: \.self) { mins in
                            let selected = (focusService.standbyIdleMinutes == mins)
                            Button {
                                focusService.standbyIdleMinutes = mins
                            } label: {
                                Text("\(mins) 分钟")
                                    .font(.system(size: 13.5, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? menuAccent.onMaterial : .secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        selected ? effectiveAccent.opacity(0.14) : Color.primary.opacity(0.045),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            // Row 5: Direct System Actions (Online Update & Exit Learning Mode)
            controlCenterSystemActionsSection
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var controlCenterSystemActionsSection: some View {
        let updateBusy = isControlCenterUpdateBusy
        let hasUpdate = updateController.hasAvailableUpdate
        let canAutoUpdate = XiaoyaAppEnvironment.allowsProductionAutoUpdate
        let coralAlert = Color(red: 0.82, green: 0.28, blue: 0.24)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // Left: Online Update Tile
                Button {
                    cancelExitConfirmation()
                    Task { await updateController.checkForUpdates(userInitiated: true) }
                } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(hasUpdate ? effectiveAccent : effectiveAccent.opacity(0.14))
                                .frame(width: 30, height: 30)
                            if updateBusy {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(hasUpdate ? menuAccent.onFill : menuAccent.onMaterial)
                            } else {
                                Image(systemName: hasUpdate ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(hasUpdate ? menuAccent.onFill : menuAccent.onMaterial)
                            }
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text(controlCenterUpdateTitle)
                                .font(.system(size: 15, weight: .bold))
                                .lineLimit(1)
                            Text(controlCenterUpdateSubtitle)
                                .font(.system(size: 13.5))
                                .foregroundStyle(hasUpdate ? menuAccent.onMaterial : .secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(
                    XiaoyaInteractiveTileButtonStyle(
                        accent: effectiveAccent,
                        isActive: hasUpdate,
                        cornerRadius: 13
                    )
                )
                .disabled(updateBusy || !canAutoUpdate)
                .help(canAutoUpdate ? "检查并安装小芽学习桌面在线更新" : "开发版已隔离关闭正式在线更新")

                // Right: Exit Learning Mode Tile (with 3s inline double-tap guard)
                Button {
                    handleControlCenterExitTap()
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: isConfirmingExit ? "checkmark.circle.fill" : "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(isConfirmingExit ? coralAlert : XiaoyaPalette.secondaryInk)
                            .frame(width: 30, height: 30)
                            .background(
                                isConfirmingExit ? coralAlert.opacity(0.14) : Color.primary.opacity(0.07),
                                in: Circle()
                            )

                        VStack(alignment: .leading, spacing: 1) {
                            Text(isConfirmingExit ? "确认退出？" : "退出学习")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(isConfirmingExit ? coralAlert : XiaoyaPalette.ink)
                                .lineLimit(1)
                            Text(isConfirmingExit ? "再点一次退出" : "返回系统桌面")
                                .font(.system(size: 13.5))
                                .foregroundStyle(isConfirmingExit ? coralAlert.opacity(0.85) : .secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(isConfirmingExit ? coralAlert.opacity(0.45) : Color.clear, lineWidth: 1.1)
                    )
                }
                .buttonStyle(
                    XiaoyaInteractiveTileButtonStyle(
                        accent: isConfirmingExit ? coralAlert : effectiveAccent,
                        isActive: false,
                        cornerRadius: 13
                    )
                )
                .help("退出学习模式并返回 macOS 桌面（轻点两次确认防误触）")
            }

            // Inline Expandable Update Detail Card (only shown when update is available / active / user-checked notice)
            if let manifest = controlCenterActiveUpdateManifest {
                controlCenterInlineUpdateCard(manifest: manifest)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if let statusMessage = controlCenterInlineUpdateNotice {
                HStack(spacing: 6) {
                    Image(systemName: statusMessage.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(statusMessage.isError ? Color.orange : effectiveAccent)
                    Text(statusMessage.text)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(.opacity)
            }
        }
        .animation(XiaoyaMotion.panel, value: updateController.state)
        .animation(XiaoyaMotion.micro, value: isConfirmingExit)
    }

    private func handleControlCenterExitTap() {
        if isConfirmingExit {
            cancelExitConfirmation()
            closeTopMenus()
            onExitLearningMode()
        } else {
            withAnimation(XiaoyaMotion.micro) {
                isConfirmingExit = true
            }
            exitConfirmResetTask?.cancel()
            exitConfirmResetTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                withAnimation(XiaoyaMotion.micro) {
                    isConfirmingExit = false
                }
                exitConfirmResetTask = nil
            }
        }
    }

    private var isControlCenterUpdateBusy: Bool {
        switch updateController.state {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }

    private var controlCenterActiveUpdateManifest: LauncherReleaseManifest? {
        switch updateController.state {
        case let .available(m, _), let .downloading(m, _), let .verifying(m), let .installing(m):
            return m
        default:
            return updateController.lastManifest
        }
    }

    private var controlCenterUpdateTitle: String {
        switch updateController.state {
        case .checking:
            return "检查更新中"
        case .available:
            return "发现新版本"
        case let .downloading(_, progress):
            return "下载 \(Int((progress * 100).rounded()))%"
        case .verifying:
            return "验签校验中"
        case .installing:
            return "正在安装…"
        case .upToDate:
            return "已是最新"
        case .idle, .notPaired, .failed:
            return updateController.hasAvailableUpdate ? "发现新版本" : "在线更新"
        }
    }

    private var controlCenterUpdateSubtitle: String {
        if !XiaoyaAppEnvironment.allowsProductionAutoUpdate {
            return "开发版已关闭"
        }
        if case .failed = updateController.state {
            return "更新失败 · 点重试"
        }
        if let manifest = controlCenterActiveUpdateManifest {
            return "v\(manifest.version) (b\(manifest.build))"
        }
        switch updateController.state {
        case .checking:
            return "连接家庭后台…"
        case .upToDate:
            return "v\(updateController.currentVersion) · 最新"
        case .notPaired:
            return "需先配对家庭"
        default:
            return "当前 v\(updateController.currentVersion)"
        }
    }

    private var controlCenterInlineUpdateNotice: (text: String, isError: Bool)? {
        switch updateController.state {
        case .notPaired:
            return ("请先在「家长入口」配对家庭账号后再检查更新。", true)
        case let .failed(message):
            return (message, true)
        default:
            return nil
        }
    }

    private func controlCenterInlineUpdateCard(manifest: LauncherReleaseManifest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("v\(manifest.version) (b\(manifest.build))")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if updateController.lastTrustLevel != nil {
                    Text("已验签")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(effectiveAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(effectiveAccent.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 4)
                Text(ByteCountFormatter.string(fromByteCount: manifest.byteSize, countStyle: .file))
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if let notes = manifest.releaseNotes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                Text(notes)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            switch updateController.state {
            case let .downloading(_, progress):
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress)
                        .tint(effectiveAccent)
                    Text("正在下载更新包… \(Int((progress * 100).rounded()))%")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            case .verifying:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("正在校验 SHA-256 与 Ed25519 签名…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            case .installing:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("正在安装更新并重启小芽学习桌面…")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(effectiveAccent)
                }
            default:
                if case let .failed(errorMessage) = updateController.state {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.orange)
                        Text(errorMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                Button {
                    onInstallLauncherUpdate()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text({
                            if case .failed = updateController.state { return "重试更新" }
                            return "下载并重启更新"
                        }())
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: effectiveAccent, compact: true))
            }
        }
        .padding(10)
        .background(effectiveAccent.opacity(0.065), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(effectiveAccent.opacity(0.22), lineWidth: 0.85)
        )
    }

    func controlCenterTile(
        title: String,
        subtitle: String,
        symbol: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(active ? menuAccent.onFill : menuAccent.onMaterial)
                    .frame(width: 30, height: 30)
                    .background(active ? effectiveAccent : effectiveAccent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                    Text(subtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: active, cornerRadius: 13))
    }

    func menuActionRow(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        trailingBadge: String?,
        action: @escaping () -> Void
    ) -> some View {
        let foreground = tint == effectiveAccent ? menuAccent.onMaterial : tint
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(foreground)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let badge = trailingBadge {
                    Text(badge)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(foreground)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .buttonStyle(XiaoyaMenuRowButtonStyle(accent: tint, cornerRadius: 11))
    }

    var wallpaperPopoverContent: some View {
        let hasLocalWallpaper = viewModel.themePrefs.localWallpaperPath != nil
        let hasCustomWallpaper = activeCustomWallpaperImage != nil
        let scrim = hasLocalWallpaper ? viewModel.themePrefs.localScrimOpacity : (viewModel.layout.wallpaperBackdrop?.scrimOpacity ?? WallpaperBackdrop.defaultScrimOpacity)
        let blur = hasLocalWallpaper ? viewModel.themePrefs.localBlurRadius : (viewModel.layout.wallpaperBackdrop?.blurRadius ?? WallpaperBackdrop.defaultBlurRadius)

        return VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("主题与壁纸")
                        .font(.system(size: 13.5, weight: .bold))
                    Spacer()
                    Button {
                        viewModel.themePrefs = NativeDesktopThemePreferences()
                        viewModel.showNotice("已恢复默认主题")
                    } label: {
                        Text("恢复默认")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(menuAccent.onMaterial)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(NativeDesktopWallpaperPalette.all, id: \.id) { item in
                        let isSelected: Bool = {
                            guard !hasLocalWallpaper else { return false }
                            if case let .preset(id) = viewModel.layout.wallpaper {
                                return id == item.id
                            }
                            return false
                        }()
                        Button {
                            updateWallpaperPreset(item.id)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [item.colors[0], item.colors[2]],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 20, height: 20)
                                    .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 1))
                                Text(item.title)
                                    .font(.system(size: 15, weight: .semibold))
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                        }
                        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: isSelected, cornerRadius: 10))
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        closeTopMenus()
                        Task { @MainActor in
                            guard let savedURL = await onPickWallpaper() else { return }
                            viewModel.themePrefs.localWallpaperPath = savedURL.path
                            viewModel.showNotice("已应用自定义壁纸")
                        }
                    } label: {
                        Label("上传本地壁纸…", systemImage: "photo.badge.plus")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: true, cornerRadius: 10))

                    if hasLocalWallpaper {
                        Button {
                            viewModel.themePrefs.localWallpaperPath = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 32, height: 30)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .red, isActive: false, cornerRadius: 10))
                        .help("移除本地壁纸")
                    }
                }

                if hasCustomWallpaper {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景暗度遮罩")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(scrim * 100)))%")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { scrim },
                                set: { next in
                                    if hasLocalWallpaper {
                                        viewModel.themePrefs.localScrimOpacity = next
                                    } else {
                                        updateWallpaperBackdrop(scrimOpacity: next, blurRadius: blur)
                                    }
                                }
                            ),
                            in: 0...WallpaperBackdrop.maxScrimOpacity,
                            step: 0.04
                        )

                        HStack {
                            Text("背景模糊")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(blur))) pt")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { blur },
                                set: { next in
                                    if hasLocalWallpaper {
                                        viewModel.themePrefs.localBlurRadius = next
                                    } else {
                                        updateWallpaperBackdrop(scrimOpacity: scrim, blurRadius: next)
                                    }
                                }
                            ),
                            in: 0...WallpaperBackdrop.maxBlurRadius,
                            step: 2
                        )
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("文字颜色")
                        .font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 6) {
                        themeOptionChip("自动", selected: viewModel.themePrefs.textToneMode == "auto") {
                            viewModel.themePrefs.textToneMode = "auto"
                        }
                        themeOptionChip("深墨", selected: viewModel.themePrefs.textToneMode == "dark") {
                            viewModel.themePrefs.textToneMode = "dark"
                        }
                        themeOptionChip("浅白", selected: viewModel.themePrefs.textToneMode == "light") {
                            viewModel.themePrefs.textToneMode = "light"
                        }
                        themeOptionChip("自定义", selected: viewModel.themePrefs.textToneMode == "custom") {
                            viewModel.themePrefs.textToneMode = "custom"
                        }
                    }
                    if viewModel.themePrefs.textToneMode == "custom" {
                        ColorPicker(
                            "自定义文字颜色",
                            selection: Binding(
                                get: { Color(xiaoyaHex: viewModel.themePrefs.customTextHex) ?? palette.primaryInk },
                                set: { viewModel.themePrefs.customTextHex = $0.xiaoyaHexString }
                            ),
                            supportsOpacity: false
                        )
                        .font(.system(size: 14, weight: .medium))
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("主题强调色")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        if viewModel.themePrefs.accentMode == "custom" {
                            Button {
                                viewModel.themePrefs.accentMode = "auto"
                            } label: {
                                Text("跟随壁纸")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                            }
                            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach(NativeDesktopThemePreferences.accentSwatches) { swatch in
                            let active = viewModel.themePrefs.accentMode == "custom" && viewModel.themePrefs.customAccentHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                            Button {
                                viewModel.themePrefs.accentMode = "custom"
                                viewModel.themePrefs.customAccentHex = swatch.hex
                            } label: {
                                Circle()
                                    .fill(Color(xiaoyaHex: swatch.hex) ?? .green)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle().stroke(active ? Color.primary : Color.white.opacity(0.65), lineWidth: active ? 2.2 : 1)
                                    )
                            }
                            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, isSelected: active, shape: Circle(), showBackground: false, hoverScale: 1.12))
                            .help(swatch.name)
                        }
                        Spacer()
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { effectiveAccent },
                                set: {
                                    viewModel.themePrefs.accentMode = "custom"
                                    viewModel.themePrefs.customAccentHex = $0.xiaoyaHexString
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("玻璃质感")
                        .font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 6) {
                        themeOptionChip("浅色通透", selected: viewModel.themePrefs.glassTone == "light") {
                            viewModel.themePrefs.glassTone = "light"
                        }
                        themeOptionChip("极致清透", selected: viewModel.themePrefs.glassTone == "clear") {
                            viewModel.themePrefs.glassTone = "clear"
                        }
                        themeOptionChip("深色磨砂", selected: viewModel.themePrefs.glassTone == "dark") {
                            viewModel.themePrefs.glassTone = "dark"
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    func themeOptionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, isSelected: selected, shape: Capsule()))
    }
}
