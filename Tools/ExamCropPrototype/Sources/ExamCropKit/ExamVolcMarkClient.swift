import CoreGraphics
import Foundation
import XiaoyaAI

// MARK: - Volcengine Homework Correction API Prototype Client (Direct-Connect via Env Vars)

public enum ExamVolcMarkError: LocalizedError, Equatable {
    case notConfigured
    case encodingFailed
    case serverError(String)
    case timeout

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "未配置识别服务凭据（API Key / Bot ID）。"
        case .encodingFailed:
            return "无法编码待识别的试卷图片。"
        case .serverError(let message):
            return message
        case .timeout:
            return "智能批改轮询超时，请稍后重试。"
        }
    }
}

public enum ExamVolcDefaultMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case cutFirst = "省钱切题 (¥0.1/页)"
    case fullMark = "整页批改 (按题计费)"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cutFirst: return "智能切题"
        case .fullMark: return "整页批改"
        }
    }
}

public enum ExamVolcCutType: String, Sendable {
    case homeworkMark = "homework_mark"
    case snapQA = "snap_qa"
}

public struct ExamVolcCutOutput: Sendable {
    public let page: ExamCropPage
    public let regions: [ExamRegion]
    public let document: ExamExtractedDocument
    public let estimatedCostYuan: Double
}

public struct ExamVolcSingleMarkOutput: Sendable {
    public let gradingStatus: ExamGradingStatus
    public let answerMarks: [ExamAnswerMark]
    public let answerSummary: String?
    public let solution: String?
    public let handwrittenText: String?
    public let fallbackStem: String
    public let fallbackOptions: [String]
    public let durationMs: Int
    public let promptTokens: Int
    public let completionTokens: Int
    public let totalTokens: Int
    public let estimatedCostYuan: Double

    public init(
        gradingStatus: ExamGradingStatus,
        answerMarks: [ExamAnswerMark],
        answerSummary: String?,
        solution: String?,
        handwrittenText: String? = nil,
        fallbackStem: String,
        fallbackOptions: [String],
        durationMs: Int,
        promptTokens: Int,
        completionTokens: Int,
        totalTokens: Int,
        estimatedCostYuan: Double
    ) {
        self.gradingStatus = gradingStatus
        self.answerMarks = answerMarks
        self.answerSummary = answerSummary
        self.solution = solution
        self.handwrittenText = handwrittenText
        self.fallbackStem = fallbackStem
        self.fallbackOptions = fallbackOptions
        self.durationMs = durationMs
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.estimatedCostYuan = estimatedCostYuan
    }
}

public struct ExamVolcMarkProgress: Sendable {
    public let taskId: String
    public let page: ExamCropPage
    public let regions: [ExamRegion]
    public let document: ExamExtractedDocument
    public let finishedCount: Int
    public let totalCount: Int
    public let isComplete: Bool
}

public struct ExamVolcMarkConfig: Equatable, Sendable {
    public var enabled: Bool
    public var apiKey: String
    public var botId: String
    public var baseURL: String
    public var enableCrossJudge: Bool
    public var defaultMode: ExamVolcDefaultMode

    public init(
        enabled: Bool = true,
        apiKey: String = "",
        botId: String = "",
        baseURL: String = "",
        enableCrossJudge: Bool = false,
        defaultMode: ExamVolcDefaultMode = .cutFirst
    ) {
        self.enabled = enabled
        self.apiKey = apiKey
        self.botId = botId
        self.baseURL = baseURL
        self.enableCrossJudge = enableCrossJudge
        self.defaultMode = defaultMode
    }

    public var isCutReady: Bool {
        enabled && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var isMarkReady: Bool {
        isCutReady && !botId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var isReady: Bool {
        isCutReady
    }
}

public enum ExamVolcMarkClient {
    static let defaultBaseURLString = "https://open.feedcoopapi.com/agent_api/agent/home_work/mark"
    static let defaultCutURLString = "https://open.feedcoopapi.com/agent_api/agent/edu_question/cut"
    static let serviceNameHeader = "ask_echo"

    public static let cutUnitCostYuan: Double = 0.10
    public static let promptCostPer1KYuan: Double = 0.015
    public static let completionCostPer1KYuan: Double = 0.043

    public static func estimatedMarkCostYuan(promptTokens: Int, completionTokens: Int) -> Double {
        Double(max(0, promptTokens)) * promptCostPer1KYuan / 1000.0
            + Double(max(0, completionTokens)) * completionCostPer1KYuan / 1000.0
    }

    private enum DefaultsKey {
        static let enabled = "xiaoya.examCrop.volcMark.enabled"
        static let apiKey = "xiaoya.examCrop.volcMark.apiKey"
        static let botId = "xiaoya.examCrop.volcMark.botId"
        static let baseURL = "xiaoya.examCrop.volcMark.baseURL"
        static let crossJudge = "xiaoya.examCrop.volcMark.crossJudge"
        static let defaultMode = "xiaoya.examCrop.volcMark.defaultMode"
    }

    public static var isCutConfigured: Bool {
        cutCredentials() != nil
    }

    public static var isMarkConfigured: Bool {
        credentials() != nil
    }

    public static var isConfigured: Bool {
        isCutConfigured || isMarkConfigured
    }

    public static var preferredDefaultMode: ExamVolcDefaultMode {
        let saved = loadSavedConfig()
        if saved.isCutReady {
            if saved.defaultMode == .fullMark && saved.isMarkReady {
                return .fullMark
            }
            return .cutFirst
        }
        return .cutFirst
    }

    public static var defaultCrossJudgeEnabled: Bool {
        let saved = loadSavedConfig()
        if saved.isCutReady {
            return saved.enableCrossJudge
        }
        let raw = XiaoyaAIHelperEnvironment.effectiveEnvironment()["XIAOYA_VOLC_MARK_CROSS_JUDGE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return raw == "1" || raw == "true" || raw == "yes"
    }

    public static func loadSavedConfig(defaults: UserDefaults = .standard) -> ExamVolcMarkConfig {
        let hasEnabled = defaults.object(forKey: DefaultsKey.enabled) != nil
        let enabled = hasEnabled ? defaults.bool(forKey: DefaultsKey.enabled) : true
        let apiKey = defaults.string(forKey: DefaultsKey.apiKey) ?? ""
        let botId = defaults.string(forKey: DefaultsKey.botId) ?? ""
        let baseURL = defaults.string(forKey: DefaultsKey.baseURL) ?? ""
        let crossJudge = defaults.bool(forKey: DefaultsKey.crossJudge)
        let mode = defaults.string(forKey: DefaultsKey.defaultMode).flatMap(ExamVolcDefaultMode.init(rawValue:)) ?? .cutFirst
        return ExamVolcMarkConfig(
            enabled: enabled,
            apiKey: apiKey,
            botId: botId,
            baseURL: baseURL,
            enableCrossJudge: crossJudge,
            defaultMode: mode
        )
    }

    public static func saveConfig(_ config: ExamVolcMarkConfig, defaults: UserDefaults = .standard) {
        defaults.set(config.enabled, forKey: DefaultsKey.enabled)
        defaults.set(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: DefaultsKey.apiKey)
        defaults.set(config.botId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: DefaultsKey.botId)
        defaults.set(config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: DefaultsKey.baseURL)
        defaults.set(config.enableCrossJudge, forKey: DefaultsKey.crossJudge)
        defaults.set(config.defaultMode.rawValue, forKey: DefaultsKey.defaultMode)
    }

    public static func clearSavedConfig(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: DefaultsKey.enabled)
        defaults.removeObject(forKey: DefaultsKey.apiKey)
        defaults.removeObject(forKey: DefaultsKey.botId)
        defaults.removeObject(forKey: DefaultsKey.baseURL)
        defaults.removeObject(forKey: DefaultsKey.crossJudge)
        defaults.removeObject(forKey: DefaultsKey.defaultMode)
    }

    struct CutCredentials: Sendable {
        let apiKey: String
        let cutURL: URL
    }

    struct Credentials: Sendable {
        let apiKey: String
        let botId: String
        let submitURL: URL
        let queryURL: URL
    }

    static func resolveCutURL(from customBase: String?) -> URL? {
        let trimmed = customBase?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return URL(string: defaultCutURLString)
        }
        let clean = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.hasSuffix("/home_work/mark") {
            let derived = String(clean.dropLast("/home_work/mark".count)) + "/edu_question/cut"
            return URL(string: derived)
        }
        if clean.hasSuffix("/cut") {
            return URL(string: clean)
        }
        return URL(string: "\(clean)/cut")
    }

    static func cutCredentials(
        env: [String: String] = XiaoyaAIHelperEnvironment.effectiveEnvironment(),
        defaults: UserDefaults? = .standard
    ) -> CutCredentials? {
        if let defaults {
            let saved = loadSavedConfig(defaults: defaults)
            let savedKey = saved.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !savedKey.isEmpty {
                guard saved.enabled, let cutURL = resolveCutURL(from: saved.baseURL) else { return nil }
                return CutCredentials(apiKey: savedKey, cutURL: cutURL)
            }
        }

        guard let rawKey = env["XIAOYA_VOLC_MARK_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty else {
            return nil
        }
        let explicitCut = env["XIAOYA_VOLC_CUT_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cutURL: URL?
        if let explicitCut, !explicitCut.isEmpty {
            cutURL = URL(string: explicitCut)
        } else {
            cutURL = resolveCutURL(from: env["XIAOYA_VOLC_MARK_BASE_URL"])
        }
        guard let cutURL else { return nil }
        return CutCredentials(apiKey: rawKey, cutURL: cutURL)
    }

    static func credentials(
        env: [String: String] = XiaoyaAIHelperEnvironment.effectiveEnvironment(),
        defaults: UserDefaults? = .standard
    ) -> Credentials? {
        if let defaults {
            let saved = loadSavedConfig(defaults: defaults)
            let savedKey = saved.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let savedBot = saved.botId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !savedKey.isEmpty && !savedBot.isEmpty {
                guard saved.enabled else { return nil }
                let rawBase = saved.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                let baseStr = (rawBase.isEmpty ? defaultBaseURLString : rawBase)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                guard let submitURL = URL(string: "\(baseStr)/submit"),
                      let queryURL = URL(string: "\(baseStr)/query") else {
                    return nil
                }
                return Credentials(apiKey: savedKey, botId: savedBot, submitURL: submitURL, queryURL: queryURL)
            }
        }

        guard let rawKey = env["XIAOYA_VOLC_MARK_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty,
              let rawBot = env["XIAOYA_VOLC_MARK_BOT_ID"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBot.isEmpty else {
            return nil
        }
        let rawBase = env["XIAOYA_VOLC_MARK_BASE_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseStr = (rawBase?.isEmpty == false ? rawBase! : defaultBaseURLString)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let submitURL = URL(string: "\(baseStr)/submit"),
              let queryURL = URL(string: "\(baseStr)/query") else {
            return nil
        }
        return Credentials(apiKey: rawKey, botId: rawBot, submitURL: submitURL, queryURL: queryURL)
    }

    /// Cost-optimal default tier (¥0.10 flat per page, synchronous):
    /// Calls Volcengine `EduQuestionCut` to return dewarped image + question boxes + clean printed OCR + figures.
    public static func cutExam(
        from page: ExamCropPage,
        cutType: ExamVolcCutType = .homeworkMark
    ) async throws -> ExamVolcCutOutput {
        guard let creds = cutCredentials() else {
            throw ExamVolcMarkError.notConfigured
        }
        let start = ContinuousClock.now
        guard let jpegData = encodeCompactJPEG(from: page.previewImage) else {
            throw ExamVolcMarkError.encodingFailed
        }
        let dataURL = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 45
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let reqBody = VolcCutRequest(
            imageBase64: dataURL,
            cutType: cutType.rawValue,
            enableImageDewarp: true,
            enableOrientationClassification: true
        )
        let result: VolcCutResult = try await postJSON(
            url: creds.cutURL,
            body: reqBody,
            apiKey: creds.apiKey,
            session: session
        )

        try Task.checkCancellation()

        // Decode inline dewarped base64 image so coordinates align 1:1 with zero extra network hop
        let workingPage: ExamCropPage
        if let rawDataURL = result.preprocessedImageBase64,
           let imgBytes = decodeDataURLImageBytes(rawDataURL),
           let loaded = try? await Task.detached(priority: .userInitiated, operation: {
               try ExamCropDetector.loadFast(data: imgBytes)
           }).value {
            workingPage = loaded.withSourceImageSha256(page.sourceImageSha256)
        } else {
            workingPage = page
        }

        let elapsedMs = elapsedMilliseconds(since: start)
        let converted = convertCutResultsToWorkbenchModels(
            cutResults: result.cutResults ?? [],
            imageSize: workingPage.imageSize,
            subjectType: result.subjectType,
            departmentType: result.departmentType,
            durationMs: elapsedMs
        )
        return ExamVolcCutOutput(
            page: workingPage,
            regions: converted.regions,
            document: converted.document,
            estimatedCostYuan: cutUnitCostYuan
        )
    }

    struct MarkTransport: Sendable {
        let submitURL: URL
        let queryURL: URL
        let authorization: String
        let botId: String?
        let serviceName: String?
        let profileId: String?
        let isPlatform: Bool
    }

    public static func platformMarkURLs(from endpoint: XiaoyaAIEndpointConfig) -> (submit: URL, query: URL)? {
        guard case let .platformManaged(chatURL, _, _) = endpoint,
              var comps = URLComponents(url: chatURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.query = nil
        comps.fragment = nil
        comps.path = "/api/v1/device/models/exam/mark/submit"
        guard let submitURL = comps.url, XiaoyaAIHelperEnvironment.isValidHTTPURL(submitURL) else {
            return nil
        }
        comps.path = "/api/v1/device/models/exam/mark/query"
        guard let queryURL = comps.url, XiaoyaAIHelperEnvironment.isValidHTTPURL(queryURL) else {
            return nil
        }
        return (submitURL, queryURL)
    }

    static func platformMarkTransport(
        profileId: String? = nil,
        endpoint: XiaoyaAIEndpointConfig? = nil
    ) -> MarkTransport? {
        guard let resolved = endpoint ?? XiaoyaAIHelperEnvironment.loadPlatformConfig(),
              case let .platformManaged(_, authorization, _) = resolved,
              let urls = platformMarkURLs(from: resolved) else {
            return nil
        }
        let cleanAuth = authorization.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanAuth.isEmpty else { return nil }
        let cleanProfile = profileId?.trimmingCharacters(in: .whitespacesAndNewlines)
        return MarkTransport(
            submitURL: urls.submit,
            queryURL: urls.query,
            authorization: cleanAuth,
            botId: nil,
            serviceName: nil,
            profileId: (cleanProfile?.isEmpty == false) ? cleanProfile : nil,
            isPlatform: true
        )
    }

    private static func directMarkTransport(from creds: Credentials) -> MarkTransport {
        MarkTransport(
            submitURL: creds.submitURL,
            queryURL: creds.queryURL,
            authorization: "Bearer \(creds.apiKey)",
            botId: creds.botId,
            serviceName: serviceNameHeader,
            profileId: nil,
            isPlatform: false
        )
    }

    /// Cost-optimal on-demand grading (~¥0.06 per question):
    /// Crops ONLY one selected question from the already-dewarped page and sends it to `HomeWorkMark`
    /// with dewarp/orientation disabled so returned answer marks map cleanly back to full-page coordinates.
    public static func markSingleQuestion(
        region: ExamRegion,
        from page: ExamCropPage
    ) async throws -> ExamVolcSingleMarkOutput {
        guard let creds = credentials() else {
            throw ExamVolcMarkError.serverError("单题批改需要同时配置 API Key 与 Bot ID。")
        }
        return try await markSingleQuestion(
            region: region,
            from: page,
            transport: directMarkTransport(from: creds)
        )
    }

    /// Routes single-question `HomeWorkMark` grading through the family backend proxy (`/api/v1/device/models/exam/mark/*`).
    public static func markSingleQuestionViaPlatform(
        region: ExamRegion,
        from page: ExamCropPage,
        profileId: String? = nil
    ) async throws -> ExamVolcSingleMarkOutput {
        guard let transport = platformMarkTransport(profileId: profileId) else {
            throw ExamVolcMarkError.serverError("尚未连接家庭后台，无法调用作业批改 Bot。")
        }
        return try await markSingleQuestion(region: region, from: page, transport: transport)
    }

    private static func markSingleQuestion(
        region: ExamRegion,
        from page: ExamCropPage,
        transport: MarkTransport
    ) async throws -> ExamVolcSingleMarkOutput {
        let start = ContinuousClock.now
        guard let cropped = page.crop(region),
              let jpegData = encodeCompactJPEG(from: cropped) else {
            throw ExamVolcMarkError.encodingFailed
        }
        let dataURL = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let croppedSize = CGSize(width: cropped.width, height: cropped.height)
        let fullPageSize = page.imageSize

        let config = transport.isPlatform
            ? XiaoyaPlatformHTTP.ephemeralConfiguration(for: transport.submitURL)
            : URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 50
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let submitBody = VolcSubmitRequest(
            botId: transport.botId,
            imageBase64: dataURL,
            enableImageDewarp: false,
            enableOrientationClassification: false,
            enableCrossJudge: false
        )
        let submitResult: VolcSubmitResult = try await postJSON(
            url: transport.submitURL,
            body: submitBody,
            authorization: transport.authorization,
            serviceName: transport.serviceName,
            profileId: transport.profileId,
            session: session
        )

        let maxPolls = 24
        for _ in 0..<maxPolls {
            try await Task.sleep(for: .milliseconds(2200))
            try Task.checkCancellation()

            let queryBody = VolcQueryRequest(taskId: submitResult.taskId, botId: transport.botId)
            let queryResult: VolcQueryResult = try await postJSON(
                url: transport.queryURL,
                body: queryBody,
                authorization: transport.authorization,
                serviceName: transport.serviceName,
                profileId: transport.profileId,
                session: session
            )
            let status = queryResult.status.lowercased()
            if status == "failed" {
                throw ExamVolcMarkError.serverError("单题批改任务失败，请重试。")
            }
            if status == "success" {
                let elapsedMs = elapsedMilliseconds(since: start)
                return buildSingleQuestionOutput(
                    from: queryResult,
                    region: region,
                    croppedSize: croppedSize,
                    fullPageSize: fullPageSize,
                    durationMs: elapsedMs
                )
            }
        }
        throw ExamVolcMarkError.timeout
    }

    /// Submits a sheet to Volcengine Homework Correction API, fetches the dewarped `preprocessed_image_url`,
    /// and polls `HomeWorkMarkQuery` (> 2s interval) with incremental progress callbacks until complete.
    public static func markExam(
        from page: ExamCropPage,
        enableCrossJudge: Bool = false,
        onProgress: (@Sendable @MainActor (ExamVolcMarkProgress) -> Void)? = nil
    ) async throws -> ExamVolcMarkProgress {
        guard let creds = credentials() else {
            throw ExamVolcMarkError.notConfigured
        }
        return try await markExam(
            from: page,
            enableCrossJudge: enableCrossJudge,
            transport: directMarkTransport(from: creds),
            onProgress: onProgress
        )
    }

    /// Routes full-page `HomeWorkMark` grading through the family backend proxy (`/api/v1/device/models/exam/mark/*`).
    public static func markExamViaPlatform(
        from page: ExamCropPage,
        profileId: String? = nil,
        enableCrossJudge: Bool = false,
        onProgress: (@Sendable @MainActor (ExamVolcMarkProgress) -> Void)? = nil
    ) async throws -> ExamVolcMarkProgress {
        guard let transport = platformMarkTransport(profileId: profileId) else {
            throw ExamVolcMarkError.serverError("尚未连接家庭后台，无法调用作业批改 Bot。")
        }
        return try await markExam(
            from: page,
            enableCrossJudge: enableCrossJudge,
            transport: transport,
            onProgress: onProgress
        )
    }

    private static func markExam(
        from page: ExamCropPage,
        enableCrossJudge: Bool,
        transport: MarkTransport,
        onProgress: (@Sendable @MainActor (ExamVolcMarkProgress) -> Void)?
    ) async throws -> ExamVolcMarkProgress {
        let start = ContinuousClock.now
        guard let jpegData = encodeCompactJPEG(from: page.previewImage) else {
            throw ExamVolcMarkError.encodingFailed
        }
        let dataURL = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"

        let config = transport.isPlatform
            ? XiaoyaPlatformHTTP.ephemeralConfiguration(for: transport.submitURL)
            : URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 50
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        // 1. Submit task
        let submitBody = VolcSubmitRequest(
            botId: transport.botId,
            imageBase64: dataURL,
            enableImageDewarp: true,
            enableOrientationClassification: true,
            enableCrossJudge: enableCrossJudge
        )
        let submitResult: VolcSubmitResult = try await postJSON(
            url: transport.submitURL,
            body: submitBody,
            authorization: transport.authorization,
            serviceName: transport.serviceName,
            profileId: transport.profileId,
            session: session
        )

        try Task.checkCancellation()

        // 2. Download dewarped/re-oriented preprocessed image so all polygon coordinates align 1:1
        let workingPage: ExamCropPage
        if let rawURL = submitResult.preprocessedImageURL,
           let imgURL = URL(string: rawURL),
           let downloaded = try? await downloadPreprocessedPage(from: imgURL, session: session) {
            workingPage = downloaded.withSourceImageSha256(page.sourceImageSha256)
        } else {
            workingPage = page
        }

        try Task.checkCancellation()

        // 3. Emit immediate initial boxes from submit response
        let initialElapsedMs = elapsedMilliseconds(since: start)
        let initialConverted = convertToWorkbenchModels(
            markResults: submitResult.markResults ?? [],
            imageSize: workingPage.imageSize,
            subjectType: nil,
            departmentType: nil,
            usage: nil,
            durationMs: initialElapsedMs,
            applyWrongOnlyDefault: false
        )
        let initialProgress = ExamVolcMarkProgress(
            taskId: submitResult.taskId,
            page: workingPage,
            regions: initialConverted.regions,
            document: initialConverted.document,
            finishedCount: initialConverted.finishedCount,
            totalCount: initialConverted.totalCount,
            isComplete: false
        )
        if let onProgress {
            await onProgress(initialProgress)
        }

        // 4. Poll HomeWorkMarkQuery every 2.5s (doc requires > 2s interval per task)
        let maxPolls = 36
        var lastProgress = initialProgress
        for _ in 0..<maxPolls {
            try await Task.sleep(for: .milliseconds(2500))
            try Task.checkCancellation()

            let queryBody = VolcQueryRequest(taskId: submitResult.taskId, botId: transport.botId)
            let queryResult: VolcQueryResult = try await postJSON(
                url: transport.queryURL,
                body: queryBody,
                authorization: transport.authorization,
                serviceName: transport.serviceName,
                profileId: transport.profileId,
                session: session
            )

            let status = queryResult.status.lowercased()
            if status == "failed" {
                throw ExamVolcMarkError.serverError("作业批改任务执行失败，请重试。")
            }

            let isSuccess = (status == "success")
            let elapsedMs = elapsedMilliseconds(since: start)
            let converted = convertToWorkbenchModels(
                markResults: queryResult.markResults ?? [],
                imageSize: workingPage.imageSize,
                subjectType: queryResult.subjectType,
                departmentType: queryResult.departmentType,
                usage: queryResult.usage,
                durationMs: elapsedMs,
                applyWrongOnlyDefault: isSuccess
            )
            let progress = ExamVolcMarkProgress(
                taskId: submitResult.taskId,
                page: workingPage,
                regions: converted.regions,
                document: converted.document,
                finishedCount: converted.finishedCount,
                totalCount: converted.totalCount,
                isComplete: isSuccess
            )
            lastProgress = progress
            if let onProgress {
                await onProgress(progress)
            }
            if isSuccess {
                return progress
            }
        }

        if lastProgress.finishedCount > 0 {
            return ExamVolcMarkProgress(
                taskId: lastProgress.taskId,
                page: lastProgress.page,
                regions: lastProgress.regions,
                document: lastProgress.document,
                finishedCount: lastProgress.finishedCount,
                totalCount: lastProgress.totalCount,
                isComplete: true
            )
        }
        throw ExamVolcMarkError.timeout
    }

    // MARK: - HTTP & Image Helpers

    private static func encodeCompactJPEG(from image: CGImage) -> Data? {
        if let first = ExamVLMExtractor.encodeUploadJPEG(from: image, maxEdge: 1600, quality: 0.80),
           first.count <= 750_000 {
            return first
        }
        if let medium = ExamVLMExtractor.encodeUploadJPEG(from: image, maxEdge: 1440, quality: 0.72),
           medium.count <= 1_400_000 {
            return medium
        }
        return ExamVLMExtractor.encodeUploadJPEG(from: image, maxEdge: 1200, quality: 0.65)
    }

    private static func downloadPreprocessedPage(from url: URL, session: URLSession) async throws -> ExamCropPage {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty else {
            throw ExamVolcMarkError.serverError("下载去畸变预处理图失败。")
        }
        return try await Task.detached(priority: .userInitiated) {
            try ExamCropDetector.loadFast(data: data)
        }.value
    }

    private static func postJSON<Req: Encodable, Res: Decodable>(
        url: URL,
        body: Req,
        apiKey: String,
        session: URLSession
    ) async throws -> Res {
        try await postJSON(
            url: url,
            body: body,
            authorization: "Bearer \(apiKey)",
            serviceName: serviceNameHeader,
            profileId: nil,
            session: session
        )
    }

    private struct PlatformErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String?
            let message: String?
        }
        let error: Detail?
    }

    private static func postJSON<Req: Encodable, Res: Decodable>(
        url: URL,
        body: Req,
        authorization: String,
        serviceName: String?,
        profileId: String?,
        session: URLSession
    ) async throws -> Res {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if let serviceName, !serviceName.isEmpty {
            request.setValue(serviceName, forHTTPHeaderField: "ServiceName")
        }
        if let profileId, !profileId.isEmpty {
            request.setValue(profileId, forHTTPHeaderField: "X-Xiaoya-Model-Profile")
        }
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ExamVolcMarkError.serverError("识别服务返回了无效响应。")
        }

        if let envelope = try? JSONDecoder().decode(VolcAPIEnvelope<Res>.self, from: data) {
            if let err = envelope.responseMetadata?.error {
                let code = err.code ?? "API_ERROR"
                let msg = err.message ?? "请求失败"
                throw ExamVolcMarkError.serverError("识别服务报错（\(code)）：\(msg)")
            }
            if let result = envelope.result, (200..<300).contains(http.statusCode) {
                return result
            }
        }

        if let platformErr = try? JSONDecoder().decode(PlatformErrorEnvelope.self, from: data),
           let msg = platformErr.error?.message, !msg.isEmpty {
            throw ExamVolcMarkError.serverError(msg)
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw ExamVolcMarkError.serverError("API Key 或 Bot ID 鉴权失败（HTTP \(http.statusCode)）。")
        }
        let preview = String(data: data.prefix(240), encoding: .utf8) ?? ""
        throw ExamVolcMarkError.serverError("识别服务请求失败（HTTP \(http.statusCode)）：\(preview)")
    }

    private static func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Int {
        let d = start.duration(to: .now).components
        return Int((Double(d.seconds) + Double(d.attoseconds) / 1e18) * 1000.0)
    }

    // MARK: - Wire Models (Volcengine EduQuestionCut & HomeWorkMark)

    struct VolcCutRequest: Encodable {
        let imageBase64: String
        let cutType: String
        let enableImageDewarp: Bool
        let enableOrientationClassification: Bool

        enum CodingKeys: String, CodingKey {
            case imageBase64 = "image_base64"
            case cutType = "cut_type"
            case enableImageDewarp = "enable_image_dewarp"
            case enableOrientationClassification = "enable_orientation_classification"
        }
    }

    struct VolcCutResult: Decodable {
        let preprocessedImageBase64: String?
        let subjectType: Int?
        let departmentType: Int?
        let cutResults: [VolcCutResultItem]?
        let orientation: Int?
        let dewarpStrength: Double?

        enum CodingKeys: String, CodingKey {
            case preprocessedImageBase64 = "preprocessed_image_base64"
            case subjectType = "subject_type"
            case departmentType = "department_type"
            case cutResults = "cut_results"
            case orientation
            case dewarpStrength = "dewarp_strength"
        }
    }

    struct VolcCutResultItem: Decodable, Equatable {
        let cutPoints: [VolcImagePoint]
        let questionType: Int?
        let ocrResult: VolcOcrResult?
        let figureDetectionResult: [VolcFigureDetectionResult]?

        enum CodingKeys: String, CodingKey {
            case cutPoints = "cut_points"
            case questionType = "question_type"
            case ocrResult = "ocr_result"
            case figureDetectionResult = "figure_detection_result"
        }
    }

    struct VolcSubmitRequest: Encodable {
        let botId: String?
        let imageBase64: String
        let enableImageDewarp: Bool
        let enableOrientationClassification: Bool
        let enableCrossJudge: Bool

        enum CodingKeys: String, CodingKey {
            case botId = "bot_id"
            case imageBase64 = "image_base64"
            case enableImageDewarp = "enable_image_dewarp"
            case enableOrientationClassification = "enable_orientation_classification"
            case enableCrossJudge = "enable_cross_judge"
        }
    }

    struct VolcQueryRequest: Encodable {
        let taskId: String
        let botId: String?

        enum CodingKeys: String, CodingKey {
            case taskId = "task_id"
            case botId = "bot_id"
        }
    }

    struct VolcAPIEnvelope<T: Decodable>: Decodable {
        let responseMetadata: VolcResponseMetadata?
        let result: T?

        enum CodingKeys: String, CodingKey {
            case responseMetadata = "ResponseMetadata"
            case result = "Result"
        }
    }

    struct VolcResponseMetadata: Decodable {
        let requestId: String?
        let error: VolcAPIError?

        enum CodingKeys: String, CodingKey {
            case requestId = "RequestId"
            case error = "Error"
        }
    }

    struct VolcAPIError: Decodable {
        let code: String?
        let message: String?

        enum CodingKeys: String, CodingKey {
            case code = "Code"
            case message = "Message"
        }
    }

    struct VolcSubmitResult: Decodable {
        let taskId: String
        let preprocessedImageURL: String?
        let markResults: [VolcMarkResult]?

        enum CodingKeys: String, CodingKey {
            case taskId = "task_id"
            case preprocessedImageURL = "preprocessed_image_url"
            case markResults = "mark_results"
        }
    }

    struct VolcQueryResult: Decodable {
        let taskId: String
        let preprocessedImageURL: String?
        let status: String
        let markResults: [VolcMarkResult]?
        let usage: VolcTokenUsage?
        let subjectType: Int?
        let departmentType: Int?
        let orientation: Int?
        let dewarpStrength: Double?

        enum CodingKeys: String, CodingKey {
            case taskId = "task_id"
            case preprocessedImageURL = "preprocessed_image_url"
            case status
            case markResults = "mark_results"
            case usage
            case subjectType = "subject_type"
            case departmentType = "department_type"
            case orientation
            case dewarpStrength = "dewarp_strength"
            case dewarpStreangth = "dewarp_streangth"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            taskId = try c.decode(String.self, forKey: .taskId)
            preprocessedImageURL = try c.decodeIfPresent(String.self, forKey: .preprocessedImageURL)
            status = try c.decode(String.self, forKey: .status)
            markResults = try c.decodeIfPresent([VolcMarkResult].self, forKey: .markResults)
            usage = try c.decodeIfPresent(VolcTokenUsage.self, forKey: .usage)
            subjectType = try c.decodeIfPresent(Int.self, forKey: .subjectType)
            departmentType = try c.decodeIfPresent(Int.self, forKey: .departmentType)
            orientation = try c.decodeIfPresent(Int.self, forKey: .orientation)
            dewarpStrength = try c.decodeIfPresent(Double.self, forKey: .dewarpStrength)
                ?? c.decodeIfPresent(Double.self, forKey: .dewarpStreangth)
        }
    }

    struct VolcImagePoint: Codable, Equatable {
        let x: Double
        let y: Double
    }

    struct VolcAnswerResult: Decodable, Equatable {
        let id: Int
        let answerPoints: [VolcImagePoint]
        let correct: Bool

        enum CodingKeys: String, CodingKey {
            case id
            case upperId = "Id"
            case answerPoints = "answer_points"
            case correct
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(Int.self, forKey: .id)
                ?? c.decodeIfPresent(Int.self, forKey: .upperId)
                ?? 0
            answerPoints = try c.decodeIfPresent([VolcImagePoint].self, forKey: .answerPoints) ?? []
            correct = try c.decodeIfPresent(Bool.self, forKey: .correct) ?? false
        }
    }

    struct VolcOcrLineResult: Codable, Equatable {
        let lineText: String
        let lineType: Int?
        let linePoints: [VolcImagePoint]?
        let score: Double?

        enum CodingKeys: String, CodingKey {
            case lineText = "line_text"
            case lineType = "line_type"
            case linePoints = "line_points"
            case score
        }
    }

    struct VolcOcrResult: Codable, Equatable {
        let pageText: String?
        let machineLines: [VolcOcrLineResult]?
        let handedLines: [VolcOcrLineResult]?

        enum CodingKeys: String, CodingKey {
            case pageText = "page_text"
            case machineLines = "machine_lines"
            case handedLines = "handed_lines"
        }
    }

    struct VolcFigureDetectionResult: Decodable, Equatable {
        let className: Int
        let figurePoints: [VolcImagePoint]
        let score: Double

        enum CodingKeys: String, CodingKey {
            case className = "class_name"
            case figurePoints = "figure_points"
            case score
        }
    }

    struct VolcTokenUsage: Decodable, Equatable {
        let promptTokens: Int
        let completionTokens: Int
        let totalTokens: Int

        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
            case completionTokens = "completion_tokens"
            case totalTokens = "total_tokens"
        }
    }

    struct VolcMarkResult: Decodable, Equatable {
        let markId: String
        let finish: Bool
        let markPoints: [VolcImagePoint]
        let answerResults: [VolcAnswerResult]?
        let solution: String?
        let crossQuestion: Bool?
        let crossMarkIds: [String]?
        let questionType: Int?
        let ocrResult: VolcOcrResult?
        let figureDetectionResult: [VolcFigureDetectionResult]?

        enum CodingKeys: String, CodingKey {
            case markId = "mark_id"
            case finish
            case markPoints = "mark_points"
            case answerResults = "answer_results"
            case solution
            case crossQuestion = "cross_question"
            case crossMarkIds = "cross_mark_id"
            case questionType = "question_type"
            case ocrResult = "ocr_result"
            case figureDetectionResult = "figure_detection_result"
        }
    }

    // MARK: - Coordinate Normalization, Cross-Column Grouping & Clean Text Parsing

    struct ConvertedResult {
        let regions: [ExamRegion]
        let document: ExamExtractedDocument
        let finishedCount: Int
        let totalCount: Int
    }

    static func normalizedBox(from points: [VolcImagePoint], imageSize: CGSize) -> ExamNormalizedBox? {
        guard !points.isEmpty, imageSize.width > 0, imageSize.height > 0 else { return nil }
        let w = Double(imageSize.width)
        let h = Double(imageSize.height)
        guard let minX = points.map(\.x).min(),
              let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(),
              let maxY = points.map(\.y).max() else {
            return nil
        }
        let x1 = max(0, min(1, minX / w))
        let y1 = max(0, min(1, minY / h))
        let x2 = max(0, min(1, maxX / w))
        let y2 = max(0, min(1, maxY / h))
        guard x2 > x1, y2 > y1 else { return nil }
        return ExamNormalizedBox(x1: x1, y1: y1, x2: x2, y2: y2)
    }

    static func decodeDataURLImageBytes(_ dataURL: String) -> Data? {
        let trimmed = dataURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let payload: String
        if let comma = trimmed.firstIndex(of: ",") {
            payload = String(trimmed[trimmed.index(after: comma)...])
        } else {
            payload = trimmed
        }
        return Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
    }

    static func convertCutResultsToWorkbenchModels(
        cutResults: [VolcCutResultItem],
        imageSize: CGSize,
        subjectType: Int?,
        departmentType: Int?,
        durationMs: Int
    ) -> ConvertedResult {
        struct IndexedCut {
            let originalIndex: Int
            let item: VolcCutResultItem
            let box: ExamNormalizedBox
            let firstPrintedY: CGFloat?
        }

        var indexed: [IndexedCut] = []
        for (idx, item) in cutResults.enumerated() {
            guard let box = normalizedBox(from: item.cutPoints, imageSize: imageSize) else { continue }
            let firstY = firstPrintedLineMinY(in: item.ocrResult)
            indexed.append(IndexedCut(originalIndex: idx, item: item, box: box, firstPrintedY: firstY))
        }

        // Natural paper reading order: if two-column layout, read left column top-to-bottom then right column
        indexed = sortInReadingOrder(indexed, box: \.box)

        var regions: [ExamRegion] = []
        var questions: [ExamExtractedQuestion] = []

        for (seqIdx, entry) in indexed.enumerated() {
            let item = entry.item
            let box = entry.box

            // Prevent downward handwriting bleed-over from swallowing the next question's printed header/LaTeX
            let clipMaxY = downstreamOverlapCutoffY(
                forBox: box,
                firstPrintedY: entry.firstPrintedY,
                among: indexed.map { ($0.box, $0.firstPrintedY) },
                imageHeight: imageSize.height
            )

            var figureBoxes: [ExamNormalizedBox] = []
            var figurePixelRects: [CGRect] = []
            for fig in item.figureDetectionResult ?? [] {
                guard fig.className != 11, fig.score >= 0.35,
                      let figBox = normalizedBox(from: fig.figurePoints, imageSize: imageSize) else { continue }
                if let cutoff = clipMaxY, let pxRect = pixelRect(from: fig.figurePoints), pxRect.midY >= cutoff {
                    continue
                }
                figureBoxes.append(figBox)
                if let pxRect = pixelRect(from: fig.figurePoints) {
                    figurePixelRects.append(pxRect)
                }
            }

            let parsed = parseCleanQuestionText(
                from: item.ocrResult,
                answerResults: [],
                figurePixelRects: figurePixelRects,
                clipMaxY: clipMaxY
            )
            let numberInt = parsed.numberInt ?? (seqIdx + 1)
            let numberStr = parsed.numberText ?? "\(numberInt)"

            let region = ExamRegion(
                number: numberInt,
                bounds: box.cgRect,
                continuationBounds: nil,
                needsReview: false,
                kind: .question
            )
            regions.append(region)

            let stem = parsed.stem.isEmpty ? "（看图作答）" : parsed.stem
            let qType = questionTypeName(item.questionType)
            let handwrittenSummary = summarizeHandwrittenLines(item.ocrResult?.handedLines)
            let rawOCRJSON = encodeOCRJSON(item.ocrResult)
            var question = ExamExtractedQuestion(
                id: "volc_cut_\(entry.originalIndex + 1)_\(UUID().uuidString.prefix(6))",
                section: "",
                sectionTitle: "",
                number: numberStr,
                type: qType,
                stem: stem,
                options: parsed.options,
                passageId: nil,
                questionBox: box,
                figureBoxes: figureBoxes,
                isIncluded: true,
                handwrittenText: handwrittenSummary,
                ocrRawJSON: rawOCRJSON
            )
            question.structured = ExamQuestionStructurer.structure(question: question)
            questions.append(question)
        }

        let doc = ExamExtractedDocument(
            modelName: "智能切题",
            modelId: "EduQuestionCut",
            durationMs: durationMs,
            passages: [],
            questions: questions,
            subjectName: subjectName(subjectType),
            departmentName: departmentName(departmentType),
            estimatedCostYuan: cutUnitCostYuan
        )
        return ConvertedResult(
            regions: regions,
            document: doc,
            finishedCount: questions.count,
            totalCount: questions.count
        )
    }

    static func buildSingleQuestionOutput(
        from queryResult: VolcQueryResult,
        region: ExamRegion,
        croppedSize: CGSize,
        fullPageSize: CGSize,
        durationMs: Int
    ) -> ExamVolcSingleMarkOutput {
        let items = queryResult.markResults ?? []
        let allAnswers = items.flatMap { $0.answerResults ?? [] }

        let answerMarks: [ExamAnswerMark] = allAnswers.enumerated().compactMap { idx, ans in
            guard let localBox = normalizedBox(from: ans.answerPoints, imageSize: croppedSize),
                  let mappedBox = ExamVLMExtractor.remapRegionBox(localBox, for: region, pageSize: fullPageSize) else {
                return nil
            }
            return ExamAnswerMark(id: "single_\(queryResult.taskId)_a\(ans.id)_\(idx)", box: mappedBox, isCorrect: ans.correct)
        }

        let gradingStatus: ExamGradingStatus
        if allAnswers.isEmpty {
            gradingStatus = .unanswered
        } else if allAnswers.contains(where: { !$0.correct }) {
            gradingStatus = .wrong
        } else {
            gradingStatus = .correct
        }

        let summaries: [String] = items.compactMap { parseStructuredSolution($0.solution).summary }
        let bodies: [String] = items.compactMap { parseStructuredSolution($0.solution).body }
        let mergedSummary = summaries.isEmpty ? nil : summaries.joined(separator: "；")
        let mergedBody = bodies.isEmpty ? nil : bodies.joined(separator: "\n\n")

        let primaryOCR = items.first(where: { $0.ocrResult != nil })?.ocrResult
        let parsed = parseCleanQuestionText(from: primaryOCR, answerResults: allAnswers, figurePixelRects: [])

        let pTok = queryResult.usage?.promptTokens ?? 0
        let cTok = queryResult.usage?.completionTokens ?? 0
        let tTok = queryResult.usage?.totalTokens ?? (pTok + cTok)
        let cost = estimatedMarkCostYuan(promptTokens: pTok, completionTokens: cTok)

        return ExamVolcSingleMarkOutput(
            gradingStatus: gradingStatus,
            answerMarks: answerMarks,
            answerSummary: mergedSummary,
            solution: mergedBody,
            fallbackStem: parsed.stem,
            fallbackOptions: parsed.options,
            durationMs: durationMs,
            promptTokens: pTok,
            completionTokens: cTok,
            totalTokens: tTok,
            estimatedCostYuan: cost
        )
    }

    static func convertToWorkbenchModels(
        markResults: [VolcMarkResult],
        imageSize: CGSize,
        subjectType: Int?,
        departmentType: Int?,
        usage: VolcTokenUsage?,
        durationMs: Int,
        applyWrongOnlyDefault: Bool
    ) -> ConvertedResult {
        // 1. Group cross-column linked mark results so each logical question becomes 1 ExamRegion + 1 ExamExtractedQuestion
        var groupIndexByKey: [String: Int] = [:]
        var groups: [[VolcMarkResult]] = []

        for item in markResults {
            let groupKey: String
            if item.crossQuestion == true, let linked = item.crossMarkIds, linked.count > 1 {
                groupKey = linked.sorted().joined(separator: "|")
            } else {
                groupKey = item.markId
            }
            if let existingIdx = groupIndexByKey[groupKey] {
                groups[existingIdx].append(item)
            } else {
                groupIndexByKey[groupKey] = groups.count
                groups.append([item])
            }
        }

        // 2. Sort parts within each group (left column before right column, then top to bottom)
        struct PreparedGroup {
            let boxedParts: [(item: VolcMarkResult, box: ExamNormalizedBox)]
            let primary: (item: VolcMarkResult, box: ExamNormalizedBox)
            let continuationBox: ExamNormalizedBox?
            let primaryMeta: VolcMarkResult
            let isFinished: Bool
            let firstPrintedY: CGFloat?
        }

        var preparedGroups: [PreparedGroup] = []
        for rawParts in groups {
            let boxedParts: [(item: VolcMarkResult, box: ExamNormalizedBox)] = rawParts.compactMap { part in
                guard let box = normalizedBox(from: part.markPoints, imageSize: imageSize) else { return nil }
                return (part, box)
            }.sorted { lhs, rhs in
                let dx = lhs.box.x1 - rhs.box.x1
                if abs(dx) > 0.25 { return dx < 0 }
                return lhs.box.y1 < rhs.box.y1
            }

            guard let primary = boxedParts.first else { continue }
            let continuationBox = boxedParts.dropFirst().first?.box
            let primaryMeta = boxedParts.first(where: { $0.item.finish && $0.item.ocrResult != nil })?.item
                ?? boxedParts.first(where: { $0.item.finish })?.item
                ?? primary.item
            let isFinished = boxedParts.allSatisfy(\.item.finish)
            let firstY = firstPrintedLineMinY(in: primaryMeta.ocrResult)
            preparedGroups.append(PreparedGroup(
                boxedParts: boxedParts,
                primary: primary,
                continuationBox: continuationBox,
                primaryMeta: primaryMeta,
                isFinished: isFinished,
                firstPrintedY: firstY
            ))
        }

        preparedGroups = sortInReadingOrder(preparedGroups, box: { $0.primary.box })
        let allGroupAnchors = preparedGroups.map { ($0.primary.box, $0.firstPrintedY) }

        var regions: [ExamRegion] = []
        var questions: [ExamExtractedQuestion] = []
        var finishedCount = 0

        for (groupIdx, group) in preparedGroups.enumerated() {
            let boxedParts = group.boxedParts
            let primary = group.primary
            let continuationBox = group.continuationBox
            let primaryMeta = group.primaryMeta
            let isFinished = group.isFinished
            if isFinished { finishedCount += 1 }

            let clipMaxY: CGFloat? = (continuationBox == nil) ? downstreamOverlapCutoffY(
                forBox: primary.box,
                firstPrintedY: group.firstPrintedY,
                among: allGroupAnchors,
                imageHeight: imageSize.height
            ) : nil

            // Collect normalized answer marks (deduplicated by id + position)
            let rawAnswers = primaryMeta.answerResults ?? []
            let answerMarks: [ExamAnswerMark] = rawAnswers.enumerated().compactMap { idx, ans in
                guard let box = normalizedBox(from: ans.answerPoints, imageSize: imageSize) else { return nil }
                return ExamAnswerMark(id: "\(primary.item.markId)_a\(ans.id)_\(idx)", box: box, isCorrect: ans.correct)
            }

            let gradingStatus: ExamGradingStatus
            if !isFinished {
                gradingStatus = .pending
            } else if rawAnswers.isEmpty {
                gradingStatus = .unanswered
            } else if rawAnswers.contains(where: { !$0.correct }) {
                gradingStatus = .wrong
            } else {
                gradingStatus = .correct
            }

            // Collect figures across all parts of this question (filter background class 11 and low confidence)
            var figureBoxes: [ExamNormalizedBox] = []
            var figurePixelRects: [CGRect] = []
            for part in boxedParts {
                for fig in part.item.figureDetectionResult ?? [] {
                    guard fig.className != 11, fig.score >= 0.35,
                          let box = normalizedBox(from: fig.figurePoints, imageSize: imageSize) else { continue }
                    if let cutoff = clipMaxY, let pxRect = pixelRect(from: fig.figurePoints), pxRect.midY >= cutoff {
                        continue
                    }
                    figureBoxes.append(box)
                    if let pxRect = pixelRect(from: fig.figurePoints) {
                        figurePixelRects.append(pxRect)
                    }
                }
            }

            let parsed = parseCleanQuestionText(
                from: primaryMeta.ocrResult,
                answerResults: rawAnswers,
                figurePixelRects: figurePixelRects,
                clipMaxY: clipMaxY
            )
            let numberInt = parsed.numberInt ?? (groupIdx + 1)
            let numberStr = parsed.numberText ?? "\(numberInt)"

            let region = ExamRegion(
                number: numberInt,
                bounds: primary.box.cgRect,
                continuationBounds: continuationBox?.cgRect,
                needsReview: continuationBox != nil,
                kind: .question
            )
            regions.append(region)

            let stem = parsed.stem.isEmpty ? (isFinished ? "（看图作答）" : "正在识别与批改…") : parsed.stem
            let qType = questionTypeName(primaryMeta.questionType)
            let structuredSolution = parseStructuredSolution(primaryMeta.solution)
            let handwrittenSummary = summarizeHandwrittenLines(primaryMeta.ocrResult?.handedLines)
            let rawOCRJSON = encodeOCRJSON(primaryMeta.ocrResult)

            var question = ExamExtractedQuestion(
                id: "volc_\(primary.item.markId)",
                section: "",
                sectionTitle: "",
                number: numberStr,
                type: qType,
                stem: stem,
                options: parsed.options,
                passageId: nil,
                questionBox: primary.box,
                figureBoxes: figureBoxes,
                isIncluded: true,
                gradingStatus: gradingStatus,
                answerMarks: answerMarks,
                answerSummary: structuredSolution.summary,
                solution: structuredSolution.body,
                handwrittenText: handwrittenSummary,
                ocrRawJSON: rawOCRJSON
            )
            question.structured = ExamQuestionStructurer.structure(question: question)
            questions.append(question)
        }

        // Smart default selection once grading completes: if any question is wrong, pre-select only wrong ones
        if applyWrongOnlyDefault && questions.contains(where: { $0.gradingStatus == .wrong }) {
            for idx in questions.indices {
                questions[idx].isIncluded = (questions[idx].gradingStatus == .wrong)
            }
        }

        let costYuan: Double? = usage.map {
            estimatedMarkCostYuan(promptTokens: $0.promptTokens, completionTokens: $0.completionTokens)
        }
        let doc = ExamExtractedDocument(
            modelName: "智能批改",
            modelId: "HomeWorkMark",
            durationMs: durationMs,
            passages: [],
            questions: questions,
            subjectName: subjectName(subjectType),
            departmentName: departmentName(departmentType),
            promptTokens: usage?.promptTokens,
            completionTokens: usage?.completionTokens,
            totalTokens: usage?.totalTokens,
            estimatedCostYuan: costYuan
        )

        return ConvertedResult(
            regions: regions,
            document: doc,
            finishedCount: finishedCount,
            totalCount: groups.count
        )
    }

    struct ParsedCleanQuestion: Equatable {
        let numberInt: Int?
        let numberText: String?
        let stem: String
        let options: [String]
    }

    struct ParsedSolution: Equatable {
        let summary: String?
        let body: String?
    }

    static func pixelRect(from points: [VolcImagePoint]) -> CGRect? {
        guard !points.isEmpty,
              let minX = points.map(\.x).min(),
              let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(),
              let maxY = points.map(\.y).max(),
              maxX > minX, maxY > minY else {
            return nil
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func firstPrintedLineMinY(in ocr: VolcOcrResult?) -> CGFloat? {
        guard let lines = ocr?.machineLines, !lines.isEmpty else { return nil }
        return lines.compactMap { line -> CGFloat? in
            let cleaned = line.lineText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !isStrayNoiseLine(cleaned),
                  let pts = line.linePoints, let rect = pixelRect(from: pts) else { return nil }
            return rect.minY
        }.min()
    }

    /// Computes a pixel Y cutoff when a question's cut box extends downward into the next same-column question
    /// (commonly caused by tall vertical-division or scratchpad handwriting spilling across question boundaries).
    private static func downstreamOverlapCutoffY(
        forBox box: ExamNormalizedBox,
        firstPrintedY: CGFloat?,
        among allAnchors: [(box: ExamNormalizedBox, firstPrintedY: CGFloat?)],
        imageHeight: CGFloat
    ) -> CGFloat? {
        guard imageHeight > 0 else { return nil }
        let myTopY = firstPrintedY ?? (CGFloat(box.y1) * imageHeight)
        let myBottomY = CGFloat(box.y2) * imageHeight
        let myWidth = max(0.001, box.x2 - box.x1)

        var bestCutoff: CGFloat?
        for other in allAnchors {
            let overlapX = min(box.x2, other.box.x2) - max(box.x1, other.box.x1)
            let minWidth = min(myWidth, max(0.001, other.box.x2 - other.box.x1))
            guard overlapX / minWidth >= 0.35 else { continue }

            let otherTopY = other.firstPrintedY ?? (CGFloat(other.box.y1) * imageHeight)
            // Must clearly be a downstream question starting below this question's own header,
            // AND genuinely overlapping this question's downward extent (>24px, not slight paper tilt grazing).
            guard otherTopY > myTopY + 12.0,
                  (myBottomY - otherTopY) > 24.0 else { continue }

            let candidate = otherTopY - 4.0
            if let current = bestCutoff {
                bestCutoff = min(current, candidate)
            } else {
                bestCutoff = candidate
            }
        }
        return bestCutoff
    }

    /// Sorts questions in natural paper reading order: if the page is clearly two-column,
    /// reads the left column top-to-bottom first, followed by the right column top-to-bottom.
    private static func sortInReadingOrder<T>(_ items: [T], box: (T) -> ExamNormalizedBox) -> [T] {
        guard items.count >= 2 else { return items }
        let leftCount = items.filter { box($0).x2 <= 0.56 }.count
        let rightCount = items.filter { box($0).x1 >= 0.44 }.count
        let isTwoColumn = leftCount >= 2 && rightCount >= 2 && Double(leftCount + rightCount) >= Double(items.count) * 0.70

        if isTwoColumn {
            return items.sorted { lhs, rhs in
                let lb = box(lhs)
                let rb = box(rhs)
                let lCol = ((lb.x1 + lb.x2) * 0.5) < 0.50 ? 0 : 1
                let rCol = ((rb.x1 + rb.x2) * 0.5) < 0.50 ? 0 : 1
                if lCol != rCol { return lCol < rCol }
                if abs(lb.y1 - rb.y1) > 0.015 { return lb.y1 < rb.y1 }
                return lb.x1 < rb.x1
            }
        }
        return items
    }

    private static func isInsideAnyFigure(_ rect: CGRect, figures: [CGRect]) -> Bool {
        guard !figures.isEmpty else { return false }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        for fig in figures {
            let padX = max(4.0, fig.width * 0.02)
            let padY = max(6.0, fig.height * 0.08)
            let expanded = fig.insetBy(dx: -padX, dy: -padY)
            if expanded.contains(center) {
                return true
            }
        }
        return false
    }

    private static func isStrayNoiseLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let noiseTokens: Set<String> = ["。", ".", "·", "•", "→", "←", "↑", "↓", "─", "—", "-", "_", "|", "、", ",", "，", "一"]
        return noiseTokens.contains(trimmed)
    }

    private enum RowTokenKind {
        case text(String)
        case blank
    }

    private struct PositionedToken {
        let rect: CGRect
        let kind: RowTokenKind
    }

    /// Reconstructs clean horizontal visual rows from `machine_lines`, filtering out labels inside figures
    /// (such as number-line ticks 0..9) and restoring `____` blanks where handwritten answers were erased.
    private static func reconstructSpatialLines(
        machineLines: [VolcOcrLineResult],
        handedLines: [VolcOcrLineResult],
        answerResults: [VolcAnswerResult],
        figurePixelRects: [CGRect],
        clipMaxY: CGFloat? = nil
    ) -> [String] {
        var positionedPrinted: [PositionedToken] = []
        var unpositionedPrinted: [String] = []

        for line in machineLines {
            let cleaned = prettifyMathText(line.lineText)
            guard !cleaned.isEmpty else { continue }
            if let pts = line.linePoints, let rect = pixelRect(from: pts) {
                if let clipMaxY, rect.midY >= clipMaxY {
                    continue
                }
                if isInsideAnyFigure(rect, figures: figurePixelRects) {
                    continue
                }
                positionedPrinted.append(PositionedToken(rect: rect, kind: .text(cleaned)))
            } else {
                unpositionedPrinted.append(cleaned)
            }
        }

        // If OCR lines lack bounding boxes (e.g., synthetic data), fall back to line order
        guard !positionedPrinted.isEmpty else {
            return unpositionedPrinted.filter { !isStrayNoiseLine($0) }
        }

        // Collect handwritten answer slots outside figure boxes so fill-in equations keep `____` blanks
        var blankTokens: [PositionedToken] = []
        for ans in answerResults {
            guard let rect = pixelRect(from: ans.answerPoints),
                  !isInsideAnyFigure(rect, figures: figurePixelRects) else { continue }
            if let clipMaxY, rect.midY >= clipMaxY { continue }
            blankTokens.append(PositionedToken(rect: rect, kind: .blank))
        }
        if blankTokens.isEmpty {
            for handed in handedLines {
                guard let pts = handed.linePoints, let rect = pixelRect(from: pts),
                      !isInsideAnyFigure(rect, figures: figurePixelRects) else { continue }
                if let clipMaxY, rect.midY >= clipMaxY { continue }
                blankTokens.append(PositionedToken(rect: rect, kind: .blank))
            }
        }

        // Group printed tokens into visual rows by vertical overlap
        let sortedPrinted = positionedPrinted.sorted { lhs, rhs in
            if abs(lhs.rect.midY - rhs.rect.midY) > max(lhs.rect.height, rhs.rect.height) * 0.55 {
                return lhs.rect.midY < rhs.rect.midY
            }
            return lhs.rect.minX < rhs.rect.minX
        }

        struct VisualRow {
            var tokens: [PositionedToken]
            var minY: CGFloat
            var maxY: CGFloat
            var avgHeight: CGFloat {
                let sum = tokens.reduce(CGFloat(0)) { $0 + $1.rect.height }
                return max(8, sum / CGFloat(max(1, tokens.count)))
            }
            var midY: CGFloat { (minY + maxY) * 0.5 }
        }

        var rows: [VisualRow] = []
        for tok in sortedPrinted {
            if let idx = rows.firstIndex(where: { row in
                let tol = max(row.avgHeight, tok.rect.height) * 0.65
                return abs(tok.rect.midY - row.midY) <= tol
            }) {
                rows[idx].tokens.append(tok)
                rows[idx].minY = min(rows[idx].minY, tok.rect.minY)
                rows[idx].maxY = max(rows[idx].maxY, tok.rect.maxY)
            } else {
                rows.append(VisualRow(tokens: [tok], minY: tok.rect.minY, maxY: tok.rect.maxY))
            }
        }

        // Attach each single-line handwritten blank to the closest matching visual row.
        // Reject tall multi-line scratchpad blocks (e.g., vertical division work) so they never pollute nearby text rows.
        for blank in blankTokens {
            var bestRowIdx: Int?
            var bestDist = CGFloat.greatestFiniteMagnitude
            for (idx, row) in rows.enumerated() {
                let rowH = row.avgHeight
                guard blank.rect.height <= rowH * 2.6 else { continue }
                let tol = rowH * 1.15
                let dist = abs(blank.rect.midY - row.midY)
                if dist <= tol && dist < bestDist {
                    bestDist = dist
                    bestRowIdx = idx
                }
            }
            if let rowIdx = bestRowIdx {
                // Skip blanks that overlap an existing blank on the same row
                let overlapsBlank = rows[rowIdx].tokens.contains { existing in
                    if case .blank = existing.kind {
                        return existing.rect.intersects(blank.rect.insetBy(dx: -4, dy: -4))
                    }
                    return false
                }
                if !overlapsBlank {
                    rows[rowIdx].tokens.append(blank)
                }
            }
        }

        rows.sort { $0.minY < $1.minY }

        var outputLines: [String] = []
        for row in rows {
            let ordered = row.tokens.sorted { $0.rect.minX < $1.rect.minX }
            let rowH = row.avgHeight
            var lineText = ""
            var prevRect: CGRect?
            var prevWasBlank = false

            for (tokIdx, tok) in ordered.enumerated() {
                switch tok.kind {
                case .text(let piece):
                    if let prev = prevRect {
                        let gap = tok.rect.minX - prev.maxX
                        if prevWasBlank {
                            if !startsWithTightSuffix(piece) {
                                lineText += (gap > rowH * 1.6) ? "    " : "  "
                            }
                        } else if gap > rowH * 2.2 {
                            lineText += "    "
                        } else if gap > rowH * 0.35 && !lineText.hasSuffix(" ") {
                            lineText += " "
                        }
                    }
                    lineText += piece
                    prevRect = tok.rect
                    prevWasBlank = false

                case .blank:
                    // Only emit ____ when context genuinely indicates a fill-in slot (not stray marks/scores after prose)
                    let nextPiece: String? = ordered[(tokIdx + 1)...].compactMap { item -> String? in
                        if case .text(let t) = item.kind { return t }
                        return nil
                    }.first
                    let trimmedBefore = lineText.trimmingCharacters(in: .whitespaces)
                    let alreadyHasBlank = trimmedBefore.hasSuffix("____")
                        || trimmedBefore.hasSuffix("()")
                        || trimmedBefore.hasSuffix("（）")
                        || trimmedBefore.hasSuffix("( )")
                        || trimmedBefore.hasSuffix("（ ）")
                    guard !prevWasBlank && !alreadyHasBlank else { continue }
                    guard shouldEmitBlank(after: trimmedBefore, nextPiece: nextPiece) else { continue }
                    if let prev = prevRect {
                        let gap = tok.rect.minX - prev.maxX
                        if gap > rowH * 2.2 {
                            lineText += "    "
                        }
                    }
                    lineText += "____"
                    prevRect = tok.rect
                    prevWasBlank = true
                }
            }

            var trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)
            // Auto-close dangling unclosed blank parens at line end, e.g., "可以怎么走?(____" -> "可以怎么走?(____)"
            if trimmed.hasSuffix("(____") {
                trimmed += ")"
            } else if trimmed.hasSuffix("（____") {
                trimmed += "）"
            }
            if !trimmed.isEmpty && !isStrayNoiseLine(trimmed) {
                outputLines.append(trimmed)
            }
        }

        outputLines.append(contentsOf: unpositionedPrinted.filter { !isStrayNoiseLine($0) })
        return outputLines
    }

    private static func startsWithTightSuffix(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        let tightChars: Set<Character> = [
            "=", "＝", "+", "-", "－", "×", "÷", ">", "<",
            ")", "）", "]", "】", "。", "，", ",", "、", ";", "；", ":", "：", "?", "？", "!", "！",
            "%", "°", "个", "元", "角", "分", "米", "厘", "毫", "千", "克", "吨", "时", "秒",
            "棵", "箱", "只", "本", "条", "人", "岁", "天", "年", "月", "次", "倍", "页", "段"
        ]
        return tightChars.contains(first)
    }

    private static func shouldEmitBlank(after textBefore: String, nextPiece: String?) -> Bool {
        if let nextPiece {
            if textBefore.isEmpty {
                // At the very start of a row, only allow a leading ____ when directly closing a bracket (e.g. "____）箱装了")
                guard let first = nextPiece.first else { return false }
                return first == ")" || first == "）"
            }
            // Between two printed tokens on the same row: allow unless preceding text ends with terminal punctuation
            guard let last = textBefore.last else { return false }
            let terminalNoise: Set<Character> = ["。", "!", "！", "?", "？"]
            return !terminalNoise.contains(last)
        }
        // At the end of a row: only emit ____ if the line genuinely ends with a blank-inducing cue
        guard let last = textBefore.last else { return false }
        let slotTriggers: Set<Character> = [
            "=", "＝", "(", "（", "[", "【", ":", "：", "+", "-", "－", "×", "÷", ">", "<",
            "○", "□", "△", "☆", "★", "填", "为", "是", "共", "有", "约", "得", "差", "和", "积", "商", "剩", "多", "少"
        ]
        return slotTriggers.contains(last)
    }

    /// Builds a handwriting-free question stem + structured choice options from Volcengine `machine_lines`.
    static func parseCleanQuestionText(
        from ocr: VolcOcrResult?,
        answerResults: [VolcAnswerResult] = [],
        figurePixelRects: [CGRect] = [],
        clipMaxY: CGFloat? = nil
    ) -> ParsedCleanQuestion {
        guard let ocr else {
            return ParsedCleanQuestion(numberInt: nil, numberText: nil, stem: "", options: [])
        }
        let workingLines: [String]
        if let machine = ocr.machineLines, !machine.isEmpty {
            workingLines = reconstructSpatialLines(
                machineLines: machine,
                handedLines: ocr.handedLines ?? [],
                answerResults: answerResults,
                figurePixelRects: figurePixelRects,
                clipMaxY: clipMaxY
            )
        } else if let pageText = ocr.pageText, !pageText.isEmpty {
            workingLines = pageText.components(separatedBy: .newlines)
                .map { prettifyMathText($0) }
                .filter { !$0.isEmpty && !isStrayNoiseLine($0) }
        } else {
            workingLines = []
        }

        guard !workingLines.isEmpty else {
            return ParsedCleanQuestion(numberInt: nil, numberText: nil, stem: "", options: [])
        }

        var lines = workingLines
        let (numInt, numText, strippedFirst) = stripLeadingQuestionNumber(from: lines[0])
        lines[0] = strippedFirst
        lines = lines.filter { !$0.isEmpty }

        var stemLines: [String] = []
        var options: [String] = []
        let subQuestionStartRegex = try? NSRegularExpression(pattern: #"^(?:\d{1,2}\s*[\.．、]|[（(]\d{1,2}[）)])"#)
        let subQuestionCount = lines.filter { line in
            guard let regex = subQuestionStartRegex else { return false }
            let nsRange = NSRange(line.startIndex..., in: line)
            return regex.firstMatch(in: line, range: nsRange) != nil
        }.count

        // Composite reading/multi-subquestion blocks (e.g., Chinese reading passages with 1./2./3. sub-questions)
        // must preserve all sub-questions and their inline A/B/C/D options in exact sequential order inside `stem`,
        // instead of ripping out choices and swallowing subsequent sub-questions into the last option.
        if subQuestionCount >= 2 {
            let stem = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return ParsedCleanQuestion(numberInt: numInt, numberText: numText, stem: stem, options: [])
        }

        let optionStartRegex = try? NSRegularExpression(pattern: #"^[（(]?([A-H])[）).．、:\s]"#)
        let inlineOptionsRegex = try? NSRegularExpression(pattern: #"(?:^|\s)([A-H][\.．、\)）])"#)

        for line in lines {
            // Check if a single line contains multiple options like "A. 1  B. 2  C. 3  D. 4"
            if let inlineRegex = inlineOptionsRegex {
                let nsRange = NSRange(line.startIndex..., in: line)
                let matches = inlineRegex.matches(in: line, range: nsRange)
                if matches.count >= 2 {
                    var starts: [String.Index] = []
                    for m in matches {
                        if let r = Range(m.range(at: 1), in: line) {
                            starts.append(r.lowerBound)
                        }
                    }
                    if let firstStart = starts.first {
                        let before = line[..<firstStart].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !before.isEmpty { stemLines.append(before) }
                        for i in 0..<starts.count {
                            let end = (i + 1 < starts.count) ? starts[i + 1] : line.endIndex
                            let part = line[starts[i]..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                            if !part.isEmpty { options.append(part) }
                        }
                        continue
                    }
                }
            }

            if let optRegex = optionStartRegex {
                let nsRange = NSRange(line.startIndex..., in: line)
                if optRegex.firstMatch(in: line, range: nsRange) != nil {
                    options.append(line)
                    continue
                }
            }

            if !options.isEmpty {
                // Never swallow a new numbered sub-question into the last choice option
                if let subRegex = subQuestionStartRegex,
                   subRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    stemLines.append(line)
                } else {
                    options[options.count - 1] += " " + line
                }
            } else {
                stemLines.append(line)
            }
        }

        let stem = stemLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedCleanQuestion(numberInt: numInt, numberText: numText, stem: stem, options: options)
    }

    /// Splits Volcengine's Markdown solution (`## 解析 ... ## 总结 ...`) into a concise answer summary and clean steps.
    static func parseStructuredSolution(_ raw: String?) -> ParsedSolution {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ParsedSolution(summary: nil, body: nil)
        }
        let cleaned = prettifyMathText(raw)
        let lines = cleaned.components(separatedBy: .newlines)

        var analysisLines: [String] = []
        var summaryLines: [String] = []
        enum Section { case analysis, summary }
        var current: Section = .analysis
        var inCodeFence = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if !inCodeFence && trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " })
                if heading.contains("总结") || heading.contains("答案") || heading.contains("结论") {
                    current = .summary
                } else {
                    current = .analysis
                }
                continue
            }
            if trimmed.isEmpty { continue }
            let rendered = inCodeFence ? rawLine.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) : trimmed
            switch current {
            case .analysis:
                analysisLines.append(rendered)
            case .summary:
                summaryLines.append(rendered)
            }
        }

        let summaryRaw = summaryLines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = summaryRaw.isEmpty ? nil : summaryRaw
        let bodyRaw = analysisLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let body = bodyRaw.isEmpty ? summary : bodyRaw
        return ParsedSolution(summary: summary, body: body)
    }

    private static func stripLeadingQuestionNumber(from line: String) -> (Int?, String?, String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"^(\d{1,3})\s*[\.．、\)）:：]\s*"#) else {
            return (nil, nil, trimmed)
        }
        let nsRange = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = regex.firstMatch(in: trimmed, range: nsRange),
              let numRange = Range(match.range(at: 1), in: trimmed),
              let fullRange = Range(match.range, in: trimmed) else {
            return (nil, nil, trimmed)
        }
        let numStr = String(trimmed[numRange])
        let rest = String(trimmed[fullRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        // Guard against decimals like "1.5" (no whitespace between dot and following digit)
        let sepIdx = numRange.upperBound
        let afterSepIdx = trimmed.index(after: sepIdx)
        if trimmed[sepIdx] == ".", afterSepIdx < trimmed.endIndex, trimmed[afterSepIdx].isNumber {
            return (nil, nil, trimmed)
        }
        return (Int(numStr), numStr, rest)
    }

    /// Lightly converts common inline & display LaTeX markup from Volcengine OCR/solutions into readable Unicode text.
    static func prettifyMathText(_ raw: String) -> String {
        var s = raw
        // Strip display math \[ ... \] (including multiline) and inline \( ... \), $ ... $
        s = s.replacingOccurrences(of: #"\s*\\\[\s*"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s*\\\]\s*"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\\((.*?)\\\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\$([^\$]+)\$"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\*\*([^\*]+)\*\*"#, with: "$1", options: .regularExpression)

        // Strip phantom spacers FIRST so nested wrappers like \underline{4\phantom{6}} unwrap cleanly
        s = s.replacingOccurrences(of: #"\\phantom\s*\{[^{}]*\}"#, with: "", options: .regularExpression)

        // Strip array/table LaTeX wrappers (e.g., long division arrays) cleanly so raw markup never leaks
        s = s.replacingOccurrences(of: #"\\begin\s*\{(?:array|aligned|align\*?|cases|matrix|pmatrix|bmatrix)\}(?:\s*\{[^{}]*\})?"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\end\s*\{(?:array|aligned|align\*?|cases|matrix|pmatrix|bmatrix)\}"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\hline\b"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\enclose\s*\{[^{}]*\}\s*\{([^{}]+)\}"#, with: ")$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\(?:left|right)\s*"#, with: "", options: .regularExpression)

        // Unwrap style wrappers: \boldsymbol{C}, \mathbf{A}, \text{cm}, \mathrm{m}, \underline{14}, \boxed{5}
        let wrappers = [
            #"\\boldsymbol\s*\{([^{}]+)\}"#,
            #"\\mathbf\s*\{([^{}]+)\}"#,
            #"\\text\s*\{([^{}]+)\}"#,
            #"\\mathrm\s*\{([^{}]+)\}"#,
            #"\\underline\s*\{([^{}]+)\}"#,
            #"\\overline\s*\{([^{}]+)\}"#,
            #"\\boxed\s*\{([^{}]+)\}"#,
            #"\\operatorname\s*\{([^{}]+)\}"#,
        ]
        for _ in 0..<2 {
            for pattern in wrappers {
                s = s.replacingOccurrences(of: pattern, with: "$1", options: .regularExpression)
            }
        }
        s = s.replacingOccurrences(of: #"\\\\\s*"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\\(?:qquad|quad|,|;|!|:)"#, with: " ", options: .regularExpression)

        // Convert simple \sqrt{...} and \frac{a}{b} (iterate twice for nested expressions like \frac{\sqrt{5}}{2})
        for _ in 0..<2 {
            s = s.replacingOccurrences(of: #"\\sqrt\s*\{([^{}]+)\}"#, with: "√$1", options: .regularExpression)
            s = s.replacingOccurrences(of: #"\\frac\s*\{([^{}]+)\}\s*\{([^{}]+)\}"#, with: "$1/$2", options: .regularExpression)
        }

        // Longest LaTeX tokens MUST come before shorter prefixes (e.g., \geqslant before \ge, ^\circ before \circ)
        let replacements: [(String, String)] = [
            (#"\geqslant"#, "≥"),
            (#"\leqslant"#, "≤"),
            (#"^{\circ}"#, "°"),
            (#"^\circ"#, "°"),
            (#"\bigtriangleup"#, "△"),
            (#"\triangle"#, "△"),
            (#"\bigcirc"#, "○"),
            (#"\square"#, "□"),
            (#"\bigstar"#, "★"),
            (#"\star"#, "★"),
            (#"\checkmark"#, "√"),
            (#"\times"#, "×"),
            (#"\div"#, "÷"),
            (#"\pm"#, "±"),
            (#"\leq"#, "≤"),
            (#"\le"#, "≤"),
            (#"\geq"#, "≥"),
            (#"\ge"#, "≥"),
            (#"\neq"#, "≠"),
            (#"\ne"#, "≠"),
            (#"\approx"#, "≈"),
            (#"\cdots"#, "…"),
            (#"\ldots"#, "…"),
            (#"\dots"#, "…"),
            (#"\cdot"#, "·"),
            (#"\pi"#, "π"),
            (#"\circ"#, "°"),
            (#"\angle"#, "∠"),
            (#"\perp"#, "⊥"),
            (#"\parallel"#, "∥"),
            (#"\because"#, "∵"),
            (#"\therefore"#, "∴"),
        ]
        for (latex, unicode) in replacements {
            s = s.replacingOccurrences(of: latex, with: unicode)
        }
        // Convert common chemical/physics/math subscripts & superscripts (e.g., H_2O -> H₂O, CO_{2} -> CO₂, m/s^2 -> m/s², 10^{3} -> 10³)
        s = convertSubSuperscripts(s)
        // Clean stray unmatched `$` LaTeX delimiters (e.g., "商为103余6$" or "$ 104")
        s = s.replacingOccurrences(of: #"(?:^|(?<=[\s，。；、！？：0-9a-zA-Z\p{Han}]))\$(?=[\s，。；、！？：]|$)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?:^|(?<=\s))\$\s+"#, with: "", options: .regularExpression)
        // Collapse excessive blank lines produced by display-math stripping
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func convertSubSuperscripts(_ input: String) -> String {
        let subMap: [Character: Character] = [
            "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
            "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
            "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
        ]
        let supMap: [Character: Character] = [
            "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
            "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
            "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾",
        ]
        func mapChars(_ text: String, using table: [Character: Character]) -> String? {
            var out = ""
            for ch in text {
                guard let mapped = table[ch] else { return nil }
                out.append(mapped)
            }
            return out.isEmpty ? nil : out
        }

        var result = input
        // Replace braced and single-digit superscripts: x^{2}, 10^{-3}, m/s^2
        if let supRegex = try? NSRegularExpression(pattern: #"(?<=[A-Za-z0-9\)\]])\^(?:\{([0-9+\-=()]+)\}|([0-9]))"#) {
            let ns = result as NSString
            let matches = supRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let capRange = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
                guard capRange.location != NSNotFound else { continue }
                let raw = ns.substring(with: capRange)
                if let converted = mapChars(raw, using: supMap), let swiftRange = Range(m.range, in: result) {
                    result.replaceSubrange(swiftRange, with: converted)
                }
            }
        }
        // Replace braced and single-digit subscripts after chemical/variable letters (never touching `____` blanks!): CO_2, H_{2}O
        if let subRegex = try? NSRegularExpression(pattern: #"(?<=[A-Za-z])_(?:\{([0-9+\-=()]+)\}|([0-9]))(?!_)"#) {
            let ns = result as NSString
            let matches = subRegex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let capRange = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
                guard capRange.location != NSNotFound else { continue }
                let raw = ns.substring(with: capRange)
                if let converted = mapChars(raw, using: subMap), let swiftRange = Range(m.range, in: result) {
                    result.replaceSubrange(swiftRange, with: converted)
                }
            }
        }
        return result
    }

    // MARK: - Enum Display Names

    private static func summarizeHandwrittenLines(_ lines: [VolcOcrLineResult]?) -> String? {
        guard let lines, !lines.isEmpty else { return nil }
        let joined = lines.map { $0.lineText.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }

    private static func encodeOCRJSON(_ ocr: VolcOcrResult?) -> String? {
        guard let ocr, let data = try? JSONEncoder().encode(ocr) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func subjectName(_ code: Int?) -> String? {
        switch code {
        case 1: return "语文"
        case 2: return "数学"
        case 3: return "英语"
        case 4: return "物理"
        case 5: return "化学"
        case 6: return "历史"
        case 7: return "地理"
        case 8: return "生物"
        case 9: return "政治"
        case 51: return "法律"
        case 52: return "健康"
        case 102: return "财务与会计"
        case 134: return "经济与金融"
        case 136: return "计算机"
        case 142: return "数据科学"
        default: return nil
        }
    }

    static func departmentName(_ code: Int?) -> String? {
        switch code {
        case 1: return "小学"
        case 2: return "初中"
        case 3: return "高中"
        case 4: return "大学"
        case 6: return "非K12"
        default: return nil
        }
    }

    static func questionTypeName(_ code: Int?) -> String {
        switch code {
        case 1: return "选择题"
        case 2: return "填空题"
        case 3: return "判断题"
        case 4: return "解答题"
        case 5: return "计算题"
        case 6: return "口算题"
        case 7: return "竖式计算题"
        case 8: return "脱式计算题"
        case 9: return "代数式化简题"
        case 10: return "解方程"
        case 11: return "解方程组"
        default: return "题目"
        }
    }
}
