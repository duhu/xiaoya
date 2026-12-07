# XiaoyaLauncher Agent 开发与发布规范（AGENTS.md）

本文件为所有在此仓库协作的 AI Agent 与开发者提供统一规范，尤其是**打包构建、版本号递增、Ed25519 签名与在线更新发布**的标准执行流程。

---

## 1. 仓库结构速览

- `Packages/XiaoyaCore/`：领域模型、状态机、Bridge v2 路由、桌面布局与核心纯逻辑（SwiftPM）
- `Packages/XiaoyaPlatform/`：SQLite WAL 存储、家长 PIN（`AdminPolicyStore` / `ParentPinVerifier`）、平台同步、`FocusCompanionStateMachine`、宿主在线更新器（`LauncherUpdater`）
- `App/Sources/`：macOS 宿主应用（`Host/{Widgets,LittleForest,DabingPet,Desktop,Window}/`、`ParentUI/`、`Kiosk/`、`Cast/`、`Recovery/`）
- `Supervisor/`、`AudioCapture/`、`Tools/ExamCropPrototype/`：独立辅助进程与沙盒切图组件
- `Web/`：Web Launcher 兜底首页、Bridge SDK、独立应用示例与合规校验测试
- `Ops/`：构建、打包、Ed25519 签名、同步与高级多账户运维脚本
- `project.yml`：XcodeGen 唯一工程真源（**禁止手改 `XiaoyaLauncher.xcodeproj`**，增删文件或改版本号后必须运行 `xcodegen generate`）

---

## 2. 提交前必跑验证清单

任何代码修改在提交或打包前，必须全部通过以下命令：

```sh
# 1. 若增删 Swift 文件或改动 project.yml，先重新生成工程
xcodegen generate

# 2. 全量单元测试与合规门禁
swift test --package-path Packages/XiaoyaCore
swift test --package-path Packages/XiaoyaPlatform
swift test --package-path Tools/ExamCropPrototype
npm --prefix Web run check
node Ops/validate-app.mjs --all
node Ops/validate-app.mjs --built

# 3. Debug 全 Target 编译（XiaoyaLauncher / XiaoyaSupervisor / XiaoyaAudioCapture / XiaoyaExamCrop）
xcodebuild -project XiaoyaLauncher.xcodeproj -scheme XiaoyaLauncher -configuration Debug \
  -derivedDataPath build/DerivedData build
```

---

## 3. 标准打包构建与在线更新发布流程（SOP）

> 所有 Agent 在执行「打包 / 发版 / 生成更新包」任务时，**必须严格按以下步骤顺序执行**，不得回退到旧版 `.command` 终端安装脚本，也不得跳过校验或把私钥写入仓库。

### Step 1：递增版本号（仅发新版本时）
1. 修改 [`project.yml`](project.yml) 中的 `CFBundleShortVersionString`（如 `1.0.3` → `1.0.4`）和 `CFBundleVersion`（整数严格递增，如 `4` → `5`）。
2. 运行 `xcodegen generate` 自动同步更新 `App/Resources/Info.plist`。
3. 确认客户端版本号严格高于线上版本（客户端 `LauncherVersionComparator` 会拒绝同版本或降级更新）。

### Step 2：确认 Ed25519 发布私钥与默认钉扎公钥
- 本机私钥固定位置：`~/.xiaoya/release-signing.pem`（权限 `0600`，**严禁提交到任何 Git 仓库**）。
- 仓库 [`project.yml`](project.yml) 已默认钉扎对应公钥 `XIAOYA_UPDATE_PUBLIC_KEY`。
- 检查私钥是否存在且与 `project.yml` 公钥一致：
  ```sh
  node Ops/release-sign.mjs pubkey --key ~/.xiaoya/release-signing.pem
  ```
- 若在新构建机上首次生成（仅更换发布身份时）：
  ```sh
  node Ops/release-sign.mjs keygen --out ~/.xiaoya/release-signing.pem
  # 将输出的 XIAOYA_UPDATE_PUBLIC_KEY 更新至 project.yml 并重新 xcodegen generate
  ```

### Step 3：执行一键 Universal Release 打包与签名
```sh
./Ops/package-release.sh \
  --sign-key ~/.xiaoya/release-signing.pem \
  --release-notes "简明中文更新说明（会展示在家长中心更新卡片中）"
```

说明：
- 如已配备 Apple Developer ID 证书，追加 `--sign 'Developer ID Application: ...' --team-id <TEAM_ID>`。
- 如需随包内置离线 AirPlay 接收引擎，追加 `--airplay-runtime <universal-airplay-dir>`。
- 仅在刚刚跑完 `npm --prefix Web run build && ./Ops/sync-web-assets.sh --from-web-build` 且未改动 `Web/` 时才可加 `--skip-web-build`。
- 脚本内置防线会拒绝 `App/Resources/BundledWeb/Apps` 残留目录，并自动校验 4 个二进制均为 `arm64 + x86_64` Universal、`codesign --verify --deep --strict`、相机/麦克风/ExamCrop 沙盒 entitlements 与隐私描述。

### Step 4：校验发行产物与 Ed25519 签名
打包完成后必须执行以下校验，并清理临时中间构建目录 `build/DerivedData-Release`：

```sh
# 1. 核对 SHA-256 校验和
(cd build/release && shasum -a 256 -c SHA256SUMS.txt)

# 2. 核对 App 内钉扎公钥与 launcher-release.json 的 Ed25519 签名一致
PINNED_PUBKEY="$(/usr/libexec/PlistBuddy -c 'Print :XiaoyaUpdatePublicKey' \
  build/release/XiaoyaLauncher-*-universal/XiaoyaLauncher.app/Contents/Info.plist)"
node Ops/release-sign.mjs verify --manifest build/release/launcher-release.json --pubkey "$PINNED_PUBKEY"

# 3. 核对 DMG 为标准拖放结构（含 Applications 软链接，无 .command 脚本）
ls -la build/release/XiaoyaLauncher-*-universal/

# 4. 清理临时 Release 编译缓存，保持 build/ 整洁
rm -rf build/DerivedData-Release
```

### Step 5：产物交付与在线更新发布
`build/release/` 下最终产出 4 个文件：
1. `XiaoyaLauncher-<version>-universal.dmg`：给新设备安装用（标准拖放至 `Applications`，首次打开走 App 内图形化 PIN 引导）。
2. `XiaoyaLauncher-<version>-universal.zip`：上传至 `xiaoya-platform` 的在线更新包（顶层直接含 `XiaoyaLauncher.app/`）。
3. `launcher-release.json`：随 `.zip` 一起上传至 `xiaoya-platform` 的发布清单（含 `sha256`、`byteSize`、`ed25519Signature`、`releaseNotes`、`downloadPath`）。
4. `SHA256SUMS.txt`：发行校验记录。

后端接口规格与客户端验签细节见 [docs/安装与在线更新设计.md](docs/安装与在线更新设计.md)；多账户 `/Library` 只读运维与应急回滚见 [docs/运维与恢复手册.md](docs/运维与恢复手册.md)。

---

## 4. 关键红线（禁止事项）

1. **严禁提交私钥或临时构建产物**：`~/.xiaoya/release-signing.pem`、`build/`、`XiaoyaLauncher.xcodeproj/` 绝不入库。
2. **严禁留下 `App/Resources/BundledWeb/Apps/`**：`Ops/sync-web-assets.sh` 只同步 `Launcher`，残留 `Apps/` 会导致 `XiaoyaPlatformTests` 与 `package-release.sh` 失败。
3. **严禁在 `build/` 留下多个一次性 DerivedData 目录**：日常构建统一复用 `build/DerivedData`，Release 打包验收完清理 `build/DerivedData-Release`。
4. **严禁修改 `build/release-baselines/` 下属于相邻仓库 `dev-xiaoya-platform` 的 worktree**，也不要跨仓库修改 `dev-xiaoai`。
