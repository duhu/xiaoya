import CoreGraphics
import Foundation

// MARK: - Unified Structured Question Schema (v1)
// Shared by L2 deterministic structurer, future L3 AI refiner, SQLite Question Bank (`structured_json`),
// polished macOS SwiftUI display, and future A4 print / XiaoyaPlatform sync.

public enum ExamStructuredSource: String, Codable, Equatable, Sendable {
    case deterministicL2 = "deterministic_l2"
    case aiRefinedL3 = "ai_refined_l3"
    case userEdited = "user_edited"
}

public enum ExamStructuredKind: String, Codable, Equatable, Sendable {
    case oralCalc = "oralCalc"
    case verticalCalc = "verticalCalc"
    case calculation = "calculation"
    case fillBlank = "fillBlank"
    case singleChoice = "singleChoice"
    case multiChoice = "multiChoice"
    case judge = "judge"
    case cloze = "cloze"
    case matching = "matching"
    case readingComposite = "readingComposite"
    case shortAnswer = "shortAnswer"
    case experiment = "experiment"
    case writing = "writing"
    case drawOrCircle = "drawOrCircle"

    public var displayName: String {
        switch self {
        case .oralCalc: return "口算题"
        case .verticalCalc: return "竖式计算"
        case .calculation: return "计算题"
        case .fillBlank: return "填空题"
        case .singleChoice: return "选择题"
        case .multiChoice: return "多选题"
        case .judge: return "判断题"
        case .cloze: return "完形填空"
        case .matching: return "匹配题"
        case .readingComposite: return "阅读理解"
        case .shortAnswer: return "解答题"
        case .experiment: return "材料/实验题"
        case .writing: return "习作/写话"
        case .drawOrCircle: return "画图/操作题"
        }
    }
}

public enum ExamFigureLayoutHint: String, Codable, Equatable, Sendable {
    case none = "none"
    case sideRight = "sideRight"
    case inlineRow = "inlineRow"
    case centeredBlock = "centeredBlock"
}

public enum ExamMaterialKind: String, Codable, Equatable, Sendable {
    case prose = "prose"
    case annotations = "annotations"
    case wordBank = "wordBank"
    case table = "table"
}

public struct ExamStructuredMaterial: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: ExamMaterialKind
    public var title: String?
    public var paragraphs: [String]
    public var items: [String]
    public var tableRows: [[String]]

    public init(
        id: String = UUID().uuidString,
        kind: ExamMaterialKind,
        title: String? = nil,
        paragraphs: [String] = [],
        items: [String] = [],
        tableRows: [[String]] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.paragraphs = paragraphs
        self.items = items
        self.tableRows = tableRows
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, paragraphs, items, tableRows
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        kind = try c.decodeIfPresent(ExamMaterialKind.self, forKey: .kind) ?? .prose
        title = try c.decodeIfPresent(String.self, forKey: .title)
        paragraphs = try c.decodeIfPresent([String].self, forKey: .paragraphs) ?? []
        items = try c.decodeIfPresent([String].self, forKey: .items) ?? []
        tableRows = try c.decodeIfPresent([[String]].self, forKey: .tableRows) ?? []
    }
}

public enum ExamCalcItemStyle: String, Codable, Equatable, Sendable {
    case box = "box"
    case blank = "blank"
    case circle = "circle"
    case verticalArea = "verticalArea"
}

public struct ExamStructuredCalcItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var expression: String
    public var starred: Bool
    public var style: ExamCalcItemStyle

    public init(
        id: String = UUID().uuidString,
        expression: String,
        starred: Bool = false,
        style: ExamCalcItemStyle = .box
    ) {
        self.id = id
        self.expression = expression
        self.starred = starred
        self.style = style
    }

    private enum CodingKeys: String, CodingKey {
        case id, expression, starred, style
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        expression = try c.decode(String.self, forKey: .expression)
        starred = try c.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        style = try c.decodeIfPresent(ExamCalcItemStyle.self, forKey: .style) ?? .box
    }
}

public struct ExamStructuredSubQuestion: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var kind: String
    public var prompt: String
    public var options: [String]
    public var gradingStatus: ExamGradingStatus?
    public var answer: String?
    public var explanation: String?

    public init(
        id: String = UUID().uuidString,
        label: String,
        kind: String = "shortAnswer",
        prompt: String = "",
        options: [String] = [],
        gradingStatus: ExamGradingStatus? = nil,
        answer: String? = nil,
        explanation: String? = nil
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.prompt = prompt
        self.options = options
        self.gradingStatus = gradingStatus
        self.answer = answer
        self.explanation = explanation
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, kind, prompt, options, gradingStatus, answer, explanation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "shortAnswer"
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        options = try c.decodeIfPresent([String].self, forKey: .options) ?? []
        gradingStatus = try c.decodeIfPresent(ExamGradingStatus.self, forKey: .gradingStatus)
        answer = try c.decodeIfPresent(String.self, forKey: .answer)
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation)
    }
}

public enum ExamSolutionBlockType: String, Codable, Equatable, Sendable {
    case text = "text"
    case equation = "equation"
    case verticalMath = "verticalMath"
    case bulletList = "bulletList"
    case subAnswer = "subAnswer"
    case figure = "figure"
}

public struct ExamSolutionBlock: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var type: ExamSolutionBlockType
    public var title: String?
    public var label: String?
    public var answer: String?
    public var content: String?
    public var items: [String]
    public var assetPath: String?

    public init(
        id: String = UUID().uuidString,
        type: ExamSolutionBlockType,
        title: String? = nil,
        label: String? = nil,
        answer: String? = nil,
        content: String? = nil,
        items: [String] = [],
        assetPath: String? = nil
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.label = label
        self.answer = answer
        self.content = content
        self.items = items
        self.assetPath = assetPath
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, title, label, answer, content, items, assetPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        type = try c.decodeIfPresent(ExamSolutionBlockType.self, forKey: .type) ?? .text
        title = try c.decodeIfPresent(String.self, forKey: .title)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        answer = try c.decodeIfPresent(String.self, forKey: .answer)
        content = try c.decodeIfPresent(String.self, forKey: .content)
        items = try c.decodeIfPresent([String].self, forKey: .items) ?? []
        assetPath = try c.decodeIfPresent(String.self, forKey: .assetPath)
    }
}

public struct ExamStructuredSolution: Codable, Equatable, Sendable {
    public var conciseAnswer: String?
    public var blocks: [ExamSolutionBlock]
    public var knowledgePoints: [String]
    public var keyTip: String?

    public init(
        conciseAnswer: String? = nil,
        blocks: [ExamSolutionBlock] = [],
        knowledgePoints: [String] = [],
        keyTip: String? = nil
    ) {
        self.conciseAnswer = conciseAnswer
        self.blocks = blocks
        self.knowledgePoints = knowledgePoints
        self.keyTip = keyTip
    }

    private enum CodingKeys: String, CodingKey {
        case conciseAnswer, blocks, knowledgePoints, keyTip
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conciseAnswer = try c.decodeIfPresent(String.self, forKey: .conciseAnswer)
        blocks = try c.decodeIfPresent([ExamSolutionBlock].self, forKey: .blocks) ?? []
        knowledgePoints = try c.decodeIfPresent([String].self, forKey: .knowledgePoints) ?? []
        keyTip = try c.decodeIfPresent(String.self, forKey: .keyTip)
    }
}

public struct ExamStructuredQuestion: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var source: ExamStructuredSource
    public var displayNumber: String
    public var sectionLabel: String?
    public var questionKind: ExamStructuredKind
    public var materials: [ExamStructuredMaterial]
    public var leadIn: String?
    public var stemParagraphs: [String]
    public var calcItems: [ExamStructuredCalcItem]
    public var options: [String]
    public var figureLayout: ExamFigureLayoutHint
    public var figureColumns: Int
    public var subQuestions: [ExamStructuredSubQuestion]
    public var solution: ExamStructuredSolution?

    public init(
        schemaVersion: Int = ExamStructuredQuestion.currentSchemaVersion,
        source: ExamStructuredSource = .deterministicL2,
        displayNumber: String = "",
        sectionLabel: String? = nil,
        questionKind: ExamStructuredKind = .shortAnswer,
        materials: [ExamStructuredMaterial] = [],
        leadIn: String? = nil,
        stemParagraphs: [String] = [],
        calcItems: [ExamStructuredCalcItem] = [],
        options: [String] = [],
        figureLayout: ExamFigureLayoutHint = .none,
        figureColumns: Int = 1,
        subQuestions: [ExamStructuredSubQuestion] = [],
        solution: ExamStructuredSolution? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.source = source
        self.displayNumber = displayNumber
        self.sectionLabel = sectionLabel
        self.questionKind = questionKind
        self.materials = materials
        self.leadIn = leadIn
        self.stemParagraphs = stemParagraphs
        self.calcItems = calcItems
        self.options = options
        self.figureLayout = figureLayout
        self.figureColumns = max(1, figureColumns)
        self.subQuestions = subQuestions
        self.solution = solution
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, source, displayNumber, sectionLabel, questionKind
        case materials, leadIn, stemParagraphs, calcItems, options
        case figureLayout, figureColumns, subQuestions, solution
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        source = try c.decodeIfPresent(ExamStructuredSource.self, forKey: .source) ?? .deterministicL2
        displayNumber = try c.decodeIfPresent(String.self, forKey: .displayNumber) ?? ""
        sectionLabel = try c.decodeIfPresent(String.self, forKey: .sectionLabel)
        questionKind = try c.decodeIfPresent(ExamStructuredKind.self, forKey: .questionKind) ?? .shortAnswer
        materials = try c.decodeIfPresent([ExamStructuredMaterial].self, forKey: .materials) ?? []
        leadIn = try c.decodeIfPresent(String.self, forKey: .leadIn)
        stemParagraphs = try c.decodeIfPresent([String].self, forKey: .stemParagraphs) ?? []
        calcItems = try c.decodeIfPresent([ExamStructuredCalcItem].self, forKey: .calcItems) ?? []
        options = try c.decodeIfPresent([String].self, forKey: .options) ?? []
        figureLayout = try c.decodeIfPresent(ExamFigureLayoutHint.self, forKey: .figureLayout) ?? .none
        figureColumns = max(1, try c.decodeIfPresent(Int.self, forKey: .figureColumns) ?? 1)
        subQuestions = try c.decodeIfPresent([ExamStructuredSubQuestion].self, forKey: .subQuestions) ?? []
        solution = try c.decodeIfPresent(ExamStructuredSolution.self, forKey: .solution)
    }

    public func encodeJSONString() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decodeJSONString(_ json: String?) -> ExamStructuredQuestion? {
        guard let json, !json.isEmpty, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ExamStructuredQuestion.self, from: data)
    }
}
