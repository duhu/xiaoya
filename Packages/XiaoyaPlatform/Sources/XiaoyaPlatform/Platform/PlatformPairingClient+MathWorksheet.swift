import Foundation

extension PlatformPairingClient {
    /// Read the local binding without probing the server or changing pairing state.
    public func currentMathWorksheetScope() throws -> PlatformGrowthScope? {
        try deviceBinding()?.growthScope
    }

    /// The server selects the child from the device. Its childId is distinct
    /// from the opaque studyScope in the device's login response.
    public func fetchMathNotebook(scope: PlatformGrowthScope) async throws -> Data {
        try await readMathWorksheet(scope: scope, asset: nil)
    }

    public func fetchMathAsset(relativePath: String, scope: PlatformGrowthScope) async throws -> Data {
        guard relativePath.wholeMatch(of: #/assets/[0-9a-f]{2}/[0-9a-f]{64}\.(?:jpg|jpeg|png)/#) != nil else {
            throw PlatformPairingError.rejected(code: "INVALID_MATH_ASSET", message: "错题配图路径无效。")
        }
        return try await readMathWorksheet(scope: scope, asset: relativePath)
    }

    private func readMathWorksheet(scope: PlatformGrowthScope, asset: String?) async throws -> Data {
        try Task.checkCancellation()
        guard let binding = try deviceBinding(), !binding.credential.isEmpty, binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录当前设备的家庭账号。")
        }
        let path = asset.map { "question-bank/\($0)" } ?? "math/mistakes"
        var request = binding.request(path: path)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue(asset == nil ? "application/json" : "image/jpeg, image/png", forHTTPHeaderField: "Accept")

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await performRawRequest(request)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            throw PlatformPairingError.rejected(code: "MATH_UNAVAILABLE", message: "无法连接小芽平台，请检查网络后重试。")
        }
        try Task.checkCancellation()
        // Compare the entire binding, including any credential rotation during the request.
        guard try deviceBinding() == binding else { throw CancellationError() }
        switch response.statusCode {
        case 200:
            return data
        case 401, 403:
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "无法访问数学错题本，请重新登录家庭账号。")
        case 404 where asset == nil:
            throw PlatformPairingError.rejected(code: "MATH_NOT_FOUND", message: "当前平台未提供数学错题本，请检查服务版本。")
        default:
            let label = asset == nil ? "数学错题本" : "错题配图"
            throw PlatformPairingError.rejected(code: "MATH_READ_FAILED", message: "无法读取\(label)，请稍后重试。")
        }
    }
}
