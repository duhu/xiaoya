# 小芽可编辑桌面与通用 App 能力契约与实施计划

> **状态**：Phase 1–4 及阶段 A（macOS 沉浸桌面）/ 阶段 B（多 WKWebView 桌面实时应用与受控长连接）已全部实现并通过 52 项 Swift 测试（25 轮）与 Debug 打包验签 · **日期**：2026-12-02 · **基线提交**：`1dfd9b7`  
> **覆盖范围**：[学习桌面与应用接入设计](学习桌面与应用接入设计.md) 与 [小芽宿主框架交接](小芽宿主框架交接-2026-12-02.md) 中的 **Step 1（可编辑桌面与时钟组件）+ Step 2（通用 App 私有文档、应用摘要、Bridge 缓存回收与接入诊断）**。  
> **非本轮范围**：`dev-xiaoai` 专注 Web 迁移与家庭服务联调（Step 3）、工具页 48pt 原生返回栏改全幅隐藏栏、儿童专用账户正式部署与公证。

---

## 1. 已确认的核心架构决策

| 决策项 | 确认结论 | 工程理由 |
| --- | --- | --- |
| **存储分层（混合存储）** | 桌面布局存独立原子 JSON；壁纸存 `wallpapers/` 目录经自定义 Scheme 只读提供；App 私有文档与摘要进 SQLite `v2` 迁移 | 桌面配置坏文件可独立留存诊断副本并瞬间恢复默认；App 文档与摘要在同一 SQLite WAL 事务内原子提交，崩溃安全且天然按 `appId` 隔离。 |
| **Bridge 协议演进** | 一次性统一升级到 **Bridge v2**（`Contracts/bridge.v2.ts`，首页、`demo-hello`、SDK 同步切到 `v: 2`） | 当前无外部已发布旧客户端，避免维护双版本路由和双重测试分支；同时将 `manifest`/`policy` 的 `schemaVersion`（维持 `1`）与 `bridgeProtocolVersion`（升为 `2`）解耦。 |
| **权限模型** | 新增显式 Capability：`app.storage.rw` 与 `app.summary.publish`，纳入 `Manifest ∩ Policy ∩ Host` 三层交集校验 | 保持最小权限原则，家长策略可精细控制哪些应用允许持久化私有文档、哪些应用允许在桌面展示摘要卡。 |
| **载荷上限** | `maxBridgePayloadBytes` 统一放宽至 **256 KB** | 足以覆盖数百条专注离线待同步记录或大量阅读书签，同时继续防范超大 JSON 阻塞主线程与内存滥用。 |
| **应用摘要字段** | 首版支持 `title`、`subtitle`、`badge`、`tone`（4 种受限语义色）、可选 `progress(current/total)`、可选 `clockAnchor(countdown/countup + targetEpochMs)`；支持随 `app.saveDocument` 原子更新或清空 | 同时自然覆盖「专注计时（动态倒计时/超时）」与「PDF/阅读器（书名+页码进度条）」两类典型场景，宿主不耦合任何具体 App 业务规则。 |
| **桌面编辑与视觉** | 首页直接可进「编辑桌面」（无需 PIN，仅改布局/壁纸）；宽屏 12 列基准网格（窄屏自动流排、拉宽复原）；基础视觉对齐高保真原型（暖白底 + 柔绿圆角） | 兼顾儿童自主布置桌面的体验与策略安全边界（应用启停仍严格受管理员/默认策略控制）。 |
| **壁纸与验收样本** | 内置 4 套轻量护眼预设背景 + 系统选择器导入本机 JPEG/PNG/WebP（≤ 15 MB、≤ 8K）；Step 2 除自动化双样本测试外，新增极简随包样例 `demo-reader` 与 `demo-hello` 同屏验证 | 无需引入重型三方库即可在真实桌面同屏验证双 App 隔离、双摘要卡、重启恢复与关闭尾写。 |

---

## 2. 跨端协议与版本常量（Bridge v2）

### 2.1 `XiaoyaCoreInfo` 常量拆分

将原先共用的 `contractVersion` 拆分为职责清晰的版本常量，避免升级 Bridge 影响已有 `manifest.json` 和 `policy.json`：

```swift
public enum XiaoyaCoreInfo {
    public static let manifestSchemaVersion: Int = 1
    public static let policySchemaVersion: Int = 1
    public static let desktopLayoutSchemaVersion: Int = 1
    public static let bridgeProtocolVersion: Int = 2
    public static let maxBridgePayloadBytes: Int = 256 * 1024
    // 保留原有 scheme / host / channel 常量不变
}
```

### 2.2 新增 Capability（写入 `manifest.v1.schema.json`、`policy.v1.schema.json` 与 `PolicyEngine`）

- `app.storage.rw`：允许受控随包 App 读写**仅属于自身 `appId`** 的私有文档。
- `app.summary.publish`：允许受控随包 App 发布或清空**仅属于自身 `appId`** 的桌面摘要。

> 第三方 HTTPS 容器（`.thirdPartyWeb`）仍保持零 Bridge、零 Capability。

### 2.3 `BridgeErrorCode` 扩展

在原有 9 个错误码基础上新增 1 个冲突码：

- `"CONFLICT"`：用于 `app.saveDocument` 传入 `expectedRevision` 与服务端当前版本不一致时，避免盲写覆盖。

### 2.4 Bridge v2 方法清单（`Contracts/bridge.v2.ts`）

#### A. 首页专属方法（仅 `containerKind == .launcherHome`，Origin 必须为 `xiaoya-launcher://home`）

| 方法 | 参数 | 返回值 | 限频 | 说明 |
| --- | --- | --- | --- | --- |
| `launcher.ready` | `{}` | `{ serverTimeMs, bridgeVersion: 2 }` | 无 | 通知宿主首页已就绪 |
| `launcher.getStatus` | `{}` | `{ online, backendState, pendingSyncCount, apps, tasks, appSummaries, diagnostics }` | 5/s | `appSummaries` 仅返回**已启用 App** 的摘要，防止策略停用后信息泄漏；`diagnostics` 返回注册诊断供开发/诊断参考 |
| `launcher.openApp` | `{ appId, taskId? }` | `{ accepted: true }` | 2/s | 打开策略允许的 App |
| `launcher.requestParentUnlock` | `{}` | `{ presented: true }` | 1/2s | 唤起原生家长认证面板 |
| `launcher.getDesktop` | `{}` | `{ layout, presets, widgetCatalog, recoveredFromCorruption, recoveryDiagnostic? }` | 5/s | 读取桌面配置、4 套预设壁纸、组件目录及损坏回退提示 |
| `launcher.saveDesktop` | `{ layout }` | `{ saved: true, layout }` | 2/s | 校验网格/组件/壁纸后原子提交，转正已选临时壁纸并回收未引用壁纸 |
| `launcher.pickWallpaper` | `{}` | `{ cancelled: true }` 或 `{ cancelled: false, asset: { id, ext, url, width, height } }` | 1/2s | 宿主弹出 `NSOpenPanel` 选图并校验落盘到 `staged/`，防重入 |
| `launcher.discardStagedWallpapers` | `{ assetIds?: string[] }` | `{ discardedCount: number }` | 2/s | 取消编辑时立即回收本次导入但未提交的临时壁纸 |

#### B. 受控 App 专属方法（仅 `containerKind == .controlledApp`，Origin 必须为 `xiaoya-app://<session.appId>`）

宿主始终从已验证的 `ActiveAppSession.appId` 确定归属，**拒绝通过参数指定 `appId`**。

| 方法 | 所需权限 | 宽限期尾写 | 参数 | 返回值 | 限频 |
| --- | --- | --- | --- | --- | --- |
| `app.ready` | 无 | 否 | `{ sdkVersion }` | `{ appSessionId, grantedCapabilities, serverTimeMs }` | 无 |
| `learning.getContext` | `learning.context.read` | 否 | `{}` | `{ appId, taskId?, taskTitle?, lastCheckpoint?, lastRevision }` | 5/s |
| `learning.saveProgress` | `learning.progress.write` | 是 | `{ checkpoint, clientRevision }` | `{ savedRevision, synced }` | 2/s |
| `learning.finishTask` | `learning.task.complete` | 是 | `{ summary, durationSec }` | `{ eventId, recorded: true }` | 2/s |
| `app.getDocument` | `app.storage.rw` | 否 | `{}` | `{ appId, revision, document, summary, updatedAtMs }` | 5/s |
| `app.saveDocument` | `app.storage.rw`（含 `summary` 字段时同时要求 `app.summary.publish`） | 是 | `{ document, expectedRevision?, summary?: AppSummaryInput \| null }` | `{ savedRevision, updatedAtMs, summary }` | 4/s |
| `app.publishSummary` | `app.summary.publish` | 是 | `{ summary: AppSummaryInput \| null }` | `{ summary, updatedAtMs }` | 4/s |

> **尾写原子性保障**：App 收到 `lifecycle.willClose`（200ms 宽限窗口）时，可通过单次 `app.saveDocument({ document, summary })` 在同一 SQLite 事务内同时持久化私有文档并刷新桌面摘要，避免多次调用竞争。

### 2.5 应用摘要结构（`AppSummaryInput` / `AppSummaryDTO`）

```ts
export type SummaryTone = "neutral" | "accent" | "warning" | "success";

export interface SummaryProgressDTO {
  current: number; // >= 0 && <= total
  total: number;   // > 0
}

export interface SummaryClockAnchorDTO {
  mode: "countdown" | "countup";
  targetEpochMs: number; // 有限正整数（毫秒时间戳）
  label?: string;        // <= 24 字符，例如 "剩余" / "已超时" / "已专注"
}

export interface AppSummaryInput {
  title: string;                      // 1...40 字符（trim 后非空）
  subtitle?: string;                  // <= 80 字符
  badge?: string;                     // <= 20 字符
  tone?: SummaryTone;                 // 默认 "neutral"
  progress?: SummaryProgressDTO;      // 可选进度条
  clockAnchor?: SummaryClockAnchorDTO;// 可选动态时间锚点，交由桌面通用时钟渲染
}

export interface AppSummaryDTO extends AppSummaryInput {
  appId: string;
  tone: SummaryTone;
  updatedAtMs: number;
}
```

---

## 3. 存储与资源安全设计

### 3.1 SQLite `v2_app_documents` 迁移（`XiaoyaDatabase.swift`）

在现有 5 张表基础上新增 2 张表（沿用 WAL 模式与 `busyMode = .timeout(5.0)`）：

```sql
CREATE TABLE app_documents (
    app_id           TEXT PRIMARY KEY,
    revision         INTEGER NOT NULL DEFAULT 1,
    payload_json     TEXT NOT NULL,
    updated_at_ms    INTEGER NOT NULL
);

CREATE TABLE app_summaries (
    app_id           TEXT PRIMARY KEY,
    title            TEXT NOT NULL,
    subtitle         TEXT,
    badge            TEXT,
    tone             TEXT NOT NULL DEFAULT 'neutral',
    progress_current INTEGER,
    progress_total   INTEGER,
    clock_mode       TEXT,
    clock_target_ms  INTEGER,
    clock_label      TEXT,
    updated_at_ms    INTEGER NOT NULL
);
```

- `GRDBAppDocumentStore` 实现 `AppDocumentStoreProtocol`：
  - `saveDocumentAtomically(...)` 在单次 `db.write` 事务内校验 `expectedRevision`（不匹配抛出 `AppDocumentError.revisionConflict` → Bridge 返回 `CONFLICT`）、递增 `revision` 写入 `app_documents`，并按 `summaryUpdate`（`.unchanged` / `.clear` / `.upsert(summary)`）同步更新 `app_summaries`。
  - 提供 `InMemoryAppDocumentStore` 供 `XiaoyaCoreTests` 零磁盘秒级测试。

### 3.2 桌面布局与壁纸持久化（`FileDesktopStore`）

数据目录位于 `~/Library/Application Support/XiaoyaLauncher/`（权限 `0o700`，单测可注入临时目录）：

```text
~/Library/Application Support/XiaoyaLauncher/
├── xiaoya.sqlite
├── desktop-layout.json                        # 生效桌面布局（原子写入）
├── desktop-layout.corrupt.<timestamp>.json    # 坏配置诊断备份（最多保留最近 5 份）
└── wallpapers/
    ├── <assetId>.<ext>                        # 已提交壁纸（仅当前配置引用的文件）
    └── staged/
        └── <assetId>.<ext>                    # 编辑态待提交预览壁纸
```

1. **原子写入**：先写同目录临时文件 `desktop-layout.json.tmp.<uuid>`，通过 `FileManager.replaceItemAt` 原子替换。
2. **损坏降级**：读取 `desktop-layout.json` 时若 JSON 解析失败或未通过 `DesktopLayoutValidator`，将原文件复制备份为 `desktop-layout.corrupt.<timestamp>.json`（保留最近 5 份避免磁盘堆积），记录诊断信息，返回可用默认桌面。
3. **壁纸导入校验**：
   - 宿主通过 `NSOpenPanel`（仅允许 `UTType.jpeg` / `UTType.png` / `UTType.webP`）选图；
   - 使用 `ImageIO`（`CGImageSourceCreateWithURL`）验证真实图像魔数、像素尺寸（`1...7680 × 1...4320`）及文件体积（`≤ 15 MB`），拒绝伪装扩展名或无法解码的损坏文件；
   - 生成唯一 `assetId`（UUID 小写无特殊字符），复制到 `wallpapers/staged/<assetId>.<ext>`，返回只读 Scheme URL `xiaoya-launcher://home/__wallpapers/staged/<assetId>.<ext>`。
4. **提交与垃圾回收**：
   - `saveDesktop` 若引用了 `staged` 中的壁纸，先将其原子移动到 `wallpapers/<assetId>.<ext>`，再原子写入 `desktop-layout.json`（更新引用路径），最后清理 `wallpapers/` 中未被当前布局引用的旧文件与 `wallpapers/staged/` 中多余文件。
   - 取消编辑调用 `discardStagedWallpapers` 立即删除临时文件；应用启动时也自动清扫上次意外退出遗留的 `wallpapers/staged/`。
   - 若已保存的自定义壁纸文件意外缺失，读取布局时保持所有组件不变，渲染层自动回退到预设 `morning-paper` 并记录非阻塞诊断提示。
5. **自定义 Scheme 隔离（`XiaoyaSchemeHandler.swift`）**：
   - `SchemeAssetServer` 新增 `wallpapersRoot: URL?`，仅在 `scheme == "xiaoya-launcher" && host == "home"` 且路径以 `__wallpapers/` 开头时，经 `PathSanitizer.resolveStrict(..., allowedExtensions: ["jpg", "jpeg", "png", "webp"])` 只读返回。
   - 任何 `xiaoya-app://*` 均无法访问 `__wallpapers/`；保持首页严格 CSP（`img-src 'self' data: blob:`）。

---

## 4. 桌面网格、组件目录与编辑交互

### 4.1 12 列基准网格模型（`DesktopLayout`）

- 宽屏基准：`columns = 12`，单行基础高度 `92px`，网格间距 `16px`，最多 `24` 个组件实例，最大行号 `40`。
- 每个组件实例包含：`{ id, type, col, row, colSpan, rowSpan, settings }`。
- **窄屏重排**：当窗口宽度 `< 900px` 时，前端按 `(row, col)` 排序切换为紧凑流式网格（不影响保存的 12 列基准坐标），窗口拉宽后立即恢复原始坐标。

### 4.2 首批 4 类内置组件目录

| `type` | 名称 | 支持尺寸（`colSpan × rowSpan`） | 实例设置 `settings` | 说明 |
| --- | --- | --- | --- | --- |
| `clock` | 通用时钟 | `3×2`, `4×2`, `6×2` | `{ showGreeting?: boolean }` | 本地时间/日期/时段问候，随唤醒与页面可见即时校时 |
| `today-tasks` | 今日任务 | `4×4`, `6×4`, `8×4` | `{ maxItems?: number }` | 复用现有任务列表与「开始」按钮 |
| `app-shortcuts` | 学习工具 | `3×2`（单应用）, `6×3`, `6×4`, `8×4`（工具箱） | `{ mode: "all" \| "single", appId?: string }` | 展示全部已启用 App 或单个指定 App 快捷入口 |
| `app-summary` | 应用摘要卡 | `3×2`, `4×2`, `6×2` | `{ appId: string }` | 展示对应 App 发布的摘要、进度条与动态时间锚点；点击打开该 App |

- **默认桌面布局**（在 1280×800 / 1440×900 首屏免滚动完整呈现）：
  - 行 0–1：`clock`（`0, 0, 4×2`）+ `app-summary(demo-hello)`（`4, 0, 4×2`）+ `app-summary(demo-reader)`（`8, 0, 4×2`）
  - 行 2–5：`today-tasks`（`0, 2, 6×4`）+ `app-shortcuts(mode: all)`（`6, 2, 6×4`）
  - 默认预设壁纸：`morning-paper`（晨光暖白）

### 4.3 内置 4 套护眼预设壁纸

1. `morning-paper` — 晨光暖白（对齐高保真原型 `#f7f6ef`）
2. `forest-mist` — 森林浅绿（柔和浅绿渐变）
3. `sky-breeze` — 晴空淡蓝（清新淡蓝渐变）
4. `warm-linen` — 纸感米黄（温暖米纸质感）

### 4.4 编辑流程与边界处理

- **编辑草稿**：点击顶部「编辑桌面」进入编辑态，深拷贝当前布局作为草稿；所有添加、移动、改尺寸、移除、换壁纸均实时预览。点「保存布局」调用 `launcher.saveDesktop` 确认落盘后退出；点「取消」丢弃草稿并调用 `launcher.discardStagedWallpapers`。
- **双通道操作**：支持鼠标拖拽落点预览（占用格红色冲突提示并回弹原位），同时每个组件在编辑态提供操作栏与键盘控制（方向键移动、尺寸切换按钮/`[` `]` 改尺寸、删除键移除、应用选择器更换绑定 `appId`），不依赖纯拖拽。
- **策略禁用与未知组件**：
  - `app-summary` 或单应用 `app-shortcuts` 绑定的 `appId` 被策略停用时：常规态柔和显示「已停用」或不可点击提示；编辑态显示虚线占位标明「策略已停用 · 恢复启用后自动复原」，保留原格位且可移动或移除。
  - 未来版本遗留的未知 `type` 组件：常规态安全跳过不报错；编辑态显示可移除占位卡，不阻断桌面加载。

---

## 5. Bridge 缓存回收与接入诊断

### 5.1 长期运行内存回收（`BridgeRouter` + `AppSessionCoordinator`）

- `CoordinatorEffect` 新增 `.pruneSessionBridgeState(epoch: UInt64)`：
  - 在 `appCloseGraceExpired(epoch)` 触发时发出；
  - 在立即销毁 App（`appLoadFailed`、`loadingApp` 时返回首页、App 崩溃重建/返回、无宽限期退出）时随 `.destroyAppWebView(epoch)` 一并发出。
- `BridgeRouter` 新增 `public func pruneClosedSession(epoch: UInt64)`：
  - 删除 `rateHistory` 中所有属于该 `epoch` 的桶；
  - 删除 `taskCompletionByEpoch[epoch]` 去重条目；
  - 保留当前会话存活与 200ms 尾写窗口内的全部既有限频和防重语义。

### 5.2 标准 Web 接入与诊断可见性

- **双随包样例 App**：
  - 升级 `Web/apps/demo-hello/` 至 Bridge v2，除任务进度外同步发布桌面摘要卡；
  - 新增极简随包阅读样例 `Web/apps/demo-reader/`（声明 `app.storage.rw`、`app.summary.publish`），提供两本示例书切换、翻页、书签保存、`willClose` 自动尾写，并发布含 `progress(current/total)` 的摘要卡；
  - `App/Resources/DefaultPolicy.json` 默认启用 `demo-hello` 与 `demo-reader` 并授予相应最小权限。
- **诊断输出**：
  - 原生家长面板摘要区直接展示 `registry.diagnostics`（例如 `INVALID_MANIFEST`、`ENTRY_UNAVAILABLE`、`DISABLED_BY_POLICY`）及桌面配置回退告警；
  - `launcher.getStatus` 返回 `diagnostics` 数组，方便开发期快速核对接入失败原因。

---

## 6. 分步实施计划与验收门禁

每完成一个 Phase 即跑对应自动化验证，保持提交小步、干净、可回滚：

| Phase | 核心交付 | 关键验收项 |
| --- | --- | --- |
| **Phase 1 · 契约与 `XiaoyaCore`** | `Contracts/bridge.v2.ts`、schema 更新、能力枚举、`DesktopLayout` 与校验器、`AppDocument`/`AppSummary` 模型、`BridgeRouter` v2 + 缓存回收、`CoordinatorEffect.pruneSessionBridgeState` | `swift test --filter XiaoyaCoreTests` 全绿：专注/PDF 双样本验证、冲突检测、旧会话拒写、尾写原子提交、100 轮开关后缓存归零、布局碰撞与越界拦截 |
| **Phase 2 · `XiaoyaPlatform` 与宿主装配** | SQLite `v2_app_documents` + `GRDBAppDocumentStore`、`FileDesktopStore` + 壁纸校验/GC、`XiaoyaSchemeHandler` 壁纸只读路由、`LauncherBridgeService` & `HostWindowController`（含 `NSOpenPanel` 与家长面板诊断） | `swift test` 全绿：SQLite 迁移与事务回滚、损坏布局自动备份与默认回退、非法/超大图片拦截、壁纸路径逃逸拦截、取消编辑临时文件归零 |
| **Phase 3 · 可编辑桌面与通用时钟 UI** | `Web/launcher/` 升级 Bridge v2 + 对齐高保真原型视觉 + 12 列可编辑网格 + 4 套预设壁纸 + 4 类组件（含动态 `clockAnchor` 走秒）+ 键盘/拖拽/窄屏重排 | `npm --prefix Web run check` & 新增桌面布局/时钟锚点单测全绿；本机实跑编辑保存、取消回滚、重启恢复、窄屏重排、缺图/坏配置降级 |
| **Phase 4 · SDK、双样例 App 与全链路验收** | 升级 `@xiaoya/bridge-sdk` 与 `demo-hello`、新增 `demo-reader`、更新 `DefaultPolicy.json` 与随包镜像同步、XcodeGen 与 Debug 构建 | `swift test --maximum-repetitions 25`、Web 构建与 `--from-web-build` 同步、Xcode Debug 构建及 `codesign --verify --deep --strict`、本机同屏双 App 摘要卡与隔离实跑 |

---

## 7. 扩展升级记录（阶段 A + 阶段 B，已完成）

在完成上述 Phase 1–4 后，结合大屏桌面交互预期追加落地了两项核心升级：

1. **阶段 A · macOS 沉浸式桌面与成熟交互动效**：
   - 引入 **GridStack 14**（`float: true` 任意留白自由定位、跟手拖动与自动平滑让位、右下角直接拖拽自由缩放、支持从底部组件库直接拖入桌面）、**Motion 14**（弹簧动效）与 **Lucide** 图标，由 Vite 打包进随包静态产物（`Ops/sync-web-assets.sh` 默认同步 `Web/dist`）。
   - 整屏壁纸画布 + 顶部 38px 极简毛玻璃状态栏 + 底部居中悬浮毛玻璃程序坞（Dock）；支持右键空白桌面或组件唤起上下文菜单；支持 3 种组件材质（毛玻璃 / 暖白纸面 / 无框透明悬浮）、数字/指针表盘/极简时钟样式、壁纸柔和遮罩与模糊滑块，以及通过 `launcher.toggleTask` 在桌面直接勾选任务并持久化到 SQLite。
2. **阶段 B · 原生多 WKWebView 桌面实时应用与受控长连接**：
   - `manifest.v1.schema.json` / `policy.v1.schema.json` 新增 `desktopWidget` / `allowDesktopWidget` 与 `connectOrigins` / `allowedConnectOrigins`（严格按 `Manifest ∩ Policy` 交集放行 `http/https/ws/wss` 到该 App 专属的 `connect-src` CSP，支持 SSE/WebSocket 长连接且不放开任意公网）。
   - `DesktopLayout` 新增 `"live-app"` 组件类型（硬上限最多 3 个并发实例）；`AppSessionCoordinator` 支持多并发桌面内嵌会话；`HostWindowController` 通过 `launcher.syncLiveWidgets` 在桌面卡片视口上叠加挂载独立隔离的原生 `WKWebView`（编辑/弹窗态自动隐藏保活不抢事件），并通过 `launcher.expandLiveWidget` / 返回首页实现 **0ms 同实例「桌面窗口 ↔ 全屏」无缝切换**（长连接与页面状态零中断）。
   - `demo-reader` 与 `demo-hello` 均已启用桌面实时嵌入模式（`?surface=desktop-widget` 自动隐藏调试冗余区），可直接从底部组件库拖到桌面上实时操作并一键展开全屏。

---

## 8. 第三步落地记录：首款正式业务 App `focus-timer`（专注计时）

将相邻工作区 `dev-xiaoai` 的专注计时与复盘体验完整抽离为随包独立 Web App `Web/apps/focus-timer/`（并打包同步至 `App/Resources/BundledWeb/Apps/focus-timer/`），验证桌面实时窗口、0ms 全屏展开、离线复盘与受控长连接全链路：

1. **三态计时与成长能量规则（1:1 对齐 iPad / Android `FocusTimer.swift`）**：
   - 支持设置目标与时长（快捷标签 + 10/15/20/25/30/45 分钟）、Canvas 彩色三态进度圆环（专注 / 走神 / 中断）、实时彩虹条、`+5 分钟` 续时与超时自动转正计时（`+MM:SS`）。
   - 严格沿用 60 秒分钟格规则（`>= 25s` 成格、`focus > 0 && focus >= distracted && focus >= interrupted` 得 `+1` 能量，单轮封顶 60 格）、`< 3s` 误触切回自动合并到前一段、`created` 记会话开始时间戳。
   - 单调时钟 + 墙钟双基线：休眠/锁屏触发宿主 `lifecycle.suspend` / `lifecycle.resume` 时自动将已确认离开时段标为「中断」；异常关闭重启出现 `> 30s` 未验证空白时弹出显式确认框（标为中断 / 忽略空白 / 按离开前时间结束并复盘）。
2. **纯离线优先 + 家庭服务幂等补传与受控长连接**：
   - 在 `manifest.json` 与 `App/Resources/DefaultPolicy.json` 中按白名单交集放行 `http://127.0.0.1:8090`、`http://localhost:8090`、`http://bam.home:8090`、`https://bam.home`。
   - 未连服务或断网时 100% 离线运行：本机复盘、最近 20 条历史、进行中会话与待同步队列（`pendingOutbox`）通过 Bridge v2 `app.saveDocument` 持久化在宿主 SQLite，并实时发布桌面 `clockAnchor` 摘要。
   - 配置家庭服务地址后，按稳定 `sessionId` 幂等补传 `POST /api/v1/sessions` 与作业回写 `POST /api/v1/homework/items/:id`（分别跟踪 `sessionSynced` / `homeworkSynced`，绝不丢弃临时失败记录）；实时通道优先尝试 SSE `/api/v1/events`，遇到 CORS 拦截或断网时自动无缝降级为心跳保活与指令拉取（`POST /api/v1/device/heartbeat`）。
3. **默认桌面形态与响应式双视图**：
   - `DesktopCatalog.defaultLayout` 与桌面「重置默认」在 `focus-timer` 启用时，默认于右侧直接挂一块 `5×4` 的「专注计时 · 实时窗口」（`live-app`），左侧搭配无框透明大时钟与今日任务，右下角放置次应用摘要卡。
   - `focus-timer` 通过 CSS 视口断点响应式自适应紧凑桌面卡片与全屏双栏界面，点击卡片右上角全屏按钮可在同一 `WKWebView` 实例上 0ms 无缝展开与还原。
