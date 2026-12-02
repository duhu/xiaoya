import Foundation

public enum SummaryTone: String, Sendable, Codable, Equatable, CaseIterable {
    case neutral
    case accent
    case warning
    case success
}

public struct SummaryProgress: Sendable, Codable, Equatable {
    public let current: Int
    public let total: Int

    public init(current: Int, total: Int) {
        self.current = current
        self.total = total
    }

    public var jsonValue: JSONValue {
        .object([
            "current": .number(Double(current)),
            "total": .number(Double(total))
        ])
    }
}

public enum SummaryClockMode: String, Sendable, Codable, Equatable {
    case countdown
    case countup
}

public struct SummaryClockAnchor: Sendable, Codable, Equatable {
    public let mode: SummaryClockMode
    public let targetEpochMs: Int64
    public let label: String?

    public init(mode: SummaryClockMode, targetEpochMs: Int64, label: String? = nil) {
        self.mode = mode
        self.targetEpochMs = targetEpochMs
        self.label = label
    }

    public var jsonValue: JSONValue {
        var obj: [String: JSONValue] = [
            "mode": .string(mode.rawValue),
            "targetEpochMs": .number(Double(targetEpochMs))
        ]
        if let label {
            obj["label"] = .string(label)
        }
        return .object(obj)
    }
}

public struct AppSummaryInput: Sendable, Codable, Equatable {
    public let title: String
    public let subtitle: String?
    public let badge: String?
    public let tone: SummaryTone
    public let progress: SummaryProgress?
    public let clockAnchor: SummaryClockAnchor?

    public init(
        title: String,
        subtitle: String? = nil,
        badge: String? = nil,
        tone: SummaryTone = .neutral,
        progress: SummaryProgress? = nil,
        clockAnchor: SummaryClockAnchor? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.tone = tone
        self.progress = progress
        self.clockAnchor = clockAnchor
    }
}

public struct AppSummaryRecord: Sendable, Codable, Equatable {
    public let appId: String
    public let title: String
    public let subtitle: String?
    public let badge: String?
    public let tone: SummaryTone
    public let progress: SummaryProgress?
    public let clockAnchor: SummaryClockAnchor?
    public let updatedAtMs: Int64

    public init(
        appId: String,
        title: String,
        subtitle: String? = nil,
        badge: String? = nil,
        tone: SummaryTone = .neutral,
        progress: SummaryProgress? = nil,
        clockAnchor: SummaryClockAnchor? = nil,
        updatedAtMs: Int64
    ) {
        self.appId = appId
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.tone = tone
        self.progress = progress
        self.clockAnchor = clockAnchor
        self.updatedAtMs = updatedAtMs
    }

    public var jsonValue: JSONValue {
        var obj: [String: JSONValue] = [
            "appId": .string(appId),
            "title": .string(title),
            "tone": .string(tone.rawValue),
            "updatedAtMs": .number(Double(updatedAtMs))
        ]
        if let subtitle { obj["subtitle"] = .string(subtitle) }
        if let badge { obj["badge"] = .string(badge) }
        if let progress { obj["progress"] = progress.jsonValue }
        if let clockAnchor { obj["clockAnchor"] = clockAnchor.jsonValue }
        return .object(obj)
    }
}

public enum AppSummaryUpdate: Sendable, Equatable {
    case unchanged
    case clear
    case upsert(AppSummaryInput)
}

public struct AppDocumentRecord: Sendable, Equatable {
    public let appId: String
    public let revision: Int
    public let document: [String: JSONValue]
    public let updatedAtMs: Int64

    public init(appId: String, revision: Int, document: [String: JSONValue], updatedAtMs: Int64) {
        self.appId = appId
        self.revision = revision
        self.document = document
        self.updatedAtMs = updatedAtMs
    }
}

public struct AppDocumentSnapshot: Sendable, Equatable {
    public let appId: String
    public let document: AppDocumentRecord?
    public let summary: AppSummaryRecord?

    public init(appId: String, document: AppDocumentRecord?, summary: AppSummaryRecord?) {
        self.appId = appId
        self.document = document
        self.summary = summary
    }
}

public struct AppDocumentSaveResult: Sendable, Equatable {
    public let savedRevision: Int
    public let updatedAtMs: Int64
    public let summary: AppSummaryRecord?

    public init(savedRevision: Int, updatedAtMs: Int64, summary: AppSummaryRecord?) {
        self.savedRevision = savedRevision
        self.updatedAtMs = updatedAtMs
        self.summary = summary
    }
}

public enum AppDocumentError: Error, Sendable, Equatable, LocalizedError {
    case revisionConflict(expected: Int, actual: Int)
    case invalidSummary(String)

    public var errorDescription: String? {
        switch self {
        case let .revisionConflict(expected, actual):
            return "Document revision conflict: expected \(expected), actual \(actual)"
        case let .invalidSummary(reason):
            return "Invalid app summary: \(reason)"
        }
    }
}

public enum AppSummaryValidator {
    public static let maxTitleLength = 40
    public static let maxSubtitleLength = 80
    public static let maxBadgeLength = 20
    public static let maxClockLabelLength = 24

    public static func parseAndValidate(from json: JSONValue) throws -> AppSummaryInput {
        guard let obj = json.objectValue else {
            throw AppDocumentError.invalidSummary("summary must be an object")
        }
        guard let rawTitle = obj["title"]?.stringValue else {
            throw AppDocumentError.invalidSummary("title is required")
        }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= maxTitleLength else {
            throw AppDocumentError.invalidSummary("title must be 1...\(maxTitleLength) characters")
        }

        let subtitle: String?
        if let rawSub = obj["subtitle"] {
            if case .null = rawSub {
                subtitle = nil
            } else if let str = rawSub.stringValue {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count <= maxSubtitleLength else {
                    throw AppDocumentError.invalidSummary("subtitle exceeds \(maxSubtitleLength) characters")
                }
                subtitle = trimmed.isEmpty ? nil : trimmed
            } else {
                throw AppDocumentError.invalidSummary("subtitle must be a string")
            }
        } else {
            subtitle = nil
        }

        let badge: String?
        if let rawBadge = obj["badge"] {
            if case .null = rawBadge {
                badge = nil
            } else if let str = rawBadge.stringValue {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count <= maxBadgeLength else {
                    throw AppDocumentError.invalidSummary("badge exceeds \(maxBadgeLength) characters")
                }
                badge = trimmed.isEmpty ? nil : trimmed
            } else {
                throw AppDocumentError.invalidSummary("badge must be a string")
            }
        } else {
            badge = nil
        }

        let tone: SummaryTone
        if let rawTone = obj["tone"] {
            if case .null = rawTone {
                tone = .neutral
            } else if let str = rawTone.stringValue, let parsed = SummaryTone(rawValue: str) {
                tone = parsed
            } else {
                throw AppDocumentError.invalidSummary("tone must be one of neutral/accent/warning/success")
            }
        } else {
            tone = .neutral
        }

        let progress: SummaryProgress?
        if let rawProgress = obj["progress"] {
            if case .null = rawProgress {
                progress = nil
            } else if
                let pObj = rawProgress.objectValue,
                let current = pObj["current"]?.intValue,
                let total = pObj["total"]?.intValue,
                total > 0,
                current >= 0,
                current <= total
            {
                progress = SummaryProgress(current: current, total: total)
            } else {
                throw AppDocumentError.invalidSummary("progress must have valid 0 <= current <= total and total > 0")
            }
        } else {
            progress = nil
        }

        let clockAnchor: SummaryClockAnchor?
        if let rawClock = obj["clockAnchor"] {
            if case .null = rawClock {
                clockAnchor = nil
            } else if
                let cObj = rawClock.objectValue,
                let modeStr = cObj["mode"]?.stringValue,
                let mode = SummaryClockMode(rawValue: modeStr),
                case let .number(rawTarget)? = cObj["targetEpochMs"],
                rawTarget.isFinite,
                rawTarget.rounded() == rawTarget,
                let targetMs = Int64(exactly: rawTarget),
                targetMs > 0
            {
                let label: String?
                if let rawLabel = cObj["label"] {
                    if case .null = rawLabel {
                        label = nil
                    } else if let str = rawLabel.stringValue {
                        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard trimmed.count <= maxClockLabelLength else {
                            throw AppDocumentError.invalidSummary("clockAnchor.label exceeds \(maxClockLabelLength) characters")
                        }
                        label = trimmed.isEmpty ? nil : trimmed
                    } else {
                        throw AppDocumentError.invalidSummary("clockAnchor.label must be a string")
                    }
                } else {
                    label = nil
                }
                clockAnchor = SummaryClockAnchor(mode: mode, targetEpochMs: targetMs, label: label)
            } else {
                throw AppDocumentError.invalidSummary("clockAnchor must have mode (countdown/countup) and positive integer targetEpochMs")
            }
        } else {
            clockAnchor = nil
        }

        return AppSummaryInput(
            title: title,
            subtitle: subtitle,
            badge: badge,
            tone: tone,
            progress: progress,
            clockAnchor: clockAnchor
        )
    }
}

public protocol AppDocumentStoreProtocol: Sendable {
    func loadDocumentAndSummary(appId: String) async throws -> AppDocumentSnapshot
    func saveDocumentAtomically(
        appId: String,
        document: [String: JSONValue],
        expectedRevision: Int?,
        summaryUpdate: AppSummaryUpdate
    ) async throws -> AppDocumentSaveResult
    func publishSummary(appId: String, summary: AppSummaryInput?) async throws -> (summary: AppSummaryRecord?, updatedAtMs: Int64)
    func loadSummaries(forAppIds appIds: [String]) async throws -> [String: AppSummaryRecord]
    func deleteAppData(appId: String) async throws
}

public actor InMemoryAppDocumentStore: AppDocumentStoreProtocol {
    private var documents: [String: AppDocumentRecord] = [:]
    private var summaries: [String: AppSummaryRecord] = [:]
    private let clock: any ClockProviding

    public init(clock: any ClockProviding = SystemClock()) {
        self.clock = clock
    }

    public func loadDocumentAndSummary(appId: String) async throws -> AppDocumentSnapshot {
        AppDocumentSnapshot(appId: appId, document: documents[appId], summary: summaries[appId])
    }

    public func saveDocumentAtomically(
        appId: String,
        document: [String: JSONValue],
        expectedRevision: Int?,
        summaryUpdate: AppSummaryUpdate
    ) async throws -> AppDocumentSaveResult {
        let currentRevision = documents[appId]?.revision ?? 0
        if let expectedRevision, expectedRevision != currentRevision {
            throw AppDocumentError.revisionConflict(expected: expectedRevision, actual: currentRevision)
        }
        let nowMs = Int64(clock.now().timeIntervalSince1970 * 1000)
        let nextRevision = currentRevision + 1
        documents[appId] = AppDocumentRecord(
            appId: appId,
            revision: nextRevision,
            document: document,
            updatedAtMs: nowMs
        )

        switch summaryUpdate {
        case .unchanged:
            break
        case .clear:
            summaries.removeValue(forKey: appId)
        case let .upsert(input):
            summaries[appId] = AppSummaryRecord(
                appId: appId,
                title: input.title,
                subtitle: input.subtitle,
                badge: input.badge,
                tone: input.tone,
                progress: input.progress,
                clockAnchor: input.clockAnchor,
                updatedAtMs: nowMs
            )
        }

        return AppDocumentSaveResult(
            savedRevision: nextRevision,
            updatedAtMs: nowMs,
            summary: summaries[appId]
        )
    }

    public func publishSummary(
        appId: String,
        summary: AppSummaryInput?
    ) async throws -> (summary: AppSummaryRecord?, updatedAtMs: Int64) {
        let nowMs = Int64(clock.now().timeIntervalSince1970 * 1000)
        if let input = summary {
            let record = AppSummaryRecord(
                appId: appId,
                title: input.title,
                subtitle: input.subtitle,
                badge: input.badge,
                tone: input.tone,
                progress: input.progress,
                clockAnchor: input.clockAnchor,
                updatedAtMs: nowMs
            )
            summaries[appId] = record
            return (record, nowMs)
        } else {
            summaries.removeValue(forKey: appId)
            return (nil, nowMs)
        }
    }

    public func loadSummaries(forAppIds appIds: [String]) async throws -> [String: AppSummaryRecord] {
        var result: [String: AppSummaryRecord] = [:]
        for appId in appIds {
            if let summary = summaries[appId] {
                result[appId] = summary
            }
        }
        return result
    }

    public func deleteAppData(appId: String) async throws {
        documents.removeValue(forKey: appId)
        summaries.removeValue(forKey: appId)
    }
}
