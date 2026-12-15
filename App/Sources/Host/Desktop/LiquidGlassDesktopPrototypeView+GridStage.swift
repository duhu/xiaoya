import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

extension LiquidGlassDesktopPrototypeView {
    var gridStage: some View {
        GeometryReader { proxy in
            let frameInRoot = proxy.frame(in: .named("desktopRoot"))
            let cols = max(24, min(DesktopLayout.maxGridCells, Int(floor(proxy.size.width / cellSize))))
            let rows = max(16, min(DesktopLayout.maxGridCells, Int(floor(proxy.size.height / cellSize))))
            let canvasWidth = CGFloat(cols) * cellSize
            let canvasHeight = CGFloat(rows) * cellSize
            let offsetX = floor((proxy.size.width - canvasWidth) / 2)
            let offsetY = floor((proxy.size.height - canvasHeight) / 2)

            let renderedWidgets = viewModel.projectedWidgets(cols: cols, rows: rows)

            ZStack(alignment: .topLeading) {
                if viewModel.isEditing {
                    dotGridOverlay(cols: cols, rows: rows)
                        .frame(width: canvasWidth, height: canvasHeight)
                        .allowsHitTesting(false)
                }

                if let drag = activeDrag {
                    alignmentGuidesOverlay(drag: drag, widgets: renderedWidgets, cols: cols, rows: rows)
                        .frame(width: canvasWidth, height: canvasHeight)
                        .allowsHitTesting(false)
                        .zIndex(40)

                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill((drag.isValid ? Color.green : Color.red).opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(
                                    (drag.isValid ? Color.green : Color.red).opacity(0.82),
                                    style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                                )
                        )
                        .overlay(alignment: .topTrailing) {
                            Text("\(drag.previewColSpan)×\(drag.previewRowSpan)")
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background((drag.isValid ? Color.green : Color.red).opacity(0.85), in: Capsule())
                                .padding(8)
                        }
                        .frame(
                            width: CGFloat(drag.previewColSpan) * cellSize,
                            height: CGFloat(drag.previewRowSpan) * cellSize
                        )
                        .offset(
                            x: CGFloat(drag.previewCol) * cellSize,
                            y: CGFloat(drag.previewRow) * cellSize
                        )
                        .allowsHitTesting(false)
                }

                ForEach(renderedWidgets, id: \.id) { widget in
                    widgetCell(widget: widget, allWidgets: renderedWidgets, cols: cols, rows: rows)
                }
            }
            .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)
            .coordinateSpace(name: "gridCanvas")
            .offset(x: offsetX, y: offsetY)
            .onAppear {
                updateStageGeometry(frameInRoot: frameInRoot, offsetX: offsetX, offsetY: offsetY, cols: cols, rows: rows)
            }
            .onChange(of: proxy.size) { _, _ in
                updateStageGeometry(frameInRoot: frameInRoot, offsetX: offsetX, offsetY: offsetY, cols: cols, rows: rows)
            }
            .onChange(of: frameInRoot) { _, newFrame in
                updateStageGeometry(frameInRoot: newFrame, offsetX: offsetX, offsetY: offsetY, cols: cols, rows: rows)
            }
        }
    }

    func alignmentGuidesOverlay(drag: ActiveWidgetDrag, widgets: [DesktopWidgetInstance], cols: Int, rows: Int) -> some View {
        let dragLeft = Double(drag.previewCol)
        let dragRight = Double(drag.previewCol + drag.previewColSpan)
        let dragCenterX = dragLeft + Double(drag.previewColSpan) / 2.0
        let dragTop = Double(drag.previewRow)
        let dragBottom = Double(drag.previewRow + drag.previewRowSpan)
        let dragCenterY = dragTop + Double(drag.previewRowSpan) / 2.0

        var verticalGuides: Set<Double> = []
        var horizontalGuides: Set<Double> = []

        // Canvas center guides
        let canvasCenterX = Double(cols) / 2.0
        let canvasCenterY = Double(rows) / 2.0
        if abs(dragCenterX - canvasCenterX) <= 0.5 {
            verticalGuides.insert(dragCenterX)
        }
        if abs(dragCenterY - canvasCenterY) <= 0.5 {
            horizontalGuides.insert(dragCenterY)
        }

        // Other widgets edge & center alignment guides
        for other in widgets where other.id != drag.widgetId {
            let oLeft = Double(other.col)
            let oRight = Double(other.col + other.colSpan)
            let oCenterX = oLeft + Double(other.colSpan) / 2.0
            let oTop = Double(other.row)
            let oBottom = Double(other.row + other.rowSpan)
            let oCenterY = oTop + Double(other.rowSpan) / 2.0

            for x in [dragLeft, dragRight] where x == oLeft || x == oRight {
                verticalGuides.insert(x)
            }
            if abs(dragCenterX - oCenterX) <= 0.25 {
                verticalGuides.insert(oCenterX)
            }
            for y in [dragTop, dragBottom] where y == oTop || y == oBottom {
                horizontalGuides.insert(y)
            }
            if abs(dragCenterY - oCenterY) <= 0.25 {
                horizontalGuides.insert(oCenterY)
            }
        }

        let lineColor = drag.isValid ? effectiveAccent : Color.red
        let sortedV = verticalGuides.sorted()
        let sortedH = horizontalGuides.sorted()

        return Canvas { context, size in
            let haloStyle = StrokeStyle(lineWidth: 3.0, lineCap: .round)
            let guideStyle = StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [5, 4])

            for col in sortedV {
                let x = CGFloat(col) * cellSize
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(Color.white.opacity(0.45)), style: haloStyle)
                context.stroke(path, with: .color(lineColor.opacity(0.95)), style: guideStyle)
            }

            for row in sortedH {
                let y = CGFloat(row) * cellSize
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(Color.white.opacity(0.45)), style: haloStyle)
                context.stroke(path, with: .color(lineColor.opacity(0.95)), style: guideStyle)
            }
        }
    }

    func dotGridOverlay(cols: Int, rows: Int) -> some View {
        Canvas { context, size in
            let dotColor = Color.white.opacity(0.26)
            let majorColor = Color.white.opacity(0.46)
            for row in 0...rows {
                for col in 0...cols {
                    let isMajor = (col % 4 == 0 && row % 4 == 0)
                    let radius: CGFloat = isMajor ? 1.5 : 0.9
                    let x = CGFloat(col) * cellSize
                    let y = CGFloat(row) * cellSize
                    guard x <= size.width + 1, y <= size.height + 1 else { continue }
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(isMajor ? majorColor : dotColor))
                }
            }
        }
    }

    @ViewBuilder
    func widgetCell(widget: DesktopWidgetInstance, allWidgets: [DesktopWidgetInstance], cols: Int, rows: Int) -> some View {
        let isBeingDragged = activeDrag?.widgetId == widget.id
        let isResizing = isBeingDragged && activeDrag?.mode == .resize
        let isMoving = isBeingDragged && activeDrag?.mode == .move

        let baseWidth = CGFloat(widget.colSpan) * cellSize
        let baseHeight = CGFloat(widget.rowSpan) * cellSize
        let isExpandedTimerReview = (widget.type == "timer" && !viewModel.isEditing && focusService.screen == .review)
        let stageW = CGFloat(cols) * cellSize
        let stageH = CGFloat(rows) * cellSize
        let reviewWidth = min(max(baseWidth, 516), max(baseWidth, stageW - 12))
        let reviewHeight = min(max(baseHeight, 382), max(baseHeight, stageH - 12))
        let displayWidth = isResizing
            ? CGFloat(activeDrag?.previewColSpan ?? widget.colSpan) * cellSize
            : (isExpandedTimerReview ? reviewWidth : baseWidth)
        let displayHeight = isResizing
            ? CGFloat(activeDrag?.previewRowSpan ?? widget.rowSpan) * cellSize
            : (isExpandedTimerReview ? reviewHeight : baseHeight)
        let dragOffset = isMoving ? (activeDrag?.translation ?? .zero) : .zero
        let rawX = CGFloat(widget.col) * cellSize
        let rawY = CGFloat(widget.row) * cellSize
        let resolvedX = isExpandedTimerReview ? min(rawX, max(0, stageW - displayWidth)) : rawX
        let resolvedY = isExpandedTimerReview ? min(rawY, max(0, stageH - displayHeight)) : rawY

        ZStack(alignment: .topLeading) {
            widgetBody(widget: widget, width: displayWidth, height: displayHeight)
                .allowsHitTesting(!viewModel.isEditing)

            if viewModel.isEditing {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        isBeingDragged ? palette.accent.opacity(0.9) : Color.white.opacity(0.55),
                        lineWidth: isBeingDragged ? 2 : 1.2
                    )
                    .allowsHitTesting(false)

                Color.clear
                    .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .gesture(moveGesture(for: widget, allWidgets: allWidgets, cols: cols, rows: rows))

                // Top-left delete button
                Button {
                    removeWidget(id: widget.id)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color.red.opacity(0.88), in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                }
                .buttonStyle(.plain)
                .offset(x: -7, y: -7)
                .help("移除组件")

                // Top-right quick style controls for clock widget
                if widget.type == "clock" {
                    HStack(spacing: 4) {
                        let style = widget.settings["clockStyle"]?.stringValue ?? "digital"
                        let surface = widget.settings["surface"]?.stringValue ?? "glass"
                        let styleLabel = style == "analog" ? "表盘" : (style == "flip" ? "翻页" : "数字")

                        Button(styleLabel) {
                            let nextStyle: String = {
                                switch style {
                                case "digital": return "flip"
                                case "flip": return "analog"
                                default: return "digital"
                                }
                            }()
                            updateWidgetSettings(widgetId: widget.id, patch: ["clockStyle": .string(nextStyle)])
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())

                        Button(surface == "clear" ? "透明" : "玻璃") {
                            let nextSurface = (surface == "clear") ? "glass" : "clear"
                            updateWidgetSettings(widgetId: widget.id, patch: ["surface": .string(nextSurface)])
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(8)
                } else if widget.type == "my-tree" {
                    let surface = widget.settings["surface"]?.stringValue ?? "clear"
                    Button(surface == "glass" ? "玻璃" : "无框") {
                        let nextSurface = (surface == "glass") ? "clear" : "glass"
                        updateWidgetSettings(widgetId: widget.id, patch: ["surface": .string(nextSurface)])
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(8)
                }

                // Bottom-right resize handle
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.primary.opacity(0.85))
                            .frame(width: 26, height: 26)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.65), lineWidth: 1))
                            .shadow(color: .black.opacity(0.16), radius: 4, y: 1)
                            .padding(8)
                            .gesture(resizeGesture(for: widget, allWidgets: allWidgets, cols: cols, rows: rows))
                    }
                }
            }
        }
        .frame(width: displayWidth, height: displayHeight)
        .scaleEffect(isMoving ? 1.02 : 1.0)
        .shadow(
            color: .black.opacity(isMoving ? 0.24 : (isExpandedTimerReview ? 0.12 : 0.0)),
            radius: isMoving ? 16 : (isExpandedTimerReview ? 22 : 0),
            y: isMoving ? 8 : (isExpandedTimerReview ? 10 : 0)
        )
        .offset(
            x: resolvedX + dragOffset.width,
            y: resolvedY + dragOffset.height
        )
        .zIndex(isBeingDragged ? 50 : (isExpandedTimerReview ? 24 : 1))
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: isExpandedTimerReview)
    }

    @ViewBuilder
    func widgetBody(widget: DesktopWidgetInstance, width: CGFloat, height: CGFloat) -> some View {
        switch widget.type {
        case "clock":
            let clockStyle = widget.settings["clockStyle"]?.stringValue ?? "digital"
            let surface = widget.settings["surface"]?.stringValue ?? "glass"
            let showSeconds: Bool = {
                if case let .bool(v)? = widget.settings["showSeconds"] { return v }
                return false
            }()
            NativeGlassClockWidget(
                accent: effectiveAccent,
                clockStyle: clockStyle,
                surface: surface,
                showSeconds: showSeconds,
                width: width,
                height: height,
                onUpdateSettings: { nextStyle, nextSurface, nextSeconds in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "clockStyle": .string(nextStyle),
                            "surface": .string(nextSurface),
                            "showSeconds": .bool(nextSeconds),
                        ]
                    )
                },
                onEnterStandbyClock: {
                    focusService.presentStandbyClock()
                }
            )
        case "timer":
            let initialMode = widget.settings["mode"]?.stringValue ?? "pomodoro"
            let initialMinutes = widget.settings["defaultMinutes"]?.intValue ?? 25
            let initialShortBreak = widget.settings["shortBreakMinutes"]?.intValue ?? 5
            let initialLongBreak = widget.settings["longBreakMinutes"]?.intValue ?? 15
            let initialTag = widget.settings["focusTag"]?.stringValue ?? "专注学习"
            NativeGlassTimerWidget(
                focusService: osKernel.focus,
                homeworkController: homework,
                accent: effectiveAccent,
                initialMode: initialMode,
                initialMinutes: initialMinutes,
                initialShortBreakMinutes: initialShortBreak,
                initialLongBreakMinutes: initialLongBreak,
                initialFocusTag: initialTag,
                externalFocusRequest: pendingTimerFocusRequest,
                width: width,
                height: height,
                onPersistPreferences: { mode, minutes, shortBreak, longBreak, tag in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "mode": .string(mode),
                            "defaultMinutes": .number(Double(minutes)),
                            "shortBreakMinutes": .number(Double(shortBreak)),
                            "longBreakMinutes": .number(Double(longBreak)),
                            "focusTag": .string(tag),
                        ],
                        silent: true
                    )
                },
                onOpenLittleForest: {
                    openLittleForest()
                }
            )
        case "qt-timer":
            let alarmEnabled: Bool = {
                if case let .bool(v)? = widget.settings["alarmEnabled"] { return v }
                return true
            }()
            NativeQTTimerWidget(
                accent: effectiveAccent,
                initialAlarmEnabled: alarmEnabled,
                width: width,
                height: height,
                onPersistAlarmEnabled: { nextEnabled in
                    updateWidgetSettings(widgetId: widget.id, patch: ["alarmEnabled": .bool(nextEnabled)])
                }
            )
        case "my-tree":
            let treeSurface = widget.settings["surface"]?.stringValue ?? "clear"
            let showTreeBadge: Bool = {
                if case let .bool(v)? = widget.settings["showBadge"] { return v }
                return true
            }()
            NativeGlassMyTreeWidget(
                growth: littleForestStore,
                dabing: dabingPet,
                accent: effectiveAccent,
                surface: treeSurface,
                showBadge: showTreeBadge,
                isEditingDesktop: viewModel.isEditing,
                width: width,
                height: height,
                onOpenLittleForest: {
                    openLittleForest()
                },
                onUpdateSettings: { nextSurface, nextShowBadge in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "surface": .string(nextSurface),
                            "showBadge": .bool(nextShowBadge),
                        ]
                    )
                }
            )
        case "hanzi-helper":
            NativeGlassHanziWidget(
                controller: osKernel.hanzi,
                accent: effectiveAccent,
                onExpandFullOverlay: {
                    withAnimation(.easeOut(duration: 0.24)) {
                        windowManager.launch(appId: XiaoyaBuiltInAppID.hanziHelper)
                    }
                }
            )
        case "today-tasks":
            NativeGlassTodayTasksWidget(
                tasks: viewModel.tasks,
                accent: effectiveAccent,
                onToggleTask: { taskId, completed in
                    onToggleTask(taskId, completed)
                    if completed, let task = viewModel.tasks.first(where: { $0.id == taskId }) {
                        DabingPetEventBus.shared.emit(PetCompanionEvent(
                            sourceAppId: "native.today-tasks",
                            event: .taskCompleted,
                            message: "完成「\(task.title)」啦！大饼给你比个心～",
                            rewardXp: 4,
                            priority: .normal
                        ))
                    }
                },
                onLocalTaskCompleted: { title in
                    DabingPetEventBus.shared.emit(PetCompanionEvent(
                        sourceAppId: "native.today-tasks",
                        event: .taskCompleted,
                        message: "完成「\(title)」啦！大饼给你比个心～",
                        rewardXp: 4,
                        priority: .normal
                    ))
                },
                onAllTasksCompleted: {
                    DabingPetEventBus.shared.emit(PetCompanionEvent(
                        sourceAppId: "native.today-tasks",
                        event: .milestoneAchieved,
                        message: "今日学习任务全部通关啦！大饼为你欢呼！",
                        rewardXp: 6,
                        priority: .high
                    ))
                },
                onStartFocusForTask: { title in
                    if viewModel.hasWidget(type: "timer") {
                        pendingTimerFocusRequest = NativeTimerFocusRequest(title: title)
                        viewModel.showNotice("已用专注时钟开始「\(title)」")
                    } else {
                        viewModel.showNotice("请先在「编辑桌面 → 添加组件」放入专注时钟")
                    }
                },
                onOpenApp: { appId, taskId in
                    dabingPet.showMenuPopover = false
                    onOpenApp(appId, taskId)
                }
            )
        case "app-summary":
            let appId = widget.settings["appId"]?.stringValue ?? ""
            let cardDoc = viewModel.declarativeCard(forAppId: appId)
            NativeDeclarativeCardView(
                document: cardDoc,
                accent: effectiveAccent,
                primaryInk: effectivePrimaryInk,
                secondaryInk: effectiveSecondaryInk,
                onAction: { actionId in
                    if actionId == "open-app" {
                        dabingPet.showMenuPopover = false
                        onOpenApp(appId, nil)
                    } else {
                        viewModel.showNotice("已触发原生卡片动作：\(actionId)")
                    }
                }
            )
        case "live-app":
            let appId = widget.settings["appId"]?.stringValue ?? ""
            let app = viewModel.apps.first { $0.id == appId }
            NativeGlassLiveAppPlaceholder(
                appName: app?.manifest.name ?? appId,
                iconURL: app?.iconFileURL,
                isEditing: viewModel.isEditing,
                accent: palette.accent
            )
        default:
            VStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 20))
                Text(widget.type)
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    func moveGesture(for widget: DesktopWidgetInstance, allWidgets: [DesktopWidgetInstance], cols: Int, rows: Int) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("gridCanvas"))
            .onChanged { value in
                let deltaCol = Int(round(value.translation.width / cellSize))
                let deltaRow = Int(round(value.translation.height / cellSize))
                let maxCol = max(0, cols - widget.colSpan)
                let maxRow = max(0, rows - widget.rowSpan)
                let targetCol = min(maxCol, max(0, widget.col + deltaCol))
                let targetRow = min(maxRow, max(0, widget.row + deltaRow))
                let valid = !NativeDesktopViewModel.hasCollision(
                    col: targetCol,
                    row: targetRow,
                    colSpan: widget.colSpan,
                    rowSpan: widget.rowSpan,
                    ignoring: widget.id,
                    in: allWidgets
                )
                activeDrag = ActiveWidgetDrag(
                    widgetId: widget.id,
                    mode: .move,
                    previewCol: targetCol,
                    previewRow: targetRow,
                    previewColSpan: widget.colSpan,
                    previewRowSpan: widget.rowSpan,
                    translation: value.translation,
                    isValid: valid
                )
            }
            .onEnded { _ in
                defer { activeDrag = nil }
                guard let drag = activeDrag, drag.widgetId == widget.id, drag.isValid else {
                    if activeDrag?.isValid == false {
                        viewModel.showNotice("目标位置与其它组件重叠", isError: true)
                    }
                    return
                }
                guard drag.previewCol != widget.col || drag.previewRow != widget.row else { return }
                commitWidgetMutation(
                    widgetId: widget.id,
                    col: drag.previewCol,
                    row: drag.previewRow,
                    colSpan: widget.colSpan,
                    rowSpan: widget.rowSpan
                )
            }
    }

    func resizeGesture(for widget: DesktopWidgetInstance, allWidgets: [DesktopWidgetInstance], cols: Int, rows: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("gridCanvas"))
            .onChanged { value in
                let bounds = NativeDesktopViewModel.sizeBounds(for: widget, apps: viewModel.apps)
                let deltaCols = Int(round(value.translation.width / cellSize))
                let deltaRows = Int(round(value.translation.height / cellSize))
                let maxAllowedCol = max(bounds.minCol, min(bounds.maxCol, cols - widget.col))
                let maxAllowedRow = max(bounds.minRow, min(bounds.maxRow, rows - widget.row))
                let targetColSpan = min(maxAllowedCol, max(bounds.minCol, widget.colSpan + deltaCols))
                let targetRowSpan = min(maxAllowedRow, max(bounds.minRow, widget.rowSpan + deltaRows))
                let valid = !NativeDesktopViewModel.hasCollision(
                    col: widget.col,
                    row: widget.row,
                    colSpan: targetColSpan,
                    rowSpan: targetRowSpan,
                    ignoring: widget.id,
                    in: allWidgets
                )
                activeDrag = ActiveWidgetDrag(
                    widgetId: widget.id,
                    mode: .resize,
                    previewCol: widget.col,
                    previewRow: widget.row,
                    previewColSpan: targetColSpan,
                    previewRowSpan: targetRowSpan,
                    translation: value.translation,
                    isValid: valid
                )
            }
            .onEnded { _ in
                defer { activeDrag = nil }
                guard let drag = activeDrag, drag.widgetId == widget.id, drag.isValid else {
                    if activeDrag?.isValid == false {
                        viewModel.showNotice("缩放范围与其它组件重叠", isError: true)
                    }
                    return
                }
                guard drag.previewColSpan != widget.colSpan || drag.previewRowSpan != widget.rowSpan else { return }
                commitWidgetMutation(
                    widgetId: widget.id,
                    col: widget.col,
                    row: widget.row,
                    colSpan: drag.previewColSpan,
                    rowSpan: drag.previewRowSpan
                )
            }
    }

    var addWidgetPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("添加桌面组件")
                .font(.system(size: 13, weight: .bold))

            Divider()

            addWidgetRow(
                title: "时钟",
                subtitle: "极简数字 / 玻璃翻页钟 / 瑞士机械表盘（16×8）",
                symbol: "clock.fill",
                disabled: viewModel.hasWidget(type: "clock"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "clock")
            }

            addWidgetRow(
                title: "专注时钟",
                subtitle: "倒计时 / 正计时 · 全屏暗场沉浸走时与彩虹复盘",
                symbol: "timer",
                disabled: viewModel.hasWidget(type: "timer"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "timer")
            }

            addWidgetRow(
                title: "拟物双盘闹钟",
                subtitle: "实物同款展示：左侧认表教学钟 + 右侧 60 分钟可视扇形旋钮",
                symbol: "clock.badge.checkmark.fill",
                disabled: viewModel.hasWidget(type: "qt-timer"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "qt-timer")
            }

            addWidgetRow(
                title: "我的小树",
                subtitle: "无框盆栽小树，与小森林同步成长，右键菜单可喂星与设置",
                symbol: "tree.fill",
                disabled: viewModel.hasWidget(type: "my-tree"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "my-tree")
            }

            addWidgetRow(
                title: "问生字",
                subtitle: "桌面直接语音或打字查汉字标准笔顺（18×12）",
                symbol: "character.book.closed.fill",
                disabled: viewModel.hasWidget(type: "hanzi-helper"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "hanzi-helper")
            }

            addWidgetRow(
                title: "今日任务",
                subtitle: "勾选完成学习任务或一键进入应用（20×16）",
                symbol: "checklist",
                disabled: viewModel.hasWidget(type: "today-tasks"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "today-tasks")
            }

            if !viewModel.enabledApps.isEmpty {
                Divider()
                Text("原生应用卡片（JSON 声明式）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(viewModel.enabledApps.prefix(4)) { app in
                    let alreadyAdded = viewModel.hasSummaryCard(appId: app.id)
                    addWidgetRow(
                        title: "\(app.manifest.name) · 原生卡",
                        subtitle: "Liquid Glass + Swift Charts 声明式卡片",
                        symbol: "rectangle.text.magnifyingglass",
                        iconURL: app.iconFileURL,
                        disabled: alreadyAdded,
                        disabledBadge: "已添加"
                    ) {
                        addSummaryCardWidget(app: app)
                    }
                }
            }

            if !viewModel.liveAppCandidates.isEmpty {
                Divider()
                HStack {
                    Text("桌面实时应用")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(viewModel.currentLiveAppCount)/\(DesktopLayout.maxLiveAppWidgets)")
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                ForEach(viewModel.liveAppCandidates) { app in
                    let alreadyAdded = viewModel.hasLiveApp(appId: app.id)
                    let limitReached = viewModel.currentLiveAppCount >= DesktopLayout.maxLiveAppWidgets
                    addWidgetRow(
                        title: app.manifest.name,
                        subtitle: "桌面实时运行卡片",
                        symbol: "app.badge.checkmark.fill",
                        iconURL: app.iconFileURL,
                        disabled: alreadyAdded || limitReached,
                        disabledBadge: alreadyAdded ? "已添加" : "已达上限"
                    ) {
                        addLiveAppWidget(app: app)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func addWidgetRow(
        title: String,
        subtitle: String,
        symbol: String,
        iconURL: URL? = nil,
        disabled: Bool,
        disabledBadge: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let iconURL, let img = viewModel.cachedImage(at: iconURL) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .frame(width: 26, height: 26)
                            .background(palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if disabled {
                    Text(disabledBadge)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaMenuRowButtonStyle(accent: palette.accent, cornerRadius: 10, baseFillOpacity: 0.0))
        .disabled(disabled)
    }
}
