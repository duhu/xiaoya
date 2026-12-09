# XiaoyaLauncher Agent 开发与发布规范（AGENTS.md）

本文件为所有在此仓库协作的 AI Agent 与开发者提供统一规范，尤其是**打包构建、版本号递增、Ed25519 签名与在线更新发布**的标准执行流程。

---

## 1. 仓库结构速览

- `Packages/XiaoyaAI/`：全桌面 OS 共享的基础 AI 与语音协议底座（零三方依赖：`XiaoyaAIChatTransport`、`XiaoyaAIPromptProfile`、`XiaoyaAIASRTransport`、`XiaoyaAITTSTransport`、`XiaoyaAIWAVEncoder`、双通道路由与安全环境变量透传）
- `Packages/XiaoyaCore/`：领域模型、状态机、Bridge v2 路由、桌面布局与核心纯逻辑（SwiftPM）
- `Packages/XiaoyaPlatform/`：SQLite WAL 存储、家长 PIN（`AdminPolicyStore` / `ParentPinVerifier`）、平台同步、`FocusCompanionStateMachine`、宿主在线更新器（`LauncherUpdater`）
- `App/Sources/`：macOS 宿主应用（`Host/{Widgets,LittleForest,DabingPet,Desktop,Window}/`、`ParentUI/`、`Kiosk/`、`Cast/`、`Recovery/`）
- `Supervisor/`、`AudioCapture/`、`Tools/ExamCropPrototype/`：独立辅助进程与沙盒切图组件
- `Web/`：Bridge SDK、独立应用示例（`demo-hello` / `demo-reader` / `focus-timer`）与合规校验测试（桌面已全面原生化，不再包含 Web 兜底首页）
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
npm --prefix Web run build
node Ops/validate-app.mjs --built

# 3. Debug 全 Target 编译（XiaoyaLauncher / XiaoyaSupervisor / XiaoyaAudioCapture / XiaoyaExamCrop）
xcodebuild -project XiaoyaLauncher.xcodeproj -scheme XiaoyaLauncher -configuration Debug \
  -derivedDataPath build/DerivedData build
```

---

## 3. 标准打包构建与在线更新发布流程（SOP）

> 打包与发布按以下顺序执行。只打包时，完成产物校验并交付本地文件。部署后端服务与向家庭设备发布更新包分别执行。沿用标准拖放安装流程。

### Step 1：确认源码和发版版本

1. 核对构建分支与 commit。要求使用最新代码时，先同步并核对目标分支的远端提交。工作区有未提交改动时，确认哪些改动属于本次构建。交付时记录 commit 和实际纳入的未提交改动。
2. 要发布新版本时，先在目标环境的「桌面更新」页核对目标家庭的当前发布版本和 Build，并确认待升级设备的版本。更新 [`project.yml`](project.yml) 中的 `CFBundleShortVersionString` 和整数 `CFBundleVersion`，两项都递增。后端和客户端先比较版本号，版本号相同时再比较 Build。
3. 运行 `xcodegen generate` 同步 `App/Resources/Info.plist`，再按第 2 节运行测试和构建门禁。

### Step 2：确认 Ed25519 发布私钥与默认钉扎公钥

构建机使用既有的 `~/.xiaoya/release-signing.pem`，权限为 `0600`。用下面的命令导出公钥，核对它与 [`project.yml`](project.yml) 的 `XIAOYA_UPDATE_PUBLIC_KEY` 一致。发布前再核对包内的 `XiaoyaUpdatePublicKey` 与目标后台数据目录下 `launcher-releases/ed25519-public-key` 一致。

```sh
node Ops/release-sign.mjs pubkey --key "$HOME/.xiaoya/release-signing.pem"
```

私钥缺失或公钥不匹配时，先确认正确的发布身份。**不得用 `keygen` 写入正式私钥路径**，该命令会覆盖已有文件。已安装客户端与已配置后台都钉扎原公钥，轮换需单独安排。私钥留在构建机。

### Step 3：执行一键 Universal Release 打包与签名

在仓库根目录执行。需要使用自定义输出目录时，替换 `release_dir` 的值。后续验收和上传沿用同一目录与包名。

```sh
release_dir="$PWD/build/release"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Resources/Info.plist)"
package_name="XiaoyaLauncher-${version}-universal"

./Ops/package-release.sh \
  --out "$release_dir" \
  --sign-key "$HOME/.xiaoya/release-signing.pem" \
  --release-notes "简明中文更新说明（会展示在家长中心更新卡片中）"
```

- 如已配备 Apple Developer ID 证书，追加 `--sign 'Developer ID Application: ...' --team-id <TEAM_ID>`。
- 如需内置 AirPlay，先在最新 `main` 上用 `./Ops/build-airplay-runtime.sh build/airplay-runtime-native` 编译新版零 GStreamer 原生运行库（产出单文件 Universal `Helpers/XiaoyaAirPlayHelper` 与 `Resources/AirPlay-Licenses/`），再追加 `--airplay-runtime "$PWD/build/airplay-runtime-native"`，并将后续校验的 `package_name` 改为 `XiaoyaLauncher-${version}-universal-airplay`。**严禁复用旧版 `Helpers/uxplay` + GStreamer 目录**（`package-release.sh` 会直接拒绝）。打包后核对 `Contents/Helpers/XiaoyaAirPlayHelper` 存在于成品且为 Universal，且无残留 `Helpers/uxplay` 或 `Frameworks/AirPlay`。
- 仅在刚刚跑完 `npm --prefix Web run build` 且未改动 `Web/` 时才可加 `--skip-web-build`。
- 脚本内置防线会拒绝已废弃的 `App/Resources/BundledWeb` 残留目录，并自动校验 4 个二进制均为 `arm64 + x86_64` Universal、`codesign --verify --deep --strict`、相机/麦克风/ExamCrop 沙盒 entitlements 与隐私描述。

### Step 4：校验发行产物与 Ed25519 签名

用 Step 3 的实际 `release_dir` 和 `package_name` 校验。DMG 用只读挂载检查实际成品内容。

```sh
(
  set -eu
  app_path="$release_dir/$package_name/XiaoyaLauncher.app"
  (cd "$release_dir" && shasum -a 256 -c SHA256SUMS.txt)
  pinned_key="$(/usr/libexec/PlistBuddy -c 'Print :XiaoyaUpdatePublicKey' \
    "$app_path/Contents/Info.plist")"
  node Ops/release-sign.mjs verify --manifest "$release_dir/launcher-release.json" --pubkey "$pinned_key"
  /usr/bin/codesign --verify --deep --strict "$app_path"

  /usr/bin/unzip -Z1 "$release_dir/$package_name.zip" |
    awk -F/ '$1 == "XiaoyaLauncher.app" { app = 1 }
      $1 != "XiaoyaLauncher.app" && $1 != "__MACOSX" { extra = 1 }
      END { exit (!app || extra) }'

  mount_point="$(mktemp -d /tmp/xiaoya-release-dmg.XXXXXXXX)"
  mounted=0
  trap 'if [ "$mounted" = 1 ]; then hdiutil detach "$mount_point" -quiet || exit 1; fi
    rmdir "$mount_point"' EXIT
  hdiutil attach -readonly -nobrowse -mountpoint "$mount_point" "$release_dir/$package_name.dmg" -quiet
  mounted=1
  test -d "$mount_point/XiaoyaLauncher.app"
  test "$(readlink "$mount_point/Applications")" = /Applications
  test -z "$(find "$mount_point" -maxdepth 1 -name '*.command' -print)"
)
```

产物验收后清理临时编译目录 `build/DerivedData-Release`。

### Step 5：产物交付与在线更新发布

归档同一次构建的四个文件和源码记录。默认输出目录为 `build/release/`，也可通过 `--out` 为每个版本指定独立目录。

1. `${package_name}.dmg` 用于新设备拖放安装。
2. `${package_name}.zip` 用于在线更新，顶层包含 `XiaoyaLauncher.app/`。
3. `launcher-release.json` 是与 ZIP 配套的签名发布清单。
4. `SHA256SUMS.txt` 保存发行校验记录。

收到发布指令后，确认环境和目标家庭再登记。同一版本和 Build 可用原 ZIP 与原签名清单重试。内容变更后构建更高版本。

| 目标环境 | 构建与签名 | 发布目标 |
| --- | --- | --- |
| 办公 | `bam.work` 的 `/Users/pang/Documents/dev-private/dev-xiaoya` | SSH `bam.server`（`bam@bamserver.local`），后台 [桌面更新](http://BamServer.local:8087/admin/launcher-updates) |
| 家庭 | 通过已有 SSH 通道在 `bam.air` 上构建 | 通过已有 SSH 通道在 `bam.home` 上登记，连接和服务路径以家庭环境核验结果为准 |

手工发布时，在目标后台的「桌面更新」页选同一次构建的 ZIP 和清单。Agent 从 `bam.work` 发布办公版时，将这两个文件上传到 `bam.server` 的私有临时目录，再用 `/opt/homebrew/bin/python3.13` 从 `/Users/bam/.local/share/xiaoya-platform/current` 运行 `publish-launcher-release`。数据目录为 `/Users/bam/Library/Application Support/XiaoyaPlatform`。完整命令和两套环境的核对步骤见 [运维与恢复手册](docs/运维与恢复手册.md#31-两套环境的桌面更新发布)。

发布后在目标家庭的后台核对版本与 Build，用一台配对到该环境的旧版 Mac 检查更新、下载并重启，确认 App 已替换及版本正确。包含 AirPlay 时实测投屏。只验到模拟设备成功下载时，记录实机替换仍待验收。单机恢复可用 `XiaoyaLauncher.previous.app`。给已升级设备推送修复时，构建并发布更高版本。

后端接口规格与客户端验签细节见 [docs/安装与在线更新设计.md](docs/安装与在线更新设计.md)；多账户 `/Library` 只读运维与应急回滚见 [docs/运维与恢复手册.md](docs/运维与恢复手册.md)。

---

## 4. 关键红线（禁止事项）

1. **严禁提交私钥或临时构建产物**：`~/.xiaoya/release-signing.pem`、`build/`、`XiaoyaLauncher.xcodeproj/` 绝不入库。
2. **严禁留下已废弃的 `App/Resources/BundledWeb/`**：桌面已完全使用原生 SwiftUI Liquid Glass，不再内置 Web 兜底首页或应用包，残留该目录会导致 `package-release.sh` 失败。
3. **严禁在 `build/` 留下多个一次性 DerivedData 目录**：日常构建统一复用 `build/DerivedData`，Release 打包验收完清理 `build/DerivedData-Release`。
4. **严禁修改 `build/release-baselines/` 下属于相邻仓库 `dev-xiaoya-platform` 的 worktree**，也不要跨仓库修改 `dev-xiaoai`。

---

## 5. 本机正式版与 Debug 隔离

正式版使用 Bundle ID `cn.pang.xiaoya.launcher`，标准安装位置为 `/Applications/XiaoyaLauncher.app`。保留既有的用户数据目录 `~/Library/Application Support/XiaoyaLauncher/`、系统级策略目录 `/Library/Application Support/XiaoyaLauncher/`、设备配对和登录监督。两套在线更新环境都只接收流程第 3 节产出的签名 Release 包。

Debug 产物放在 `build/DerivedData/Build/Products/Debug/`。同一 macOS 账号内运行时，Debug 应使用独立 Bundle ID `cn.pang.xiaoya.launcher.debug`、独立 UserDefaults 域和用户数据目录 `~/Library/Application Support/XiaoyaLauncher-Debug/`。SQLite、家长 PIN、设备配对凭据和已安装独立应用的数据均放在 Debug 的独立目录。调试配对只连接开发后台。Debug 默认关闭正式在线更新和登录监督，不读写正式系统级策略，不注册或调用正式版的 Supervisor 服务。

**当前代码尚未实现上述应用级隔离。** 现有 Debug 与 Release 共用 Bundle ID、用户数据与配对路径，Debug 启动时也会检查配对后台的在线更新。本机账号已有正式版数据时，使用独立的 macOS 测试账号试跑 Debug，只配对开发后台或保持未配对，并且不注册正式版登录监督。独立账号仍会读取机器级 `/Library/Application Support/XiaoyaLauncher/` 的策略和管理员 PIN。需要验证独立策略或监督时，使用没有正式版系统级配置的测试 Mac 或虚拟机。

验收隔离时，在同一账号中分别启动两套包，核对 Bundle ID、偏好域、SQLite 路径、配对目标与更新入口。修改 Debug 的设置或配对后，复查正式版设置、配对及监督状态。

---

## 6. OS 级基础能力复用规范（禁止重复造轮子）

面向整个小芽学习桌面 OS 的基础能力（**多模态/文本大模型对话与评分、语音识别 ASR、语音合成 TTS、书桌拍照录入与多端采集舞台、模型配置路由**）必须遵循**「统一协议 + 共享底座 + 统一采集界面 + 场景策略解耦」**原则：

1. **AI 对话 / 视觉推理 / 拍照评分的唯一真源在 `Packages/XiaoyaAI/`**：
   - 大模型对话、视觉理解与拍照评分（伴读答疑、作业批改、字词默写自检打分、问生字、阅读器等）统一通过 `XiaoyaAIChatTransport`、`XiaoyaAIPromptProfile`、`XiaoyaAIRoutingChatTransport` 实现；
   - 语音识别与合成统一通过 `XiaoyaAIASRTransport`、`XiaoyaAITTSTransport`、`XiaoyaAIPlatformSpeechClient`、`XiaoyaAIWAVEncoder` 实现；
   - **禁止**在任何单个业务视图、子功能或独立 Helper 里重复手写 HTTP/SSE 客户端、重复封装私有的 VLM/ASR/TTS 网络请求或复制粘贴底层协议代码。
2. **全 OS 优先复用家庭后台 `/admin/models` 托管能力**：
   - 主桌面经由 `PlatformDesktopSync`（`streamAIChat`、`transcribeSpeech`、`synthesizeSpeech`）调用；
   - 沙盒 Helper 由宿主通过 `XiaoyaAIHelperEnvironment` 安全环境变量透传（非 argv、不落盘）复用同一套家庭模型路由（Chat/Vision、Qwen-ASR、平台 TTS）；
   - 仅当未配对家庭账号、离线独立运行或平台对应槽位未开启时，才由统一底座平滑降级到本地直连或系统语音能力。
3. **书桌拍照录入与采集界面统一复用（严禁各业务自建相机/扫码拍照页）**：
   - 任何需要「书桌俯拍、拍照录入、手机 USB/扫码传图、手写纸面拍摄自检与整理」的功能（包括但不限于**试卷拍切、作业批改、伴读答疑、字词默写拍照评分与错字整理**等），**必须**走统一的采集接口与取景舞台（复用 `ExamDeskCameraEngine` 相机/校准/旋转/防重复拍、`ExamCastReceiver` 手机 USB `/desk` 与局域网扫码投屏、以及统一取景舞台与图片回调契约）；
   - **禁止**在默写字词、问生字或其他业务模块中各自另写一套 `AVCaptureSession` 相机视图、重复起一套手机扫码传图服务或另造一套独立拍照界面；
   - 各业务功能只通过统一的拍照录入接口获取规范化图像，并挂载自身的 `XiaoyaAIPromptProfile` 与业务结果面板（评分、错字整理、复盘等），共享同一套相机校准、手机机位连接与省电/画质优化成果。
4. **底层与场景解耦、控制成本**：
   - 底层底座只维护通用安全护栏（防看图编造、禁止 3xx 重定向、密钥日志 `<redacted>` 脱敏、合法 HTTP(S) 校验、无原始 LaTeX），不写死单一业务教学流程；
   - 各业务场景以 `XiaoyaAIPromptProfile` 注入专属人设与评分/教学策略，并按能力槽位（`vision` vs `llm`）及静止帧去重、前缀缓存友好原则精打细算控制 Token 成本。
5. **Swift 6 并发与系统回调红线**：
   - 涉及 macOS TCC 权限回调（`AVCaptureDevice.requestAccess`、`SFSpeechRecognizer.requestAuthorization`）、CoreAudio 实时音频 Tap（`AVAudioInputNode.installTap`）与语音识别回调时，必须从 `nonisolated` 函数中创建回调闭包，严禁在 `@MainActor` 方法内直接传递捕获主线程隔离的闭包（避免后台线程触发 `dispatch_assert_queue` SIGTRAP 闪退）。
