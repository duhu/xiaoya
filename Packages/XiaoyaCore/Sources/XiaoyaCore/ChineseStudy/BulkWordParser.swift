import Foundation

public enum BulkWordParser {
    private static let leadingMarkerPattern = #"^(?:[\(\（]?\d+[\)\）]?[\.、:：\s]+|[-•*·]\s+)"#
    private static let trimCharacterSet = CharacterSet(charactersIn: " \t\r\n\"'“”‘’。！？!?，,;；、")

    /// Parses pasted Chinese characters or words from comma/newline/numbered lists into deduplicated tokens.
    public static func parse(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let lines = trimmed.components(separatedBy: CharacterSet.newlines)
        let intraLineSeparators = CharacterSet(charactersIn: ",，;；、。！？!?\t")
        var seen = Set<String>()
        var result: [String] = []

        for rawLine in lines {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if let range = line.range(of: leadingMarkerPattern, options: .regularExpression) {
                line.removeSubrange(range)
            }
            for chunk in line.components(separatedBy: intraLineSeparators) {
                var cleaned = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else { continue }
                if let range = cleaned.range(of: leadingMarkerPattern, options: .regularExpression) {
                    cleaned.removeSubrange(range)
                }
                for sub in cleaned.components(separatedBy: .whitespaces) {
                    let token = sub.trimmingCharacters(in: trimCharacterSet)
                    guard !token.isEmpty, token.count <= 20, seen.insert(token).inserted else { continue }
                    result.append(token)
                }
            }
        }
        return result
    }
}
