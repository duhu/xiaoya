# 小芽作业台（学习台）AI 后台全托管 · 跨会话实施交接方案

> **编写日期**：2026-12-10  
> **目标**：让小芽作业台（`XiaoyaExamCrop` / `ExamStudio`）的**伴读答疑 VLM、试卷切题 OCR、整页/单题作业批改（火山 Bot）以及语音 ASR/TTS** 全部统一由家庭后台 `/admin/models` 托管，家庭中所有已配对 Mac 做到**零本地 API Key、零手动配置**；客户端右上角设置弹窗精简为「后台托管状态总览 + 离线本地直连折叠兜底」。

---

## 1. 当前现状与核心缺口（已核实源码与线上两套环境）

### 1.1 两套线上后台 `/admin/models` 现状（2026-12-10 实测）
办公预发（`bam.server`）与家庭生产（`bam.home`）均已运行 `dev-xiaoya-platform @ 388f8ac`（schema v22），且均已录入以下模型槽位：

| 能力槽位（`capability`） | `bam.server`（预发） | `bam.home`（生产） | 客户端使用现状 |
| --- | --- | --- | --- |
| `vision` | 阿里百炼 `qwen4-35b-a3b`（默认）+ 本机 MLX | 阿里百炼 `qwen4-35b-a3b`（默认）+ 本机 MLX | ✅ 伴读答疑已通过 `/api/v1/device/models/chat/completions` 接入 |
| `speechASR` | 本机 MLX `Qwen3-ASR-1.7B` | 本机 MLX `Qwen3-ASR-1.7B`（默认） | ✅ 已通过 `XiaoyaAIHelperEnvironment` 透传 |
| `ocr` | 阿里云教育 OCR（默认）+ 火山 `EduQuestionCut`（已启用） | 火山 `EduQuestionCut`（默认）+ 阿里云教育 OCR | ❌ **小芽作业台未接入！仍强制读本地 `UserDefaults` Key** |
| **作业批改（Mark / Bot）** | 尚未建槽位/代理 | 尚未建槽位/代理 | ❌ **后端缺代理，客户端仍手填本地 `API Key + Bot ID`** |

### 1.2 代码脱节精确位置
1. **`Tools/ExamCropPrototype/Sources/ExamCropKit/Studio/ExamStudioModels.swift`**：
   - 第 174–180 行：`isCutReady` 与 `isMarkReady` 仅检查本地 `volcConfig.apiKey` / `volcConfig.botId`，完全忽略宿主透传的家庭后台凭据；
   - 第 464–476 行：`launchSheetJob` 与 `gradeSingleQuestion` 直接调用 `ExamVolcMarkClient.cutExam` / `markExam` / `markSingleQuestion` 直连云端，未走家庭后台代理。
2. **`App/Sources/Host/ExamCropTool.swift`**：
   - 第 80–106 行：已通过 `XiaoyaAIHelperEnvironment` 透传了 `XIAOYA_AI_CHAT_URL`、`XIAOYA_AI_CHAT_AUTH`、`XIAOYA_AI_MODELS_URL`、`XIAOYA_EXAM_EXTRACT_URL`、`XIAOYA_EXAM_EXTRACT_AUTH` 等环境变量（**注意：严禁通过命令行 argv 或落盘文件传 Token**），但尚未透传 `/api/v1/device/models/exam/cut` 与新增的 `/api/v1/device/models/exam/mark` 端点（或由 helper 从 `XIAOYA_AI_MODELS_URL` 统一派生同一源 `/exam/cut`、`/exam/mark`）。
3. **`Tools/ExamCropPrototype/Sources/ExamCropKit/Studio/ExamStudioView.swift`**：
   - 第 442–625 行：`serviceConfigPopover` 即使已连上家庭后台，依然默认摊开展示所有本地 `视觉模型 ID / Base URL / 伴读独立 API Key / 切题 API Key / Bot ID` 输入框，对家庭使用干扰过大。
4. **`dev-xiaoya-platform/xiaoya_platform/`**：
   - `exam_ocr.py` 已实现 `GET /api/v1/device/models/exam/cut`（返回可用 OCR 列表）与 `POST /api/v1/device/models/exam/cut`（同时支持 `aliyun-ocr` `RecognizeEduPaperStructed` 与 `volcengine-ask-echo` `EduQuestionCut`）；
   - `exam_extract.py` 已实现 `POST /api/v1/device/models/exam/extract`；
   - 尚未实现火山作业批改（`HomeWorkMark`：`submit` + `query` 轮询代理）及对应 `/admin/models` 配置模型与校验。

---

## 2. 目标架构与契约设计（严格遵循 `AGENTS.md` §6）

### 2.1 后端改动（`dev-xiaoya-platform`）

#### A. `/admin/models` 扩展火山作业批改配置（无需新 SQLite 迁移！）
`family_model_registry.profiles_json` 为 JSON 列表，可零迁移支持：
- **推荐方案（复用 `ocr` 能力或新增 `examMark` 能力）**：
  - 在 `model_registry.py` 的 `CAPABILITIES` 中新增 `"examMark"`（或复用 `"ocr"` + 区分 `provider = "volcengine-homework-mark"`），推荐新增清晰的能力值 **`examMark`**（前端显示名：`作业批改`），避免和 `ocr`（切题）的默认单选槽位冲突！
  - `provider = "volcengine-homework-mark"`：
    - `endpointURL`：`https://open.feedcoopapi.com/agent_api/agent/home_work/mark`（仅允许白名单 `open.feedcoopapi.com` HTTPS 源，防 SSRF，禁止 3xx 重定向！）
    - `modelId`：填写火山批改 **Bot ID**（例如 `7662576113400022566`，后端严格校验仅允许 `[A-Za-z0-9_-]{1,120}`）
    - `apiKey`：填写火山 Bearer API Key（加密/掩码存服务端，**永不下发给客户端**，响应仅返回 `hasAPIKey: true`）。
- 在 `web/admin.html` / `web/admin.js` 的「模型管理」弹窗中：
  - 下拉框新增 `examMark`（「作业批改」）能力选项；
  - 提供一键预设快捷按钮（如「火山切题 `EduQuestionCut`」「火山批改 `HomeWorkMark`」「阿里教育 OCR」「阿里百炼视觉」），自动填入正确的 `provider`、`endpointURL`、`capability` 与 `modelId` 提示（零内联样式/事件，严格满足 `script-src 'self'` CSP！）；
  - 可选增加「测试连通性」按钮（`POST /api/v1/admin/models/test`，仅验证配置合法与上游可达，不泄露密钥）。

#### B. 新增设备端作业批改代理接口（`xiaoya_platform/exam_mark.py` + `server.py`）
- **`GET /api/v1/device/models/exam/capabilities`**（或扩展既有 `GET /api/v1/device/models/exam/cut` + `GET /api/v1/device/models/exam/mark`）：
  - 返回当前家庭已启用的切题 OCR 列表（`cutProfiles`）、默认切题模型、以及作业批改是否就绪（`markReady: bool`、`markProfiles`），供作业台打开时一次性刷新顶部状态灯与切换菜单。
- **`POST /api/v1/device/models/exam/mark`**（Device Bearer 鉴权）：
  - 入参 JSON（限制图片 ≤ 8 MiB，校验 JPEG/PNG 魔数）：
    ```json
    {
      "imageBase64": "...",
      "mode": "fullPage" | "singleQuestion",
      "enableCrossJudge": false,
      "profileId": "可选指定批改配置 ID"
    }
    ```
  - 后端使用 `model_transport.read_model_response`（自带并发闸门、防 3xx 重定向、响应大小上限）向火山 `home_work/mark/submit` 提交并在服务端轮询 `home_work/mark/query`（参考 `ExamVolcMarkClient.swift` 的 `submit` / `query` 协议与超时上限 60s），返回与客户端现有 `ExamVolcMarkClient` 解析契约一致的结构化 JSON（含 `preprocessedImageBase64` / `questions` / `answerMarks` / `solution` / `estimatedCostYuan`）。
- **`POST /api/v1/device/models/exam/cut` 响应核对**：
  - 检查 `exam_ocr.py` 对 `volcengine-ask-echo` 的输出字段是否已包含 `preprocessedImageBase64`（去畸变底图）、`subjectType`、`departmentType` 与 `cutResults`（题框、题干印刷体、配图框），若缺字段则补齐，让作业台客户端走后台切题与本地直连拥有 **100% 同等画质与坐标精度**。

#### C. 兼容与安全红线
- **必须兼容 Python 3.12**（`bam.home` 运行 Python 3.12.16，`bam.server` 运行 Python 3.13）；
- 日志中严禁打印 `apiKey`、`Authorization` 或完整图片 base64；
- 严禁放开任意 URL 代理（所有外部上游严格域名白名单 + 禁用 3xx 重定向）。

---

### 2.2 客户端改动（`dev-xiaoya`）

#### A. 宿主安全透传（`Packages/XiaoyaAI` + `App/Sources/Host/ExamCropTool.swift`）
- 复用 `XiaoyaAIHelperEnvironment`（内存环境变量透传，不落盘、不进 argv）：
  - 既有 `XIAOYA_AI_MODELS_URL`（如 `http://.../api/v1/device/models`）与 `XIAOYA_AI_CHAT_AUTH`（`Bearer <deviceToken>`）即可作为统一真源，Helper 侧派生：
    - `GET/POST {modelsURL}/exam/cut`
    - `GET/POST {modelsURL}/exam/mark`
    - `POST {modelsURL}/exam/extract`
    - `POST {modelsURL}/chat/completions`
    - `POST {modelsURL}/speech/transcriptions`
  - 当家庭账号切换、登出或 Token 刷新时，`ExamCropTool.credentialsFingerprint` 已具备指纹变更自动重启 Helper 的保护机制，保持沿用即可。

#### B. 双通道路由封装（`Tools/ExamCropPrototype/Sources/ExamCropKit/`）
- 在 `ExamVolcMarkClient.swift`（或新建 `ExamPlatformExamServiceClient.swift`）实现**家庭后台优先 + 本地直连兜底**路由：
  1. `cutExam`: 若宿主注入了家庭后台凭据且后台 `cutProfiles` 非空（且未手动关闭「优先使用家庭后台」），走 `POST /api/v1/device/models/exam/cut`（附带用户当前选中的 `profileId`）；否则降级本地 `ExamVolcMarkClient` 或离线视觉切框；
  2. `markExam` / `markSingleQuestion`: 同理，优先走 `POST /api/v1/device/models/exam/mark`；仅在未配对家庭后台或后台未启用 `examMark` 时平滑降级本地直连配置；
  3. 同步更新 `ExamStudioModels.swift` 中的 `isCutReady`、`isMarkReady`、`platformModelStatus`（包含从后台拉取的 `cutProfiles`、`markReady`、`visionModelName`、`asrReady`）。

#### C. 重构学习台「服务与模型设置」弹窗（`ExamStudioView.swift`）
将当前 180 行杂乱表单重构为清晰的分层视图：
1. **顶部「家庭后台托管状态卡」（已配对时默认展示，零输入框）**：
   - 用 4 个紧凑状态行一目了然展示：
     - 伴读视觉模型（如：`阿里百炼 · qwen4-35b-a3b` · 已就绪）
     - 试卷切题 OCR（支持轻量下拉切换后台已启用的 OCR，如「火山教育 OCR / 阿里云教育 OCR」）
     - 作业批改服务（如：`火山批改 Bot` · 已就绪 / 未配置提示）
     - 语音识别（如：`MLX Qwen3-ASR` · 已就绪）
   - 提供「刷新后台配置」按钮与「在管理后台配置模型（`/admin/models`）」只读提示，以及「拍照后自动切题」「跨栏续题」2 个纯业务偏好开关。
2. **底部折叠区 `DisclosureGroup("离线本地直连兜底（未配对家庭后台时使用）")`**：
   - 默认收起！仅在未配对家庭后台或开发者离线调试时展开，保留原有的本地 `Base URL / API Key / Bot ID` 输入框，彻底告别孩子端满屏 API Key 表单。

---

## 3. 验收标准与验证清单

### 3.1 单元测试（必须新增并全绿）
- **后端（`dev-xiaoya-platform`）**：
  - `tests/test_models.py` / `tests/test_exam_ocr.py` 新增：
    - `examMark` 模型配置校验（合法 Bot ID、域名白名单拦截 SSRF、禁止 3xx 重定向、API Key 不回显）；
    - `POST /api/v1/device/models/exam/mark` mock 上游 `submit` + `query` 轮询全流程与超时/错误码透传；
    - 跑通 `python3 -m unittest discover -s tests -q`、`node --check xiaoya_platform/web/admin.js`、`git checkout -- plugins/dist/`。
- **客户端（`dev-xiaoya`）**：
  - `Tools/ExamCropPrototype` 单测验证双通道路由优先级（平台托管优先、未配对回退本地、Token 缺失不发请求、凭证不落盘）；
  - 跑通 `AGENTS.md` §2 全量门禁（`XiaoyaCore`、`XiaoyaPlatform`、`ExamCropPrototype`、`Web`、Debug `xcodebuild`）。

### 3.2 实机联调与发版上线
1. 联调验收：在一台**未填写任何本地 API Key / Bot ID** 的 Mac 上打开小芽作业台（配对到 `bam.server`）：
   - 拍一张试卷 → 自动走后台 `/exam/cut` 切题并入题库；
   - 点击单题/整页批改 → 自动走后台 `/exam/mark` 出批改红绿标与解析；
   - 切换到伴读答疑 → 自动走后台 `/chat/completions` 流式回答；
   - 打开右上角设置弹窗 → 仅显示干净的「家庭后台托管」4 项绿灯状态与 OCR 切换，无裸露 Key 输入框。
2. 通过统一发布引擎或「小芽发版控制台」插件按单轨流程发版：
   - 先晋升办公预发 `bam.server` 验收，再原包晋升家庭生产 `bam.home`；
   - 在 `bam.home` 的 `/admin/models` 录入火山批改 `examMark` 配置，家庭所有 Mac 即刻零配置生效。
