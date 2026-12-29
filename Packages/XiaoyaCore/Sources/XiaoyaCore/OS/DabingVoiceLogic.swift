import Foundation

// MARK: - Dabing Voice Core Domain Models & Pure Guardrail / Fast-Path Logic

public enum DabingVoiceEmotion: String, Codable, Equatable, Sendable {
    case happy
    case curious
    case encourage
    case calm
    case sleepy
}

public enum DabingGrowthMetric: String, Codable, Equatable, Sendable {
    case today
    case tree
    case stars
}

public enum DabingPetCareKind: String, Codable, Equatable, Sendable {
    case snack
    case drink
    case groom
    case checkin
}

public enum DabingPetPlayKind: String, Codable, Equatable, Sendable {
    case play
    case patrol
    case stopPatrol = "stop_patrol"
    case sleep
    case wake
}

public enum DabingVoiceAction: Equatable, Sendable {
    case lookupHanzi(query: String)
    case addDictationWords(words: [String])
    case addHomework(subject: String, title: String)
    case queryHomework
    case completeHomework(keyword: String)
    case focusStart(minutes: Int?, goal: String?)
    case focusPause
    case focusResume
    case focusFinish
    case setAlarm(minutes: Int?)
    case queryGrowth(metric: DabingGrowthMetric)
    case openApp(appId: String?, keyword: String?)
    case toggleForest(open: Bool)
    case petCare(kind: DabingPetCareKind)
    case petPlay(kind: DabingPetPlayKind)
    case petStyle(scarfId: String?, accessory: String?)
    case chatOnly

    public var typeIdentifier: String {
        switch self {
        case .lookupHanzi: return "lookup_hanzi"
        case .addDictationWords: return "add_dictation_words"
        case .addHomework: return "add_homework"
        case .queryHomework: return "query_homework"
        case .completeHomework: return "complete_homework"
        case .focusStart: return "focus_start"
        case .focusPause: return "focus_pause"
        case .focusResume: return "focus_resume"
        case .focusFinish: return "focus_finish"
        case .setAlarm: return "set_alarm"
        case .queryGrowth: return "query_growth"
        case .openApp: return "open_app"
        case .toggleForest: return "toggle_forest"
        case .petCare: return "pet_care"
        case .petPlay: return "pet_play"
        case .petStyle: return "pet_style"
        case .chatOnly: return "chat_only"
        }
    }

    /// Actions permitted to execute while an active focus session is running.
    public var isAllowedDuringFocus: Bool {
        switch self {
        case .lookupHanzi, .addDictationWords, .addHomework, .queryHomework, .completeHomework,
             .focusPause, .focusResume, .focusFinish, .queryGrowth:
            return true
        case .petPlay(let kind):
            return kind == .sleep
        case .openApp, .focusStart, .setAlarm, .toggleForest, .petCare, .petStyle, .chatOnly:
            return false
        }
    }
}

extension DabingVoiceAction: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case params
    }

    private struct Params: Codable {
        var query: String?
        var words: [String]?
        var subject: String?
        var title: String?
        var minutes: Int?
        var goal: String?
        var metric: String?
        var appId: String?
        var keyword: String?
        var open: Bool?
        var kind: String?
        var scarfId: String?
        var accessory: String?
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = (try container.decodeIfPresent(String.self, forKey: .type) ?? "chat_only")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let params = try container.decodeIfPresent(Params.self, forKey: .params)

        switch type {
        case "lookup_hanzi":
            let query = params?.query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self = query.isEmpty ? .chatOnly : .lookupHanzi(query: query)
        case "add_dictation_words":
            let words = (params?.words ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            self = words.isEmpty ? .chatOnly : .addDictationWords(words: words)
        case "add_homework":
            let rawTitle = params?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = String(rawTitle.unicodeScalars.prefix(120))
            let subject = DabingVoiceFastPathMatcher.normalizeHomeworkSubject(params?.subject)
            self = title.isEmpty ? .chatOnly : .addHomework(subject: subject, title: title)
        case "query_homework":
            self = .queryHomework
        case "complete_homework":
            let keyword = params?.keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self = keyword.isEmpty ? .chatOnly : .completeHomework(keyword: keyword)
        case "focus_start":
            let minutes = params?.minutes.flatMap { (1...120).contains($0) ? $0 : nil }
            let goal = params?.goal?.trimmingCharacters(in: .whitespacesAndNewlines)
            self = .focusStart(minutes: minutes, goal: goal?.isEmpty == false ? goal : nil)
        case "focus_pause":
            self = .focusPause
        case "focus_resume":
            self = .focusResume
        case "focus_finish":
            self = .focusFinish
        case "set_alarm":
            let minutes = params?.minutes.map { FocusRestAlarmRules.clampedMinutes($0) }
            self = .setAlarm(minutes: minutes)
        case "query_growth":
            let metric = params?.metric.flatMap(DabingGrowthMetric.init(rawValue:)) ?? .today
            self = .queryGrowth(metric: metric)
        case "open_app":
            let appId = params?.appId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let keyword = params?.keyword?.trimmingCharacters(in: .whitespacesAndNewlines)
            if (appId?.isEmpty ?? true) && (keyword?.isEmpty ?? true) {
                self = .chatOnly
            } else {
                self = .openApp(
                    appId: appId?.isEmpty == false ? appId : nil,
                    keyword: keyword?.isEmpty == false ? keyword : nil
                )
            }
        case "toggle_forest":
            self = .toggleForest(open: params?.open ?? true)
        case "pet_care":
            if let kind = params?.kind.flatMap(DabingPetCareKind.init(rawValue:)) {
                self = .petCare(kind: kind)
            } else {
                self = .chatOnly
            }
        case "pet_play":
            if let kind = params?.kind.flatMap(DabingPetPlayKind.init(rawValue:)) {
                self = .petPlay(kind: kind)
            } else {
                self = .chatOnly
            }
        case "pet_style":
            let scarf = params?.scarfId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let acc = params?.accessory?.trimmingCharacters(in: .whitespacesAndNewlines)
            if (scarf?.isEmpty ?? true) && (acc?.isEmpty ?? true) {
                self = .chatOnly
            } else {
                self = .petStyle(
                    scarfId: scarf?.isEmpty == false ? scarf : nil,
                    accessory: acc?.isEmpty == false ? acc : nil
                )
            }
        default:
            self = .chatOnly
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(typeIdentifier, forKey: .type)
        var params = Params()
        switch self {
        case .lookupHanzi(let query):
            params.query = query
        case .addDictationWords(let words):
            params.words = words
        case .addHomework(let subject, let title):
            params.subject = subject
            params.title = title
        case .queryHomework:
            break
        case .completeHomework(let keyword):
            params.keyword = keyword
        case .focusStart(let minutes, let goal):
            params.minutes = minutes
            params.goal = goal
        case .focusPause, .focusResume, .focusFinish, .chatOnly:
            break
        case .setAlarm(let minutes):
            params.minutes = minutes.map { FocusRestAlarmRules.clampedMinutes($0) }
        case .queryGrowth(let metric):
            params.metric = metric.rawValue
        case .openApp(let appId, let keyword):
            params.appId = appId
            params.keyword = keyword
        case .toggleForest(let open):
            params.open = open
        case .petCare(let kind):
            params.kind = kind.rawValue
        case .petPlay(let kind):
            params.kind = kind.rawValue
        case .petStyle(let scarfId, let accessory):
            params.scarfId = scarfId
            params.accessory = accessory
        }
        try container.encode(params, forKey: .params)
    }
}

public enum DabingVoiceRoute: String, Codable, Equatable, Sendable {
    case localFastPath = "local_fast_path"
    case cloudFast = "cloud_fast"
    case localFallback = "local_fallback"
    case focusGuard = "focus_guard"
}

public struct DabingVoiceDecision: Equatable, Sendable {
    public let replyText: String
    public let emotion: DabingVoiceEmotion
    public let action: DabingVoiceAction
    public let speak: Bool
    public let cacheable: Bool
    public let route: DabingVoiceRoute

    public init(
        replyText: String,
        emotion: DabingVoiceEmotion,
        action: DabingVoiceAction,
        speak: Bool,
        cacheable: Bool,
        route: DabingVoiceRoute
    ) {
        self.replyText = replyText
        self.emotion = emotion
        self.action = action
        self.speak = speak
        self.cacheable = cacheable
        self.route = route
    }
}

// MARK: - Short-Term Conversation Memory (Max 4 Turns / 120s TTL)

public struct DabingVoiceTurn: Codable, Equatable, Sendable {
    public let role: String // "user" | "assistant"
    public let text: String
    public let actionType: String?
    public let timestamp: Date

    public init(role: String, text: String, actionType: String? = nil, timestamp: Date = Date()) {
        self.role = role
        self.text = text
        self.actionType = actionType
        self.timestamp = timestamp
    }
}

public struct DabingVoiceMemoryBuffer: Equatable, Sendable {
    public static let defaultMaxExchanges = 4
    public static let defaultTTLSeconds: TimeInterval = 120
    public static let chatBreakSuggestionThreshold = 6

    public let maxExchanges: Int
    public let ttlSeconds: TimeInterval
    public private(set) var entries: [DabingVoiceTurn] = []
    public private(set) var consecutiveChatTurns: Int = 0

    public init(
        maxExchanges: Int = defaultMaxExchanges,
        ttlSeconds: TimeInterval = defaultTTLSeconds
    ) {
        self.maxExchanges = max(1, maxExchanges)
        self.ttlSeconds = max(10, ttlSeconds)
    }

    public mutating func pruneExpired(now: Date = Date()) {
        guard let last = entries.last else { return }
        if now.timeIntervalSince(last.timestamp) > ttlSeconds {
            entries.removeAll()
            consecutiveChatTurns = 0
        }
    }

    public mutating func activeHistory(now: Date = Date()) -> [DabingVoiceTurn] {
        pruneExpired(now: now)
        return entries
    }

    public mutating func recordExchange(
        userText: String,
        assistantText: String,
        action: DabingVoiceAction,
        now: Date = Date()
    ) {
        pruneExpired(now: now)
        if Self.isFarewell(userText) {
            clear()
            return
        }
        entries.append(DabingVoiceTurn(role: "user", text: userText, actionType: nil, timestamp: now))
        entries.append(DabingVoiceTurn(role: "assistant", text: assistantText, actionType: action.typeIdentifier, timestamp: now))
        let maxEntries = maxExchanges * 2
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        if case .chatOnly = action {
            consecutiveChatTurns += 1
        } else {
            consecutiveChatTurns = 0
        }
    }

    public var shouldSuggestStudyBreak: Bool {
        consecutiveChatTurns >= Self.chatBreakSuggestionThreshold
    }

    public mutating func clear() {
        entries.removeAll()
        consecutiveChatTurns = 0
    }

    private static func isFarewell(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let markers = ["拜拜", "再见", "下次再聊", "不聊了", "先这样"]
        return markers.contains { trimmed.contains($0) }
    }
}

// MARK: - L0 Deterministic Fast-Path Intent Matcher & Focus Guardrails

public enum DabingVoiceFastPathMatcher {
    /// Deterministic fast-path matching for unambiguous high-frequency commands (< 5ms, zero network wait).
    /// Ambiguous, conversational, or follow-up utterances return nil and route to `/dabing/turn`.
    public static func match(transcript raw: String, focusActive: Bool) -> DabingVoiceDecision? {
        let text = normalize(raw)
        guard !text.isEmpty else { return nil }

        // 1. Hanzi stroke lookup (always allowed, including during focus)
        if let hanziQuery = extractHanziQuery(from: text) {
            let decision = DabingVoiceDecision(
                replyText: "好呀，大饼帮你把笔顺字卡打开啦！",
                emotion: .curious,
                action: .lookupHanzi(query: hanziQuery),
                speak: !focusActive,
                cacheable: true,
                route: .localFastPath
            )
            return enforceFocusGuardrail(decision, focusActive: focusActive)
        }

        // 1.5 Add dictation words to 小芽语文 ("把蝴蝶、奶酪加入默写", "记一下默写词 宣布 犹豫")
        if let dictWords = extractDictationWords(from: raw), !dictWords.isEmpty {
            let joined = dictWords.prefix(4).joined(separator: "、")
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "好呀，大饼帮你把「\(joined)」加入今日默写词库啦！",
                    emotion: .happy,
                    action: .addDictationWords(words: dictWords),
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }

        // 2. Homework voice actions (unified voice entry replacing old composer button)
        if let hw = extractAddHomework(from: raw) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "好呀，大饼帮你把「\(hw.subject) · \(hw.title)」记到今日作业里啦！",
                    emotion: .happy,
                    action: .addHomework(subject: hw.subject, title: hw.title),
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }
        if containsAny(text, ["还有什么作业", "今天有什么作业", "今日作业", "还有几项作业", "几项作业", "剩下什么作业", "看看作业", "查一下作业", "有哪些作业", "作业清单"]) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "大饼帮你看看今天还有哪些作业哦～",
                    emotion: .curious,
                    action: .queryHomework,
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }

        // 2.5 Alarm / reminder countdown setup (checked before focus/chat; never interrupts active focus)
        if let alarm = extractSetAlarm(from: text) {
            if focusActive {
                return DabingVoiceDecision(
                    replyText: "正在专注计时哦，先结束本轮专注再定闹钟吧～",
                    emotion: .calm,
                    action: .chatOnly,
                    speak: false,
                    cacheable: true,
                    route: .focusGuard
                )
            }
            let replyText: String
            if let mins = alarm.minutes {
                replyText = "好哒，\(mins) 分钟的闹钟定好啦，时间到我会叫你！"
            } else {
                replyText = "好哒，闹钟定好啦，时间到我会叫你！"
            }
            return DabingVoiceDecision(
                replyText: replyText,
                emotion: .happy,
                action: .setAlarm(minutes: alarm.minutes),
                speak: true,
                cacheable: true,
                route: .localFastPath
            )
        }

        // 3. Focus controls
        if focusActive {
            if containsAny(text, ["暂停", "等一下", "歇一会儿", "先停一下"]) {
                return DabingVoiceDecision(
                    replyText: "好哒，先暂停歇一会儿，大饼在这儿等你回来哦。",
                    emotion: .calm,
                    action: .focusPause,
                    speak: false,
                    cacheable: true,
                    route: .localFastPath
                )
            }
            if containsAny(text, ["继续专注", "我回来了", "回来继续", "继续计时"]) {
                return DabingVoiceDecision(
                    replyText: "欢迎回来，继续专注加油！",
                    emotion: .encourage,
                    action: .focusResume,
                    speak: false,
                    cacheable: true,
                    route: .localFastPath
                )
            }
            if containsAny(text, ["结束专注", "完成专注", "停止专注", "不计时了"])
                || text == "写完了" || text == "我写完了" || text == "大饼我写完了" {
                return DabingVoiceDecision(
                    replyText: "好呀，这就帮你结束本轮专注并结算能量！",
                    emotion: .happy,
                    action: .focusFinish,
                    speak: true,
                    cacheable: true,
                    route: .localFastPath
                )
            }
        } else if let focusStart = extractFocusStart(from: text) {
            let minsPart = focusStart.minutes.map { "\($0)分钟" } ?? ""
            let goalPart = focusStart.goal.map { "「\($0)」" } ?? "专注"
            return DabingVoiceDecision(
                replyText: "好呀，\(minsPart)\(goalPart)开始啦，大饼乖乖陪着你！",
                emotion: .encourage,
                action: .focusStart(minutes: focusStart.minutes, goal: focusStart.goal),
                speak: true,
                cacheable: focusStart.goal == nil,
                route: .localFastPath
            )
        }

        // 3b. Complete specific homework item (e.g. "数学口算写完了" / "把抄写词语勾掉")
        if let completedKeyword = extractCompleteHomework(from: text) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "太棒啦！大饼帮你把这项作业划掉哦～",
                    emotion: .happy,
                    action: .completeHomework(keyword: completedKeyword),
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }

        // 3. Growth & progress queries
        if containsAny(text, ["多少能量", "攒了多少", "今天专注", "几轮专注"]) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "大饼帮你看看今天的小树能量和专注记录～",
                    emotion: .happy,
                    action: .queryGrowth(metric: .today),
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }
        if containsAny(text, ["几颗星星", "多少星星", "星星余额"]) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "我来帮你数数攒了多少颗星星！",
                    emotion: .happy,
                    action: .queryGrowth(metric: .stars),
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }
        if containsAny(text, ["小树长", "快结果了吗", "小树怎么样"]) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "我帮你看看小树现在长到哪一阶段啦！",
                    emotion: .curious,
                    action: .queryGrowth(metric: .tree),
                    speak: !focusActive,
                    cacheable: false,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }

        // 4. Little Forest navigation
        if containsAny(text, ["打开小树森林", "去小树森林", "看看小树森林", "去小森林", "进小森林"]) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "哒哒哒，一起去小树森林逛逛吧！",
                    emotion: .happy,
                    action: .toggleForest(open: true),
                    speak: true,
                    cacheable: true,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }
        if containsAny(text, ["关闭小树森林", "退出小树森林", "回到桌面", "回桌面"]) {
            return enforceFocusGuardrail(
                DabingVoiceDecision(
                    replyText: "好哒，大饼陪你回到学习桌面啦！",
                    emotion: .calm,
                    action: .toggleForest(open: false),
                    speak: true,
                    cacheable: true,
                    route: .localFastPath
                ),
                focusActive: focusActive
            )
        }

        // 5. Pet care & play commands (short unambiguous commands only)
        if text.count <= 18 {
            if containsAny(text, ["吃零食", "喂零食", "给你吃", "吃点心", "吃苹果"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "咔嚓咔嚓！谢谢你喂大饼吃零食，真香呀！",
                        emotion: .happy,
                        action: .petCare(kind: .snack),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["喝水", "喝口水", "喝温水"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "咕嘟咕嘟，一起喝口温水润润嗓子吧！",
                        emotion: .happy,
                        action: .petCare(kind: .drink),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["梳毛", "梳梳毛", "理毛"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "呼噜呼噜，毛线梳得好蓬松好舒服呀！",
                        emotion: .happy,
                        action: .petCare(kind: .groom),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["打卡", "签到"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "叮咚！今日打卡成功，大饼给你比个心！",
                        emotion: .happy,
                        action: .petCare(kind: .checkin),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["玩球", "扔球", "毛线球", "玩毛线"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "嗖的一声扔出去啦！看大饼冲去叼毛线球！",
                        emotion: .happy,
                        action: .petPlay(kind: .play),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["停下来", "别走了", "别散步", "停下"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "好呀，大饼停下来乖乖坐好啦！",
                        emotion: .calm,
                        action: .petPlay(kind: .stopPatrol),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["散步", "巡逻", "溜达", "走一走"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "哒哒哒，大饼去桌面巡逻散个步咯！",
                        emotion: .happy,
                        action: .petPlay(kind: .patrol),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if containsAny(text, ["打盹", "睡觉", "去睡吧", "睡一会儿"]) {
                return DabingVoiceDecision(
                    replyText: "呼呼，大饼先去角落打个小盹哦…",
                    emotion: .sleepy,
                    action: .petPlay(kind: .sleep),
                    speak: !focusActive,
                    cacheable: true,
                    route: .localFastPath
                )
            }
            if containsAny(text, ["醒醒", "起床", "叫醒", "别睡了"]) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "唔…伸个大懒腰，大饼醒过来陪你啦！",
                        emotion: .happy,
                        action: .petPlay(kind: .wake),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
            if let style = extractStyleChange(from: text) {
                return enforceFocusGuardrail(
                    DabingVoiceDecision(
                        replyText: "换好新装扮啦，大饼看起来精神吗？",
                        emotion: .happy,
                        action: .petStyle(scarfId: style.scarfId, accessory: style.accessory),
                        speak: true,
                        cacheable: true,
                        route: .localFastPath
                    ),
                    focusActive: focusActive
                )
            }
        }

        return nil
    }

    /// Client-side safety net ensuring focus-session guardrails always hold even if a remote model drifts.
    public static func enforceFocusGuardrail(
        _ decision: DabingVoiceDecision,
        focusActive: Bool
    ) -> DabingVoiceDecision {
        guard focusActive else { return decision }
        if decision.action.isAllowedDuringFocus {
            // During active focus, only ending focus speaks aloud; in-progress learning/pause stays quiet.
            let allowSpeech: Bool
            if case .focusFinish = decision.action {
                allowSpeech = decision.speak
            } else {
                allowSpeech = false
            }
            return DabingVoiceDecision(
                replyText: decision.replyText,
                emotion: decision.emotion,
                action: decision.action,
                speak: allowSpeech,
                cacheable: decision.cacheable,
                route: decision.route
            )
        }
        if case .setAlarm = decision.action {
            return DabingVoiceDecision(
                replyText: "正在专注计时哦，先结束本轮专注再定闹钟吧～",
                emotion: .calm,
                action: .chatOnly,
                speak: false,
                cacheable: true,
                route: .focusGuard
            )
        }
        return DabingVoiceDecision(
            replyText: "嘘～专注完这轮大饼再陪你玩和聊哦，加油！",
            emotion: .calm,
            action: .chatOnly,
            speak: false,
            cacheable: true,
            route: .focusGuard
        )
    }

    /// Graceful offline/unconfigured fallback when `/dabing/turn` is unavailable.
    public static func offlineFallback(for transcript: String, focusActive: Bool) -> DabingVoiceDecision {
        if focusActive {
            return DabingVoiceDecision(
                replyText: "嘘～专注完这轮大饼再陪你聊哦，加油！",
                emotion: .calm,
                action: .chatOnly,
                speak: false,
                cacheable: true,
                route: .focusGuard
            )
        }
        let cleaned = normalize(transcript)
        if containsAny(cleaned, ["累", "难", "不想写", "烦", "写不完"]) {
            return DabingVoiceDecision(
                replyText: "先深呼吸歇一分钟，挑最容易的一道题开始，大饼一直陪着你！",
                emotion: .encourage,
                action: .chatOnly,
                speak: true,
                cacheable: true,
                route: .localFallback
            )
        }
        if containsAny(cleaned, ["你好", "早上好", "晚上好", "在吗", "哈喽"]) {
            return DabingVoiceDecision(
                replyText: "我在呀！今天想先查生字、开启专注，还是陪大饼玩会儿？",
                emotion: .happy,
                action: .chatOnly,
                speak: true,
                cacheable: true,
                route: .localFallback
            )
        }
        return DabingVoiceDecision(
            replyText: "嗯嗯，大饼听到啦！想查生字、记作业、开专注，或者和我玩毛线球都可以告诉我哦～",
            emotion: .curious,
            action: .chatOnly,
            speak: true,
            cacheable: false,
            route: .localFallback
        )
    }

    // MARK: - Extractors

    public static let homeworkSubjects = ["语文", "数学", "英语", "阅读", "科学", "其他"]

    public static func extractDictationWords(from raw: String) -> [String]? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Reject interrogative / read-only queries (e.g. "今天有什么默写词", "看看听写词有哪些")
        let queryMarkers = ["什么", "哪些", "多少", "几个", "看看", "查看", "查一下", "吗", "?", "？"]
        if queryMarkers.contains(where: { trimmed.contains($0) }) {
            return nil
        }

        let addVerbs = ["加入默写", "加到默写", "加进默写", "放到默写", "添加默写", "录入默写",
                        "加入听写", "加到听写", "加进听写", "放到听写", "添加听写", "录入听写"]
        let prefixTriggers = ["添加默写词", "录入默写词", "增加默写词", "新增默写词", "记一下默写词", "记下默写词", "记个默写词", "默写词加入", "默写词添加",
                              "添加听写词", "录入听写词", "增加听写词", "新增听写词", "记一下听写词", "记下听写词", "记个听写词", "听写词加入", "听写词添加",
                              "把默写词", "把听写词"]

        var payload: String? = nil
        if let baRange = trimmed.range(of: "把"),
           let endRange = addVerbs.compactMap({ trimmed.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }),
           baRange.upperBound < endRange.lowerBound {
            payload = String(trimmed[baRange.upperBound..<endRange.lowerBound])
        } else if let marker = prefixTriggers.compactMap({ trimmed.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) {
            payload = String(trimmed[marker.upperBound...])
        } else if let endRange = addVerbs.compactMap({ trimmed.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) {
            let before = String(trimmed[..<endRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let after = String(trimmed[endRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            payload = !after.isEmpty ? after : before
        }

        guard let rawPayload = payload, !rawPayload.isEmpty else { return nil }

        // Never unconditionally replace "和" — elementary words like 和平 / 温和 / 暖和 / 风和日丽 contain "和"!
        let cleaned = rawPayload
            .replacingOccurrences(of: " 和 ", with: "、")
            .replacingOccurrences(of: "还有", with: "、")
            .replacingOccurrences(of: "以及", with: "、")
            .replacingOccurrences(of: "这几个词", with: "")
            .replacingOccurrences(of: "这个词", with: "")
            .replacingOccurrences(of: "词库", with: "")
            .replacingOccurrences(of: "帮我", with: "")
            .replacingOccurrences(of: "请把", with: "")
            .replacingOccurrences(of: "今天", with: "")
        let tokens = BulkWordParser.parse(cleaned)
            .filter { $0.count >= 1 && $0.count <= 12 }
        return tokens.isEmpty ? nil : tokens
    }

    public static func normalizeHomeworkSubject(_ raw: String?) -> String {
        guard let raw else { return "其他" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return homeworkSubjects.first { $0 == trimmed } ?? "其他"
    }

    /// Parses a single spoken homework utterance captured during continuous voice recording
    /// in the Homework Composer (no trigger word required; strips conversational fillers,
    /// extracts optional spoken estimated minutes, and infers the subject from explicit names
    /// or elementary-school keywords).
    public static func parseSpokenHomeworkEntry(
        _ raw: String,
        fallbackSubject: String = "其他",
        defaultMinutes: Int = 20
    ) -> (subject: String, title: String, estimatedMinutes: Int)? {
        let sepChars = CharacterSet(charactersIn: "，。？！?!：:、,;.； ").union(.whitespacesAndNewlines)
        var body = raw.trimmingCharacters(in: sepChars)
        guard !body.isEmpty else { return nil }

        let leadingPrefixes = [
            "大饼", "小芽", "请帮我", "帮我", "给我", "我要", "我想", "今天还有", "今日还有",
            "还有一条", "还有一个", "还有", "下一条是", "下一条", "下一个", "再记一条", "再记一个", "再加一条",
            "新增一条", "新增一个", "新增", "添加一条", "添加一个", "添加",
            "记录一条", "记录一个", "记录", "新建一条", "新建",
            "记一条", "记一个", "记个", "加一条", "加一个", "加个",
            "就是", "然后", "那个", "嗯", "呃", "啊", "哦",
            "今天的作业是", "今日作业是", "今天作业是", "作业是", "今天的", "今日", "今天",
        ]
        var changed = true
        while changed {
            changed = false
            body = body.trimmingCharacters(in: sepChars)
            for prefix in leadingPrefixes {
                if body.hasPrefix(prefix), body.count > prefix.count {
                    body = String(body.dropFirst(prefix.count))
                    changed = true
                    break
                }
            }
        }
        body = body.trimmingCharacters(in: sepChars)

        let namedSubjects = ["语文", "数学", "英语", "阅读", "科学"]
        var detectedSubject: String? = nil

        if body.hasPrefix("作业") && body.count > 2 {
            body = String(body.dropFirst(2)).trimmingCharacters(in: sepChars)
        }

        for subj in namedSubjects {
            if body.hasPrefix(subj) {
                detectedSubject = subj
                let remainder = String(body.dropFirst(subj.count)).trimmingCharacters(in: sepChars)
                if !remainder.isEmpty {
                    body = remainder
                    if body.hasPrefix("的作业") && body.count > 3 {
                        body = String(body.dropFirst(3)).trimmingCharacters(in: sepChars)
                    } else if body.hasPrefix("作业") && body.count > 2 {
                        body = String(body.dropFirst(2)).trimmingCharacters(in: sepChars)
                    } else if body.hasPrefix("是") && body.count > 1 {
                        body = String(body.dropFirst(1)).trimmingCharacters(in: sepChars)
                    }
                }
                break
            }
        }

        if detectedSubject == nil {
            for subj in namedSubjects where body.contains(subj) {
                detectedSubject = subj
                break
            }
        }

        // Remove trailing polite/pause particles
        for suffix in ["吧", "呀", "哦", "啊", "呢"] {
            if body.hasSuffix(suffix), body.count > 2 {
                body = String(body.dropLast(suffix.count))
            }
        }
        body = body.trimmingCharacters(in: sepChars)

        // Extract optional spoken estimated duration (e.g. "大概 30 分钟", "半小时", "十五分钟")
        let (strippedBody, parsedMinutes) = extractSpokenHomeworkMinutes(from: body, sepChars: sepChars)
        body = strippedBody

        // Reject pure non-task noise/stop phrases
        let ignoredFillers: Set<String> = [
            "嗯", "呃", "啊", "哦", "哎", "好的", "好了", "好", "没了", "没有了", "结束了", "说完了", "停止", "算了", "作业",
        ]
        guard body.count >= 2, !ignoredFillers.contains(body) else { return nil }

        if detectedSubject == nil {
            detectedSubject = inferHomeworkSubjectByKeywords(body)
        }

        let finalSubject = detectedSubject ?? normalizeHomeworkSubject(fallbackSubject)
        let safeTitle = String(body.unicodeScalars.prefix(120))
        let clampedDefault = min(180, max(5, defaultMinutes))
        let finalMinutes = parsedMinutes.map { min(180, max(5, $0)) } ?? clampedDefault
        return (finalSubject, safeTitle, finalMinutes)
    }

    private static func extractSpokenHomeworkMinutes(
        from text: String,
        sepChars: CharacterSet
    ) -> (cleanedTitle: String, minutes: Int?) {
        let cuePrefix = #"(?:(?:大概|大约|预计|预估|需要|用时|约|花|耗时)\s*)?"#
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)

        func parseToken(_ token: String) -> Int? {
            if let arabic = Int(token) { return arabic }
            return parseChineseNumber(token)
        }

        func stripDurationMatch(_ fullRange: Range<String.Index>, minutes: Int) -> (cleanedTitle: String, minutes: Int)? {
            guard (5...180).contains(minutes) else { return nil }
            var candidate = text
            candidate.replaceSubrange(fullRange, with: "")
            candidate = candidate.trimmingCharacters(in: sepChars)
            for trailingCue in ["大概", "大约", "预计", "预估", "需要", "用时", "耗时"] {
                if candidate.hasSuffix(trailingCue) {
                    candidate = String(candidate.dropLast(trailingCue.count)).trimmingCharacters(in: sepChars)
                }
            }
            return (candidate.count >= 2 ? candidate : text, minutes)
        }

        // 1. Compound hours + minutes: "一小时二十分钟", "1小时20分", "大概1个小时15分"
        let compoundHourMinPattern = cuePrefix + #"([0-9]{1,2}|[一二两三])\s*(?:个)?小时\s*(?:零|过)?\s*([0-9]{1,2}|[一二两三四五六七八九十]{1,3})\s*(?:分钟|分种|分)"#
        if let regex = try? NSRegularExpression(pattern: compoundHourMinPattern) {
            for match in regex.matches(in: text, range: nsRange) {
                guard let fullRange = Range(match.range, in: text),
                      let hRange = Range(match.range(at: 1), in: text),
                      let mRange = Range(match.range(at: 2), in: text),
                      let hours = parseToken(String(text[hRange])),
                      let mins = parseToken(String(text[mRange])),
                      hours > 0, (1..<60).contains(mins),
                      let result = stripDurationMatch(fullRange, minutes: hours * 60 + mins) else { continue }
                return result
            }
        }

        // 2. Half-increment hours: "一个半小时", "1个半小时", "两个半小时", "一小时半"
        let halfIncrementHourPattern = cuePrefix + #"([0-9]{1,2}|[一二两三])\s*(?:个半小时|小时半)"#
        if let regex = try? NSRegularExpression(pattern: halfIncrementHourPattern) {
            for match in regex.matches(in: text, range: nsRange) {
                guard let fullRange = Range(match.range, in: text),
                      let hRange = Range(match.range(at: 1), in: text),
                      let hours = parseToken(String(text[hRange])),
                      hours > 0,
                      let result = stripDurationMatch(fullRange, minutes: hours * 60 + 30) else { continue }
                return result
            }
        }

        // 3. Standalone half hour: "半小时", "半个小时"
        let halfHourPattern = cuePrefix + #"半(?:个)?小时"#
        if let regex = try? NSRegularExpression(pattern: halfHourPattern),
           let match = regex.firstMatch(in: text, range: nsRange),
           let fullRange = Range(match.range, in: text),
           let result = stripDurationMatch(fullRange, minutes: 30) {
            return result
        }

        // 4. Whole hours: "一小时", "1个小时", "两小时"
        let wholeHourPattern = cuePrefix + #"([0-9]{1,2}|[一二两三])\s*(?:个)?小时"#
        if let regex = try? NSRegularExpression(pattern: wholeHourPattern) {
            for match in regex.matches(in: text, range: nsRange) {
                guard let fullRange = Range(match.range, in: text),
                      let hRange = Range(match.range(at: 1), in: text),
                      let hours = parseToken(String(text[hRange])),
                      let result = stripDurationMatch(fullRange, minutes: hours * 60) else { continue }
                return result
            }
        }

        // 5. Explicit minutes ("分钟" / "分种") always match.
        let explicitMinPattern = cuePrefix + #"([0-9]{1,3}|[一二两三四五六七八九十百]{1,4})\s*(?:分钟|分种)"#
        if let regex = try? NSRegularExpression(pattern: explicitMinPattern) {
            for match in regex.matches(in: text, range: nsRange) {
                guard let fullRange = Range(match.range, in: text),
                      let mRange = Range(match.range(at: 1), in: text),
                      let mins = parseToken(String(text[mRange])),
                      let result = stripDurationMatch(fullRange, minutes: mins) else { continue }
                return result
            }
        }

        // 6. Bare "分": reject exam score phrases (e.g. "100 分试卷订正", "95 分卷子改错")
        //    and require either an explicit duration cue or end-of-utterance position.
        let bareMinPattern = #"((?:大概|大约|预计|预估|需要|用时|约|花|耗时)\s*)?([0-9]{1,3}|[一二两三四五六七八九十百]{1,4})\s*分(?!钟|种)"#
        let scoreSuffixes = ["试卷", "卷子", "卷", "题", "考", "成绩", "满分", "以上", "以下", "以内"]
        if let regex = try? NSRegularExpression(pattern: bareMinPattern) {
            for match in regex.matches(in: text, range: nsRange) {
                guard let fullRange = Range(match.range, in: text),
                      let mRange = Range(match.range(at: 2), in: text),
                      let mins = parseToken(String(text[mRange])) else { continue }

                let afterMatch = String(text[fullRange.upperBound...])
                let afterTrimmedSpaces = afterMatch.trimmingCharacters(in: .whitespaces)
                let afterNoDe = afterTrimmedSpaces.hasPrefix("的")
                    ? String(afterTrimmedSpaces.dropFirst()).trimmingCharacters(in: .whitespaces)
                    : afterTrimmedSpaces
                if scoreSuffixes.contains(where: { afterTrimmedSpaces.hasPrefix($0) || afterNoDe.hasPrefix($0) }) {
                    continue
                }

                let hasDurationCue = match.range(at: 1).location != NSNotFound
                let isAtEndOfUtterance = afterMatch.trimmingCharacters(in: sepChars).isEmpty
                guard hasDurationCue || isAtEndOfUtterance else { continue }

                if let result = stripDurationMatch(fullRange, minutes: mins) {
                    return result
                }
            }
        }

        return (text, nil)
    }

    private static func parseChineseNumber(_ raw: String) -> Int? {
        let digits: [Character: Int] = [
            "零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
        ]
        if raw == "十" { return 10 }
        var total = 0
        var current = 0
        for ch in raw {
            if let d = digits[ch] {
                current = d
            } else if ch == "百" {
                total += (current == 0 ? 1 : current) * 100
                current = 0
            } else if ch == "十" {
                total += (current == 0 ? 1 : current) * 10
                current = 0
            } else {
                return nil
            }
        }
        total += current
        return total > 0 ? total : nil
    }

    private static func inferHomeworkSubjectByKeywords(_ text: String) -> String? {
        let keywordBuckets: [(subject: String, keywords: [String])] = [
            ("数学", ["口算", "计算", "竖式", "脱式", "应用题", "奥数", "算术", "分数", "小数", "乘法", "除法", "加减", "几何", "方程"]),
            ("语文", ["抄写", "生字", "词语", "默写", "听写", "古诗", "课文", "作文", "日记", "写话", "造句", "拼音", "组词", "笔顺", "背诵", "练字", "写字"]),
            ("英语", ["单词", "字母", "音标", "跟读", "英文", "自然拼读", "听力", "对话"]),
            ("阅读", ["课外书", "读书", "绘本", "故事书", "朗读", "看书", "摘抄", "好词好句"]),
            ("科学", ["实验", "观察", "植物", "标本", "昆虫", "气象"]),
        ]
        for bucket in keywordBuckets {
            if bucket.keywords.contains(where: { text.contains($0) }) {
                return bucket.subject
            }
        }
        return nil
    }

    private static func extractAddHomework(from raw: String) -> (subject: String, title: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let compact = normalize(trimmed)
        let addTriggers = ["记一条", "记一个", "记个", "记作业", "新增作业", "添加作业", "加一条", "加个", "帮我记", "记录作业", "新建作业"]
        guard addTriggers.contains(where: { compact.contains($0) }) else { return nil }
        let namedSubjects = ["语文", "数学", "英语", "阅读", "科学"]
        guard compact.contains("作业") || namedSubjects.contains(where: { compact.contains($0) }) else { return nil }

        // Strip leading wake words and trigger phrases while preserving readable spacing in the title.
        var body = trimmed
        let sepChars = CharacterSet(charactersIn: "，。？！?!：:、, ").union(.whitespacesAndNewlines)
        let leadingPrefixes = [
            "大饼", "小芽", "请帮我", "帮我", "给我", "我要", "我想",
            "新增一条", "新增一个", "新增", "添加一条", "添加一个", "添加",
            "记录一条", "记录一个", "记录", "新建一条", "新建",
            "记一条", "记一个", "记个", "加一条", "加一个", "加个", "记",
        ]
        var changed = true
        while changed {
            changed = false
            body = body.trimmingCharacters(in: sepChars)
            for prefix in leadingPrefixes {
                if body.hasPrefix(prefix), body.count > prefix.count {
                    body = String(body.dropFirst(prefix.count))
                    changed = true
                    break
                }
            }
        }
        body = body.trimmingCharacters(in: sepChars)

        var detectedSubject = "其他"
        if body.hasPrefix("今日作业") {
            body = String(body.dropFirst("今日作业".count)).trimmingCharacters(in: sepChars)
        } else if body.hasPrefix("作业") {
            body = String(body.dropFirst("作业".count)).trimmingCharacters(in: sepChars)
        }

        for subj in namedSubjects {
            if body.hasPrefix(subj) {
                detectedSubject = subj
                body = String(body.dropFirst(subj.count)).trimmingCharacters(in: sepChars)
                if body.hasPrefix("作业") {
                    body = String(body.dropFirst("作业".count)).trimmingCharacters(in: sepChars)
                }
                break
            }
        }

        // Handle phrasing like "作业数学口算20题" where subject appeared right after stripping "作业"
        if detectedSubject == "其他" {
            for subj in namedSubjects {
                if body.contains(subj) {
                    detectedSubject = subj
                    break
                }
            }
        }

        // Remove trailing polite filler particles
        for suffix in ["吧", "呀", "哦", "啊"] {
            if body.hasSuffix(suffix), body.count > 2 {
                body = String(body.dropLast(suffix.count))
            }
        }
        body = body.trimmingCharacters(in: sepChars)
        guard !body.isEmpty else { return nil }
        let safeTitle = String(body.unicodeScalars.prefix(120))
        return (detectedSubject, safeTitle)
    }

    private static func extractCompleteHomework(from text: String) -> String? {
        guard !containsAny(text, ["专注", "计时", "番茄"]) else { return nil }
        let completionSuffixes = ["作业写完了", "作业做完了", "作业完成了", "写完了", "做完了", "完成了", "搞定了"]
        var candidate: String? = nil

        for suffix in completionSuffixes {
            if text.hasSuffix(suffix), text.count > suffix.count {
                candidate = String(text.dropLast(suffix.count))
                break
            }
        }
        if candidate == nil, containsAny(text, ["划掉", "勾掉", "完成作业"]) {
            var cleaned = text
            for token in ["大饼", "帮我", "把", "这项", "这个", "今天的", "今日", "划掉", "勾掉", "完成", "作业", "吧", "啦", "了"] {
                cleaned = cleaned.replacingOccurrences(of: token, with: "")
            }
            if !cleaned.isEmpty {
                candidate = cleaned
            }
        }
        guard var rawKeyword = candidate else { return nil }
        for prefix in ["大饼", "小芽", "我的", "我把", "我", "今天的", "今日", "这个", "那个", "把"] {
            if rawKeyword.hasPrefix(prefix), rawKeyword.count > prefix.count {
                rawKeyword = String(rawKeyword.dropFirst(prefix.count))
            }
        }
        rawKeyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rawKeyword.count >= 2 else { return nil }
        return rawKeyword
    }

    private static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: "。", with: "")
            .replacingOccurrences(of: "？", with: "")
            .replacingOccurrences(of: "！", with: "")
            .replacingOccurrences(of: "?", with: "")
            .replacingOccurrences(of: "!", with: "")
            .replacingOccurrences(of: " ", with: "")
    }

    private static func containsAny(_ text: String, _ keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }

    private static func extractHanziQuery(from text: String) -> String? {
        // Skip short ambiguous follow-ups like "那蜂呢" so the LLM can use conversation history.
        let triggers = ["怎么写", "笔顺", "查字", "查一下字", "查生字", "笔画"]
        guard triggers.contains(where: { text.contains($0) }) else { return nil }
        var cleaned = text
        for prefix in ["大饼", "小芽", "帮我", "请问", "查一下", "查查", "我想问", "问一下"] {
            cleaned = cleaned.replacingOccurrences(of: prefix, with: "")
        }
        for suffix in ["怎么写呀", "怎么写啊", "怎么写呢", "怎么写", "的笔顺是什么", "的笔顺", "笔顺", "怎么画", "的笔画", "笔画", "字"] {
            if cleaned.hasSuffix(suffix), cleaned.count > suffix.count {
                cleaned = String(cleaned.dropLast(suffix.count))
            }
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? text : cleaned
    }

    private struct AlarmMatch {
        let minutes: Int?
    }

    private static func extractSetAlarm(from text: String) -> AlarmMatch? {
        // Never hijack active focus commands, questions, or cancel/stop utterances.
        if containsAny(text, [
            "专注", "番茄钟", "作业", "默写", "听写",
            "取消", "关闭", "关掉", "停掉", "停止",
            "怎么", "为什么", "什么", "哪里", "几点", "多久", "几分钟了", "还有几分", "剩几分", "响了",
        ]) {
            return nil
        }

        let parsedMinutes = parseMinutes(from: text).map { FocusRestAlarmRules.clampedMinutes($0) }

        // 1. Explicit "闹钟" with duration or setup verb ("帮我设置一个5分钟的闹钟", "帮我定个闹钟", "来个20分钟的闹钟")
        if text.contains("闹钟") {
            let setupVerbs = ["定", "设", "来个", "来一", "开个", "开一", "加个", "加一", "启动", "开启", "帮我", "给我", "我要", "想"]
            if parsedMinutes != nil || containsAny(text, setupVerbs) {
                return AlarmMatch(minutes: parsedMinutes)
            }
            return nil
        }

        // 2. Explicit "定时" with duration or setup verb ("帮我定时5分钟", "设个10分钟定时", "定个定时")
        if text.contains("定时") && !text.contains("定时关机") {
            let setupVerbs = ["设", "定个", "定一", "来个", "来一", "开个", "开一", "启动", "开启"]
            if parsedMinutes != nil || containsAny(text, setupVerbs) {
                return AlarmMatch(minutes: parsedMinutes)
            }
            return nil
        }

        // 3. Explicit duration + reminder/call-me cue ("5分钟后叫我", "十分钟后提醒我", "定个5分钟的提醒")
        if let mins = parsedMinutes {
            if containsAny(text, ["叫我", "喊我", "叫一下我"]) {
                return AlarmMatch(minutes: mins)
            }
            if text.contains("提醒"),
               containsAny(text, ["提醒我", "的提醒", "定个", "定一", "设个", "设一", "设置", "后提醒", "来个"]) {
                return AlarmMatch(minutes: mins)
            }
        }

        return nil
    }

    private static func extractFocusStart(from text: String) -> (minutes: Int?, goal: String?)? {
        guard containsAny(text, ["开始专注", "陪我专注", "专注计时", "计时", "写作业", "番茄钟"]) ||
            (text.contains("专注") && parseMinutes(from: text) != nil) else {
            return nil
        }
        // Avoid hijacking questions like "今天专注了多久"
        if containsAny(text, ["多久", "多少", "几轮", "结束", "暂停", "取消"]) {
            return nil
        }
        let minutes = parseMinutes(from: text)
        let subjects = ["数学", "语文", "英语", "练字", "阅读", "背诵", "作文", "听写", "口算", "科学", "画画"]
        let goal = subjects.first { text.contains($0) }.map { "\($0)学习" }
        return (minutes, goal)
    }

    static func parseMinutes(from text: String) -> Int? {
        // Arabic digits + 分钟/分
        if let regex = try? NSRegularExpression(pattern: "(\\d{1,3})\\s*分"),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let value = Int(text[range]),
           (1...120).contains(value) {
            return value
        }
        // Common Chinese spoken numerals + 分钟/分
        if let regex = try? NSRegularExpression(pattern: "([一二两三四五六七八九十半]{1,4})\\s*分"),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            let token = String(text[range])
            if let value = parseChineseMinutes(token), (1...120).contains(value) {
                return value
            }
        }
        if text.contains("一刻钟") {
            return 15
        }
        if text.contains("三刻钟") {
            return 45
        }
        if text.contains("半小时") || text.contains("半个小时") {
            return 30
        }
        if text.contains("一小时") || text.contains("一个小时") || text.contains("1小时") || text.contains("1个小时") {
            return 60
        }
        return nil
    }

    private static func parseChineseMinutes(_ s: String) -> Int? {
        let digits: [Character: Int] = [
            "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
        ]
        if s == "十" { return 10 }
        let chars = Array(s)
        if chars.count == 1, let v = digits[chars[0]] {
            return v
        }
        if let tenIndex = chars.firstIndex(of: "十") {
            let tens: Int
            if tenIndex == 0 {
                tens = 1
            } else if tenIndex == 1, let d = digits[chars[0]] {
                tens = d
            } else {
                return nil
            }
            let ones: Int
            if tenIndex == chars.count - 1 {
                ones = 0
            } else if tenIndex == chars.count - 2, let d = digits[chars[chars.count - 1]] {
                ones = d
            } else {
                return nil
            }
            return tens * 10 + ones
        }
        return nil
    }

    private static func extractStyleChange(from text: String) -> (scarfId: String?, accessory: String?)? {
        let wantsStyle = containsAny(text, ["换", "戴", "摘", "围巾", "眼镜", "蝴蝶结", "睡帽", "嫩芽", "灯笼", "星箍", "发箍", "红梅", "梅花"])
        guard wantsStyle else { return nil }

        var scarfId: String? = nil
        if text.contains("灰蓝") || text.contains("原版") { scarfId = "classic" }
        else if text.contains("福红") || text.contains("新春红") || text.contains("中国红") { scarfId = "crimson_gold" }
        else if text.contains("星蓝") || text.contains("跨年蓝") || text.contains("星空蓝") { scarfId = "starry_midnight" }
        else if text.contains("苹果红") || (text.contains("红") && text.contains("围巾")) { scarfId = "apple" }
        else if text.contains("蜜桃") || text.contains("粉") { scarfId = "peach" }
        else if text.contains("橙") || text.contains("橘") { scarfId = "orange" }
        else if text.contains("雪梨") || text.contains("黄") { scarfId = "pear" }
        else if text.contains("樱桃") { scarfId = "cherry" }
        else if text.contains("星光") || text.contains("金") { scarfId = "starfruit" }

        var accessory: String? = nil
        if text.contains("摘") && containsAny(text, ["头饰", "眼镜", "蝴蝶结", "睡帽", "嫩芽", "灯笼", "星箍", "发箍", "红梅", "梅花"]) {
            accessory = "none"
        } else if text.contains("眼镜") {
            accessory = "glasses"
        } else if text.contains("蝴蝶结") {
            accessory = "bow"
        } else if text.contains("睡帽") {
            accessory = "sleepCap"
        } else if text.contains("嫩芽") || text.contains("小草") {
            accessory = "sprout"
        } else if text.contains("灯笼") {
            accessory = "lanternPin"
        } else if text.contains("星箍") || text.contains("星星发箍") || text.contains("发箍") {
            accessory = "starHeadband"
        } else if text.contains("红梅") || text.contains("梅花") {
            accessory = "plumBlossom"
        }

        if scarfId == nil && accessory == nil { return nil }
        return (scarfId, accessory)
    }
}
