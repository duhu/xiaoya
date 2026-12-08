# 小芽学习桌面（Xiaoya Learning OS）统一架构与接入指南

> 适用范围：`dev-xiaoya`（macOS 大屏宿主桌面）、`dev-xiaoya-platform`（家庭平台与手机遥控服务）、`dev-xiaoai`（原「小米成长」数据迁出源）\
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
    Growth["GrowthLedgerService\n6 阶段小树 / 小森林 / SQLite 成长快照"]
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
   - 学习奖励的能量自动加给主树。每颗小星星可给指定树加 3 点能量，或给指定果种加 3 点发芽能量。树首次达到 300 点结 1 颗熟果，此后每累计 15 点循环能量触发结果，每棵树最多同时挂 4 颗。熟果可以摘进果篮，也可以落地育苗。果种达到 20 点发芽能量可长成一棵初始 45 能量的 Lv.2 新树，小森林最多 9 棵树。
   - 本机将成长快照写入 SQLite 的 `native_growth_state`。需同步的事件携带 `eventId` 写入 `native_growth_outbox`，收到平台回执后按事件 ID 清理。旧版 `growth_ledger.json` 用于旧数据迁移和本机存储回退。
3. **`DabingCompanionService`（`NativeDabingPetController`）**：通过 `DabingPetEventBus.shared` 响应专注开始、走神、完成、外部插件打卡与家长鼓励事件，驱动气泡台词、亲密度与情绪动画。
4. **`XiaoyaVoicePlayer`**：离线播放 `App/Resources/PetVoices/` 中的 15 条 WAV 语音（`pet_voice_00.wav` ~ `pet_voice_14.wav`）与索引表 `pet_voice_index.json`。

### 3.2 原生桌面小组件：「我的小树」

- 在 `Packages/XiaoyaCore/Sources/XiaoyaCore/Desktop/DesktopLayout.swift` 中注册为内置小组件 `"my-tree"`，并在 `dev-xiaoya-platform/xiaoya_platform/desktop_config.py` 中同步放行校验。
- 在桌面常驻展示当前主树阶段、能量进度条、连学天数、星星余额，支持一键「喂 1 颗星 (+3)」及一键「进小森林」。

### 3.3 平台实时通道、云端水合与在线态联动

- `HostWindowController` 启动时将 `PlatformDesktopSync` 绑定至 `XiaoyaOSKernel.shared.attachPlatformSync(_:)`。
- 配对完成、换绑家庭或重装启动后，桌面先尝试上行当前 `PlatformGrowthScope` 的待同步事件，再调用 `GET /api/v1/device/growth` 拉取家庭快照。同一范围有待同步事件时，桌面暂缓覆盖本机快照。切换范围时，桌面按新范围加载平台快照，待同步队列仍按范围隔离。
- **Mac → 手机专注态实时回传**：专注开始、三态切换、结束以及运行中每 10 秒，客户端自动调用 `POST /api/v1/device/focus-state` 上报实时专注状态，手机 `/remote` 顶部状态条每 4 秒刷新展示。
- **真实平台在线态联动**：已配对模式下，桌面状态栏与 `launcher.getStatus` 的 `online` / `platformConnected` 实时跟随 `PlatformDesktopSync` 的 SSE 与心跳连接态。
- **纯逻辑下沉 `XiaoyaCore`**：专注分段统计、3 秒防误触合并、能量格/星星结算与 6 阶段成长规则已下沉至 `Packages/XiaoyaCore/Sources/XiaoyaCore/OS/OSKernelLogic.swift`，并配套 `OSKernelLogicTests.swift`。

### 3.4 小森林本机与平台结算差异

已摘果子按果种记在果篮里，每种分别保存当前可用库存和累计采摘。采摘时两项各加 1，喂大饼或首次染围巾时只扣可用库存。树上熟果和地上果种逐颗保存，果种还有自己的发芽进度。桌面把这些字段存进同一份 SQLite 成长快照，家庭平台分别存入 `orchard_basket` 和 `orchard_fruits`。 [本机模型](../App/Sources/Host/LittleForest/LittleForestModels.swift#L63) · [平台表结构](../../dev-xiaoya-platform/xiaoya_platform/migrations/009_growth_orchard_remote.sql#L55)

桌面先更新本机快照，再上传成长事件。平台按家庭账本重新结算，桌面收到回执后拉取家庭快照。平台按 `eventId` 对重试去重，两个设备独立发出的操作各有自己的事件 ID。采摘、落地和喂果种的事件未携带果实实例 ID，因此平台可能处理另一颗果实。 [本机事件](../App/Sources/Host/LittleForest/LittleForestStore.swift#L435) · [平台事件处理](../../dev-xiaoya-platform/xiaoya_platform/orchard_service.py#L277) · [桌面回填](../App/Sources/Host/XiaoyaOSServices.swift#L1121)

| 场景 | 本机结算 | 平台结算与可见差异 |
| --- | --- | --- |
| 已满级的树一次收到 30 点能量，结果进度从 0 开始 | 本次最多结 1 颗，剩余 15 点留到后续入账处理。 | 树上有两个空位时本次结 2 颗，结果进度归零。两边的挂果上限都是 4 颗，达到上限时已触发的结果机会会消耗。 |
| 同种熟果有多颗，摘果或选「落地育苗」 | 处理点中的那颗熟果。 | 按果种处理最早的一颗熟果。同种果子挂在多棵树时，同步后可能换成另一棵树少一颗果子。 |
| 两台设备各摘了最后一颗同种熟果 | 两台设备各以自己的快照判断是否可摘。 | 第二笔即使找不到树上熟果，也会增加库存、累计采摘和亲密度。同一颗果子可能在家庭账本上记为两次采摘。 |
| 地上有多颗果种，或目标果种已经发芽 | 选中的果种加 3 点。找不到目标时保留星星。 | 先扣 1 星，再为最早落地的果种加 3 点。点中的果种可能没有进度变化。家中已没有落地果种时，平台仍会扣星并返回事件回执。 |
| 熟果落地，或另一台设备已将森林种满 | 按原树位置计算落点。已有 9 棵树时关闭落地入口。 | 平台沿用生成熟果时的坐标，多颗果种可能在回填后重叠。平台在发芽时检查 9 棵上限，因此其他设备此前发出的落地事件仍可能在满园时生效。 |
| 两台设备尝试用掉最后一颗库存果子 | 喂大饼或首次染围巾前检查库存。 | 喂食事件可在库存为 0 时增加亲密度，首次染色也可在无库存时解锁围巾。家庭账本可能把同一份库存用于两次奖励。 |
| 喂指定树时，平台找不到相同槽位的树 | 点中的树加 3 点。找不到目标时保留星星。 | 平台有星星余额时会把 3 点加给主树。目标树只存在于本机快照时可能出现这种变化。 |
| 使用体验升阶或在小森林摸大饼 | 体验可直接增加累计能量、升阶或触发结果。抚摸给小森林账本亲密度加 1，并单独更新宠物档案。 | 体验和小森林抚摸亲密度只保存本机快照，平台回填后这些字段可能回退。 |
| 未配对期间积累成长进度，之后首次配对 | 未配对的事件写入 `device-local` 队列。 | 配对后上传当前范围的队列，家庭快照可能覆盖尚未迁入平台的主树、星星和果篮。已配对期间的断网事件属于对应范围，恢复网络后会重试。 |
| 成长足迹遇到间隔学习、跨周或时区边界 | 按本机星期几更新快照。当前星期格首次点亮时，连学天数加 1。 | 平台按日期记账，根据是否紧接前一天计算连学，并按平台日期重建本周足迹。原生专注事件未传 `sessionDate` 时，平台取 UTC 事件时间的日期部分。回填后连学天数或小花所属日期可能变化。 |

已配对时，作业本、背词和听写会先保存学习进度，平台领奖并回填后，小森林才显示奖励。原生专注结束时先更新本机成长账本，两条路径的反馈时间不同。 [学习记录保存](../Packages/XiaoyaPlatform/Sources/XiaoyaPlatform/Platform/PlatformPairingClient.swift#L364) · [专注入账](../App/Sources/Host/XiaoyaOSServices.swift#L908)

验证依据为桌面 `a271402` 与平台 `d7062a7`。平台既有 8 项成长测试通过，另用临时数据库验证了批量结果、挂果上限、果种坐标重叠、果种选择、无熟果仍入篮、空篮仍可消费、满园仍可落地和无果种仍扣星。桌面行为按 Swift 源码核对，双设备交互和跨午夜表现待实机复核。 [平台回归测试](../../dev-xiaoya-platform/tests/test_growth_remote.py)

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
| `orchard_basket` | 按果种分别保存累计采摘数和当前库存，库存可用于喂大饼或首次染围巾 |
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
