import Foundation

public enum HanziLookupMergeResult: Equatable, Sendable {
    case mergedIntoExisting(word: DictationWord, event: DictationWordEvent)
    case createdMappedWord(word: DictationWord, event: DictationWordEvent)
    case ignoredByUser
    case belowThreshold
    case disabledByRule
    case noElementaryWord
}

/// Handles smart single-char-to-word merging for desktop Hanzi lookups, bulk word parsing, and lesson shifting.
public enum HanziWordMerger {
    /// Merges a looked-up Hanzi character into the review pool without creating duplicate single-char entries
    /// or homophone-ambiguous isolated characters. Never inserts a 1-character word into the dictation pool.
    public static func mergeHanziLookup(
        character: String,
        lookupCount: Int,
        existingWords: [DictationWord],
        suggestedElementaryWord: String?,
        today: StudyDay,
        rules: DictationRules = DictationRules(),
        idGenerator: () -> String = { UUID().uuidString }
    ) -> HanziLookupMergeResult {
        let safeRules = rules.sanitized()
        let char = character.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !char.isEmpty else { return .belowThreshold }
        guard safeRules.hanziAutoImport else { return .disabledByRule }
        guard lookupCount >= safeRules.hanziMinLookupCount else { return .belowThreshold }

        // Respect explicit parent dismissal so ignored characters never re-appear.
        if existingWords.contains(where: {
            $0.status == .ignored && ($0.text == char || $0.coreChar == char)
        }) {
            return .ignoredByUser
        }

        // Prefer merging into an existing active multi-char word that already contains this character (e.g. 蝶 -> 蝴蝶).
        if var existing = existingWords.first(where: {
            $0.status == .active && $0.text.count >= 2 && $0.text.contains(char)
        }) {
            if !existing.sources.contains(.hanziLookup) {
                existing.sources.append(.hanziLookup)
            }
            if existing.coreChar == nil {
                existing.coreChar = char
            }
            let event = DictationWordEvent(
                id: idGenerator(),
                wordId: existing.id,
                eventDay: today,
                sourceType: .hanziLookup,
                note: "问生字「\(char)」自动合并至词条「\(existing.text)」"
            )
            return .mergedIntoExisting(word: existing, event: event)
        }

        // Always map single character to a 2-4 char elementary word; never store an isolated single character.
        let candidate = suggestedElementaryWord?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let mappedText = candidate, mappedText.count >= 2, mappedText.count <= 4, mappedText.contains(char) else {
            return .noElementaryWord
        }
        let wordId = idGenerator()
        let word = DictationWord(
            id: wordId,
            text: mappedText,
            coreChar: char,
            contextWord: "含生字「\(char)」",
            sources: [.hanziLookup],
            status: .active,
            srsStage: 0,
            nextReviewDay: today.addingDays(1),
            wrongCount: 0,
            correctStreak: 0
        )
        let event = DictationWordEvent(
            id: idGenerator(),
            wordId: wordId,
            eventDay: today,
            sourceType: .hanziLookup,
            note: "问生字「\(char)」自动配词「\(mappedText)」入池"
        )
        return .createdMappedWord(word: word, event: event)
    }
}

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

public enum LessonPlanScheduler {
    /// Shifts all `.pending` lessons on or after `fromDay` forward by `days`, keeping completed/earlier lessons intact.
    public static func shiftPendingLessons(
        _ lessons: [DictationLesson],
        from fromDay: StudyDay,
        byDays days: Int
    ) -> [DictationLesson] {
        guard days != 0 else { return lessons }
        return lessons.map { lesson in
            guard lesson.status == .pending, lesson.scheduledDay >= fromDay else {
                return lesson
            }
            var shifted = lesson
            shifted.scheduledDay = lesson.scheduledDay.addingDays(days)
            return shifted
        }
    }
}
