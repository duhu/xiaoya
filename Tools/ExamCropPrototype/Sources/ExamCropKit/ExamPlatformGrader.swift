import CoreGraphics
import Foundation
import XiaoyaAI

// MARK: - Platform-Managed Exam Cutting & Grading (Routes via /admin/models)

public enum ExamPlatformGrader {
    public struct ParsedGrade: Equatable, Sendable {
        public let gradingStatus: ExamGradingStatus
        public let handwrittenText: String?
        public let answerSummary: String?
        public let solution: String?

        public init(
            gradingStatus: ExamGradingStatus,
            handwrittenText: String? = nil,
            answerSummary: String? = nil,
            solution: String? = nil
        ) {
            self.gradingStatus = gradingStatus
            self.handwrittenText = handwrittenText
            self.answerSummary = answerSummary
            self.solution = solution
        }
    }

    /// Parses structured grading JSON returned by a backend-managed vision model.
    public static func parseGradingJSON(_ raw: String) -> ParsedGrade? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let firstNewline = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: firstNewline)...])
            }
            if let endFence = cleaned.range(of: "```", options: .backwards) {
                cleaned = String(cleaned[..<endFence.lowerBound])
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start < end else {
            return nil
        }
        let slice = String(cleaned[start...end])
        guard let data = slice.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let rawStatus = (json["gradingStatus"] as? String ?? json["status"] as? String ?? "pending")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let status: ExamGradingStatus
        switch rawStatus {
        case "correct", "right":
            status = .correct
        case "wrong", "incorrect", "partial":
            status = .wrong
        case "unanswered", "blank", "empty":
            status = .unanswered
        default:
            status = .pending
        }

        func nonEmpty(_ key: String) -> String? {
            guard let val = json[key] as? String else { return nil }
            let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        return ParsedGrade(
            gradingStatus: status,
            handwrittenText: nonEmpty("handwrittenText"),
            answerSummary: nonEmpty("answerSummary"),
            solution: nonEmpty("solution")
        )
    }

    /// Cuts a full exam page using the backend OCR profile, optionally enriching missing printed stems via the selected vision profile.
    public static func cutExam(
        from page: ExamCropPage,
        ocrProfileId: String?,
        visionProfileId: String?
    ) async throws -> ExamVolcCutOutput {
        let start = ContinuousClock.now
        let cutDoc = try await ExamVLMExtractor.cutRegions(from: page, profileId: ocrProfileId)
        let regions = cutDoc.examRegions
        let needsStemExtraction = cutDoc.regions.contains {
            ($0.printedStem ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        var extractedQuestions: [ExamExtractedQuestion] = []
        var passages: [ExamExtractedPassage] = []
        if needsStemExtraction, ExamVLMExtractor.isConfigured {
            if let vlmDoc = try? await ExamVLMExtractor.extract(from: page, ocrLayout: true, profileId: visionProfileId) {
                passages = vlmDoc.passages
                extractedQuestions = vlmDoc.questions
            }
        }

        var usedMatchedIndices: Set<Int> = []
        let questions: [ExamExtractedQuestion] = cutDoc.regions.enumerated().map { idx, rawRegion in
            let fallbackNum = "\(rawRegion.number)"
            let cleanStem = rawRegion.printedStem?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let matchedVLM = matchExtractedQuestion(
                for: rawRegion,
                in: extractedQuestions,
                excluding: &usedMatchedIndices
            )
            let stem: String
            let options: [String]
            let typeLabel: String
            let passageId: String?
            if !cleanStem.isEmpty {
                stem = cleanStem
                options = matchedVLM?.options ?? []
                typeLabel = rawRegion.questionType ?? matchedVLM?.type ?? "题目"
                passageId = matchedVLM?.passageId
            } else if let matchedVLM {
                stem = matchedVLM.stem
                options = matchedVLM.options
                typeLabel = rawRegion.questionType ?? matchedVLM.type
                passageId = matchedVLM.passageId
            } else {
                stem = "第 \(fallbackNum) 题"
                options = []
                typeLabel = rawRegion.questionType ?? "题目"
                passageId = nil
            }
            return ExamExtractedQuestion(
                id: "plat_q_\(idx + 1)",
                number: fallbackNum,
                type: typeLabel,
                stem: stem,
                options: options,
                passageId: passageId,
                questionBox: rawRegion.bounds,
                figureBoxes: rawRegion.figureBoxes ?? matchedVLM?.figureBoxes ?? [],
                isIncluded: true
            )
        }

        let elapsedMs = max(1, Int(start.duration(to: .now).components.seconds * 1000))
        let doc = ExamExtractedDocument(
            modelName: cutDoc.modelName,
            modelId: cutDoc.modelId,
            durationMs: cutDoc.durationMs > 0 ? cutDoc.durationMs : elapsedMs,
            passages: passages,
            questions: questions
        )
        return ExamVolcCutOutput(
            page: page,
            regions: regions,
            document: doc,
            estimatedCostYuan: 0
        )
    }

    /// Grades a single cropped question region using the backend-managed vision model profile.
    public static func gradeSingleQuestion(
        region: ExamRegion,
        from page: ExamCropPage,
        printedStem: String? = nil,
        visionProfileId: String? = nil
    ) async throws -> ExamVolcSingleMarkOutput {
        guard let platformEndpoint = XiaoyaAIHelperEnvironment.loadPlatformConfig() else {
            throw ExamVLMError.notConfigured
        }
        guard let cropped = page.crop(region),
              let jpegData = ExamVLMExtractor.encodeUploadJPEG(from: cropped, maxEdge: 1280, quality: 0.80) else {
            throw ExamVLMError.encodingFailed
        }

        let cleanStem = printedStem?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stemHint = cleanStem.isEmpty ? "" : "\n已知题干参考：\(cleanStem)"
        let prompt = """
        你是严谨的中小学作业批改老师。请仔细查看这张单题图片（含印刷题干与学生手写解答），判定作答是否正确。\(stemHint)
        只输出合法 JSON 对象，不要附加多余解释或 Markdown 代码块：
        {
          "gradingStatus": "correct | wrong | unanswered | pending",
          "handwrittenText": "学生手写内容摘要，未作答留空字符串",
          "answerSummary": "简洁标准答案（自然中文数学符号 ×、÷、=、（））",
          "solution": "面向小学生的分步讲解（自然中文数学符号，禁止 raw LaTeX 与 <think>）"
        }
        """

        let trimmedProfile = visionProfileId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = XiaoyaAIChatRequest(
            capability: .vision,
            scenarioId: "exam.grade.single",
            messages: [
                XiaoyaAIMessage(role: .user, parts: [.imageJPEG(jpegData), .text(prompt)]),
            ],
            profileId: (trimmedProfile?.isEmpty == false) ? trimmedProfile : nil,
            temperature: 0.1,
            maxTokens: 1200,
            metadata: ["client": "XiaoyaExamCrop"]
        )

        let start = ContinuousClock.now
        let transport = XiaoyaAIOpenAIChatTransport(endpoint: platformEndpoint, requestTimeoutSeconds: 45)
        var filter = XiaoyaAIReasoningStreamFilter()
        var buffer = ""
        var promptTokens = 0
        var completionTokens = 0
        var totalTokens = 0
        var costYuan = 0.0

        for try await event in transport.streamChat(request) {
            if Task.isCancelled { throw CancellationError() }
            switch event {
            case .delta(let chunk):
                let visible = filter.push(chunk)
                if !visible.isEmpty { buffer += visible }
            case .usage(let u):
                promptTokens = u.promptTokens
                completionTokens = u.completionTokens
                totalTokens = u.totalTokens
                costYuan = u.estimatedCostYuan
            case .finished:
                break
            }
        }
        buffer += filter.flush()

        guard let parsed = parseGradingJSON(buffer) else {
            throw ExamVLMError.serverError("批改模型未返回有效的 JSON 判定结果，请重试。")
        }

        let elapsedMs = max(1, Int(start.duration(to: .now).components.seconds * 1000))
        return ExamVolcSingleMarkOutput(
            gradingStatus: parsed.gradingStatus,
            answerMarks: [],
            answerSummary: parsed.answerSummary,
            solution: parsed.solution,
            handwrittenText: parsed.handwrittenText,
            fallbackStem: cleanStem,
            fallbackOptions: [],
            durationMs: elapsedMs,
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            totalTokens: totalTokens,
            estimatedCostYuan: costYuan
        )
    }

    /// Cuts the page first, then grades each question via the backend vision model with bounded concurrency (max 2).
    public static func gradeExamPage(
        from page: ExamCropPage,
        ocrProfileId: String?,
        visionProfileId: String?
    ) async throws -> ExamVolcMarkProgress {
        let cut = try await cutExam(from: page, ocrProfileId: ocrProfileId, visionProfileId: visionProfileId)
        var doc = cut.document
        let regions = cut.regions
        let total = doc.questions.count
        var promptSum = 0
        var completionSum = 0
        var totalSum = 0
        var costSum = cut.estimatedCostYuan

        let indexedPairs: [(Int, ExamRegion, String)] = doc.questions.enumerated().compactMap { idx, q in
            guard let rIdx = ExamRegionMatcher.matchRegionIndex(for: q, in: regions, allQuestions: doc.questions) else {
                return nil
            }
            return (idx, regions[rIdx], q.stem)
        }

        let maxConcurrent = 2
        var results: [Int: ExamVolcSingleMarkOutput] = [:]
        var nextIndex = 0
        try await withThrowingTaskGroup(of: (Int, ExamVolcSingleMarkOutput?).self) { group in
            func enqueueOne() {
                guard nextIndex < indexedPairs.count else { return }
                let (qi, region, stem) = indexedPairs[nextIndex]
                nextIndex += 1
                group.addTask {
                    let out = try? await gradeSingleQuestion(
                        region: region,
                        from: page,
                        printedStem: stem,
                        visionProfileId: visionProfileId
                    )
                    return (qi, out)
                }
            }
            for _ in 0..<min(maxConcurrent, indexedPairs.count) {
                enqueueOne()
            }
            for try await (qi, output) in group {
                if let output {
                    results[qi] = output
                }
                enqueueOne()
            }
        }

        var finishedCount = 0
        for (qi, output) in results {
            finishedCount += 1
            doc.questions[qi].gradingStatus = output.gradingStatus
            doc.questions[qi].answerMarks = output.answerMarks
            if let ans = output.answerSummary, !ans.isEmpty {
                doc.questions[qi].answerSummary = ans
            }
            if let sol = output.solution, !sol.isEmpty {
                doc.questions[qi].solution = sol
            }
            if let hw = output.handwrittenText, !hw.isEmpty {
                doc.questions[qi].handwrittenText = hw
            }
            promptSum += output.promptTokens
            completionSum += output.completionTokens
            totalSum += output.totalTokens
            costSum += output.estimatedCostYuan
        }
        doc.promptTokens = promptSum > 0 ? promptSum : nil
        doc.completionTokens = completionSum > 0 ? completionSum : nil
        doc.totalTokens = totalSum > 0 ? totalSum : nil
        doc.estimatedCostYuan = costSum > 0 ? costSum : nil

        return ExamVolcMarkProgress(
            taskId: "platform_\(UUID().uuidString.prefix(8))",
            page: cut.page,
            regions: regions,
            document: doc,
            finishedCount: finishedCount,
            totalCount: total,
            isComplete: true
        )
    }

    private static func matchExtractedQuestion(
        for rawRegion: ExamCloudCutRegion,
        in candidates: [ExamExtractedQuestion],
        excluding used: inout Set<Int>
    ) -> ExamExtractedQuestion? {
        guard !candidates.isEmpty else { return nil }
        let target = rawRegion.bounds.cgRect
        var bestIdx: Int?
        var bestScore: CGFloat = 0.25
        for (idx, q) in candidates.enumerated() where !used.contains(idx) {
            if let box = q.questionBox?.cgRect {
                let inter = target.intersection(box)
                if !inter.isNull {
                    let interArea = inter.width * inter.height
                    let unionArea = target.width * target.height + box.width * box.height - interArea
                    let iou = unionArea > 0 ? interArea / unionArea : 0
                    if iou > bestScore {
                        bestScore = iou
                        bestIdx = idx
                    }
                }
            }
        }
        if let bestIdx {
            used.insert(bestIdx)
            return candidates[bestIdx]
        }
        if let numMatch = candidates.indices.first(where: { !used.contains($0) && candidates[$0].number == "\(rawRegion.number)" }) {
            used.insert(numMatch)
            return candidates[numMatch]
        }
        return nil
    }
}
