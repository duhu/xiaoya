# 小芽独立 App 开发包

在本机使用 Node.js 20.19+ 的 20.x 或 Node.js 22.12+。`starter/` 是可以直接打包的应用，包含一份随包交付的 Bridge SDK。使用模板无需克隆宿主仓库或下载依赖。打包使用 macOS 自带的 `ditto`。

## 从空目录打包

将 `kit` 设为收到的开发包所在目录。在自己的工作目录运行以下命令。

~~~sh
kit="/path/to/XiaoyaAppKit-1.0.0"
cp -R "$kit/starter" ./example-notepad
node "$kit/tools/validate-app.mjs" ./example-notepad --host-version 1.0
node "$kit/tools/package-app.mjs" ./example-notepad ./packages
~~~

在小芽的「家长中心 → 应用管理」点击「导入应用包…」，选择命令输出的 `.xiaoyaapp`，确认其私有存储权限。打开应用，输入一条记录并保存，返回桌面后重新打开，确认读到同一条记录。另一个 App 使用自己的应用 ID，会获得自己的初始空记录。重复使用同一个 ID 会进入现有应用的更新流程。

## 接入自己的项目

- 在 `manifest.json` 设置自己的稳定应用 ID、应用版本、入口、图标和所需权限。兼容当前接入基线的 App 可以声明 `minimumHostVersion: "1.0.0"`。
- **macOS 26+ 原生 Liquid Glass 桌面适配**：
  - 实时应用卡片（`live-app`）运行在 **16pt 自适应网格**（默认 `30×22 ≈ 480×352px`，最小 `18×14 ≈ 288×224px`），宿主会注入 `html[data-xiaoya-mode="widget"][data-xiaoya-glass="1"]`、`--xiaoya-corner-inset-right`（44px）与 `--xiaoya-widget-radius`（24px）。建议在玻璃卡片态下将 `html, body` 设为透明背景，并使用柔和深墨文字（避免纯 `#000000`）。
  - 如需零 WebView 的轻量化桌面摘要卡片，可在应用根目录提供可选的 `native-card.json`（支持 `vstack`、`hstack`、`text`、`badge`、`icon`、`progress`、`chart`、`button`、`toggle`、`divider`、`spacer` 共 11 种声明式原语）。
- 如果项目已有打包器，可以用 `npm install "$kit/sdk"` 接入 `@xiaoya/bridge-sdk`，依赖包含编译后的 ES 模块和 TypeScript 类型。团队也可以用 `npm pack "$kit/sdk"` 生成可分发的版本化 npm 包。将 SDK 打入最终产物，检查产物的根目录含 `manifest.json`，再运行 `package-app.mjs`。模板里的相对路径导入适合无需打包器的项目。
- 首先等待 `appReady()`，从 `getAppDocument()` 读取 `revision`，保存时把它传给 `saveAppDocument(..., { expectedRevision })`。`FORBIDDEN` 表示当前会话缺少权限，`CONFLICT` 表示应重新读取最新文档，`STALE_SESSION` 表示原会话已结束。SDK 抛出的 `UNAVAILABLE` 表示页面未挂载小芽 Bridge。
- **桌面陪伴宠物「大饼」联动（Dabing Companion Protocol v1）**：应用可在关键学习节点调用 `emitPetEvent({ event, message?, rewardXp?, priority? })` 触发大饼的专注陪伴、庆祝欢呼、喝水/护眼提醒、鼓励、零食或玩球动作（支持 `focus.started` / `focus.completed` / `focus.interrupted` / `task.completed` / `milestone.achieved` / `break.suggested` / `encourage` / `snack.reward` / `play.invite`），也可调用 `getPetState()` 读取大饼当前状态与亲密等级。宿主自动实施 3 秒节流、单次 `rewardXp <= 5` / 每分钟 `<= 15` 防刷上限，以及专注期防打扰保护。
- `schemaVersion` 表示 Manifest 格式，当前为 `1`。Bridge 请求的 `v` 表示运行协议，SDK 自动填 `2`。`minimumHostVersion` 表示应用要求的三段宿主产品版本，支持此字段的宿主会在安装与启动注册时对照自己的构建版本。早于本接入基线的构建没有这个门禁。
- 将 HTML、JS、CSS、字体和图片放在应用包中，使用相对路径。部署目录只包含运行产物。具体契约见同目录的 `contracts/manifest.v1.schema.json` 与 `contracts/bridge.v2.ts`。

格式校验通过后，还应在受控宿主中重新打开 App 验证持久化，并确认未获批准的能力被拒绝。测试用的记录会按应用 ID 保存在本机。
