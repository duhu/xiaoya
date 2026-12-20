import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

extension LiquidGlassDesktopPrototypeView {
    @ViewBuilder
    var topMenuBar: some View {
        let bar = HStack(spacing: 10) {
            // Global ⌘K shortcut for 问生字 even while menus are closed
            Button("") {
                toggleHanziHelper()
            }
            .keyboardShortcut("k", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)

            // Global ⌘D shortcut for 查单词 even while menus are closed
            Button("") {
                toggleEnglishWordHelper()
            }
            .keyboardShortcut("d", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)

            if canUseNativeHomework {
                Button("") {
                    openHomeworkComposer()
                }
                .keyboardShortcut("j", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            if canShowHomeworkMotionPreview {
                Button("") { addHomeworkMotionSample() }
                    .keyboardShortcut("j", modifiers: [.option, .command])
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            if let devBadge = XiaoyaAppEnvironment.environmentBadgeText {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(red: 0.92, green: 0.55, blue: 0.12))
                        .frame(width: 7, height: 7)
                    Text("\(devBadge) 隔离调试版")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.72, green: 0.36, blue: 0.04))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color(red: 1.0, green: 0.95, blue: 0.84).opacity(0.92), in: Capsule())
                .overlay(Capsule().stroke(Color(red: 0.92, green: 0.55, blue: 0.12).opacity(0.35), lineWidth: 1))
                .help("当前运行的是独立隔离开发版（\(XiaoyaAppEnvironment.debugBundleIdentifier)），数据存放在 ~/Library/Application Support/XiaoyaLauncher-Debug/，与正式版完全隔离。")
            }

            if viewModel.isEditing {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.3x3.topleft.filled")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(effectiveAccent)
                    Text("编辑桌面 · \(gridCols)×\(gridRows)")
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .xiaoyaLiquidGlass(in: Capsule())
            }

            if focusService.screen == .resting && !focusService.isRestImmersivePresented {
                TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                    let remainingText = FocusClockEngine.formatCountdown(
                        remainingMs: focusService.currentRestRemainingMs(now: timeline.date)
                    )
                    Button {
                        focusService.presentRestImmersive()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(FocusClockPalette.restAccent)
                            Text("休息中 \(remainingText)")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(FocusClockPalette.restText)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(FocusClockPalette.restPillBg.opacity(0.92), in: Capsule())
                        .overlay(Capsule().stroke(FocusClockPalette.restPillBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help("点击展开全屏大字休息倒计时")
                }
            }

            Spacer()

            if viewModel.isEditing {
                Button {
                    toggleTopMenu(.addWidget)
                } label: {
                    Label("添加组件", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: activeTopMenu == .addWidget))

                Button {
                    toggleEditingMode()
                } label: {
                    Label("完成编辑", systemImage: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: true, baseTint: effectiveAccent.opacity(0.32)))
            } else {
                // 1. 学习工具菜单
                Button {
                    toggleTopMenu(.learningTools)
                } label: {
                    HStack(spacing: 5) {
                        Label("学习工具", systemImage: "book.pages.fill")
                            .font(.system(size: 15, weight: .semibold))
                        if castManager.isAnyCastStreaming {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6, height: 6)
                        } else if isCastReceiverMinimized {
                            Circle()
                                .fill(Color(red: 0.98, green: 0.73, blue: 0.22))
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: showHanziHelper || showCastReceiver || activeTopMenu == .learningTools))
                .help("学习工具（问生字 · 专注时钟 · 暗场待机 · 无线投屏）")

                // 2. 成长空间菜单（小森林 · 成长足迹 · 大饼）
                Button {
                    toggleTopMenu(.growthSpace)
                } label: {
                    HStack(spacing: 5) {
                        Label("成长空间", systemImage: "leaf.fill")
                            .font(.system(size: 15, weight: .semibold))
                        if littleForestStore.ripeFruitCount > 0 || littleForestStore.dashboardBadgeCount > 0 {
                            Circle()
                                .fill(Color(red: 0.92, green: 0.48, blue: 0.12))
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: showLittleForest || showFootprints || showGiftShop || activeTopMenu == .growthSpace))
                .help("成长空间（礼物商城 · 小森林 · 成长看板 · 陪伴大饼）")

                // 3. macOS 风格控制中心（系统状态 · 编辑桌面 · 添加组件 · 主题壁纸 · 家长入口）
                Button {
                    controlCenterPage = .main
                    toggleTopMenu(.controlCenter)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "switch.2")
                            .font(.system(size: 13.5, weight: .semibold))
                            .frame(width: 34, height: 32)
                        if updateController.hasAvailableUpdate {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 7, height: 7)
                                .offset(x: -5, y: 5)
                        } else if !viewModel.isOnline || viewModel.pendingSyncCount > 0 {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6.5, height: 6.5)
                                .offset(x: -5, y: 5)
                        }
                    }
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: activeTopMenu == .controlCenter))
                .help("控制中心（桌面设置 · 壁纸 · 添加组件 · 家长入口）")
            }
        }
        .padding(.horizontal, 18)

        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 12) { bar }
        } else {
            bar
        }
    }

    func toggleTopMenu(_ menu: TopBarMenuKind) {
        cancelExitConfirmation()
        withAnimation(XiaoyaMotion.panel) {
            if activeTopMenu == menu {
                activeTopMenu = nil
                controlCenterPage = .main
            } else {
                activeTopMenu = menu
            }
        }
    }

    func closeTopMenus() {
        cancelExitConfirmation()
        withAnimation(XiaoyaMotion.micro) {
            activeTopMenu = nil
            controlCenterPage = .main
        }
    }

    func cancelExitConfirmation() {
        exitConfirmResetTask?.cancel()
        exitConfirmResetTask = nil
        if isConfirmingExit {
            withAnimation(XiaoyaMotion.micro) {
                isConfirmingExit = false
            }
        }
    }

    private func addHomeworkMotionSample() {
        closeTopMenus()
        homeworkMotionPreview.addSample()
    }

    @ViewBuilder
    func menuPanelContent(_ menu: TopBarMenuKind) -> some View {
        switch menu {
        case .learningTools:
            learningToolsPopoverContent
        case .growthSpace:
            growthSpacePopoverContent
        case .controlCenter:
            controlCenterPopoverContent
        case .addWidget:
            addWidgetPopoverContent
        }
    }

    func inWindowTopMenuPanel(_ menu: TopBarMenuKind) -> some View {
        GeometryReader { proxy in
            let edgeMargin: CGFloat = 18
            let preferredWidth: CGFloat = {
                switch menu {
                case .learningTools: return 320
                case .growthSpace: return 328
                case .controlCenter: return 340
                case .addWidget: return 328
                }
            }()
            let panelWidth = min(preferredWidth, max(230, proxy.size.width - edgeMargin * 2))
            let desiredTrailing: CGFloat = {
                switch menu {
                case .controlCenter: return edgeMargin
                case .growthSpace: return 58
                case .learningTools: return 148
                case .addWidget: return 104
                }
            }()
            let maxSafeTrailing = max(edgeMargin, proxy.size.width - panelWidth - edgeMargin)
            let clampedTrailing = min(maxSafeTrailing, max(edgeMargin, desiredTrailing))
            let maxPanelHeight = max(200, min(620, proxy.size.height - 96))

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)

                    ViewThatFits(in: .vertical) {
                        menuPanelContent(menu)
                            .frame(width: panelWidth, alignment: .topLeading)
                            .fixedSize(horizontal: false, vertical: true)

                        ScrollView(.vertical, showsIndicators: false) {
                            menuPanelContent(menu)
                                .frame(width: panelWidth, alignment: .topLeading)
                        }
                        .scrollIndicators(.hidden)
                        .frame(width: panelWidth, height: maxPanelHeight, alignment: .top)
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.45), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
                    .padding(.top, 56)
                    .padding(.trailing, clampedTrailing)
                }

                Spacer(minLength: 0)
            }
        }
    }

    func openHanziHelper() {
        let inImmersive = focusService.isImmersiveActive
        if !inImmersive {
            focusService.minimizeRestImmersive()
            focusService.dismissStandbyClock()
        }
        closeTopMenus()
        hanziOpenedInImmersive = inImmersive
        withAnimation(.easeInOut(duration: inImmersive ? 0.34 : 0.24)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.hanziHelper)
        }
    }

    func toggleHanziHelper() {
        closeTopMenus()
        if showHanziHelper {
            hanziOpenedInImmersive = false
            withAnimation(.easeInOut(duration: focusService.isImmersiveActive ? 0.34 : 0.2)) {
                windowManager.close(appId: XiaoyaBuiltInAppID.hanziHelper)
            }
        } else {
            openHanziHelper()
        }
    }

    func openEnglishWordHelper() {
        focusService.minimizeImmersive()
        focusService.minimizeRestImmersive()
        focusService.dismissStandbyClock()
        closeTopMenus()
        withAnimation(.easeInOut(duration: 0.24)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.englishWordHelper)
        }
    }

    func toggleEnglishWordHelper() {
        closeTopMenus()
        if showEnglishWordHelper {
            withAnimation(.easeInOut(duration: 0.2)) {
                windowManager.close(appId: XiaoyaBuiltInAppID.englishWordHelper)
            }
        } else {
            openEnglishWordHelper()
        }
    }

    var learningToolsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("学习工具")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            if canUseNativeHomework {
                let pendingCount = homework.paperTasks.count
                menuActionRow(
                    title: "记今日作业",
                    subtitle: pendingCount > 0
                        ? "当前右侧作业塔还有 \(pendingCount) 块 · 支持连续语音记多条"
                        : "语音连录或键盘记今日作业，摞成桌面积木塔",
                    symbol: "square.stack.3d.up.fill",
                    tint: Color(red: 0.72, green: 0.34, blue: 0.14),
                    trailingBadge: "⌘J"
                ) {
                    closeTopMenus()
                    openHomeworkComposer()
                }
            }

            if canShowHomeworkMotionPreview {
                menuActionRow(
                    title: "作业塔预览（+1 项）",
                    subtitle: "模拟叠上一块今日作业积木",
                    symbol: "square.stack.3d.up.fill",
                    tint: effectiveAccent,
                    trailingBadge: "⌥⌘J"
                ) {
                    addHomeworkMotionSample()
                }
            }

            menuActionRow(
                title: "问生字 · 学笔顺",
                subtitle: "离线 9,574 字标准笔顺 · 局域网语音查字",
                symbol: "character.book.closed.fill",
                tint: Color(red: 0.043, green: 0.431, blue: 0.310),
                trailingBadge: "⌘K"
            ) {
                closeTopMenus()
                toggleHanziHelper()
            }

            menuActionRow(
                title: "查单词 · 英语词典",
                subtitle: "中英互查 · 自然拼读 · 教材定位 · 例句",
                symbol: "text.book.closed.fill",
                tint: effectiveAccent,
                trailingBadge: "⌘D"
            ) {
                closeTopMenus()
                toggleEnglishWordHelper()
            }

            let focusRunning = focusService.screen == .active
            let restRunning = focusService.screen == .resting
            menuActionRow(
                title: focusRunning ? "回到沉浸专注" : "快速开始专注",
                subtitle: focusRunning
                    ? "正在专注「\(focusService.focusTag)」· 点击展开全屏暗场"
                    : (focusService.timerMode == .countUp
                        ? "立即开启正计时沉浸专注"
                        : "立即开启 \(focusService.focusMinutes) 分钟专注时钟"),
                symbol: focusRunning ? "moon.stars.fill" : "timer",
                tint: focusRunning ? Color(red: 0.85, green: 0.47, blue: 0.02) : effectiveAccent,
                trailingBadge: focusRunning ? "进行中" : nil
            ) {
                closeTopMenus()
                if focusRunning {
                    focusService.presentImmersive()
                } else {
                    focusService.start()
                }
            }

            if restRunning {
                menuActionRow(
                    title: "回到大屏休息闹钟",
                    subtitle: "休息倒计时进行中 · 点击展开全屏大字时钟",
                    symbol: "cup.and.saucer.fill",
                    tint: FocusClockPalette.restAccent,
                    trailingBadge: "休息中"
                ) {
                    closeTopMenus()
                    focusService.presentRestImmersive()
                }
            } else if !focusRunning {
                menuActionRow(
                    title: "暗场待机时钟",
                    subtitle: "屏幕整体暗下，只留居中大时钟安静报时",
                    symbol: "moon.stars.fill",
                    tint: Color(red: 0.34, green: 0.44, blue: 0.62),
                    trailingBadge: nil
                ) {
                    closeTopMenus()
                    focusService.presentStandbyClock()
                }
            }

            let castStreaming = castManager.isAnyCastStreaming
            let airPlayListening = castManager.isAirPlayListeningOrActive
            menuActionRow(
                title: "无线投屏接收",
                subtitle: "iPad AirPlay 镜像 · Android 扫码投屏",
                symbol: "airplayvideo",
                tint: castStreaming ? Color.green : Color(red: 0.16, green: 0.44, blue: 0.76),
                trailingBadge: castStreaming ? "投屏中" : (isCastReceiverMinimized ? "已收起" : (airPlayListening ? "广播中" : nil))
            ) {
                openCastReceiver()
            }

            Divider()
                .padding(.vertical, 2)

            let airPlayTint: Color = {
                if !castManager.airPlayAvailability.isInstalled { return Color.secondary }
                if castManager.airPlayState.isStreaming { return Color.green }
                if castManager.airPlayState.isListeningOrActive { return Color(red: 0.16, green: 0.44, blue: 0.76) }
                if case .error = castManager.airPlayState { return Color.orange }
                return Color.secondary
            }()
            HStack(spacing: 10) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(airPlayTint)
                    .frame(width: 30, height: 30)
                    .background(airPlayTint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text("AirPlay 常驻接收")
                        .font(.system(size: 15, weight: .semibold))
                    Text(castManager.airPlayStatusSummary)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Toggle("", isOn: Binding(
                    get: { castManager.airPlayAlwaysOn && castManager.airPlayAvailability.isInstalled },
                    set: { next in
                        castManager.setAirPlayAlwaysOn(next)
                        if next && castManager.airPlayAlwaysOn {
                            viewModel.showNotice("已开启 AirPlay 后台常驻广播「\(castManager.airPlayReceiverName)」")
                        } else if !next {
                            viewModel.showNotice("已关闭 AirPlay 后台常驻广播")
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!castManager.airPlayAvailability.isInstalled)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .opacity(castManager.airPlayAvailability.isInstalled ? 1.0 : 0.65)
            .help(castManager.airPlayAvailability.isInstalled
                ? "开启后小芽会在后台持续广播「\(castManager.airPlayReceiverName)」，iPhone/iPad 可随时投屏"
                : castManager.airPlayAvailability.summary)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
    }

    private func openGrowthDashboard(_ tab: GrowthDashboardTab) {
        openFootprints(tab: tab)
    }

    var growthSpacePopoverContent: some View {
        let tree = littleForestStore.primaryTree
        let ripe = littleForestStore.ripeFruitCount
        let bond = dabingPet.bondInfo

        return VStack(alignment: .leading, spacing: 8) {
            Text("成长空间")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            let redeemableGifts = littleForestStore.redeemableGiftCount
            menuActionRow(
                title: "礼物商城",
                subtitle: redeemableGifts > 0
                    ? "\(redeemableGifts) 份心愿现在就能换"
                    : "挑心愿礼物 · 换大饼装扮",
                symbol: "gift.fill",
                tint: effectiveAccent,
                trailingBadge: redeemableGifts > 0 ? "可换" : nil
            ) {
                openGiftShop()
            }

            menuActionRow(
                title: "小米的小森林",
                subtitle: ripe > 0
                    ? "Lv.\(tree.stage) \(tree.species.name) · \(ripe) 颗熟果可摘"
                    : "Lv.\(tree.stage) \(tree.species.name) · 共 \(littleForestStore.snapshot.trees.count) 棵树",
                symbol: "tree.fill",
                tint: effectiveAccent,
                trailingBadge: ripe > 0 ? "\(ripe)果" : nil
            ) {
                openLittleForest()
            }

            menuActionRow(
                title: "成长看板",
                subtitle: littleForestStore.snapshot.cardsOnly
                    ? "能量 \(littleForestStore.snapshot.totalEnergy) · 肥料 \(littleForestStore.snapshot.fertilizerBalance) 袋"
                    : "能量 \(littleForestStore.snapshot.totalEnergy) · 肥料 \(littleForestStore.snapshot.fertilizerBalance) 袋 · 礼券 \(littleForestStore.snapshot.outfitTickets) 张",
                symbol: "chart.bar.doc.horizontal.fill",
                tint: effectiveAccent,
                trailingBadge: littleForestStore.dashboardBadgeCount > 0 ? "\(littleForestStore.dashboardBadgeCount)" : nil
            ) {
                openGrowthDashboard(.overview)
            }

            if let album = littleForestStore.snapshot.learningCards {
                menuActionRow(
                    title: "我的卡册",
                    subtitle: "可用 \(album.wallet.available) 张 · 已点亮 \(album.catalog.filter(\.isLit).count) / \(album.catalog.count) 种",
                    symbol: "rectangle.stack",
                    tint: effectiveAccent,
                    trailingBadge: nil
                ) {
                    openGrowthDashboard(.cards)
                }
            }

            Divider()
                .padding(.vertical, 2)

            HStack(spacing: 10) {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(menuAccent.onMaterial)
                    .frame(width: 30, height: 30)
                    .background(effectiveAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text("陪伴宠物大饼")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Lv.\(bond.level) \(bond.title) · \(dabingPet.mode.displayLabel)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Toggle("", isOn: Binding(
                    get: { dabingPet.profile.visible },
                    set: { next in
                        if next != dabingPet.profile.visible {
                            dabingPet.toggleVisible()
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
