import Foundation

public enum XiaoyaAgentPromptTier: String, CaseIterable, Sendable, Equatable, Identifiable {
    case full = "full"
    case staticWeb = "staticWeb"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .full: return "完整规范版（推荐 · Tier 2/3）"
        case .staticWeb: return "极速静态 Web 版（Tier 1 零 SDK）"
        }
    }
}

public struct XiaoyaAgentPromptOptions: Sendable, Equatable {
    public var appIdea: String
    public var tier: XiaoyaAgentPromptTier
    public var includeDesktopWidget: Bool
    public var includeNativeCard: Bool
    public var includeAudioOutput: Bool
    public var includeBridgeStorageAndSummary: Bool
    public var includeMediaCapture: Bool

    public init(
        appIdea: String = "",
        tier: XiaoyaAgentPromptTier = .full,
        includeDesktopWidget: Bool = true,
        includeNativeCard: Bool = true,
        includeAudioOutput: Bool = true,
        includeBridgeStorageAndSummary: Bool = true,
        includeMediaCapture: Bool = false
    ) {
        self.appIdea = appIdea
        self.tier = tier
        self.includeDesktopWidget = includeDesktopWidget
        self.includeNativeCard = includeNativeCard
        self.includeAudioOutput = includeAudioOutput
        self.includeBridgeStorageAndSummary = includeBridgeStorageAndSummary
        self.includeMediaCapture = includeMediaCapture
    }
}

/// Generates a 100% self-contained specification prompt (v1.2) for external AI coding agents
/// (Claude Code, Cursor, Codex, Gemini, etc.) so they can independently develop and
/// package a compliant `.xiaoyaapp` learning app for XiaoyaLauncher.
public enum XiaoyaAgentPromptBuilder {
    public static func build(options: XiaoyaAgentPromptOptions = .init()) -> String {
        let trimmedIdea = options.appIdea.trimmingCharacters(in: .whitespacesAndNewlines)
        let ideaBlock = trimmedIdea.isEmpty
            ? "[请在此替换你要开发的儿童学习应用需求，例如：做一个小学二年级英语单词闪卡工具，支持发音跟读、拼写测验与每日打卡]"
            : trimmedIdea

        var caps: [String] = []
        if options.tier == .full && options.includeBridgeStorageAndSummary {
            caps.append("\"app.storage.rw\"")
            caps.append("\"app.summary.publish\"")
        }
        if options.includeAudioOutput {
            caps.append("\"media.audio.output\"")
        }
        if options.includeMediaCapture {
            caps.append("\"media.mic.capture\"")
            caps.append("\"media.camera.capture\"")
        }

        let capsJSON: String
        if caps.isEmpty {
            capsJSON = "[]"
        } else {
            capsJSON = "[\n    " + caps.joined(separator: ",\n    ") + "\n  ]"
        }

        let desktopWidgetJSON: String
        if options.includeDesktopWidget {
            desktopWidgetJSON = """
            ,
              "desktopWidget": {
                "enabled": true,
                "minColSpan": 4,
                "minRowSpan": 3,
                "defaultColSpan": 5,
                "defaultRowSpan": 4
              }
            """
        } else {
            desktopWidgetJSON = ""
        }

        let tierModeDesc = options.tier == .full
            ? "Tier 2/3（macOS 26+ Liquid Glass 无边框桌面实时卡片 + 全屏自适应 + 可选原生声明式卡片 & Bridge v2 数据持久化）"
            : "Tier 1（零 SDK 标准静态 Web App，利用宿主按 appId 物理隔离的持久化 localStorage/IndexedDB 运行）"

        let nativeCardTreeLine = options.includeNativeCard
            ? "├── native-card.json       # 【可选】macOS 26+ 原生 Liquid Glass 摘要卡片声明（零 WebView）\n"
            : ""

        var sections: [String] = []

        sections.append("""
        # 任务：为「小芽学习桌面（XiaoyaLauncher）」独立开发并打包一款合规学习应用（规范 v1.2）

        你是一名资深前端与教育交互工程师。请完全遵循下方自包含技术规范，独立完成一款儿童友好、零外部依赖、通过小芽严格安全门禁的 Web 学习应用，并交付可直接导入「家长中心 → 应用管理」的标准应用目录与 `.xiaoyaapp` 安装包。

        ## 1. 本次开发需求
        \(ideaBlock)

        - **目标接入档位**：\(tierModeDesc)
        - **目标受众与视觉基调**：儿童学习终端（护眼柔和浅色/纸感或半透明液态玻璃配色，**避免刺眼纯黑 `#000000` 文字与厚重纯黑边框**，建议使用柔和深墨色如 `#14352d`；核心点击热区不小于 `36×36px`；正向鼓励反馈，无广告、无外链跳转）。
        """)

        sections.append("""
        ## 2. 交付目录结构与 `.xiaoyaapp` 打包格式（必须严格遵守）

        最终产出的应用目录（如 `dist/<appId>/` 或 `<appId>/`）必须采用相对路径，结构如下：
        ```text
        <appId>/
        ├── manifest.json          # 【必填】应用清单（严格校验，严禁未知字段）
        ├── icon.svg               # 【必填】正方形应用图标（.svg / .png / .webp）
        ├── index.html             # 【必填】入口 HTML（零内联脚本、零内联事件）
        \(nativeCardTreeLine)├── style.css              # 或 Vite 构建后的 assets/index-xxxx.css（相对路径 ./ 引用）
        └── app.js                 # 或 Vite 构建后的 assets/index-xxxx.js（type="module"）
        ```

        - 若使用 Vite/Webpack 等构建工具，**必须设置 `base: "./"`**，并确保构建产物目录根目录直接包含 `manifest.json`、`icon.svg`、`index.html`。
        - 打包成 `.xiaoyaapp`（本质为标准 ZIP，供家长在「家长中心 → 应用管理 → 导入应用包…」直接导入安装）：
          ```bash
          # macOS 推荐：
          ditto -c -k --sequesterRsrc --keepParent <appDir> <appId>-1.0.0.xiaoyaapp
          # 或跨平台 zip：
          zip -r <appId>-1.0.0.xiaoyaapp <appDir>
          ```
        """)

        sections.append("""
        ## 3. `manifest.json` 严格契约（`additionalProperties: false`）

        请按以下模板生成 `manifest.json`，**切勿新增模板外的任意自定义字段**（否则导入体检会被拦截）：
        ```json
        {
          "schemaVersion": 1,
          "id": "my-learning-app",
          "name": "我的学习工具",
          "version": "1.0.0",
          "type": "web",
          "category": "training",
          "icon": "icon.svg",
          "entry": {
            "kind": "bundled",
            "path": "index.html"
          },
          "capabilities": \(capsJSON),
          "offline": "bundled"\(desktopWidgetJSON)
        }
        ```

        **字段精确校验规则**：
        1. `schemaVersion`：固定数字 `1`。
        2. `id`：全小写字母、数字和连字符，匹配正则 `^[a-z0-9][a-z0-9-]{1,62}$`（例如 `word-flashcards`）。
        3. `name`：1–40 字符的中文/英文展示名。
        4. `version`：标准 SemVer（如 `1.0.0`）。
        5. `type`：固定 `"web"`；`offline`：随包离线运行固定 `"bundled"`。
        6. `category` 仅允许以下枚举之一：`"core"` | `"textbook"` | `"training"` | `"creative"` | `"ai"` | `"reference"`。
        7. `capabilities` 仅按最小权限从以下白名单选取（去重）：
           `learning.context.read`、`learning.progress.write`、`learning.task.complete`、`app.storage.rw`、`app.summary.publish`、`media.audio.output`、`media.mic.capture`、`media.camera.capture`。
        8. `desktopWidget`（支持嵌入桌面实时卡片时填写，保持 `manifest.json` 兼容字段）：`minColSpan` 范围 `3..10`（建议 `4`），`minRowSpan` 范围 `3..8`（建议 `3`），`defaultColSpan >= minColSpan`，`defaultRowSpan >= minRowSpan`。在 macOS 26+ 原生 Liquid Glass 桌面中，宿主会自动将其映射到 **16pt 自适应网格**（`live-app` 格位范围 `18×14`..`96×72`，默认 `30×22 ≈ 480×352px`）。
        9. `connectOrigins`（仅当确实需要访问本地或远程 API 时才添加，纯离线应用请勿添加）：数组元素必须为纯 Origin（`^(https?|wss?)://[^/@?#]+$`），禁止末尾 `/` 或路径。
        """)

        sections.append("""
        ## 4. 安全门禁与严格 CSP 铁律（违反任意一条将被宿主拒绝安装或白屏）

        宿主强制执行以下响应头 CSP（HTML `<meta>` 无法放宽）：
        ```text
        default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self' blob:; media-src 'self' blob:; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; font-src 'self'; connect-src 'self'; frame-ancestors 'none'
        ```

        **必须 100% 遵守**：
        1. **零内联脚本**：禁止任何不带 `src` 的 `<script>...</script>` 代码块（包括内联 `type="module"`）。所有 JS 必须放在外部 `.js`/`.mjs` 文件中用 `<script type="module" src="./app.js"></script>` 引入。
        2. **零内联事件属性**：HTML 中禁止 `onclick=`、`onchange=`、`oninput=`、`onload=`、`onerror=`、`onsubmit=` 等任何 `on*=` 属性，全部改用 JS `addEventListener`。
        3. **零外网 CDN**：禁止引用 Google Fonts、jsdelivr、unpkg、cdnjs 等外网 JS/CSS/字体。图标请用内联 SVG 或本地文件，音效优先用 WebAudio API 合成或随包内置 `.wav`/`.mp3`。
        4. **允许的静态文件扩展名白名单**：`html, htm, js, mjs, css, json, svg, png, webp, jpg, jpeg, woff2, ttf, wasm, pdf, mp4, mp3, wav`（切勿在最终包里留下 `.map`、`.ts`、`.md` 或符号链接）。
        5. **禁止路径穿越与伪协议**：禁止 `../` 越界引用，禁止 `javascript:` 链接。
        """)

        var nextSection = 5

        if options.includeDesktopWidget {
            sections.append("""
            ## \(nextSection). 16pt 自适应网格、Liquid Glass 透明融合与全屏排版规范（Tier 2）

            小芽原生桌面采用 **16pt 自适应网格**，实时应用卡片（`live-app`）可在最小 `18×14 ≈ 288×224px`、默认 `30×22 ≈ 480×352px` 到全屏 `≈ 1440×852px` 之间 0ms 无重载平滑切换：
            1. **满幅根容器**：必须设置 `html, body { margin: 0; width: 100%; height: 100%; overflow: hidden; }`，禁止出现整页滚动条或左右死白边；需要滚动的内容放在内部局部容器。
            2. **Liquid Glass 原生玻璃融合**：在桌面卡片态下，宿主会在透明 `WKWebView` 底层提供原生 `NSGlassEffectView` 液态玻璃背景，并自动在 `<html>` 注入属性与 CSS 变量：
               - `data-xiaoya-mode="widget" | "fullscreen"`
               - `data-xiaoya-glass="1" | "0"`（同时注入 `--xiaoya-glass-host: 1 | 0`）
               - `--xiaoya-corner-inset-right`（卡片态为 `44px`，全屏态为 `0px`，用于避让右上角原生玻璃全屏按钮）
               - `--xiaoya-widget-radius`（默认 `24px`，用于对齐卡片圆角）
               ```css
               /* 桌面玻璃卡片态下透明化页面底色，直接融合原生 Liquid Glass 质感 */
               html[data-xiaoya-mode="widget"][data-xiaoya-glass="1"],
               html[data-xiaoya-mode="widget"][data-xiaoya-glass="1"] body {
                 background: transparent !important;
               }
               html[data-xiaoya-mode="widget"][data-xiaoya-glass="1"] .app-shell {
                 background: transparent;
                 border-radius: var(--xiaoya-widget-radius, 24px);
               }
               /* 内部次级面板使用柔和半透明白，避免纯白死板块或纯黑文字 */
               html[data-xiaoya-mode="widget"][data-xiaoya-glass="1"] .panel {
                 background: rgba(255, 255, 255, 0.56);
                 border: 1px solid rgba(20, 53, 45, 0.08);
                 color: #14352d;
               }
               /* 避让右上角原生全屏展开按钮 */
               html[data-xiaoya-mode="widget"] .topbar {
                 padding-right: var(--xiaoya-corner-inset-right, 44px);
               }
               ```
            3. **监听形态切换事件**（无需 SDK）：
               ```js
               window.addEventListener("xiaoya:displaymodechange", (event) => {
                 const { mode, glassHost } = event.detail; // mode: "widget" | "fullscreen", glassHost: boolean
               });
               ```
            4. 在 `288×224` 紧凑卡片尺寸下，确保核心学习交互首屏直接可用、文字清晰不重叠；进入 `fullscreen` 后恢复完整页面底色并舒展展示更多辅助信息或设置。
            """)
            nextSection += 1
        }

        if options.includeNativeCard {
            sections.append("""
            ## \(nextSection). 原生 Liquid Glass 声明式桌面摘要卡片（可选 `native-card.json`）

            除了 Web 实时卡片，小芽原生桌面还支持零 WebView、极低功耗的 **原生 SwiftUI + Liquid Glass + Swift Charts 声明式卡片**（`app-summary` 格位，默认 `20×14 ≈ 320×224px`）。在应用根目录放置 `native-card.json`，桌面即可直接用原生组件渲染：
            - **顶层字段**：`schemaVersion`（固定 `1`）、`accentHex`（可选十六进制强调色）、`root`（根节点对象）。
            - **支持的 11 种声明式原语**（最大嵌套深度 `8`）：
              - 布局：`vstack`（`spacing`, `alignment`, `children`）、`hstack`（`spacing`, `alignment`, `children`）、`spacer`、`divider`
              - 展示：`text`（`content`, `style`: `metric|title|headline|body|caption`, `tone`: `primary|secondary|accent|success|warning`）、`badge`（`label`, `symbol`, `tone`）、`icon`（`symbol`, `size`, `tone`）
              - 数据：`progress`（`value`, `total`, `style`: `bar|ring`, `label`）、`chart`（`kind`: `bar|line`, `points`: `[{label, value}]`, `unit`）
              - 交互：`button`（`label`, `symbol`, `actionId`, `style`: `primary|secondary`）、`toggle`（`label`, `isOn`, `actionId`）
            - **打开完整应用动作**：在 `button` 上配置 `"actionId": "open-app"`，点击即可直接进入应用全屏界面。
            - 示例 `native-card.json`：
              ```json
              {
                "schemaVersion": 1,
                "accentHex": "#147758",
                "root": {
                  "type": "vstack",
                  "spacing": 10,
                  "alignment": "leading",
                  "children": [
                    {
                      "type": "hstack",
                      "spacing": 8,
                      "children": [
                        { "type": "icon", "symbol": "book.fill", "size": 14, "tone": "accent" },
                        { "type": "text", "content": "单词小伙伴", "style": "headline", "tone": "primary" },
                        { "type": "spacer" },
                        { "type": "badge", "label": "连续 5 天", "tone": "accent" }
                      ]
                    },
                    { "type": "text", "content": "今日已完成 12 / 15 词", "style": "caption", "tone": "secondary" },
                    { "type": "progress", "value": 12, "total": 15, "style": "bar", "label": "12/15" },
                    {
                      "type": "chart",
                      "kind": "bar",
                      "points": [
                        { "label": "一", "value": 10 },
                        { "label": "二", "value": 14 },
                        { "label": "三", "value": 12 }
                      ],
                      "unit": "词"
                    },
                    { "type": "button", "label": "继续背单词", "symbol": "play.fill", "actionId": "open-app", "style": "primary" }
                  ]
                }
              }
              ```
            """)
            nextSection += 1
        }

        if options.tier == .full && options.includeBridgeStorageAndSummary {
            sections.append("""
            ## \(nextSection). 存储持久化与 Bridge v2 零依赖集成（Tier 3）

            - **基础持久化**：宿主为每个 `appId` 分配独立持久化存储（`WKWebsiteDataStore`），`localStorage` / `IndexedDB` 重启不丢失且跨应用隔离。
            - **同步到宿主 SQLite 与桌面摘要卡**：请将以下零依赖 Bridge v2 封装放入应用，并在**普通浏览器独立预览时自动无报错降级**：
            ```js
            export function isInXiaoyaHost() {
              return Boolean(window.webkit?.messageHandlers?.xiaoyaBridge);
            }
            export async function callBridge(method, params = {}) {
              const handler = window.webkit?.messageHandlers?.xiaoyaBridge;
              if (!handler) return null;
              const requestId = (crypto?.randomUUID?.()) || `req-${Date.now()}-${Math.random().toString(16).slice(2)}`;
              const reply = await handler.postMessage({ v: 2, requestId, method, params });
              if (!reply || !reply.ok) {
                const err = reply?.error ?? { code: "INTERNAL_ERROR" };
                throw Object.assign(new Error(err.message || err.code), { code: err.code });
              }
              return reply.result;
            }
            ```

            **标准生命周期与方法调用**：
            1. 启动握手：`await callBridge("app.ready", { sdkVersion: "2.0.0" })`
            2. 读取私有文档：`const { revision, document } = await callBridge("app.getDocument", {})`
            3. 原子保存文档（上限 256KB，可同时发布摘要）：
               ```js
               await callBridge("app.saveDocument", {
                 document: myStateObject,
                 expectedRevision: currentRevision,
                 summary: {
                   title: "应用标题",
                   subtitle: "今日已完成 8/15 题",
                   badge: "进行中",
                   tone: "accent", // 仅允许: "neutral" | "accent" | "warning" | "success"
                   progress: { current: 8, total: 15 }
                 }
               });
               ```
            4. 单独更新桌面摘要：`await callBridge("app.publishSummary", { summary: { ... } })`
            5. **触发桌面陪伴宠物「大饼」联动（Dabing Companion Protocol v1，无需额外权限）**：
               - 发送事件：`await callBridge("pet.emitEvent", { event: "focus.completed", message: "完成一轮单词背诵！", rewardXp: 5, priority: "high" })`
               - 支持的标准事件枚举：`focus.started`、`focus.completed`、`focus.interrupted`、`task.completed`、`milestone.achieved`、`break.suggested`、`encourage`、`snack.reward`、`play.invite`
               - 读取大饼状态：`const pet = await callBridge("pet.getState", {})`（返回 `{ visible, mode, bondLevel, bondTitle, scarfId, accessory }`）
               - 宿主防刷与专注保护：单应用非专注切换事件每 3 秒限流 1 次（超频返回 `{ accepted: false, throttled: true }`）；外部 `rewardXp` 单次上限 `5`、每分钟上限 `15`；专注期间自动屏蔽娱乐打扰。
            """)
            nextSection += 1
        } else {
            sections.append("""
            ## \(nextSection). 存储持久化（Tier 1 零 SDK）

            宿主为每个 `appId` 自动分配按 ID 隔离的持久化存储容器，应用直接使用标准 `localStorage` 或 `IndexedDB` 即可跨重启保留学习记录，且不会与其他应用冲突。无需引入任何宿主专用 SDK。
            """)
            nextSection += 1
        }

        if options.includeMediaCapture {
            sections.append("""
            ## \(nextSection). 麦克风 / 摄像头安全上下文与降级要求

            - 小芽宿主在本地 `http://127.0.0.1:<appPort>` 安全上下文（`window.isSecureContext === true`）下运行应用，支持标准 `navigator.mediaDevices.getUserMedia`。
            - **必须处理无设备或拒权场景**：部分设备（如无摄像头的 Mac mini）会抛出 `NotFoundError`，拒绝授权会抛出 `NotAllowedError`。请捕获异常并展示清晰的中文引导，同时提供无需硬件即可继续使用的降级体验（如键盘/点击替代）。
            """)
        }

        let glassChecklistLine = options.includeDesktopWidget
            ? "- [ ] 在 `data-xiaoya-mode=\"widget\"` 且 `data-xiaoya-glass=\"1\"` 下背景透明融合原生 Liquid Glass，右上角留出 `--xiaoya-corner-inset-right`（44px）安全区，无纯黑刺眼文本。\n"
            : ""
        let nativeCardChecklistLine = options.includeNativeCard
            ? "- [ ] （如已提供 `native-card.json`）JSON 合法且仅使用规范内的 11 种声明式原语，嵌套深度不超过 8 层。\n"
            : ""

        sections.append("""
        ## 交付前必须完成的自检清单
        在输出最终结果和 `.xiaoyaapp` 包之前，请逐项检查并向我汇报结果：
        - [ ] `manifest.json` 为合法 JSON，仅包含规范允许字段，无任何多余 key，`icon` 与 `entry.path` 均指向真实存在的文件。
        - [ ] 全项目 HTML 文件中不存在任何内联 `<script>...</script>`、不存在任何 `onclick=`/`on*=` 属性、不存在外网 CDN 引用。
        - [ ] 打包后的目录内无 `.map`、`.DS_Store` 或外部符号链接，静态文件均采用 `./` 相对路径。
        \(glassChecklistLine)\(nativeCardChecklistLine)- [ ] 在普通浏览器中打开 `index.html`（通过本地静态服务器）无控制台报错，且在 `288×224` / `480×352`（桌面卡片）与 `1280×800`（全屏）视口下均无布局溢出或遮挡。
        - [ ] 已产出可直接导入「家长中心 → 应用管理」的 `<appId>-<version>.xiaoyaapp` 安装包并说明文件路径与核心功能。
        """)

        return sections.joined(separator: "\n\n---\n\n")
    }
}
