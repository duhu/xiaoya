import CoreGraphics
import Foundation

// MARK: - Question Bank Domain Models (Local-First SQLite, Future XiaoyaPlatform Sync Ready)

public enum ExamMasteryStatus: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case normal = "normal"
    case wrongActive = "wrong_active"
    case reviewing = "reviewing"
    case mastered = "mastered"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .normal: return "普通"
        case .wrongActive: return "待攻克"
        case .reviewing: return "重做中"
        case .mastered: return "已掌握"
        }
    }
}

public enum ExamBankGradingFilter: String, CaseIterable, Equatable, Sendable, Identifiable {
    case all = "全部"
    case wrongActive = "错题本"
    case ungraded = "未批改"
    case correct = "做对的题"
    case mastered = "已掌握"

    public var id: String { rawValue }
}

public enum ExamQuestionSourceKind: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case studentScan = "student_scan"
    case workbookCanonical = "workbook_canonical"
    case examPaper = "exam_paper"

    public var id: String { rawValue }
}

public enum ExamQuestionItemRole: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case exercise = "exercise"
    case workedExample = "worked_example"
    case extensionChallenge = "extension"

    public var id: String { rawValue }
}

public struct ExamBookSource: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var publisher: String
    public var edition: String
    public var subject: String
    public var gradeStage: String
    public var semester: String
    public var mainPdfSha256: String?
    public var answerPdfSha256: String?
    public let createdAt: Date

    public init(
        id: String,
        title: String,
        publisher: String = "",
        edition: String = "",
        subject: String = "",
        gradeStage: String = "",
        semester: String = "",
        mainPdfSha256: String? = nil,
        answerPdfSha256: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.publisher = publisher
        self.edition = edition
        self.subject = subject
        self.gradeStage = gradeStage
        self.semester = semester
        self.mainPdfSha256 = mainPdfSha256
        self.answerPdfSha256 = answerPdfSha256
        self.createdAt = createdAt
    }
}

public struct ExamBookNode: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let bookId: String
    public var parentId: String?
    public var nodeType: String
    public var sortOrder: Int
    public var title: String
    public var printedPageStart: Int?
    public var printedPageEnd: Int?
    public var answerPageStart: Int?
    public var answerPageEnd: Int?

    public init(
        id: String,
        bookId: String,
        parentId: String? = nil,
        nodeType: String,
        sortOrder: Int,
        title: String,
        printedPageStart: Int? = nil,
        printedPageEnd: Int? = nil,
        answerPageStart: Int? = nil,
        answerPageEnd: Int? = nil
    ) {
        self.id = id
        self.bookId = bookId
        self.parentId = parentId
        self.nodeType = nodeType
        self.sortOrder = sortOrder
        self.title = title
        self.printedPageStart = printedPageStart
        self.printedPageEnd = printedPageEnd
        self.answerPageStart = answerPageStart
        self.answerPageEnd = answerPageEnd
    }
}

public struct ExamBankFigureAsset: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var box: ExamNormalizedBox
    public var cleanAssetPath: String?
    public var className: Int?
    public var caption: String?
    public var role: String?

    public init(
        id: String = UUID().uuidString,
        box: ExamNormalizedBox,
        cleanAssetPath: String? = nil,
        className: Int? = nil,
        caption: String? = nil,
        role: String? = nil
    ) {
        self.id = id
        self.box = box
        self.cleanAssetPath = cleanAssetPath
        self.className = className
        self.caption = caption
        self.role = role
    }
}

public struct ExamBankAttempt: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let questionId: String
    public let attemptNo: Int
    public var sourceCropAssetPath: String?
    public var handwrittenText: String?
    public var gradingStatus: String
    public var answerMarks: [ExamAnswerMark]
    public var mistakeReason: String?
    public var gradedBy: String
    public let attemptedAt: Date

    public init(
        id: String = UUID().uuidString,
        questionId: String,
        attemptNo: Int,
        sourceCropAssetPath: String? = nil,
        handwrittenText: String? = nil,
        gradingStatus: String,
        answerMarks: [ExamAnswerMark] = [],
        mistakeReason: String? = nil,
        gradedBy: String = "ungraded",
        attemptedAt: Date = Date()
    ) {
        self.id = id
        self.questionId = questionId
        self.attemptNo = attemptNo
        self.sourceCropAssetPath = sourceCropAssetPath
        self.handwrittenText = handwrittenText
        self.gradingStatus = gradingStatus
        self.answerMarks = answerMarks
        self.mistakeReason = mistakeReason
        self.gradedBy = gradedBy
        self.attemptedAt = attemptedAt
    }
}

public struct ExamBankSheet: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var examDate: String
    public var subject: String
    public var gradeStage: String
    public var preprocessedImagePath: String?
    public var imageSha256: String
    public var engineMode: String
    public var estimatedCostFen: Int
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        title: String,
        examDate: String,
        subject: String = "",
        gradeStage: String = "",
        preprocessedImagePath: String? = nil,
        imageSha256: String,
        engineMode: String,
        estimatedCostFen: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.examDate = examDate
        self.subject = subject
        self.gradeStage = gradeStage
        self.preprocessedImagePath = preprocessedImagePath
        self.imageSha256 = imageSha256
        self.engineMode = engineMode
        self.estimatedCostFen = estimatedCostFen
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ExamBankQuestion: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let sheetId: String
    public var sheetTitle: String
    public var examDate: String
    public var orderIndex: Int
    public var displayNumber: String
    public var subject: String
    public var gradeStage: String
    public var questionType: String
    public var stem: String
    public var options: [String]
    public var passageId: String?
    public var passageTitle: String?
    public var passageContent: String?
    public var questionBounds: ExamNormalizedBox?
    public var continuationBounds: ExamNormalizedBox?
    public var rawCropAssetPath: String?
    public var preprocessedPagePath: String?
    public var figures: [ExamBankFigureAsset]
    public var answerSummary: String?
    public var solution: String?
    public var ocrRawJSON: String?
    public var structured: ExamStructuredQuestion?
    public var canonicalHash: String?
    public var textSimHash: UInt64?
    public var figureDHashes: [UInt64]
    public var latestGradingStatus: ExamGradingStatus?
    public var answerMarks: [ExamAnswerMark]
    public var masteryStatus: ExamMasteryStatus
    public var wrongCount: Int
    public var practiceCount: Int
    public var mistakeReason: String?
    public var tags: [String]
    public var userEdited: Bool
    public var revision: Int
    public var sourceKind: ExamQuestionSourceKind = .studentScan
    public var bookId: String? = nil
    public var bookNodeId: String? = nil
    public var itemRole: ExamQuestionItemRole = .exercise
    public var difficultyTier: Int? = nil
    public var qaStatus: String? = nil
    public var questionTypeCode: String? = nil
    public var questionTypeLabel: String? = nil
    public var knowledgePoints: [ExamKnowledgePointTag] = []
    public var remoteQuestionId: String? = nil
    public var localQuestionId: String? = nil
    public var matchedCanonicalWorkbook: Bool = false
    public let createdAt: Date
    public var updatedAt: Date
    public var attempts: [ExamBankAttempt]

    public var effectiveQuestionTypeLabel: String {
        if let label = questionTypeLabel, !label.isEmpty { return label }
        return questionType
    }

    public var allAssetRelativePaths: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        func append(_ path: String?) {
            guard let path, !path.isEmpty, seen.insert(path).inserted else { return }
            result.append(path)
        }
        for fig in figures {
            append(fig.cleanAssetPath)
        }
        if let blocks = structured?.solution?.blocks {
            for block in blocks {
                append(block.assetPath)
            }
        }
        return result
    }

    public var displayHeader: String {
        if let sec = structured?.sectionLabel, !sec.isEmpty, displayNumber.isEmpty {
            return sec
        }
        return displayNumber.isEmpty ? questionType : "第 \(displayNumber) 题"
    }

    public var resolvedStructured: ExamStructuredQuestion {
        if let structured { return structured }
        return ExamQuestionStructurer.structure(
            displayNumber: displayNumber,
            questionType: questionType,
            stem: stem,
            options: options,
            passageTitle: passageTitle,
            passageContent: passageContent,
            questionBox: questionBounds,
            figureBoxes: figures.map(\.box),
            answerMarks: answerMarks,
            answerSummary: answerSummary,
            solution: solution
        )
    }

    public func toExtractedQuestion() -> ExamExtractedQuestion {
        ExamExtractedQuestion(
            id: id,
            section: "",
            sectionTitle: "",
            number: displayNumber,
            type: questionType,
            stem: stem,
            options: options,
            passageId: passageId,
            questionBox: questionBounds,
            figureBoxes: figures.map(\.box),
            figureAssetPaths: figures.compactMap(\.cleanAssetPath),
            isIncluded: true,
            gradingStatus: latestGradingStatus,
            answerMarks: answerMarks,
            answerSummary: answerSummary,
            solution: solution,
            structured: resolvedStructured
        )
    }

    public func toExamRegion() -> ExamRegion? {
        guard let box = questionBounds else { return nil }
        let num = ExamRegionMatcher.leadingQuestionNumber(from: displayNumber) ?? (orderIndex + 1)
        return ExamRegion(
            number: num,
            bounds: box.cgRect,
            continuationBounds: continuationBounds?.cgRect,
            needsReview: false,
            kind: .question
        )
    }
}

public struct ExamKnowledgePointTag: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let parentId: String?
    public let weight: String?
    public let source: String?

    public init(
        id: String,
        code: String,
        name: String,
        parentId: String? = nil,
        weight: String? = nil,
        source: String? = nil
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.parentId = parentId
        self.weight = weight
        self.source = source
    }

    private enum CodingKeys: String, CodingKey {
        case id, code, name, parentId, weight, source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        name = try c.decode(String.self, forKey: .name)
        parentId = try c.decodeIfPresent(String.self, forKey: .parentId)
        if let strWeight = try? c.decodeIfPresent(String.self, forKey: .weight) {
            weight = strWeight
        } else if let numWeight = try? c.decodeIfPresent(Double.self, forKey: .weight) {
            weight = String(numWeight)
        } else {
            weight = nil
        }
        source = try c.decodeIfPresent(String.self, forKey: .source)
    }
}

public struct ExamPlatformBook: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let publisher: String
    public let edition: String
    public let subject: String
    public let gradeStage: String
    public let semester: String
    public let nodeCount: Int
    public let questionCount: Int

    public init(
        id: String,
        title: String,
        publisher: String = "",
        edition: String = "",
        subject: String = "",
        gradeStage: String = "",
        semester: String = "",
        nodeCount: Int = 0,
        questionCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.publisher = publisher
        self.edition = edition
        self.subject = subject
        self.gradeStage = gradeStage
        self.semester = semester
        self.nodeCount = nodeCount
        self.questionCount = questionCount
    }
}

public struct ExamPlatformBookNode: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let bookId: String
    public let parentId: String?
    public let nodeType: String
    public let sortOrder: Int
    public let title: String
    public let printedPageStart: Int?
    public let printedPageEnd: Int?
    public let questionCount: Int

    public init(
        id: String,
        bookId: String,
        parentId: String? = nil,
        nodeType: String,
        sortOrder: Int,
        title: String,
        printedPageStart: Int? = nil,
        printedPageEnd: Int? = nil,
        questionCount: Int = 0
    ) {
        self.id = id
        self.bookId = bookId
        self.parentId = parentId
        self.nodeType = nodeType
        self.sortOrder = sortOrder
        self.title = title
        self.printedPageStart = printedPageStart
        self.printedPageEnd = printedPageEnd
        self.questionCount = questionCount
    }
}

public struct ExamPlatformTaxonomyNode: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let parentId: String?
    public let subject: String
    public let gradeStage: String
    public let level: Int
    public let sortOrder: Int
    public let questionCount: Int

    public init(
        id: String,
        code: String,
        name: String,
        parentId: String? = nil,
        subject: String = "",
        gradeStage: String = "",
        level: Int = 1,
        sortOrder: Int = 0,
        questionCount: Int = 0
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.parentId = parentId
        self.subject = subject
        self.gradeStage = gradeStage
        self.level = level
        self.sortOrder = sortOrder
        self.questionCount = questionCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, code, name, parentId, subject, gradeStage, level, sortOrder, questionCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        name = try c.decode(String.self, forKey: .name)
        parentId = try c.decodeIfPresent(String.self, forKey: .parentId)
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? ""
        gradeStage = try c.decodeIfPresent(String.self, forKey: .gradeStage) ?? ""
        level = try c.decodeIfPresent(Int.self, forKey: .level) ?? (parentId == nil ? 1 : 2)
        sortOrder = try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        questionCount = try c.decodeIfPresent(Int.self, forKey: .questionCount) ?? 0
    }
}

public struct ExamPlatformQuestionType: Identifiable, Codable, Equatable, Sendable {
    public let code: String
    public let label: String
    public let count: Int
    public var id: String { code }

    public init(code: String, label: String, count: Int = 0) {
        self.code = code
        self.label = label
        self.count = count
    }

    private enum CodingKeys: String, CodingKey {
        case code, label, count, questionCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        label = try c.decode(String.self, forKey: .label)
        if let qCount = try c.decodeIfPresent(Int.self, forKey: .questionCount) {
            count = qCount
        } else {
            count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(label, forKey: .label)
        try c.encode(count, forKey: .questionCount)
    }
}

public struct ExamPlatformTaxonomy: Equatable, Sendable {
    public let knowledgePoints: [ExamPlatformTaxonomyNode]
    public let questionTypes: [ExamPlatformQuestionType]

    public static let empty = ExamPlatformTaxonomy(knowledgePoints: [], questionTypes: [])

    public init(
        knowledgePoints: [ExamPlatformTaxonomyNode],
        questionTypes: [ExamPlatformQuestionType]
    ) {
        self.knowledgePoints = knowledgePoints
        self.questionTypes = questionTypes
    }
}

public struct ExamBankFilter: Equatable, Sendable {
    public var gradingFilter: ExamBankGradingFilter
    public var subject: String?
    public var searchText: String
    public var includeUnpracticedWorkbook: Bool
    public var bookId: String?
    public var bookNodeId: String?
    public var knowledgePointId: String?
    public var questionTypeCode: String?
    public var difficultyTier: Int?

    public init(
        gradingFilter: ExamBankGradingFilter = .all,
        subject: String? = nil,
        searchText: String = "",
        includeUnpracticedWorkbook: Bool = true,
        bookId: String? = nil,
        bookNodeId: String? = nil,
        knowledgePointId: String? = nil,
        questionTypeCode: String? = nil,
        difficultyTier: Int? = nil
    ) {
        self.gradingFilter = gradingFilter
        self.subject = subject
        self.searchText = searchText
        self.includeUnpracticedWorkbook = includeUnpracticedWorkbook
        self.bookId = bookId
        self.bookNodeId = bookNodeId
        self.knowledgePointId = knowledgePointId
        self.questionTypeCode = questionTypeCode
        self.difficultyTier = difficultyTier
    }
}

public struct ExamBankStats: Equatable, Sendable {
    public let totalQuestions: Int
    public let wrongActiveCount: Int
    public let correctCount: Int
    public let ungradedCount: Int
    public let masteredCount: Int
    public let sheetCount: Int
    public let subjects: [String]

    public static let empty = ExamBankStats(
        totalQuestions: 0,
        wrongActiveCount: 0,
        correctCount: 0,
        ungradedCount: 0,
        masteredCount: 0,
        sheetCount: 0,
        subjects: []
    )
}
