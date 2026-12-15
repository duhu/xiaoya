# XiaoyaLauncher Agent 开发与发布规范（AGENTS.md）

本文件为所有在此仓库协作的 AI Agent 与开发者提供统一规范，尤其是**打包构建、版本号递增、Ed25519 签名与在线更新发布**的标准执行流程。

---

## 1. 仓库结构速览

- `Packages/XiaoyaAI/`：全桌面 OS 共享的基础 AI 与语音协议底座（零三方依赖：`XiaoyaAIChatTransport`、`XiaoyaAIPromptProfile`、`XiaoyaAIASRTransport`、`XiaoyaAITTSTransport`、`XiaoyaAIWAVEncoder`、双通道路由与安全环境变量透传）
- `Packages/XiaoyaCore/`：领域模型、状态机、Bridge v2 路由、桌面布局与核心纯逻辑（SwiftPM）
- `Packages/XiaoyaPlatform/`：SQLite WAL 存储、家长 PIN（`AdminPolicyStore` / `ParentPinVerifier`）、平台同步、`FocusCompanionStateMachine`、宿主在线更新器（`LauncherUpdater`）
- `Packages/XiaoyaUI/`：主桌面与 `ExamCropKit` 共享的 Liquid Glass / 晨光纸面设计系统与动效令牌（`XiaoyaDesignSystem`、`XiaoyaMotionSystem`）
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

# 3. Debug 全 Target 编译（XiaoyaLauncher（已内置 ExamCropKit） / XiaoyaSupervisor / XiaoyaAudioCapture）
xcodebuild -project XiaoyaLauncher.xcodeproj -scheme XiaoyaLauncher -configuration Debug \
  -derivedDataPath build/DerivedData build
```

---

## 3. 标准打包构建与在线更新发布流程（SOP）

> **统一单轨发布原则**：**开发 → 唯一签名机一次构建归档（不可变联合发布包）→ 办公预发（Staging：`bam.server`）验证 → 家庭生产（Prod：`bam.home`）原包晋升**。两套环境严格复用**同一份**经 Ed25519 签名验收的发布包，不再在家庭机器重新构建或重复签名。

### 3.0 推荐入口：统一发布与晋升引擎（`Ops/release-flow.sh`）

配置模板见 [`Ops/deploy-targets.example.json`](Ops/deploy-targets.example.json)，本机实际配置存于 `~/.xiaoya/deploy-targets.json`（权限 `0600`，**绝不入库**）。

```sh
# 1. 查看本地归档包、NAS 产物库与预发/生产环境实时状态（含环境标识、schema 版本与当前 OTA）
./Ops/release-flow.sh status

# 2. 推荐先递增 project.yml 版本并提交（保持归档包 dirtyWorkingTree=false、commit 严格可追溯），再一次构建联合发布包：
#    产出：build/releases/v<ver>-b<build>/（含 .dmg / .zip / launcher-release.json / xiaoya-platform-<sha>.tar.gz / release-bundle.json / SHA256SUMS.txt）
./Ops/release-flow.sh build \
  --release-notes "简明中文更新说明（会展示在家长中心更新卡片中）"
# （也可在 build 中直接追加 --version 1.0.14 --build 15 自动改写 project.yml 并运行 xcodegen generate）

# 3. 晋升到办公预发（先在线备份 SQLite → 切换后端并同步「预发 · 办公」标识 → /healthz 严检 → 登记 OTA）
./Ops/release-flow.sh promote staging v1.0.14-b15

# 4. 办公实机验收并获用户明确确认后，将同一份已验签发布包晋升到家庭生产（内置先预发再生产防呆门禁）
./Ops/release-flow.sh promote prod v1.0.14-b15

# 5. 如需回滚到历史归档包或手动同步 NAS 产物库
./Ops/release-flow.sh rollback staging v1.0.13-b14
./Ops/release-flow.sh sync-artifacts v1.0.14-b15          # 推送至 NAS（若已启用）
./Ops/release-flow.sh sync-artifacts v1.0.14-b15 --pull   # 从 NAS 拉取并验签
```

#### Agent 接手执行发版标准检查表（必看）

任何 Agent 接手发布任务时，严格按以下 6 步执行，不得跳步：
1. **先查状态**：运行 `./Ops/release-flow.sh status` 核对 `staging`（`bam.server`）与 `prod`（`bam.home`）当前 `schemaVersion`、`current` 和 `OTA`；确认 `dev-xiaoya` 与相邻 `../dev-xiaoya-platform` 工作区干净且已推送 `origin/main`。
2. **跨 Python 版本与迁移演练（若后端有新迁移）**：`bam.server` 运行 Python 3.13，而 **`bam.home` 运行 Python 3.12**；若本次包含新 SQLite 迁移，先在 `bam.home` 用 `platform.sqlite3` 的临时副本演练 `migrate()` + `PRAGMA integrity_check` + `PRAGMA foreign_key_check`，确认零风险再发版。
3. **版本递增与干净提交**：递增 `project.yml` 的 `CFBundleShortVersionString` 与 `CFBundleVersion` → `xcodegen generate` → 提交推送，再运行 `./Ops/release-flow.sh build --release-notes "..."`（自动跑全量门禁、Universal + 零 GStreamer AirPlay 构建、Ed25519 签名、SHA-256、`codesign --verify --deep --strict`、只读 DMG 挂载校验并清理 `build/DerivedData-Release`）。
4. **先预发验证**：执行 `./Ops/release-flow.sh promote staging vX.Y.Z-bN`，核对 `status` 输出为 `env=预发 · 办公` 且新版本已登记。
5. **经用户确认再晋升生产**：**严禁未经用户确认或跳过 `staging` 直接执行 `promote prod`**（除非用户明确指示应急跳过）。获得确认后执行 `./Ops/release-flow.sh promote prod vX.Y.Z-bN`。
6. **生产后置核对**：核对 `status` 输出 `bam.home` 为 `env=生产 · 家庭`、目标 `schemaVersion` 与目标 `OTA`；并确认 `bam.home` 上独立运行的 4 个本地 MLX 守护进程（`mlx-asr` / `mlx-vlm` / `mlx-watchdog` / `sqlite-backup`，绑定在独立目录 `releases/mlx-split.*`）保持正常运行、未受干扰。

> **网络排查提示**：若 `bam.home` 访问变慢或超 300ms（退化到 Tailscale `DERP` 中继），用 `tailscale status` 与 `tailscale ping bam-home` 排查。macOS 上切勿把 `100.64.0.0/10` 写入 Shadowrocket 的 `bypass-tun`（会抢走 Tailscale 的 `utun` 路由导致 SSH 超时），只需保留在 `skip-proxy` 与 `[Rule]`；同时 `bam.home` 侧保持不开启接管全局 UDP 的 TUN 代理即可稳定维持国内公网 P2P 直连（约 30ms）。详参 [运维与恢复手册 §3.2](docs/运维与恢复手册.md#32-tailscale-跨网直连与代理分流避坑指南)。

> 若需要手工分步打包或排查底层步骤，以下 Step 1～Step 5 为底层规范细则（`Ops/release-flow.sh` 已完整自动化这些校验）。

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

| 目标环境 | 后台环境标识 | SSH 别名与运行布局 | 端口 / LaunchAgent / Python |
| --- | --- | --- | --- |
| 预发 · 办公（`staging`） | `XIAOYA_ENV_NAME=staging`（顶栏琥珀色 `预发 · 办公`） | `bam.server`，目录 `/Users/bam/.local/share/xiaoya-platform` | `:8087` / `cn.pang.xiaoya.platform` / `python3.13` |
| 生产 · 家庭（`prod`） | `XIAOYA_ENV_NAME=prod`（顶栏绿色 `生产 · 家庭`） | `bam.home`（Tailscale P2P 直连），目录 `/Users/pang/Services/xiaoya-platform`（**复用 `bam.work` 同一已验签发布包**；另含独立目录的 MLX 守护进程） | `:18087` / `cn.pang.xiaoya-platform` / `python3.12` |

手工发布时，在目标后台的「桌面更新」页选同一次构建的 ZIP 和清单。Agent 从 `bam.work` 发布办公版时，将这两个文件上传到 `bam.server` 的私有临时目录，再用 `/opt/homebrew/bin/python3.13` 从 `/Users/bam/.local/share/xiaoya-platform/current` 运行 `publish-launcher-release`。数据目录为 `/Users/bam/Library/Application Support/XiaoyaPlatform`。完整命令和两套环境的核对步骤见 [运维与恢复手册](docs/运维与恢复手册.md#31-两套环境的桌面更新发布)。

发布后在目标家庭的后台核对版本与 Build，用一台配对到该环境的旧版 Mac 检查更新、下载并重启，确认 App 已替换及版本正确。包含 AirPlay 时实测投屏。只验到模拟设备成功下载时，记录实机替换仍待验收。单机恢复可用 `~/Library/Application Support/XiaoyaLauncher/Backups/XiaoyaLauncher.previous.app`。给已升级设备推送修复时，构建并发布更高版本。

后端接口规格与客户端验签细节见 [docs/安装与在线更新设计.md](docs/安装与在线更新设计.md)；多账户 `/Library` 只读运维与应急回滚见 [docs/运维与恢复手册.md](docs/运维与恢复手册.md)。

---

## 4. 关键红线与日常防堆积规范（严禁留下垃圾）

1. **严禁提交私钥、目标配置或临时构建产物**：`~/.xiaoya/release-signing.pem`、`~/.xiaoya/deploy-targets.json`、`build/`、`XiaoyaLauncher.xcodeproj/` 绝不入库。
2. **严禁留下已废弃的 `App/Resources/BundledWeb/`**：桌面已完全使用原生 SwiftUI Liquid Glass，不再内置 Web 兜底首页或应用包，残留该目录会导致 `package-release.sh` 失败。
3. **严禁堆积散落构建目录与过程产物**：
   - 日常调试编译统一复用 `build/DerivedData`；禁止私自新建 `build/DerivedData-*`、`build/release-*`、`build/tmp*` 等一次性目录；
   - Release 打包统一通过 `./Ops/release-flow.sh build` 产出到 `build/releases/vX.Y.Z-bN/`，引擎会在 `build` 后自动清理 `build/DerivedData-Release`、历史散落目录与超出保留数（默认最新 3 份）的旧归档包；
   - 每次 `promote` 成功后，引擎自动按保留策略滚动清理目标服务器的旧 `releases/`（默认留 3 份，并自动解析所有 LaunchAgent plist 保护活跃服务与 `bam.home` 的 MLX 目录）、旧 `backups/`（默认留 7 份）与旧客户端 OTA `package.zip`（默认留 2 份）；
   - 如需主动瘦身或定期巡检，随时执行 `./Ops/release-flow.sh prune --dry-run` 预览，再运行 `./Ops/release-flow.sh prune`（追加 `--deep` 可连同 `build/DerivedData` 与 SwiftPM `.build` 一并清空）。
4. **任务结束前必须清理工作区与过时分支**：
   - 临时脚本、排查日志、实验数据放会话 scratch 目录，绝不残留在仓库根目录或 `Ops/`；
   - 特性分支合入 `main` 后立即清理已合并本地分支（`git branch -d`）与 `git fetch --prune`；禁止遗留废弃 worktree；
   - 严禁修改 `build/release-baselines/` 下属于相邻仓库 `dev-xiaoya-platform` 的 worktree，也不要跨仓库修改 `dev-xiaoai`。

---

## 5. 本机正式版与 Debug 隔离

正式版与 Debug 版已通过 [`XiaoyaAppEnvironment`](Packages/XiaoyaPlatform/Sources/XiaoyaPlatform/Runtime/XiaoyaAppEnvironment.swift) 实现**完整应用级隔离**，支持在同一 macOS 账号下安全共存，互不污染数据、配对或系统监督：

| 维度 | 正式版（`Release`） | 隔离调试版（`Debug`） |
| --- | --- | --- |
| App 名称 / 显示名 | `/Applications/XiaoyaLauncher.app`（`小芽学习桌面`） | `build/DerivedData/.../XiaoyaLauncherDev.app`（`小芽学习桌面 Dev`） |
| Bundle ID / UserDefaults 域 | `cn.pang.xiaoya.launcher` | `cn.pang.xiaoya.launcher.debug` |
| 用户数据目录（SQLite / PIN / 配对 / 应用） | `~/Library/Application Support/XiaoyaLauncher/` | `~/Library/Application Support/XiaoyaLauncher-Debug/` |
| 系统级 `/Library` 策略读取 | 开启（多账户只读保护优先） | **关闭**（重定向至 Debug 用户目录，不干扰正式策略） |
| 正式在线更新（OTA） | 开启（办公机连 `bam.server`、家用机连 `bam.home`） | **关闭**（不轮询、不自替换，界面显示 Dev 提示） |
| 登录监督（`SMAppService` / XPC） | 开启 | **关闭**（不注册、不注销、不连接正式版 Supervisor） |
| 界面识别标识 | 干净正式桌面 | 顶栏常驻琥珀色 `DEV 隔离调试版` 徽章 |

验收隔离时，可在同一 macOS 账号分别启动 `/Applications/XiaoyaLauncher.app` 与 `build/DerivedData/Build/Products/Debug/XiaoyaLauncherDev.app`，核对两者的 Bundle ID、数据目录、顶栏 Dev 徽章以及正式版数据零变化。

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

---

## 7. UI 视觉精致与克制红线（强制遵守）

所有 macOS 原生界面修改与新功能开发必须严格遵守 [`docs/小芽视觉设计规范.md`](docs/小芽视觉设计规范.md) 并复用 `App/Sources/Host/XiaoyaDesignSystem.swift` 与 `XiaoyaMotionSystem.swift`：

1. **严格单主色 + 中性纸面**：大面积背景与卡片必须保持晨光暖白/中性玻璃，全屏只使用 1 个动态主色（`accent`）做视觉焦点；**禁止**给不同统计卡片铺满蓝/粉/绿/黄/紫彩虹底色，语义状态色（琥珀/珊瑚红）只用于细圆点、微描边或小号文字。
2. **全界面 100% 禁用原生 Emoji**：导航 Tab、标题、按钮、资产卡、收藏明细、弹窗提示一律禁止使用原生彩色 Emoji；功能图标统一用 SF Symbols（`12–16pt`），果实与装扮等具象收藏统一用 `XiaoyaFruitGlyph` / `XiaoyaOutfitGlyph` / `XiaoyaGiftGlyph` 轻量单色线稿矢量；后台同步文本必须经 `XiaoyaTextSanitizer.clean(_:)` 过滤 Emoji 后再展示。
3. **一屏一主 CTA**：同一视野内最多只允许 1 个实心主色按钮（`XiaoyaPrimaryButtonStyle`），其余同级按钮必须降级为中性次按钮（`XiaoyaSecondaryButtonStyle`）或轻毛玻璃胶囊（`XiaoyaGlassPillButtonStyle`）；禁止在同屏并排放置多枚不同颜色的实心渐变大胶囊。
4. **图标尺寸收敛**：顶栏品牌小标 ≤ `28×28pt` 浅底单色，子卡片图标 ≤ `26–28pt` 轻底或纯 `15–16pt` SF Symbol；**禁止**在卡片内部放置 `40pt+` 带高光渐变与重阴影的「大图标方块（Medallion）」。
5. **统一弹窗壳体与交互反馈**：浮层原生窗口统一使用 `XiaoyaOverlayShell` 三段式顶栏（左小标+标题、中胶囊分段器、右轻量中性入口+统一 `32pt` 关闭钮）；所有可点击控件必须绑定 `XiaoyaMotion` 动效与 `xiaoyaPointerHover()` 手型光标。
6. **31 寸 / 60cm 儿童护眼字号红线（严禁 `< 13pt` 蚂蚁字）**：面向小学生在大屏显示器 60cm 健康坐距下使用，所有 macOS 屏幕界面文字**严禁低于 `13pt`**（A4 物理打印除外）；常规正文/按钮/预设选项使用 `15–16.5pt`，卡片与顶栏标题 `18.5–20pt`，汉字/词单/古诗展示 `21–28pt` 楷体加粗；统一复用 `XiaoyaType` 与高对比度 `XiaoyaPalette.secondaryInk`/`tertiaryInk`（严禁低于 `0.55` 透明度的浅灰字）。

