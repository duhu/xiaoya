import Foundation

public struct PlatformHomeworkTask: Codable, Identifiable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending, completed, archived
    }

    public static let subjects = ["语文", "数学", "英语", "阅读", "科学", "其他"]

    public let id: String
    public let subject: String
    public let title: String
    public let assignedDate: String?
    public let status: Status
    public let revision: Int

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
