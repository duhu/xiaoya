import Foundation
import XiaoyaCore

// MARK: - Platform Wire Contracts for Dabing Voice (/dabing/turn & /models/speech/tts)

public struct PlatformDabingAppDescriptor: Codable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct PlatformDabingHomeworkItem: Codable, Equatable, Sendable {
    public let id: String
    public let subject: String
    public let title: String

    public init(id: String, subject: String, title: String) {
        self.id = id
        self.subject = subject
        self.title = title
    }
}

public struct PlatformDabingHistoryItem: Codable, Equatable, Sendable {
    public let role: String
    public let text: String
    public let actionType: String?

    public init(role: String, text: String, actionType: String? = nil) {
        self.role = role
        self.text = text
        self.actionType = actionType
    }

    public init(turn: DabingVoiceTurn) {
        self.role = turn.role
        self.text = turn.text
        self.actionType = turn.actionType
    }
}

public struct PlatformDabingDeviceContext: Codable, Equatable, Sendable {
    public let childNickname: String
    public let dayPeriod: String
    public let dabingMode: String
    public let bondLevel: Int
    public let todayFocusRounds: Int
    public let todayEnergy: Int
    public let starBalance: Int
    public let installedApps: [PlatformDabingAppDescriptor]
    public let pendingHomeworks: [PlatformDabingHomeworkItem]?

    public init(
        childNickname: String = "小米",
        dayPeriod: String,
        dabingMode: String,
        bondLevel: Int,
        todayFocusRounds: Int,
        todayEnergy: Int,
        starBalance: Int,
        installedApps: [PlatformDabingAppDescriptor],
        pendingHomeworks: [PlatformDabingHomeworkItem]? = nil
    ) {
        self.childNickname = childNickname
        self.dayPeriod = dayPeriod
        self.dabingMode = dabingMode
        self.bondLevel = bondLevel
        self.todayFocusRounds = todayFocusRounds
        self.todayEnergy = todayEnergy
        self.starBalance = starBalance
        self.installedApps = installedApps
        self.pendingHomeworks = pendingHomeworks
    }
}

public struct PlatformDabingTurnRequest: Codable, Equatable, Sendable {
    public let transcript: String
    public let focusActive: Bool
    public let history: [PlatformDabingHistoryItem]
    public let deviceContext: PlatformDabingDeviceContext

    public init(
        transcript: String,
        focusActive: Bool,
        history: [PlatformDabingHistoryItem],
        deviceContext: PlatformDabingDeviceContext
    ) {
        self.transcript = transcript
        self.focusActive = focusActive
        self.history = history
        self.deviceContext = deviceContext
    }
}

public struct PlatformDabingSpeechHint: Codable, Equatable, Sendable {
    public let speak: Bool
    public let cacheable: Bool
    public let style: String?

    public init(speak: Bool = true, cacheable: Bool = false, style: String? = nil) {
        self.speak = speak
        self.cacheable = cacheable
        self.style = style
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        speak = try c.decodeIfPresent(Bool.self, forKey: .speak) ?? true
        cacheable = try c.decodeIfPresent(Bool.self, forKey: .cacheable) ?? false
        style = try c.decodeIfPresent(String.self, forKey: .style)
    }
}

public struct PlatformDabingTurnMeta: Codable, Equatable, Sendable {
    public let route: String?
    public let model: String?
    public let latencyMs: Int?

    public init(route: String? = nil, model: String? = nil, latencyMs: Int? = nil) {
        self.route = route
        self.model = model
        self.latencyMs = latencyMs
    }
}

public struct PlatformDabingTurnResponse: Codable, Equatable, Sendable {
    public let replyText: String
    public let emotion: DabingVoiceEmotion
    public let action: DabingVoiceAction
    public let speech: PlatformDabingSpeechHint
    public let meta: PlatformDabingTurnMeta?

    public init(
        replyText: String,
        emotion: DabingVoiceEmotion = .happy,
        action: DabingVoiceAction = .chatOnly,
        speech: PlatformDabingSpeechHint = PlatformDabingSpeechHint(),
        meta: PlatformDabingTurnMeta? = nil
    ) {
        self.replyText = replyText
        self.emotion = emotion
        self.action = action
        self.speech = speech
        self.meta = meta
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        replyText = try c.decode(String.self, forKey: .replyText)
        emotion = try c.decodeIfPresent(DabingVoiceEmotion.self, forKey: .emotion) ?? .happy
        action = try c.decodeIfPresent(DabingVoiceAction.self, forKey: .action) ?? .chatOnly
        speech = try c.decodeIfPresent(PlatformDabingSpeechHint.self, forKey: .speech) ?? PlatformDabingSpeechHint()
        meta = try c.decodeIfPresent(PlatformDabingTurnMeta.self, forKey: .meta)
    }

    public func toDecision() -> DabingVoiceDecision {
        let route: DabingVoiceRoute
        switch meta?.route {
        case "local_fallback": route = .localFallback
        case "focus_guard": route = .focusGuard
        case "local_fast_path": route = .localFastPath
        default: route = .cloudFast
        }
        return DabingVoiceDecision(
            replyText: replyText.trimmingCharacters(in: .whitespacesAndNewlines),
            emotion: emotion,
            action: action,
            speak: speech.speak,
            cacheable: speech.cacheable,
            route: route
        )
    }
}

public struct PlatformSpeechTTSRequest: Codable, Equatable, Sendable {
    public let text: String
    public let voiceProfile: String
    public let style: String?
    public let format: String
    public let pinyin: String?

    public init(
        text: String,
        voiceProfile: String = "dabing_default",
        style: String? = nil,
        format: String = "mp3",
        pinyin: String? = nil
    ) {
        self.text = text
        self.voiceProfile = voiceProfile
        self.style = style
        self.format = format
        self.pinyin = pinyin
    }
}

public struct PlatformSpeechTTSResult: Equatable, Sendable {
    public let audioData: Data
    public let mimeType: String
    public let voiceId: String?
    public let playbackSpeed: Float
    public let isFailover: Bool

    public init(
        audioData: Data,
        mimeType: String,
        voiceId: String?,
        playbackSpeed: Float = 1.0,
        isFailover: Bool = false
    ) {
        self.audioData = audioData
        self.mimeType = mimeType
        self.voiceId = voiceId
        self.playbackSpeed = playbackSpeed
        self.isFailover = isFailover
    }
}

public struct PlatformResolvedVoiceRecord: Codable, Equatable, Sendable {
    public let revision: Int
    public let voiceId: String
    public let playbackSpeed: Float

    public init(revision: Int, voiceId: String, playbackSpeed: Float) {
        self.revision = revision
        self.voiceId = voiceId
        self.playbackSpeed = playbackSpeed
    }
}

/// Persisted role -> resolved voiceId/speed map so cold app restarts immediately hit local TTS disk cache
/// and transient failover responses never overwrite the primary role's cache scope.
public struct PlatformVoiceScopeRegistry: Codable, Equatable, Sendable {
    public var byRole: [String: PlatformResolvedVoiceRecord]

    public init(byRole: [String: PlatformResolvedVoiceRecord] = [:]) {
        self.byRole = byRole
    }

    public static func load(from url: URL) -> PlatformVoiceScopeRegistry {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PlatformVoiceScopeRegistry.self, from: data) else {
            return PlatformVoiceScopeRegistry()
        }
        return decoded
    }

    public func save(to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public func cacheScope(forRole role: String, modelRevision: Int) -> String {
        if let entry = byRole[role], entry.revision == modelRevision, !entry.voiceId.isEmpty {
            return "\(role)-r\(modelRevision)-\(entry.voiceId)"
        }
        return "\(role)-r\(modelRevision)"
    }

    public func playbackSpeed(forRole role: String, modelRevision: Int) -> Float {
        if let entry = byRole[role], entry.revision == modelRevision {
            return entry.playbackSpeed
        }
        return 1.0
    }

    @discardableResult
    public mutating func record(
        voiceId: String?,
        playbackSpeed: Float = 1.0,
        forRole role: String,
        modelRevision: Int,
        isFailover: Bool = false
    ) -> (scope: String, changed: Bool) {
        let clean = (voiceId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let clampedSpeed = min(1.3, max(0.7, playbackSpeed))
        if isFailover {
            let failoverScope = clean.isEmpty
                ? cacheScope(forRole: role, modelRevision: modelRevision)
                : "\(role)-r\(modelRevision)-\(clean)"
            return (failoverScope, false)
        }
        var changed = false
        if !clean.isEmpty {
            let next = PlatformResolvedVoiceRecord(
                revision: modelRevision,
                voiceId: clean,
                playbackSpeed: clampedSpeed
            )
            if byRole[role] != next {
                byRole[role] = next
                changed = true
            }
        }
        return (cacheScope(forRole: role, modelRevision: modelRevision), changed)
    }
}
