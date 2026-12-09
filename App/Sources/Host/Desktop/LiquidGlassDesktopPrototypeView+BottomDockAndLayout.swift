import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

private struct DockTooltipTarget {
    let title: String
    let anchor: Anchor<CGRect>
}

private struct DockTooltipTargets: PreferenceKey {
    static var defaultValue: [String: DockTooltipTarget] { [:] }

    static func reduce(value: inout [String: DockTooltipTarget], nextValue: () -> [String: DockTooltipTarget]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension LiquidGlassDesktopPrototypeView {
    @ViewBuilder
    var bottomDock: some View {
        let canChangeDock = viewModel.canEdit && viewModel.isEditing
        let hasHomeworkPlugin = viewModel.apps.contains { $0.id == "homework-2" }
        let hasChineseStudyPlugin = viewModel.apps.contains { $0.id == "chinese-dictation" }
        let dockContent = HStack(spacing: 12) {
            // Permanent leftmost core entry: 小芽作业台 (XiaoyaExamCrop)
            dockTile(
                id: "xiaoya-exam-crop",
                title: "小芽作业台",
                dotColor: examCropTool.isToolRunning ? effectiveAccent : .clear,
                isRunning: examCropTool.isToolRunning
            ) {
                onOpenExamCrop()
            } icon: {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.11, green: 0.67, blue: 0.52),
                                    Color(red: 0.05, green: 0.45, blue: 0.37)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                        )
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 17.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 34, height: 34)
            }

            if !hasHomeworkPlugin && canUseNativeHomework {
                dockTile(
                    id: "native-homework-core",
                    title: "记作业",
                    dotColor: showHomeworkComposer ? effectiveAccent : .clear,
                    isRunning: showHomeworkComposer
                ) {
                    openHomeworkComposer()
                } icon: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.24, green: 0.56, blue: 0.96),
                                        Color(red: 0.14, green: 0.39, blue: 0.80)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                            )
                        Image(systemName: "checklist")
                            .font(.system(size: 17.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 34, height: 34)
                }
            }

            if !hasChineseStudyPlugin && canUseNativeChineseStudy {
                dockTile(
                    id: "native-chinese-study-core",
                    title: "小芽语文",
                    dotColor: showChineseStudy ? effectiveAccent : .clear,
                    isRunning: showChineseStudy
                ) {
                    openChineseStudy()
                } icon: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.95, green: 0.56, blue: 0.20),
                                        Color(red: 0.82, green: 0.38, blue: 0.14)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                            )
                        Image(systemName: "pencil.and.outline")
                            .font(.system(size: 17.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 34, height: 34)
                }
            }

            ForEach(viewModel.dockApps) { app in
                let isMountedOnDesktop = viewModel.hasLiveApp(appId: app.id)
                let isNativeOverlayActive =
                    (app.id == "chinese-dictation" && canUseNativeChineseStudy && showChineseStudy)
                    || (app.id == "homework-2" && canUseNativeHomework && showHomeworkComposer)
                let isRunningWindow = viewModel.activeAppWindowId == app.id || isNativeOverlayActive
                let isMinimizedWindow = viewModel.activeAppWindowId == app.id && viewModel.isAppWindowMinimized
                let title = isMinimizedWindow ? "\(app.manifest.name)（已收起，点此恢复）" : app.manifest.name
                let dotColor = isMinimizedWindow ? Color(red: 0.98, green: 0.73, blue: 0.22)
                    : ((isRunningWindow || isMountedOnDesktop) ? effectiveAccent : .clear)

                dockTile(id: app.id, title: title, dotColor: dotColor, isRunning: isRunningWindow) {
                    if app.id == "homework-2" && canUseNativeHomework {
                        openHomeworkComposer()
                    } else if app.id == "chinese-dictation" && canUseNativeChineseStudy {
                        openChineseStudy()
                    } else {
                        onOpenApp(app.id, nil)
                    }
                } icon: {
                    if let iconURL = app.iconFileURL, let img = NSImage(contentsOf: iconURL) {
                        Image(nsImage: img).resizable().scaledToFit().frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "app.fill").font(.system(size: 26))
                    }
                }
            }

            ForEach(nativeDock.shortcuts) { shortcut in
                let isRunning = nativeDock.activeShortcutID == shortcut.id
                dockTile(id: "native-\(shortcut.id)", title: shortcut.name,
                         dotColor: isRunning ? effectiveAccent : .clear, isRunning: isRunning) {
                    onNativeDockCommand(.open(shortcut.id))
                } icon: {
                    Image(nsImage: nativeDock.icon(for: shortcut)).resizable().scaledToFit().frame(width: 34, height: 34)
                }
                .contextMenu {
                    if canChangeDock {
                        Button("从 Dock 移除", role: .destructive) { onNativeDockCommand(.remove(shortcut.id)) }
                        Button("启用关闭窗口后返回小芽") { onNativeDockCommand(.enableWindowTracking) }
                    }
                }
            }

            if canChangeDock {
                dockTile(id: "native-dock-add", title: "添加本机应用") {
                    onNativeDockCommand(.add)
                } icon: {
                    Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)

        let fittingDock = ViewThatFits(in: .horizontal) {
            dockContent.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal) { dockContent }
                .frame(height: 76)
                .scrollIndicators(.hidden)
        }
        Group {
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 18) {
                    fittingDock
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            } else {
                fittingDock
                    .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .overlayPreferenceValue(DockTooltipTargets.self) { targets in
            GeometryReader { geometry in
                ZStack {
                    if let id = hoveredDockAppId, let target = targets[id] {
                        let bounds = geometry[target.anchor]
                        Text(target.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(red: 0.09, green: 0.15, blue: 0.12).opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
                            .fixedSize()
                            .position(x: bounds.midX, y: bounds.minY - 19)
                            .id(id)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.16), value: hoveredDockAppId)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    func dockTile<Icon: View>(
        id: String, title: String, dotColor: Color = .clear, isRunning: Bool = false,
        action: @escaping () -> Void, @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isHovered = hoveredDockAppId == id
        return VStack(spacing: 4) {
            Button {
                dabingPet.showMenuPopover = false
                action()
            } label: {
                icon().frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 15, style: .continuous), interactive: true)
            .scaleEffect(isHovered ? 1.12 : 1.0)
            .offset(y: isHovered ? -4 : 0)
            .animation(XiaoyaMotion.playful, value: isHovered)
            .xiaoyaPointerHover { inside in
                hoveredDockAppId = inside ? id : (hoveredDockAppId == id ? nil : hoveredDockAppId)
            }
            .anchorPreference(key: DockTooltipTargets.self, value: .bounds) { anchor in
                [id: DockTooltipTarget(title: title, anchor: anchor)]
            }
            .onDisappear {
                if hoveredDockAppId == id { hoveredDockAppId = nil }
            }

            Circle().fill(dotColor).frame(width: isRunning ? 5.5 : 4.5, height: isRunning ? 5.5 : 4.5)
        }
    }

    // MARK: - Little Forest Transition Choreography

    func openLittleForest() {
        guard !showLittleForest else { return }
        dabingPet.beginEnterLittleForest()
        withAnimation(.easeOut(duration: 0.26)) {
            showLittleForest = true
        }
    }

    func closeLittleForest() {
        guard showLittleForest || dabingPet.isTransitioningForest else { return }
        withAnimation(.easeInOut(duration: 0.24)) {
            showLittleForest = false
        }
        dabingPet.beginExitLittleForest()
    }

    // MARK: - Layout Actions & Persistence

    func toggleEditingMode() {
        let next = !viewModel.isEditing
        viewModel.isEditing = next
        if !next {
            closeTopMenus()
            activeDrag = nil
        }
        onSetEditing(next)
    }

    func updateWallpaperPreset(_ presetId: String) {
        viewModel.themePrefs.localWallpaperPath = nil
        let updated = viewModel.preservingReferenceGrid(wallpaper: .preset(id: presetId))
        persistLayout(updated)
    }

    func updateWallpaperBackdrop(scrimOpacity: Double, blurRadius: Double) {
        let clampedScrim = min(WallpaperBackdrop.maxScrimOpacity, max(0, scrimOpacity))
        let clampedBlur = min(WallpaperBackdrop.maxBlurRadius, max(0, blurRadius))
        let updated = viewModel.preservingReferenceGrid(
            wallpaperBackdrop: WallpaperBackdrop(scrimOpacity: clampedScrim, blurRadius: clampedBlur)
        )
        persistLayout(updated)
    }

    func updateWidgetSettings(widgetId: String, patch: [String: JSONValue]) {
        let nextWidgets = viewModel.layout.widgets.map { w -> DesktopWidgetInstance in
            guard w.id == widgetId else { return w }
            var merged = w.settings
            for (k, v) in patch {
                merged[k] = v
            }
            return DesktopWidgetInstance(
                id: w.id,
                type: w.type,
                col: w.col,
                row: w.row,
                colSpan: w.colSpan,
                rowSpan: w.rowSpan,
                settings: merged
            )
        }
        let updated = viewModel.preservingReferenceGrid(widgets: nextWidgets)
        persistLayout(updated)
    }

    func commitWidgetMutation(widgetId: String, col: Int, row: Int, colSpan: Int, rowSpan: Int) {
        let projected = viewModel.projectedWidgets(cols: gridCols, rows: gridRows)
        let nextWidgets = projected.map { w -> DesktopWidgetInstance in
            guard w.id == widgetId else { return w }
            return DesktopWidgetInstance(
                id: w.id,
                type: w.type,
                col: col,
                row: row,
                colSpan: colSpan,
                rowSpan: rowSpan,
                settings: w.settings
            )
        }
        let updated = viewModel.normalizedForSave(widgets: nextWidgets, gridCols: gridCols, gridRows: gridRows)
        persistLayout(updated)
    }

    func removeWidget(id: String) {
        let nextWidgets = viewModel.layout.widgets.filter { $0.id != id }
        let updated = viewModel.preservingReferenceGrid(widgets: nextWidgets)
        persistLayout(updated)
    }

    func addBuiltInWidget(type: String) {
        guard let entry = NativeDesktopViewModel.catalogEntry(for: type) else { return }
        if !entry.allowMultiple && viewModel.hasWidget(type: type) { return }
        let sizesToTry = [
            entry.defaultSize,
            DesktopWidgetSize(colSpan: entry.minColSpan, rowSpan: entry.minRowSpan),
        ]
        let currentWidgets = viewModel.projectedWidgets(cols: gridCols, rows: gridRows)
        for size in sizesToTry {
            if let slot = NativeDesktopViewModel.findOpenSlot(
                colSpan: size.colSpan,
                rowSpan: size.rowSpan,
                gridCols: gridCols,
                gridRows: gridRows,
                existing: currentWidgets
            ) {
                let settings: [String: JSONValue]
                if type == "clock" {
                    settings = ["showGreeting": .bool(true), "clockStyle": .string("digital"), "surface": .string("glass"), "showSeconds": .bool(false)]
                } else if type == "my-tree" {
                    settings = ["surface": .string("clear"), "showBadge": .bool(true)]
                } else if type == "hanzi-helper" {
                    settings = ["surface": .string("glass")]
                } else if type == "qt-timer" {
                    settings = ["alarmEnabled": .bool(true)]
                } else {
                    settings = ["mode": .string("countdown"), "defaultMinutes": .number(25), "shortBreakMinutes": .number(5), "longBreakMinutes": .number(15), "focusTag": .string("专注学习"), "surface": .string("glass")]
                }
                let instance = DesktopWidgetInstance(
                    id: "widget-\(type)-\(UUID().uuidString.prefix(8).lowercased())",
                    type: type,
                    col: slot.col,
                    row: slot.row,
                    colSpan: size.colSpan,
                    rowSpan: size.rowSpan,
                    settings: settings
                )
                let updated = viewModel.normalizedForSave(
                    widgets: currentWidgets + [instance],
                    gridCols: gridCols,
                    gridRows: gridRows
                )
                closeTopMenus()
                persistLayout(updated)
                return
            }
        }
        viewModel.showNotice("桌面剩余空间不足，请先腾出空位", isError: true)
    }

    func addSummaryCardWidget(app: DiscoveredAppEntry) {
        guard !viewModel.hasSummaryCard(appId: app.id),
              let entry = NativeDesktopViewModel.catalogEntry(for: "app-summary") else { return }
        let sizesToTry = [
            entry.defaultSize,
            DesktopWidgetSize(colSpan: entry.minColSpan, rowSpan: entry.minRowSpan),
        ]
        let currentWidgets = viewModel.projectedWidgets(cols: gridCols, rows: gridRows)
        for size in sizesToTry {
            if let slot = NativeDesktopViewModel.findOpenSlot(
                colSpan: size.colSpan,
                rowSpan: size.rowSpan,
                gridCols: gridCols,
                gridRows: gridRows,
                existing: currentWidgets
            ) {
                let instance = DesktopWidgetInstance(
                    id: "widget-card-\(UUID().uuidString.prefix(8).lowercased())",
                    type: "app-summary",
                    col: slot.col,
                    row: slot.row,
                    colSpan: size.colSpan,
                    rowSpan: size.rowSpan,
                    settings: ["appId": .string(app.id), "surface": .string("glass")]
                )
                let updated = viewModel.normalizedForSave(
                    widgets: currentWidgets + [instance],
                    gridCols: gridCols,
                    gridRows: gridRows
                )
                closeTopMenus()
                persistLayout(updated)
                return
            }
        }
        viewModel.showNotice("桌面剩余空间不足以放入「\(app.manifest.name)」原生卡片", isError: true)
    }

    func addLiveAppWidget(app: DiscoveredAppEntry) {
        guard !viewModel.hasLiveApp(appId: app.id),
              viewModel.currentLiveAppCount < DesktopLayout.maxLiveAppWidgets,
              let entry = NativeDesktopViewModel.catalogEntry(for: "live-app") else { return }

        let defaultW = min(entry.maxColSpan, max(entry.minColSpan, app.manifest.desktopWidget?.defaultColSpan ?? entry.defaultSize.colSpan))
        let defaultH = min(entry.maxRowSpan, max(entry.minRowSpan, app.manifest.desktopWidget?.defaultRowSpan ?? entry.defaultSize.rowSpan))
        let minW = min(entry.maxColSpan, max(entry.minColSpan, app.manifest.desktopWidget?.minColSpan ?? entry.minColSpan))
        let minH = min(entry.maxRowSpan, max(entry.minRowSpan, app.manifest.desktopWidget?.minRowSpan ?? entry.minRowSpan))

        let sizesToTry = [
            DesktopWidgetSize(colSpan: defaultW, rowSpan: defaultH),
            DesktopWidgetSize(colSpan: minW, rowSpan: minH),
        ]
        let currentWidgets = viewModel.projectedWidgets(cols: gridCols, rows: gridRows)
        for size in sizesToTry {
            if let slot = NativeDesktopViewModel.findOpenSlot(
                colSpan: size.colSpan,
                rowSpan: size.rowSpan,
                gridCols: gridCols,
                gridRows: gridRows,
                existing: currentWidgets
            ) {
                let instance = DesktopWidgetInstance(
                    id: "widget-live-\(UUID().uuidString.prefix(8).lowercased())",
                    type: "live-app",
                    col: slot.col,
                    row: slot.row,
                    colSpan: size.colSpan,
                    rowSpan: size.rowSpan,
                    settings: ["appId": .string(app.id), "surface": .string("glass")]
                )
                let updated = viewModel.normalizedForSave(
                    widgets: currentWidgets + [instance],
                    gridCols: gridCols,
                    gridRows: gridRows
                )
                closeTopMenus()
                persistLayout(updated)
                return
            }
        }
        viewModel.showNotice("桌面剩余空间不足以放入「\(app.manifest.name)」", isError: true)
    }

    func persistLayout(_ candidate: DesktopLayout) {
        do {
            try DesktopLayoutValidator.validate(candidate)
            viewModel.layout = candidate
            onSaveLayout(candidate)
        } catch {
            viewModel.showNotice("布局校验未通过：\(error.localizedDescription)", isError: true)
        }
    }

    func updateStageGeometry(frameInRoot: CGRect, offsetX: CGFloat, offsetY: CGFloat, cols: Int, rows: Int) {
        let gridOriginRect = CGRect(
            x: frameInRoot.minX + offsetX,
            y: frameInRoot.minY + offsetY,
            width: CGFloat(cols) * cellSize,
            height: CGFloat(rows) * cellSize
        )
        if gridCols != cols { gridCols = cols }
        if gridRows != rows { gridRows = rows }
        if stageFrameInRoot != gridOriginRect {
            stageFrameInRoot = gridOriginRect
        }
    }

    func syncEmbeddedSlotsIfNeeded(force: Bool = false) {
        guard stageFrameInRoot.width > 0, stageFrameInRoot.height > 0 else { return }
        let visible = !viewModel.isEditing && !showCastReceiver && !isImmersiveFocusVisible
        let projected = viewModel.projectedWidgets(cols: gridCols, rows: gridRows)
        let slots: [NativeEmbeddedSlotRequest] = projected.compactMap { widget in
            guard widget.type == "live-app",
                  let appId = widget.settings["appId"]?.stringValue else { return nil }
            let frame = EmbeddedWidgetFrame(
                x: Double(stageFrameInRoot.minX + CGFloat(widget.col) * cellSize),
                y: Double(stageFrameInRoot.minY + CGFloat(widget.row) * cellSize),
                width: Double(CGFloat(widget.colSpan) * cellSize),
                height: Double(CGFloat(widget.rowSpan) * cellSize),
                cornerRadius: 24
            )
            return NativeEmbeddedSlotRequest(widgetId: widget.id, appId: appId, frame: frame)
        }
        if !force && lastSyncedVisible == visible && lastSyncedSlots == slots {
            return
        }
        lastSyncedVisible = visible
        lastSyncedSlots = slots
        onSyncEmbeddedWidgets(visible, slots)
    }
}
