import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

extension LiquidGlassDesktopPrototypeView {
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
                        .font(.system(size: 11, weight: .bold))
                    Text("控制中心")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(effectiveAccent)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
            Spacer()
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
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
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)

                    Text("·")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)

                    Text(updateController.currentVersion)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Text(isDebugBuild ? "调试" : "正式")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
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
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if viewModel.pendingSyncCount > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("待同步 \(viewModel.pendingSyncCount) 条学习记录")
                            .font(.system(size: 10.5, weight: .medium))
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
                    title: "家长入口",
                    subtitle: updateController.availableVersionSummary.map { "有新版本 \($0)" } ?? "管控与设置",
                    symbol: "lock.fill",
                    active: updateController.hasAvailableUpdate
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
                            .foregroundStyle(effectiveAccent)
                            .frame(width: 30, height: 30)
                            .background(effectiveAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("添加桌面组件")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("时钟 · 专注 · 小树 · 问生字 · 任务")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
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
                            .foregroundStyle(effectiveAccent)
                        Text("主题与壁纸")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text("全部设置")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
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
                                    .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? effectiveAccent : .secondary)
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
                        .foregroundStyle(effectiveAccent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("暗场待机时钟")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(focusService.standbyAutoEnabled ? "空闲 \(focusService.standbyIdleMinutes) 分钟自动进入" : "仅手动进入")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button {
                        closeTopMenus()
                        focusService.presentStandbyClock()
                    } label: {
                        Text("立即进入")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(effectiveAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(effectiveAccent.opacity(0.13), in: Capsule())
                    }
                    .buttonStyle(.plain)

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
                                    .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? effectiveAccent : .secondary)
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
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .foregroundStyle(active ? .white : effectiveAccent)
                    .frame(width: 30, height: 30)
                    .background(active ? effectiveAccent : effectiveAccent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                    Text(subtitle)
                        .font(.system(size: 10))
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
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let badge = trailingBadge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(tint)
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
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(effectiveAccent)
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
                                    .font(.system(size: 12, weight: .semibold))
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
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: true, cornerRadius: 10))

                    if hasLocalWallpaper {
                        Button {
                            viewModel.themePrefs.localWallpaperPath = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12, weight: .semibold))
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
                                .font(.system(size: 11.5, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(scrim * 100)))%")
                                .font(.system(size: 11, design: .monospaced))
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
                                .font(.system(size: 11.5, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(blur))) pt")
                                .font(.system(size: 11, design: .monospaced))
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
                        .font(.system(size: 12, weight: .semibold))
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
                        .font(.system(size: 11.5, weight: .medium))
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("主题强调色")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if viewModel.themePrefs.accentMode == "custom" {
                            Button {
                                viewModel.themePrefs.accentMode = "auto"
                            } label: {
                                Text("跟随壁纸")
                                    .font(.system(size: 11, weight: .medium))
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
                        .font(.system(size: 12, weight: .semibold))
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
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, isSelected: selected, shape: Capsule()))
    }
}
