import Foundation

public struct PlatformHomeworkTask: Codable, Identifiable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending, completed, archived
    }

    public static let subjects = ["语文", "数学", "英语", "阅读", "科学", "其他"]
    public static let defaultEstimatedMinutes = 20
    public static let presetEstimatedMinutes = [10, 15, 20, 25, 30, 45]

    public let id: String
    public let subject: String
    public let title: String
    public let assignedDate: String?
    public let estimatedMinutes: Int
    public let status: Status
    public let revision: Int

    public init(
        id: String,
        subject: String,
        title: String,
        assignedDate: String?,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes,
        status: Status,
        revision: Int
    ) {
        self.id = id
        self.subject = subject
        self.title = title
        self.assignedDate = assignedDate
        self.estimatedMinutes = Self.clampedEstimatedMinutes(estimatedMinutes)
        self.status = status
        self.revision = revision
    }

    private enum CodingKeys: String, CodingKey {
        case id, subject, title, assignedDate, estimatedMinutes, status, revision
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.subject = try container.decode(String.self, forKey: .subject)
        self.title = try container.decode(String.self, forKey: .title)
        self.assignedDate = try container.decodeIfPresent(String.self, forKey: .assignedDate)
        let rawMinutes = try container.decodeIfPresent(Int.self, forKey: .estimatedMinutes)
        self.estimatedMinutes = Self.clampedEstimatedMinutes(rawMinutes ?? Self.defaultEstimatedMinutes)
        self.status = try container.decode(Status.self, forKey: .status)
        self.revision = try container.decode(Int.self, forKey: .revision)
    }

    public static func clampedEstimatedMinutes(_ minutes: Int) -> Int {
        min(180, max(5, minutes))
    }

    public static func localDay(_ date: Date = .now) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

public struct PlatformHomeworkDay: Decodable, Sendable {
    public let date: String
    public let tasks: [PlatformHomeworkTask]
}
