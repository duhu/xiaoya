import Foundation

extension PlatformPairingClient {
    /// Read the local binding without probing the server or changing pairing state.
    public func currentMathWorksheetScope() throws -> PlatformGrowthScope? {
        try deviceBinding()?.growthScope
    }

    /// The server selects the child from the device. Its childId is distinct
    /// from the opaque studyScope in the device's login response.
    public func fetchMathNotebook(scope: PlatformGrowthScope) async throws -> Data {
        try await readMathWorksheet(binding: mathBinding(scope), path: "math/mistakes", label: "数学错题本")
    }

    private struct WorkbenchPage: Decodable {
        struct Question: Decodable { let id: String }
        let total: Int
        let limit: Int
        let offset: Int
        let questions: [Question]
    }

    /// Keep the original JSON for ExamCropKit. Its grading rules also consider
    /// partial credit, the latest attempt and parent annotations.
    public func fetchMathWorkbenchPages(scope: PlatformGrowthScope) async throws -> [Data] {
        let binding = try mathBinding(scope)
        let limit = 200
        let maxQuestions = 20_000
        let tooLarge = PlatformPairingError.rejected(
            code: "MATH_WORKBENCH_TOO_LARGE", message: "作业台数学题库过大，无法一次读取。"
        )
        let invalidPage = PlatformPairingError.rejected(
            code: "MATH_WORKBENCH_INVALID_PAGE", message: "作业台数学题库分页数据不完整，请刷新重试。"
        )
        var remainingBytes = 64 * 1024 * 1024
        var pages: [Data] = []
        var ids = Set<String>()
        var total: Int?
        var offset = 0
        while true {
            let data = try await readMathWorksheet(
                binding: binding, path: "question-bank/questions", label: "作业台数学题库",
                query: [
                    URLQueryItem(name: "subject", value: "数学"),
                    URLQueryItem(name: "includeUnpracticedWorkbook", value: "true"),
                    URLQueryItem(name: "gradingFilter", value: "all"),
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset))
                ]
            )
            guard data.count <= 8 * 1024 * 1024, data.count <= remainingBytes else { throw tooLarge }
            guard let page = try? JSONDecoder().decode(WorkbenchPage.self, from: data),
                  page.offset == offset, page.limit == limit, page.total >= offset,
                  total == nil || total == page.total else { throw invalidPage }
            guard page.total <= maxQuestions else { throw tooLarge }
            // A short page or a repeated ID could silently drop questions if the
            // bank changed during pagination. Never return a partial batch.
            guard page.questions.count == min(limit, page.total - offset) else { throw invalidPage }
            for question in page.questions {
                guard !question.id.isEmpty, ids.insert(question.id).inserted else { throw invalidPage }
            }
            pages.append(data)
            remainingBytes -= data.count
            total = page.total
            offset += page.questions.count
            if offset == page.total {
                try checkMathBinding(binding)
                return pages
            }
        }
    }

    public func fetchMathAsset(relativePath: String, scope: PlatformGrowthScope) async throws -> Data {
        guard relativePath.wholeMatch(of: #/assets/[0-9a-f]{2}/[0-9a-f]{64}\.(?:jpg|jpeg|png)/#) != nil else {
            throw PlatformPairingError.rejected(code: "INVALID_MATH_ASSET", message: "错题配图路径无效。")
        }
        return try await readMathWorksheet(
            binding: mathBinding(scope), path: "question-bank/\(relativePath)", label: "错题配图", image: true
        )
    }

    private func mathBinding(_ scope: PlatformGrowthScope) throws -> PlatformDeviceBinding {
        try Task.checkCancellation()
        guard let binding = try deviceBinding(), !binding.credential.isEmpty, binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录当前设备的家庭账号。")
        }
        return binding
    }

    private func checkMathBinding(_ binding: PlatformDeviceBinding) throws {
        try Task.checkCancellation()
        // Pin the original credentials for every page, including a rotation within the same scope.
        guard try deviceBinding() == binding else { throw CancellationError() }
    }

    private func readMathWorksheet(
        binding: PlatformDeviceBinding, path: String, label: String,
        query: [URLQueryItem] = [], image: Bool = false
    ) async throws -> Data {
        try checkMathBinding(binding)
        var request = binding.request(path: path)
        if !query.isEmpty { request.url = request.url?.appending(queryItems: query) }
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue(image ? "image/jpeg, image/png" : "application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await performRawRequest(request)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            try checkMathBinding(binding)
            throw PlatformPairingError.rejected(code: "MATH_UNAVAILABLE", message: "无法连接小芽平台，请检查网络后重试。")
        }
        try checkMathBinding(binding)
        switch response.statusCode {
        case 200:
            return data
        case 401, 403:
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "无法访问\(label)，请重新登录家庭账号。")
        case 404 where !image:
            throw PlatformPairingError.rejected(code: "MATH_NOT_FOUND", message: "当前平台未提供\(label)，请检查服务版本。")
        default:
            throw PlatformPairingError.rejected(code: "MATH_READ_FAILED", message: "无法读取\(label)，请稍后重试。")
        }
    }
}
