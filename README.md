# XiaoyaLauncher

面向闲置 Mac mini M4 的 macOS 儿童学习终端（Swift 6 + AppKit + WKWebView + LaunchAgent 监督）。

## 文档索引

- 上游需求与验收基线：[Kids-Launcher-技术设计.md](Kids-Launcher-技术设计.md)
- 可编码架构与接口设计：[docs/架构设计.md](docs/架构设计.md)
- 运维、部署与恢复手册：[docs/运维与恢复手册.md](docs/运维与恢复手册.md)
- 跨端协议契约：[Contracts/](Contracts/)

## 快速验证与运行（M1 单进程 Kiosk 与离线安全底座）

```sh
# 1. 拉取固定版本 GRDB.swift v7.12.1 源码包（8 MB + SHA-256 校验，不拉 300 MB Git 历史）
./Ops/fetch-deps.sh

# 2. 运行核心层 + 平台层全部 Swift Testing 单元测试（19 项）
swift test

# 3. 同步 Web 资源、生成 Xcode 工程并构建 XiaoyaLauncher.app
./Ops/sync-web-assets.sh
xcodegen generate
xcodebuild -project XiaoyaLauncher.xcodeproj -scheme XiaoyaLauncher -configuration Debug \
  -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build

# 4. 可选：在管理员账户初始化家长 PIN（写入 /Library/Application Support/XiaoyaLauncher/parent-auth.json）
sudo ./Ops/set-parent-pin.sh

# 5. 启动普通调试窗口
open build/DerivedData/Build/Products/Debug/XiaoyaLauncher.app
```

## 当前阶段

- **M0（已完成）**：`XiaoyaCore` 领域核心 + `XiaoyaPlatform` 容器/Scheme/Bridge + AppKit 外壳 + 本地首页与 `demo-hello` 演示工具。
- **M1（已完成）**：
  - `XiaoyaDatabase` + `GRDBProgressStore`：5 表 SQLite WAL 持久化（`task_snapshots`、`progress_checkpoints`、`sync_outbox`、`content_cache_index`、`auth_rate_limit`），事务性检查点+Outbox、离线任务快照回退；
  - `AdminPolicyStore` + `ParentPinVerifier`：管理员只读维护域策略覆盖、PBKDF2-HMAC-SHA256（31 万次迭代）恒定时间比对与重启不清零的递增防爆破锁；
  - `KioskController` + `KioskWindow`：锁屏/解锁、休眠/唤醒、会话切换与外接副屏遮罩监听（非 `.screenSaver` 层级保护中文输入法候选框与 TCC 弹窗）；
  - `Ops/fetch-deps.sh`（8 MB 固定版本 Release 源码包 + SHA-256 校验）与 `Ops/set-parent-pin.sh`。
