# XiaoyaLauncher

面向闲置 Mac mini M4 的 macOS 儿童学习终端（Swift 6 + AppKit + WKWebView + LaunchAgent 监督）。

## 文档索引

- Agent 开发、测试与发版 SOP：[AGENTS.md](AGENTS.md)
- 零脚本安装流程与在线更新设计（含后台契约）：[docs/安装与在线更新设计.md](docs/安装与在线更新设计.md)
- 运维、部署与恢复手册：[docs/运维与恢复手册.md](docs/运维与恢复手册.md)
- 上游需求与验收基线：[Kids-Launcher-技术设计.md](Kids-Launcher-技术设计.md)
- 可编码架构与接口设计：[docs/架构设计.md](docs/架构设计.md)
- 可编辑桌面、组件与专注计时接入设计：[docs/学习桌面与应用接入设计.md](docs/学习桌面与应用接入设计.md)
- 可编辑桌面与通用 App 契约与实施计划：[docs/桌面与通用App契约与实施计划.md](docs/桌面与通用App契约与实施计划.md)
- M2 评审与修复记录：[docs/M2-代码审查与修复交接.md](docs/M2-代码审查与修复交接.md)
- M2 本机验收：[docs/M2-本机验收-2026-12-02.md](docs/M2-本机验收-2026-12-02.md)
- 当前宿主框架交接：[docs/小芽宿主框架交接-2026-12-02.md](docs/小芽宿主框架交接-2026-12-02.md)
- [语文阅读书库与阅读计划 v1](docs/语文阅读书库与阅读计划实施规范.md) · [纸书伴读开发交接](docs/纸书伴读开发交接.md)
- 跨端协议契约：[Contracts/](Contracts/)

## 本地构建与运行

需要 macOS、包含 macOS 26 或更新 SDK 的 Xcode、`xcodegen` 和 Node.js 20.19 或更新的 20.x（或 22.12 及以上）。最低运行版本为 macOS 15。以下命令从仓库根目录运行。

```sh
./Ops/fetch-deps.sh
npm --prefix Web ci
npm --prefix Web run check
npm --prefix Web run build
swift test

xcodegen generate
xcodebuild -project XiaoyaLauncher.xcodeproj -scheme XiaoyaLauncher -configuration Debug \
  -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build

open build/DerivedData/Build/Products/Debug/XiaoyaLauncher.app --args --dev
```

`fetch-deps.sh` 下载并校验固定版本的 GRDB.swift。独立应用包由后台登记后发布到设备。若旧版小芽正在运行，先正常退出再打开刚构建的 `.app`。

macOS 15 及以上统一使用原生 Liquid Glass 学习桌面（macOS 26 自动启用原生 Liquid Glass 材质）。正式打包、零脚本安装、在线更新与版本回滚见[安装与在线更新设计](docs/安装与在线更新设计.md)与[运维与恢复手册](docs/运维与恢复手册.md)。

## 独立 App 接入

在 `Web` 安装依赖后，生成开发包并运行本机接入验收。

~~~sh
npm --prefix Web run build:app-kit
node Ops/check-external-app.mjs
~~~

开发包生成到 `build/XiaoyaAppKit-<SDK 版本>`，已有同名目录时会另建目录并打印路径。可把整个目录交给 App 开发者，内部包含 SDK、模板、打包工具和说明。验收命令从仓库外的临时目录构建两个 `.xiaoyaapp`，通过正式安装器装入隔离的测试目录，再用真实 WebKit 和 SQLite 验证 Bridge、权限与持久化。[独立开发包说明](Ops/app-dev-kit/README.md)

## 当前阶段

- **M0（已完成）**：`XiaoyaCore` 领域核心 + `XiaoyaPlatform` 容器/Scheme/Bridge + AppKit 外壳 + 本地首页与 `demo-hello` 演示工具。
- **M1（已完成）**：
  - `XiaoyaDatabase` + `GRDBProgressStore`：5 表 SQLite WAL 持久化（`task_snapshots`、`progress_checkpoints`、`sync_outbox`、`content_cache_index`、`auth_rate_limit`），事务性检查点+Outbox、离线任务快照回退；
  - `AdminPolicyStore` + `ParentPinVerifier`：管理员只读维护域策略覆盖、PBKDF2-HMAC-SHA256（31 万次迭代）恒定时间比对与重启不清零的递增防爆破锁；
  - `KioskController` + `KioskWindow`：锁屏/解锁、休眠/唤醒、会话切换与外接副屏遮罩监听（非 `.screenSaver` 层级保护中文输入法候选框与 TCC 弹窗）；
  - `Ops/fetch-deps.sh`（8 MB 固定版本 Release 源码包 + SHA-256 校验）与 `Ops/set-parent-pin.sh`。
- **M2（实现与本机构建验证完成）**：`XiaoyaSupervisor` 登录启动和进程观察、XPC 对端验签、启动超时退避、管理员暂停恢复，以及持久化确认后的家长退出。家长 PIN 限频在同一数据库事务内更新，首页区分离线、需重新绑定和服务不稳定。

发布签名和目标 M4 儿童账户下的自动启动、授权退出及故障恢复按[运维与恢复手册](docs/运维与恢复手册.md)验收。
