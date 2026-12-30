import Foundation
import XiaoyaCore

extension PlatformPairingClient {
    public func fetchMathStudyToday(day: String? = nil) async throws -> MathStudyTodaySnapshot {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/study/today")
        if let day, !day.isEmpty,
           var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            components.queryItems = [URLQueryItem(name: "date", value: day)]
            request.url = components.url
        }
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathStudyTodaySnapshot.self, from: data)
    }

    public func createMathStudySession(_ payload: MathCreateSessionRequest) async throws -> MathCalcSessionPayload {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/study/sessions")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 201 && response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathCalcSessionPayload.self, from: data)
    }

    public func submitMathStudySession(
        sessionId: String,
        payload: MathSubmitSessionRequest
    ) async throws -> MathSessionSubmitResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/study/sessions/\(sessionId)/submit")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathSessionSubmitResponse.self, from: data)
    }

    public func fetchMathStudySession(sessionId: String) async throws -> MathCalcSessionPayload {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        let request = binding.request(path: "math/study/sessions/\(sessionId)")
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathCalcSessionPayload.self, from: data)
    }

    public func gradeMathPaperPhotos(
        sessionId: String,
        imagesDataURLs: [String]
    ) async throws -> MathPaperPhotoGradeResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/study/sessions/\(sessionId)/grade-photo")
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(MathPaperPhotoGradeRequest(images: imagesDataURLs))
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathPaperPhotoGradeResponse.self, from: data)
    }

    public func fetchMathMistakesList() async throws -> MathDeviceNotebookResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        let request = binding.request(path: "math/mistakes")
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathDeviceNotebookResponse.self, from: data)
    }

    public func generateMathMistakeVariant(mistakeId: String) async throws -> MathVerifiedVariantResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/mistakes/\(mistakeId)/variant")
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathVerifiedVariantResponse.self, from: data)
    }

    public func submitMathMistakeReview(
        mistakeId: String,
        revision: Int,
        result: String,
        staged: Bool = true,
        variantPassed: Bool = false,
        originalSolved: Bool = false,
        pitfallNote: String? = nil
    ) async throws -> MathDeviceNotebookResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/mistakes/\(mistakeId)/review")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            MathMistakeReviewRequest(
                revision: revision,
                result: result,
                staged: staged,
                variantPassed: variantPassed,
                originalSolved: originalSolved,
                pitfallNote: pitfallNote
            )
        )
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathDeviceNotebookResponse.self, from: data)
    }

    public func fetchMathWeakPoints() async throws -> MathWeakPointsResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        let request = binding.request(path: "math/weak-points")
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathWeakPointsResponse.self, from: data)
    }

    public func createMathWeakPointPack(_ payload: MathCreateWeakPackRequest) async throws -> MathWeakPackResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/weak-points/packs")
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 201 && response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathWeakPackResponse.self, from: data)
    }

    public func fetchMathWeakPointPack(packId: String) async throws -> MathWeakPackResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        let request = binding.request(path: "math/weak-points/packs/\(packId)")
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathWeakPackResponse.self, from: data)
    }

    public func submitMathWeakPointPack(
        packId: String,
        payload: MathWeakPackSubmitRequest
    ) async throws -> MathWeakPackSubmitResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先在家长控制中心登录家庭账号。")
        }
        var request = binding.request(path: "math/weak-points/packs/\(packId)/submit")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(MathWeakPackSubmitResponse.self, from: data)
    }
}
