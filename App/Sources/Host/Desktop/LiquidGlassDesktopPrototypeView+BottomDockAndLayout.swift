import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

struct DockTooltipTarget {
    let title: String
    let anchor: Anchor<CGRect>
}

struct DockTooltipTargets: PreferenceKey {
    static var defaultValue: [String: DockTooltipTarget] { [:] }

    static func reduce(value: inout [String: DockTooltipTarget], nextValue: () -> [String: DockTooltipTarget]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension LiquidGlassDesktopPrototypeView {
    @ViewBuilder
    var bottomDock: some View {
        let canChangeDock = viewModel.canEdit && viewModel.isEditing
        let hasChineseStudyPlugin = viewModel.apps.contains { $0.id == "chinese-dictation" }
        let visibleDockApps = viewModel.dockApps.filter { app in
            !(app.id == "homework-2" && canUseNativeHomework)
        }
        let dockContent = HStack(spacing: 12) {
            // Permanent leftmost core entry: 小芽作业台 (In-Process ExamCropKit)
            let examDotColor: Color = isExamCropMinimized
                ? Color(red: 0.98, green: 0.73, blue: 0.22)
                : (showExamCrop ? effectiveAccent : .clear)
            dockTile(
                id: "xiaoya-exam-crop",
                title: isExamCropMinimized ? "小芽作业台（已收起，点此恢复）" : "小芽作业台",
                dotColor: examDotColor,
                isRunning: showExamCrop || isExamCropMinimized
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

            // Independent OS entry: 学习资料 (Finder-style Learning Resources & Paper Reading)
            let lrDotColor: Color = isLearningResourcesMinimized
                ? Color(red: 0.98, green: 0.73, blue: 0.22)
                : (showLearningResources ? effectiveAccent : .clear)
            dockTile(
                id: "xiaoya-learning-resources",
                title: isLearningResourcesMinimized ? "学习资料（已收起，点此恢复）" : "学习资料",
                dotColor: lrDotColor,
                isRunning: showLearningResources || isLearningResourcesMinimized
            ) {
                openLearningResources(initialTab: .library)
            } icon: {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.56, blue: 0.44),
                                    Color(red: 0.09, green: 0.39, blue: 0.31)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                        )
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 34, height: 34)
            }
            .contextMenu {
                Button("打开学习资料库") { openLearningResources(initialTab: .library) }
                Button("今日纸书伴读") { openLearningResources(initialTab: .today) }
            }

            if !hasChineseStudyPlugin && canUseNativeChineseStudy {
                let csDotColor: Color = isChineseStudyMinimized
                    ? Color(red: 0.98, green: 0.73, blue: 0.22)
                    : (showChineseStudy ? effectiveAccent : .clear)
                dockTile(
                    id: "native-chinese-study-core",
                    title: isChineseStudyMinimized ? "小芽语文（已收起，点此恢复）" : "小芽语文",
                    dotColor: csDotColor,
                    isRunning: showChineseStudy || isChineseStudyMinimized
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
                .contextMenu {
                    Button("打开小芽语文") { openChineseStudy() }
                    Button("今日默写") { openChineseStudyQuickDictation() }
                    Button("录生词") { openChineseStudyQuickWordEntry() }
                }
            }

            let enDotColor: Color = isEnglishStudyMinimized
                ? Color(red: 0.98, green: 0.73, blue: 0.22)
                : (showEnglishStudy ? effectiveAccent : .clear)
            dockTile(
                id: "native-english-study-core",
                title: isEnglishStudyMinimized ? "小芽英语（已收起，点此恢复）" : "小芽英语",
                dotColor: enDotColor,
                isRunning: showEnglishStudy || isEnglishStudyMinimized
            ) {
                openEnglishStudy()
            } icon: {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.22, green: 0.56, blue: 0.85),
                                    Color(red: 0.14, green: 0.40, blue: 0.70)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                        )
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 34, height: 34)
            }
            .contextMenu {
                Button("打开小芽英语") { openEnglishStudy() }
                Button("背词卡片") { openEnglishStudy(initialScreen: .cards) }
                Button("今日默写") { openEnglishStudy(initialScreen: .dictation) }
            }

            ForEach(visibleDockApps) { app in
                let isMountedOnDesktop = viewModel.hasLiveApp(appId: app.id)
                let unifiedWebId = XiaoyaBuiltInAppID.webApp(id: app.id)
                let isWebWindowActive = windowManager.coordination.activePrimaryAppId == unifiedWebId
                let isWebWindowMinimized = windowManager.coordination.minimizedAppIds.contains(unifiedWebId)
                let isNativeOverlayActive =
                    (app.id == "chinese-dictation" && canUseNativeChineseStudy && showChineseStudy)
                let isNativeOverlayMinimized =
                    (app.id == "chinese-dictation" && canUseNativeChineseStudy && isChineseStudyMinimized)
                let isRunningWindow = isWebWindowActive || isWebWindowMinimized || isNativeOverlayActive || isNativeOverlayMinimized
                let isMinimizedWindow = isWebWindowMinimized || isNativeOverlayMinimized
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
                    if let iconURL = app.iconFileURL, let img = viewModel.cachedImage(at: iconURL) {
                        Image(nsImage: img).resizable().scaledToFit().frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "app.fill").font(.system(size: 26))
                    }
                }
                .contextMenu {
                    if app.id == "chinese-dictation" && canUseNativeChineseStudy {
                        Button("打开小芽语文") { openChineseStudy() }
                        Button("今日默写") { openChineseStudyQuickDictation() }
                        Button("录生词") { openChineseStudyQuickWordEntry() }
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
    }

    @ViewBuilder
    func dockFloatingOverlay(targets: [String: DockTooltipTarget]) -> some View {
        GeometryReader { geometry in
            let activeQuickId = hoveredDockQuickMenuId
            ZStack {
                if let quickId = activeQuickId,
                   isChineseStudyDockTile(quickId),
                   let target = targets[quickId] {
                    let bounds = geometry[target.anchor]
                    let fanWidth: CGFloat = 176
                    let fanHeight: CGFloat = 126
                    // Align the right-side icon column dead-center above the Dock icon (just like macOS Fan Stacks)
                    let idealCenterX = bounds.midX - 61
                    let clampedX = min(max(idealCenterX, fanWidth * 0.5 + 12), max(fanWidth * 0.5 + 12, geometry.size.width - fanWidth * 0.5 - 12))
                    ChineseStudyDockFanStackView(
                        onTodayDictation: {
                            dabingPet.showMenuPopover = false
                            openChineseStudyQuickDictation()
                        },
                        onAddWords: {
                            dabingPet.showMenuPopover = false
                            openChineseStudyQuickWordEntry()
                        },
                        onHoverChange: { inside in
                            if inside {
                                dockQuickMenuCloseTask?.cancel()
                                dockQuickMenuCloseTask = nil
                                hoveredDockQuickMenuId = quickId
                                hoveredDockAppId = quickId
                            } else {
                                scheduleDockQuickMenuClose(expectedId: quickId)
                            }
                        }
                    )
                    .frame(width: fanWidth, height: fanHeight)
                    .position(x: clampedX, y: bounds.minY - fanHeight * 0.5 + 2)
                    .id("fan-\(quickId)")
                    .transition(.opacity)
                } else if let id = hoveredDockAppId,
                          !isChineseStudyDockTile(id),
                          let target = targets[id] {
                    let bounds = geometry[target.anchor]
                    Text(target.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(red: 0.09, green: 0.15, blue: 0.12).opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
                        .fixedSize()
                        .position(x: bounds.midX, y: bounds.minY - 19)
                        .id(id)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.16), value: hoveredDockAppId)
            .animation(.easeInOut(duration: 0.16), value: hoveredDockQuickMenuId)
        }
        .allowsHitTesting(hoveredDockQuickMenuId != nil)
    }

    private func isChineseStudyDockTile(_ id: String) -> Bool {
        canUseNativeChineseStudy && (id == "native-chinese-study-core" || id == "chinese-dictation")
    }

    private func handleDockTileHover(id: String, inside: Bool) {
        if inside {
            dockQuickMenuCloseTask?.cancel()
            dockQuickMenuCloseTask = nil
            hoveredDockAppId = id
            if isChineseStudyDockTile(id) {
                hoveredDockQuickMenuId = id
            } else {
                hoveredDockQuickMenuId = nil
            }
        } else if isChineseStudyDockTile(id) {
            scheduleDockQuickMenuClose(expectedId: id)
        } else if hoveredDockAppId == id {
            hoveredDockAppId = nil
        }
    }

    private func scheduleDockQuickMenuClose(expectedId: String) {
        dockQuickMenuCloseTask?.cancel()
        dockQuickMenuCloseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(190))
            guard !Task.isCancelled else { return }
            if hoveredDockQuickMenuId == expectedId {
                hoveredDockQuickMenuId = nil
            }
            if hoveredDockAppId == expectedId {
                hoveredDockAppId = nil
            }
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
                handleDockTileHover(id: id, inside: inside)
            }
            .anchorPreference(key: DockTooltipTargets.self, value: .bounds) { anchor in
                [id: DockTooltipTarget(title: title, anchor: anchor)]
            }
            .onDisappear {
                if hoveredDockAppId == id { hoveredDockAppId = nil }
                if hoveredDockQuickMenuId == id { hoveredDockQuickMenuId = nil }
            }

            Circle().fill(dotColor).frame(width: isRunning ? 5.5 : 4.5, height: isRunning ? 5.5 : 4.5)
        }
    }

    // MARK: - Little Forest Transition Choreography

    func openLittleForest() {
        guard !showLittleForest else { return }
        closeTopMenus()
        dabingPet.beginEnterLittleForest()
        withAnimation(.easeOut(duration: 0.26)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.littleForest)
        }
    }

    func closeLittleForest() {
        guard showLittleForest || dabingPet.isTransitioningForest else { return }
        withAnimation(.easeInOut(duration: 0.24)) {
            windowManager.close(appId: XiaoyaBuiltInAppID.littleForest)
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

    func updateWidgetSettings(widgetId: String, patch: [String: JSONValue], silent: Bool = false) {
        var didChange = false
        let nextWidgets = viewModel.layout.widgets.map { w -> DesktopWidgetInstance in
            guard w.id == widgetId else { return w }
            var merged = w.settings
            for (k, v) in patch {
                if merged[k] != v {
                    didChange = true
                    merged[k] = v
                }
            }
            guard didChange else { return w }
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
        guard didChange else { return }
        let updated = viewModel.preservingReferenceGrid(widgets: nextWidgets)
        persistLayout(updated, silent: silent)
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
                let settings = XiaoyaDesktopWidgetRegistry.defaultSettings(for: type)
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

    func persistLayout(_ candidate: DesktopLayout, silent: Bool = false) {
        do {
            try DesktopLayoutValidator.validate(candidate)
            if viewModel.layout != candidate {
                viewModel.layout = candidate
            }
            onSaveLayout(candidate, silent)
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
        let visible = !viewModel.isEditing && !isImmersiveFocusVisible && !windowManager.coordination.blocksEmbeddedWebWidgets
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

/// Authentic macOS Dock Fan Stack quick-action popup rising directly out of the 「小芽语文」 Dock icon.
private struct ChineseStudyDockFanStackView: View {
    let onTodayDictation: () -> Void
    let onAddWords: () -> Void
    let onHoverChange: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false
    @State private var hoveredIdx: Int? = nil

    private struct FanAction: Identifiable {
        let id: Int
        let title: String
        let systemImage: String
        let colors: [Color]
        let angle: Double
        let arcOffsetX: CGFloat
        let pitchY: CGFloat
        let action: () -> Void
    }

    private var fanActions: [FanAction] {
        [
            FanAction(
                id: 0,
                title: "今日默写",
                systemImage: "play.fill",
                colors: [Color(red: 0.13, green: 0.67, blue: 0.50), Color(red: 0.08, green: 0.50, blue: 0.39)],
                angle: -1.8,
                arcOffsetX: 0,
                pitchY: 0,
                action: onTodayDictation
            ),
            FanAction(
                id: 1,
                title: "录生词",
                systemImage: "mic.fill",
                colors: [Color(red: 0.96, green: 0.57, blue: 0.21), Color(red: 0.84, green: 0.40, blue: 0.15)],
                angle: -5.4,
                arcOffsetX: -6,
                pitchY: -50,
                action: onAddWords
            )
        ]
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // Invisible vertical hover bridge connecting the Dock icon smoothly to both fanned rows
            Color.clear
                .frame(width: 148, height: 122)
                .contentShape(Rectangle())

            ForEach(fanActions) { item in
                let isRowHovered = hoveredIdx == item.id
                Button(action: item.action) {
                    HStack(spacing: 10) {
                        // Left: Iconic macOS frosted white Liquid Glass label pill
                        Text(item.title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.10, green: 0.16, blue: 0.14))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6.5)
                            .background(
                                Capsule()
                                    .fill(.ultraThinMaterial)
                                    .overlay(
                                        Capsule()
                                            .fill(Color.white.opacity(isRowHovered ? 0.82 : 0.68))
                                    )
                            )
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(isRowHovered ? 0.98 : 0.85), lineWidth: 1)
                            )
                            .shadow(
                                color: .black.opacity(isRowHovered ? 0.20 : 0.14),
                                radius: isRowHovered ? 12 : 8,
                                y: isRowHovered ? 5 : 3
                            )

                        // Right: Tactile glossy rounded-square icon badge (aligned above Dock icon)
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: item.colors,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.32), Color.clear],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(Color.white.opacity(isRowHovered ? 0.72 : 0.36), lineWidth: 1)
                            Image(systemName: item.systemImage)
                                .font(.system(size: 16.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 38, height: 38)
                        .shadow(
                            color: (item.colors.first ?? .black).opacity(isRowHovered ? 0.42 : 0.28),
                            radius: isRowHovered ? 11 : 7,
                            y: isRowHovered ? 5 : 3
                        )
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover { inside in
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.76)) {
                        hoveredIdx = inside ? item.id : (hoveredIdx == item.id ? nil : hoveredIdx)
                    }
                }
                .rotationEffect(
                    .degrees(isExpanded ? (isRowHovered ? item.angle * 0.4 : item.angle) : 0),
                    anchor: .trailing
                )
                .scaleEffect(
                    isExpanded ? (isRowHovered ? 1.07 : 1.0) : 0.42,
                    anchor: .bottomTrailing
                )
                .offset(
                    x: isExpanded ? (item.arcOffsetX + (isRowHovered ? -3 : 0)) : 0,
                    y: isExpanded ? (item.pitchY - 16) : 26
                )
                .opacity(isExpanded ? 1 : 0)
                .animation(
                    reduceMotion
                        ? .easeOut(duration: 0.14)
                        : .spring(response: 0.34, dampingFraction: 0.72).delay(Double(item.id) * 0.045),
                    value: isExpanded
                )
                .padding(.trailing, 8)
            }
        }
        .onHover { inside in
            onHoverChange(inside)
        }
        .onAppear {
            isExpanded = true
        }
    }
}
