# XiaoyaLauncher

面向闲置 Mac mini M4 的 macOS 儿童学习终端（Swift 6 + AppKit + WKWebView + LaunchAgent 监督）。

## 文档索引

- 上游需求与验收基线：[Kids-Launcher-技术设计.md](Kids-Launcher-技术设计.md)
- 可编码架构与接口设计：[docs/架构设计.md](docs/架构设计.md)
- 跨端协议契约：[Contracts/](Contracts/)

## 快速验证（M0）

```sh
# 1. 运行纯 Swift 核心层单元测试（Swift Testing，无需 GUI / 网络）
swift test

# 2. 使用 XcodeGen 生成 Xcode 工程
xcodegen generate
```

## 当前阶段

- **M0 骨架**：已完成 Git 初始化、`Package.swift`、`project.yml`、`Contracts/` 契约、`XiaoyaCore` 核心领域模块（状态机、注册表与路径防逃逸、策略交集引擎、Bridge 路由、离线 Outbox 与 Mock 后端、Supervisor 状态机）及 Swift Testing 单元测试。
