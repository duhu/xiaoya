# XiaoyaLauncher

面向闲置 Mac mini M4 的 macOS 儿童学习终端（Swift 6 + AppKit + WKWebView + LaunchAgent 监督）。

## 文档索引

- 上游需求与验收基线：[Kids-Launcher-技术设计.md](Kids-Launcher-技术设计.md)
- 可编码架构与接口设计：[docs/架构设计.md](docs/架构设计.md)
- 跨端协议契约：[Contracts/](Contracts/)

## 快速验证与运行（M0 完整界面闭环）

```sh
# 1. 运行核心层 + 平台层全部 Swift Testing 单元测试（16 项，无需 GUI / 网络）
swift test

# 2. 同步 Web 首页与随包学习工具资源，生成 Xcode 工程并构建 .app
./Ops/sync-web-assets.sh
xcodegen generate
xcodebuild -project XiaoyaLauncher.xcodeproj -scheme XiaoyaLauncher -configuration Debug \
  -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build

# 3. 启动普通窗口开发模式（体验：首页 -> 启动 demo-hello -> 保存检查点 -> 安全越权自检 -> 返回首页 -> 家长解锁[默认调试 PIN: 2468] -> 模拟故障恢复）
open build/DerivedData/Build/Products/Debug/XiaoyaLauncher.app
```

## 当前阶段

- **M0 界面闭环已完成**：
  - `XiaoyaCore`：状态机、注册表与路径/符号链接防逃逸、策略交集、Bridge 路由、离线 Outbox 与 Supervisor 状态机（13 项单测）
  - `XiaoyaPlatform`：`XiaoyaSchemeHandler`（`xiaoya-launcher://` 与 `xiaoya-app://`，含 `206 Range` 与严格 CSP）、`NavigationPolicy`、`BridgeGateway`、`WebContainerFactory`（3 项集成测）
  - `App/`：AppKit 宿主窗口、工具顶部原生返回栏、原生家长 PIN / 管理面板与零 WebKit 依赖恢复界面
  - `Web/`：`@xiaoya/bridge-sdk`、本地学习首页 `Web/launcher/` 与随包演示工具 `Web/apps/demo-hello/`
