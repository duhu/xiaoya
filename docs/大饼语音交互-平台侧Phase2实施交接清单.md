# 大饼语音交互 · 平台侧 Phase 2 实施交接清单（`dev-xiaoya-platform`）

> **交接对象**：`dev-xiaoya-platform`（Python + SQLite WAL，家庭服务端 `:8087`）  
> **前置完成**：`dev-xiaoya` 客户端 Phase 1 已全部落地并通过全量测试与 Debug 编译（见 `Packages/XiaoyaCore/Sources/XiaoyaCore/OS/DabingVoiceLogic.swift`、`Packages/XiaoyaPlatform/Sources/XiaoyaPlatform/Platform/PlatformDabingVoice.swift`、`PlatformDesktopSync.swift` 与 `App/Sources/Host/DabingPet/DabingVoiceController.swift`）。  
> **目标**：补齐平台侧 2 个设备端点与 `/admin/models` 路由配置，打通「M4 录音 → M6 `Qwen3-ASR` → 云端快模型/M6 3B 熔断决策 → 云端复刻大饼音色 TTS → M4 动画播报」全链路。

---

## 1. 客户端已固化的调用约定（严禁偏离）

`XiaoyaLauncher` 的 `PlatformDeviceBinding.request(path:)` 统一拼接前缀 `/api/v1/device/` 并附带 `Authorization: Bearer <deviceCredential>`：

| 端点 | 方法 | 客户端超时 | 状态 |
| --- | --- | --- | --- |
| `/api/v1/device/models/speech/transcriptions` | `POST` | 25 s | **已有**（复用于大饼录音转写） |
| `/api/v1/device/dabing/turn` | `POST` | **8 s** | **Phase 2 新增** |
| `/api/v1/device/models/speech/tts` | `POST` | **10 s** | **Phase 2 新增** |
| `/api/v1/device/models` | `GET` | 3 s | **已有**（含 `tts` 能力槽） |

### 统一错误包体与关键红线

- 错误 JSON 统一返回 `{ "error": { "code": "...", "message": "..." } }`。
- **重要红线**：上游云端 API Key 失效或鉴权失败时，平台必须返回 `502` / `503`（如 `UPSTREAM_AUTH_ERROR`、`TTS_UPSTREAM_ERROR`），**严禁透传 `401`**！客户端收到 `401` 会误判为设备令牌被吊销并自动解绑设备。

---

## 2. 接口 1：`POST /api/v1/device/dabing/turn`

负责在未命中客户端 L0 本地快路径时，完成「短期多轮上下文理解 + 大饼人设回复 + 结构化动作提取 + 专注期守门 + 超时熔断降级」。

### 2.1 请求体（Request JSON）

与 `PlatformDabingTurnRequest` 严格一一对应：

```json
{
  "transcript": "那蜜蜂的蜂呢",
  "focusActive": false,
  "history": [
    {
      "role": "user",
      "text": "蝴蝶的蝶怎么写"
    },
    {
      "role": "assistant",
      "text": "好呀，大饼帮你把笔顺字卡打开啦！",
      "actionType": "lookup_hanzi"
    }
  ],
  "deviceContext": {
    "childNickname": "小米",
    "dayPeriod": "evening",
    "dabingMode": "rest",
    "bondLevel": 3,
    "todayFocusRounds": 2,
    "todayEnergy": 45,
    "starBalance": 12,
    "installedApps": [
      { "id": "demo-reader", "name": "语文朗读" }
    ],
    "pendingHomeworks": [
      { "id": "hw-1", "subject": "数学", "title": "口算 20 题" }
    ]
  }
}
```

### 2.2 响应体（Response JSON）

与 `PlatformDabingTurnResponse` 与 `DabingVoiceAction` 严格一一对应：

```json
{
  "replyText": "蜜蜂的蜂来啦，看大饼给你展示笔顺哦！",
  "emotion": "curious",
  "action": {
    "type": "lookup_hanzi",
    "params": {
      "query": "蜜蜂的蜂"
    }
  },
  "speech": {
    "speak": true,
    "cacheable": false,
    "style": "cheerful"
  },
  "meta": {
    "route": "cloud_fast",
    "model": "qwen-flash",
    "latencyMs": 580
  }
}
```

#### 字段枚举白名单（服务端输出前必须校验与兜底归一化）

- `replyText`：`String`，必填，清理 Markdown 符号后建议限制 **≤ 55 字**；空串时兜底 `"大饼听到啦，我们一起加油！"`。
- `emotion`：`"happy" | "curious" | "encourage" | "calm" | "sleepy"`（非法值默认 `"happy"`）。
- `meta.route`：`"cloud_fast" | "local_fallback" | "focus_guard" | "local_fast_path"`。
- `action.type` 与 `action.params` 白名单（未命中白名单一律降级为 `{"type":"chat_only","params":{}}`）：

| `action.type` | 允许的 `params` 字段 | 专注期放行 |
| --- | --- | --- |
| `lookup_hanzi` | `query: String`（非空） | 是（`speech.speak` 强制 `false`） |
| `add_homework` | `subject: "语文"\|"数学"\|"英语"\|"阅读"\|"科学"\|"其他"`, `title: String (1..120)` | 是（静音） |
| `query_homework` | `{}` | 是（静音） |
| `complete_homework` | `keyword: String`（非空，客户端按标题/学科模糊匹配并触发 3 秒可撤销划掉） | 是（静音） |
| `focus_start` | `minutes?: Int (1..120)`, `goal?: String` | 否 |
| `focus_pause` | `{}` | 是（静音） |
| `focus_resume` | `{}` | 是（静音） |
| `focus_finish` | `{}` | 是（允许播报） |
| `query_growth` | `metric?: "today" \| "tree" \| "stars"` | 是（静音） |
| `open_app` | `appId?: String`, `keyword?: String` | 否 |
| `toggle_forest` | `open: Bool` | 否 |
| `pet_care` | `kind: "snack" \| "drink" \| "groom" \| "checkin"` | 否 |
| `pet_play` | `kind: "play" \| "patrol" \| "stop_patrol" \| "sleep" \| "wake"` | 仅 `sleep` 放行 |
| `pet_style` | `scarfId?: "classic"\|"apple"\|"peach"\|"orange"\|"pear"\|"cherry"\|"starfruit"`, `accessory?: "none"\|"glasses"\|"bow"\|"sleepCap"\|"sprout"` | 否 |
| `chat_only` | `{}` | 专注期拦截并替换劝回语（`speak: false`） |

### 2.3 路由与超时熔断降级策略

```text
收到 /api/v1/device/dabing/turn
  │
  ├─ 1. 基础校验：transcript 非空、长度 ≤ 200 字；做儿童安全敏感词预筛
  │
  ├─ 2. 尝试主路由（云端非思考快模型，如百炼 qwen-flash / qwen-turbo）
  │     • 强制传 enable_thinking: false, temperature: 0.35, max_tokens: 140
  │     • 单次请求硬超时：1.8s（connect 0.8s + read 1.8s）
  │     • 成功解析合法 JSON → 走步骤 4
  │
  ├─ 3. 主路超时 / 5xx / 断网 / JSON 解析失败 → 自动熔断切本地兜底
  │     • 调用 M6 本机 mlx-vlm (http://127.0.0.1:18082/v1, Qwen2.5-VL-3B-Instruct-4bit)
  │     • 硬超时：3.5s，meta.route = "local_fallback"
  │     • 若本机也异常 → 返回温和规则兜底 JSON（绝不让孩子看到报错）
  │
  └─ 4. 后置安全与专注期护栏（服务端二次兜底）
        • 若 focusActive == true 且 action 不在专注放行集合：
          强制改写为 action=chat_only, speech.speak=false, meta.route="focus_guard",
          replyText="嘘～专注完这轮大饼再陪你聊哦，加油！"
        • 记录精简审计指标（route、model、latencyMs、actionType；默认不长期落盘原始闲聊文本）
```

### 2.4 推荐 System Prompt 模板（直接复用已验证版本）

```text
你是「大饼」，小芽学习桌面里一只暖乎乎的针织小狗伴学伙伴，正在陪伴小学生学习。
你的职责：听懂孩子的语音，做出温暖简短的回应，并在需要时触发桌面或桌宠动作。

严格规则：
1. 只能输出合法 JSON，禁止输出 Markdown 代码块或任何额外解释。
2. replyText 必须 1~2 句、不超过 45 个汉字，童趣温暖、口语自然，像一只可爱的小伙伴，不说教、不长篇大论。
3. 当 focusActive=true 时，仅放行学习/计时指令（lookup_hanzi, add_homework, query_homework, complete_homework, focus_pause, focus_resume, focus_finish, query_growth, pet_play(sleep)）；若是闲聊或玩耍请求，必须返回 action.type="chat_only"、speech.speak=false，并轻柔提醒专注完这轮再聊。
4. 若孩子提到「记作业 / 新增作业」，输出 add_homework(subject, title)；若提到「还有什么作业」，输出 query_homework；若提到完成某项具体作业，优先结合 deviceContext.pendingHomeworks 输出 complete_homework(keyword)；若提到「打开某个应用」，优先从 deviceContext.installedApps 中匹配 appId 或提取 keyword。
5. 结合 history 理解顺口追问（例如上一轮查了“蝶”字，本轮问“那蜂呢”应输出 lookup_hanzi(query="蜂")）。
6. 遇到不适合儿童的话题时，温和转移回学习或日常小鼓励。
7. action.type 只能从白名单选择：lookup_hanzi, add_homework, query_homework, complete_homework, focus_start, focus_pause, focus_resume, focus_finish, query_growth, open_app, toggle_forest, pet_care, pet_play, pet_style, chat_only。
8. emotion 只能是：happy | curious | encourage | calm | sleepy。

输出 JSON 格式：
{"replyText":"...","emotion":"happy","action":{"type":"chat_only","params":{}},"speech":{"speak":true,"cacheable":false,"style":"cheerful"}}
```

---

## 3. 接口 2：`POST /api/v1/device/models/speech/tts`

负责代理调用云端儿童/萌宠 TTS（优先使用阿里云百炼复刻的大饼音色），客户端拿到音频后直接由 `XiaoyaVoicePlayer` 播放并驱动大饼嘴部动效。

### 3.1 请求体（Request JSON）

与 `PlatformSpeechTTSRequest` 严格对应：

```json
{
  "text": "蜜蜂的蜂来啦，看大饼给你展示笔顺哦！",
  "voiceProfile": "dabing_default",
  "style": "cheerful",
  "format": "mp3"
}
```

### 3.2 响应规范（Response）

- **成功（`200 OK`）**：
  - `Content-Type`: `audio/mpeg` 或 `audio/wav`（`AVAudioPlayer` 均原生支持）
  - **推荐返回头**：`X-Xiaoya-Voice-Id: <当前使用的复刻音色ID>`  
    > 客户端按 `sha256(voiceId + ":" + text)` 做磁盘 LRU 缓存；后台切换音色后只要改变该响应头，客户端缓存自动失效更新。
  - Body：完整音频字节流（Phase 2 先支持整段聚合或 HTTP Chunked 返回，单句 ≤ 45 字时 MP3 仅 ~20–45 KB，局域网传输 < 5 ms）。
- **未配置 / 上游超时 / 异常**：
  - 未启用 `tts` 模型槽：返回 `503`，`{"error":{"code":"TTS_NOT_CONFIGURED","message":"尚未配置语音合成模型"}}`
  - 上游超时（建议设 **4.5s** 硬超时）或错误：返回 `503`，`{"error":{"code":"TTS_UPSTREAM_TIMEOUT","message":"语音合成超时"}}`
  - 客户端收到非 200 时会**静默降级为仅显示气泡**，不弹错误框。

### 3.3 阿里云百炼（DashScope）复刻大饼音色对接步骤

后台已绑定百炼多模态 API Key，可直接复用同一 Key 完成音色复刻与合成：

1. **生成大饼专属 `voice_id`（一次性操作）**  
   在构建机或 M6 上执行本仓库自带工具（已自动使用 `App/Resources/PetVoices/pet_voice_00.wav + 01.wav` 13.79 秒 24kHz 原声母带）：
   ```sh
   DASHSCOPE_API_KEY="后台已有的百炼Key" node Ops/dabing-voice-bench.mjs clone-voice
   ```
   执行成功后从 `build/dabing-phase0/cloned-voice.json` 复制 `voiceId` 与 `targetModel`（默认 `qwen3-tts-vc-2026-01-22`）。
2. **服务端调用百炼合成**：
   - Endpoint：`https://dashscope.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation`
   - Headers：
     - `Authorization: Bearer <DASHSCOPE_API_KEY>`
     - `Content-Type: application/json`
     - `X-DashScope-SSE: enable`（开启 SSE 拿到流式 Base64 PCM 块，拼接后封装 24kHz/1ch/16-bit WAV 头返回 `audio/wav`；或取最终 `output.audio.url` 代理返回）
   - Payload：
     ```json
     {
       "model": "qwen3-tts-vc-2026-01-22",
       "input": {
         "text": "<清洗后的短文本，截断 ≤ 80 字>",
         "voice": "<voiceId>",
         "language_type": "Chinese"
       }
     }
     ```
   - **服务端轻量缓存（强烈推荐）**：在平台侧也可按 `(model, voiceId, sha256(text))` 缓存高频短句音频到 SQLite/磁盘（上限 50 MB），多台设备共享零延迟命中且节省 TTS 调用费。

---

## 4. `/admin/models` 后台配置建议

沿用现有 `AIModelRegistry` 五能力槽位（`speechASR` / `vision` / `ocr` / `llm` / `tts`），无需改动客户端注册表协议：

| 能力槽 | 建议配置 | 说明 |
| --- | --- | --- |
| `speechASR` | `http://127.0.0.1:18081/v1` · `mlx-community/Qwen3-ASR-1.7B-8bit` | 保持不变，供查生字与大饼共用 |
| `vision` | `http://127.0.0.1:18082/v1` · `mlx-community/Qwen2.5-VL-3B-Instruct-4bit` | 保持不变 |
| `llm`（主） | `https://dashscope.aliyuncs.com/compatible-mode/v1` · `qwen-flash`（复用已有百炼 Key） | 默认给 `/dabing/turn` 主路使用（开启 `enable_thinking: false`） |
| `llm`（兜底） | `http://127.0.0.1:18082/v1` · `mlx-community/Qwen2.5-VL-3B-Instruct-4bit` | 云端超时 >1.8s 或外网不可用时自动降级 |
| `tts` | `https://dashscope.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation` · `qwen3-tts-vc-2026-01-22` + `voiceId` | 启用后 `XiaoyaOSKernel.shared.hasPlatformTTSConfigured` 自动感知，无需客户端发版 |

---

## 5. Phase 2 联调与验收清单

服务端实现完成后，按以下 8 项逐一验收：

1. **鉴权校验**：无 `Authorization` 或无效设备 Token 调用 `/dabing/turn`、`/models/speech/tts` 返回 `401`；上游百炼 Key 故意填错时返回 `502/503`（确认不返回 `401`）。
2. **多轮追问查字**：向 `/dabing/turn` 发送 `history=["蝴蝶的蝶怎么写" -> lookup_hanzi]` + `transcript="那蜜蜂的蜂呢"`，返回 `action.type == "lookup_hanzi"` 且 `params.query` 包含 `"蜂"`。
3. **专注期双重守门**：`focusActive=true` + `transcript="大饼我们玩毛线球吧"`，返回 `action.type == "chat_only"` 且 `speech.speak == false`。
4. **熔断降级演练**：人为断开 M6 外网（或把云端超时临时调至 50ms），调用 `/dabing/turn` 能在 2 秒内自动降级 M6 `mlx-vlm` 返回 `meta.route == "local_fallback"` 与合法 JSON。
5. **TTS 二进制音频与缓存头**：调用 `/models/speech/tts` 返回 `200 OK`、`audio/wav` 或 `audio/mpeg`、可被 `afplay` 正常播放，且带 `X-Xiaoya-Voice-Id`。
6. **TTS 优雅降级**：在 `/admin/models` 临时禁用 `tts` 槽位，客户端按住和大饼说话仍能正常弹出气泡和执行动作，无任何报错提示。
7. **M4 ↔ M6 端到端实测**：
   - 说“大饼扔毛线球” → L0 快路径秒触发抛球，首次合成后二次说出零延迟播报；
   - 说“大饼我今天考了一百分” → 1.0~1.2s 弹气泡+爱心粒子，1.4~1.8s 大饼嘴部随声波开合说出复刻大饼音色鼓励语；
   - 大饼说话中途再次按住 `🎤` 或小键盘按键 → 立即打断当前播放并切入倾听竖耳状态。
8. **延迟验收线**：动态闲聊端到端 P50 ≤ 1.8 s、P95 ≤ 2.5 s；高频指令（L0 + 缓存）P50 ≤ 0.6 s。
