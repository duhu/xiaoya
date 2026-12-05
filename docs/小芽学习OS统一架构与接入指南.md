# 小芽学习桌面（Xiaoya Learning OS）统一架构与接入指南

> 适用范围：`dev-xiaoya`（macOS 大屏宿主桌面）、`dev-xiaoya-platform`（家庭平台与手机遥控服务）、`dev-xiaoai`（原「小米成长」数据迁出源）  
> 文档版本：v1.1（对应 Phase 1–4 统一架构 + 客户端基建收口）

## 1. 背景与核心设计理念

「小芽学习桌面」是从原多端应用「小米成长（`dev-xiaoai`）」演进而来的 macOS 大屏学习操作系统。早期方案将「小米成长」整体作为独立子应用嵌入宿主桌面，导致专注计时、成长小树、小森林和大饼宠物被割裂在单个页面里，无法与其他学科应用互通。

在统一 OS 架构下，系统将高频核心能力**拆解为 OS 级基础服务层**，通过统一协议与数据总线串联：

- **零额外应用即可独立闭环**：即使尚未安装任何第三方或学科 App，桌面原生提供的「专注时钟 + 成长足迹 + 我的小树小组件 + 2.5D 小森林 + 统一大饼」即可完整承载「小米成长」的全部核心体验。
- **大饼单一实体（可内可外）**：桌面上的大饼与小森林内的大饼共享同一个 `DabingCompanionService` 状态与语音播放器（复用原版 15 条离线 WAV 语音），避免出现两只不同步的宠物。
- **所有学习行为汇入同一本成长账本**：无论是原生专注钟完成一轮专注，还是外部学科插件（如作业本、背词、听写）完成打卡，都通过统一的成长事件模型累加能量与小星星，并驱动 6 阶段小树成长与熟果采摘。
- **离线优先 + 平台实时双向同步**：Mac 端先落盘本地账本并缓存待同步队列（`pendingEvents`），在线后按事件 ID 幂等上行至 `dev-xiaoya-platform`；家长手机端打开 `/remote` 即可通过平台 SSE 通道毫秒级遥控 Mac 专注钟状态与发送大饼语音鼓励。

## 2. 三仓职责与总体架构

| 仓库 | 定位 | 关键模块 |
| --- | --- | --- |
| `dev-xiaoya` | macOS 大屏宿主 OS（Swift / SwiftUI / WebKit） | `XiaoyaOSKernel`、原生桌面小组件、2.5D 小森林、`BridgeRouter`（`growth.emit`）、`PlatformDesktopSync`（SSE 接收与 ACK） |
| `dev-xiaoya-platform` | 家庭管理平台、成长云账本与手机遥控（Python 3.10+ / SQLite） | `009_growth_orchard_remote.sql`、`orchard_service.py`、`remote_control.py`、`web/remote.html`、学科插件源码与 `.xiaoyaapp` 打包脚本、旧数据迁移脚本 |
| `dev-xiaoai` | 原「小米成长」v3.2.0 资产与历史数据源 | 15 条大饼离线语音资产（已迁入 `dev-xiaoya/App/Resources/PetVoices/`）、历史 SQLite 数据库（由迁移脚本幂等导入平台） |

```mermaid
flowchart TB
  subgraph Mobile["家长手机端 / 浏览器"]
    RemoteUI["/remote 遥控器页面"]
    AdminUI["家庭管理后台"]
  end

  subgraph Platform["dev-xiaoya-platform (Python + SQLite)"]
    RemoteAPI["remote_control.py\nPOST /api/v1/commands"]
    SSE["SSE 事件流\nGET /api/v1/device/events"]
    OrchardSvc["orchard_service.py\n6阶段成长与双轨星星"]
    AppStore["app_contract.py / app_package.py\n.xiaoyaapp 插件校验与分发"]
    DB[("platform.sqlite3\n009_growth_orchard_remote")]
  end

  subgraph MacOS["dev-xiaoya (macOS 宿主桌面)"]
    Sync["PlatformDesktopSync\nSSE 监听 + 10s 队列上行"]
    Kernel["XiaoyaOSKernel.shared"]
    Focus["FocusSessionService\n三态专注钟"]
    Growth["GrowthLedgerService\n6阶段小树 / 小森林 / growth_ledger.json"]
    Dabing["DabingCompanionService\n统一大饼 + 15条离线语音"]
    Widgets["原生桌面小组件\n专注钟 / 我的小树 / 小森林"]
    Bridge["BridgeRouter\ngrowth.emit / pet.emitEvent"]
    Plugins["受控 WebView 学科插件\n作业本 2.0 / 英语背词 / 语文听写"]
  end

  RemoteUI --> RemoteAPI --> DB
  RemoteAPI --> SSE -->|remote.command| Sync
  Sync -->|ACK| RemoteAPI
  Sync --> Kernel
  Kernel --> Focus
  Kernel --> Growth
  Kernel --> Dabing
  Focus -->|完成一轮专注| Growth
  Focus -->|状态切换| Dabing
  Widgets <--> Kernel
  Plugins -->|growth.emit| Bridge --> Kernel
  Growth -->|pendingEvents 幂等上行| Sync -->|POST /api/v1/device/growth/events| OrchardSvc --> DB
  AdminUI --> OrchardSvc
  AdminUI --> AppStore
```

## 3. Mac 端 OS 内核与核心服务（`dev-xiaoya`）

### 3.1 `XiaoyaOSKernel.shared`（统一单例内核）

核心代码位于 `App/Sources/Host/XiaoyaOSServices.swift`，在启动时串联 4 个基础服务：

1. **`FocusSessionService`**：三态专注计时器（`focus` 专注 / `distracted` 走神 / `interrupted` 打断），内置 3 秒防误触合并（`misTapMergeMs`）、按分钟能量格计算、软超时提醒以及远程指令入口 `applyRemoteCommand(_:)`。
2. **`GrowthLedgerService`（`LittleForestStore`）**：统一成长账本与 2.5D 小森林状态源。
   - **6 阶段树名（与 `dev-xiaoai` 1:1 对齐）**：`破土嫩芽`（0）→ `舒展小苗`（30）→ `枝繁小树`（80）→ `满树开花`（150）→ `青涩挂果`（230）→ `硕果成熟`（300）。
   - **双轨激励**：完成专注可获得小星星（`starBalance`），点击「喂 1 颗星」为当前主树注入 `+3` 能量；成熟树每累计 15 点循环能量结出熟果，可采摘入果篮或落地育苗（最多 9 棵树）。
   - **本地持久化与离线队列**：状态实时落盘至 `~/Library/Application Support/XiaoyaLauncher/growth_ledger.json`，每条成长变更生成全局唯一 `eventId` 写入 `pendingEvents`，待平台确认后通过 `markEventsSynced(ids:)` 清理。
3. **`DabingCompanionService`（`NativeDabingPetController`）**：通过 `DabingPetEventBus.shared` 响应专注开始、走神、完成、外部插件打卡与家长鼓励事件，驱动气泡台词、亲密度与情绪动画。
4. **`XiaoyaVoicePlayer`**：离线播放 `App/Resources/PetVoices/` 中的 15 条 WAV 语音（`pet_voice_00.wav` ~ `pet_voice_14.wav`）与索引表 `pet_voice_index.json`。

### 3.2 原生桌面小组件：「我的小树」

- 在 `Packages/XiaoyaCore/Sources/XiaoyaCore/Desktop/DesktopLayout.swift` 中注册为内置小组件 `"my-tree"`，并在 `dev-xiaoya-platform/xiaoya_platform/desktop_config.py` 中同步放行校验。
- 在桌面常驻展示当前主树阶段、能量进度条、连学天数、星星余额，支持一键「喂 1 颗星 (+3)」及一键「进小森林」。

### 3.3 平台实时通道、云端水合与在线态联动

- `HostWindowController` 启动时将 `PlatformDesktopSync` 绑定至 `XiaoyaOSKernel.shared.attachPlatformSync(_:)`。
- **云端成长快照下行水合**：配对完成、换绑家庭或重装启动后，先上行当前 `PlatformGrowthScope` 的未同步队列，再调用 `GET /api/v1/device/growth` 拉取权威快照并水合至 `LittleForestStore`（保留未上行离线事件，切换家庭时自动隔离）。
- **Mac → 手机专注态实时回传**：专注开始、三态切换、结束以及运行中每 10 秒，客户端自动调用 `POST /api/v1/device/focus-state` 上报实时专注状态，手机 `/remote` 顶部状态条每 4 秒刷新展示。
- **真实平台在线态联动**：已配对模式下，桌面状态栏与 `launcher.getStatus` 的 `online` / `platformConnected` 实时跟随 `PlatformDesktopSync` 的 SSE 与心跳连接态。
- **纯逻辑下沉 `XiaoyaCore`**：专注分段统计、3 秒防误触合并、能量格/星星结算与 6 阶段成长规则已下沉至 `Packages/XiaoyaCore/Sources/XiaoyaCore/OS/OSKernelLogic.swift`，并配套 `OSKernelLogicTests.swift`。

## 4. 平台成长服务、手机遥控与数据库 Schema（`dev-xiaoya-platform`）

### 4.1 数据库扩展（`009_growth_orchard_remote.sql`）

共新增 8 张核心表，按 `family_id` 隔离：

| 表名 | 用途 |
| --- | --- |
| `growth_profiles` | 家庭成长总览（星星余额、总能量、累计专注轮次与分钟数、连学天数、大饼亲密度与围巾解锁） |
| `growth_focus_sessions` | 专注记录明细，按 `(family_id, event_id)` 唯一约束防重复记账 |
| `growth_daily_flowers` | 按日聚合的专注轮次与专注时长（用于成长足迹日历） |
| `orchard_trees` | 小森林树木实例（树种、随机种子、能量、槽位、主树标记、结果循环能量） |
| `orchard_fruits` | 树上熟果与落地育苗状态 |
| `orchard_basket` | 果篮按树种统计的累计采摘数与可喂食库存 |
| `growth_events_applied` | 幂等事件去重表，记录已消费的设备上报事件与迁移标记 |
| `device_remote_commands` | 家长遥控指令表（`pending` → `acked`） |

### 4.2 核心 HTTP / SSE 接口

| 方法与路径 | 调用方 | 说明 |
| --- | --- | --- |
| `GET /remote` | 家长手机浏览器 | 移动端遥控页面（`xiaoya_platform/web/remote.html`） |
| `GET /api/v1/admin/growth` | 家长后台 / 手机遥控 | 获取家庭成长快照（档案、树木、果篮、近期专注与足迹） |
| `GET /api/v1/commands` | 家长后台 / 手机遥控 | 查询近期下发的遥控指令及回执状态 |
| `POST /api/v1/commands` | 家长手机遥控 | 下发遥控指令（写入 `device_remote_commands` 并向设备推送 SSE `remote.command`） |
| `GET /api/v1/device/events` | Mac 宿主桌面 | 设备长连接 SSE 事件流，承载桌面配置更新与 `remote.command` |
| `GET /api/v1/device/growth` | Mac 宿主桌面 | 拉取平台侧最新成长快照（用于启动/重装/换绑水合） |
| `POST /api/v1/device/growth/events` | Mac 宿主桌面 | 批量上行离线成长事件，按 `eventId` 幂等处理并返回 `appliedEventIds` / `skippedEventIds` |
| `POST /api/v1/device/focus-state` | Mac 宿主桌面 | 上报当前专注状态、目标、设定时长与已进行秒数（写入 `010_device_focus_state.sql`） |
| `GET /api/v1/admin/focus-state` | 家长后台 / 手机遥控 | 获取家庭下所有 Mac 设备的实时专注状态 |
| `POST /api/v1/device/commands/{cmdId}/ack` | Mac 宿主桌面 | 回执遥控指令已执行 |

### 4.3 遥控指令 Action 列表

`FocusSessionService.applyRemoteCommand(_:)` 支持以下指令：

- `start` / `start_focus`：按指定 `goal` 与 `minutes` 启动专注
- `focus` / `resume`：切换回专注状态（若未开始则自动启动）
- `distracted`：标记走神（触发大饼语音提醒）
- `interrupted` / `wait` / `pause`：标记临时打断
- `finish` / `stop` / `complete`：结束本轮专注并结算能量与星星
- `abort` / `cancel`：放弃当前轮次
- `encourage`：触发大饼播放鼓励语音并在桌面弹出家长鼓励气泡（支持自定义 `message`）

## 5. `growth.emit` 协议与学科插件接入规范

### 5.1 权限声明（`manifest.json`）

第三方或学科 Web 应用打包为 `.xiaoyaapp`（ZIP 格式）时，需在 `manifest.json` 的 `capabilities` 中声明 `"growth.emit"`。平台端（`xiaoya_platform/app_contract.py`）与宿主端（`PolicyEngine.swift`）均已内置该能力校验。

```json
{
  "schemaVersion": 1,
  "id": "homework-2",
  "name": "作业本 2.0",
  "version": "2.0.1",
  "type": "web",
  "category": "core",
  "icon": "icon.svg",
  "entry": { "kind": "bundled", "path": "index.html" },
  "capabilities": ["app.storage.rw", "growth.emit"],
  "offline": "bundled"
}
```

> 安全约束：`app_package.py` 会强制校验包内 HTML 不得包含内联 `<script>` 代码、不得使用 `onclick="..."` 等内联事件属性、不得引用外网脚本或 CSS 资源；所有 JS/CSS/图标必须以包内相对路径随包交付。

### 5.2 Bridge 调用格式

插件加载时用 Bridge v2 调用 `app.ready`。打卡后调用 `growth.emit`，收到成功回执后显示已记录。宿主对每个会话限流，每秒最多 4 次，并允许在关闭宽限期内写入。

```js
const bridge = window.webkit.messageHandlers.xiaoyaBridge;
async function callBridge(method, params) {
  const reply = await bridge.postMessage({
    v: 2,
    requestId: `${method}-${Date.now()}-${Math.random().toString(16).slice(2)}`,
    method,
    params
  });
  if (!reply.ok) throw new Error(reply.error.message);
  return reply.result;
}

const ready = callBridge("app.ready", { sdkVersion: "2.0.0" });

// 打卡事件处理中调用。
await ready;
await callBridge("growth.emit", {
  kind: "homework_done",
  energy: 4,
  stars: 1,
  minutes: 10,
  note: "完成数学口算练习"
});
```

宿主侧流转路径：`BridgeRouter` 鉴权与参数裁剪 → 产生 `CoordinatorEffect.growthEvent(GrowthBridgeEvent)` → `HostWindowController` 调用 `XiaoyaOSKernel.shared.handleExternalGrowthEvent(...)` → 更新小树能量/星星、触发大饼祝贺并异步同步至平台。

除写入型 `growth.emit` 外，Bridge v2 还提供两项只读查询接口（与 `pet.getState` 一致，无需额外写权限，每秒限流 5 次）：

- `growth.getSummary`：返回星星余额、累计能量、专注轮次/分钟数、连学天数、树木数、熟果数与主树当前阶段。
- `focus.getState`：返回当前是否专注中、三态值（`idle` / `focus` / `distracted` / `interrupted`）、专注目标、设定时长、已进行秒数及今日统计。

### 5.3 官方首批学科插件包

源码位于 `dev-xiaoya-platform/plugins/`，已通过 `scripts/build_plugins.py` 构建并校验生成以下安装包：

| 插件 ID | 名称 | 分类 | 产物路径 |
| --- | --- | --- | --- |
| `homework-2` | 作业本 2.0 | `core` | `dev-xiaoya-platform/plugins/dist/homework-2.xiaoyaapp` |
| `vocab-trainer` | 英语自然拼读与背词 | `training` | `dev-xiaoya-platform/plugins/dist/vocab-trainer.xiaoyaapp` |
| `chinese-dictation` | 语文错字听写与问生字 | `textbook` | `dev-xiaoya-platform/plugins/dist/chinese-dictation.xiaoyaapp` |

## 6. 旧数据迁移与日常运维验证

### 6.1 迁移原「小米成长（`dev-xiaoai`）」历史数据

脚本 `dev-xiaoya-platform/scripts/migrate_from_xiaoai.py` 会将 `focus_sessions`、`orchard_trees`、`orchard_basket` 幂等导入平台库，重复执行不会产生重复记录：

```bash
cd /Users/pang/Documents/dev-private/dev-xiaoya-platform
/opt/homebrew/bin/python3 scripts/migrate_from_xiaoai.py \
  --source /path/to/xiaoai.db \
  --target /path/to/platform.sqlite3 \
  --family-id <目标family_id>
```

执行完成后会输出 JSON 格式的导入计数与迁移后的 `afterSnapshot` 供核对。

### 6.2 本地开发与回归验收命令

> 注意：macOS 系统自带 `/usr/bin/python3` 为 3.9，平台代码使用 Python 3.10+ 类型语法，请统一使用 `/opt/homebrew/bin/python3`。

- **平台端构建插件并运行全部成长/遥控/插件单测**：
  ```bash
  cd /Users/pang/Documents/dev-private/dev-xiaoya-platform
  /opt/homebrew/bin/python3 scripts/build_plugins.py
  /opt/homebrew/bin/python3 -m unittest tests/test_growth_remote.py tests/test_plugins.py -v
  ```
- **Mac 端核心 Swift 文件快速语法校验**：
  ```bash
  cd /Users/pang/Documents/dev-private/dev-xiaoya
  swiftc -parse \
    App/Sources/Host/XiaoyaOSServices.swift \
    App/Sources/Host/NativeLittleForestView.swift \
    App/Sources/Host/LiquidGlassDesktopPrototype.swift \
    App/Sources/Host/HostWindowController.swift \
    Packages/XiaoyaCore/Sources/XiaoyaCore/Policy/PolicyEngine.swift \
    Packages/XiaoyaCore/Sources/XiaoyaCore/StateMachine/AppSessionCoordinator.swift \
    Packages/XiaoyaCore/Sources/XiaoyaCore/Bridge/BridgeRouter.swift \
    Packages/XiaoyaPlatform/Sources/XiaoyaPlatform/Platform/PlatformGrowthSync.swift \
    Packages/XiaoyaPlatform/Sources/XiaoyaPlatform/Platform/PlatformDesktopSync.swift
  ```

### 6.3 里程碑提交索引

- `dev-xiaoya`：`edf5579`（Phase 1 OS 内核与桌面闭环）→ `9f6a02e`（Phase 3 平台 SSE 遥控与成长队列同步）→ `1259b9d`（Phase 4 `growth.emit` 协议与内核转发）
- `dev-xiaoya-platform`：`b857e6f`（Phase 2 成长服务、手机遥控与迁移脚本）→ `f5562aa`（Phase 4 `growth.emit` 能力契约与 3 个学科插件包）
