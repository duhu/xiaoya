import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A read-only snapshot for one worksheet session, from child-scoped libraries or a local package.
public struct MathWorksheetSource: Sendable {
    public let json: String

    private struct LoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    private struct Mistake: Decodable {
        let id, questionId: String?
        let revision, subNumber: Int?
        let sample: Bool?
        let subject: String
        let grade, term, topic, book, source, questionNo: String?
        let pageNo, mastery: Int?
        let question, answer, myAnswer: String?
        let reasons, tags, figures: [String]?
        let figureScale: Double?
        let createdAt: Int64?
        let figureAssetPaths, solutionFigureAssetPaths, solutionFigures: [String]?
        let missingFigure, missingSolutionFigure: Bool?
        // Reject a duplicated answer photo in either figure list. Never send these fields to WebKit.
        let answerShot, answerShotAssetPath: String?
        let images: [String]?

        // The device notebook already applies edits and extracts individual subquestions.
        // Replacing 'question' with the original stem would discard those changes.
        func worksheetItem(id: String, figures: [String]) -> [String: Any] {
            [
                "id": id, "subject": "数学", "grade": grade ?? "", "term": term ?? "",
                "topic": topic ?? "", "book": book ?? "", "source": source ?? "",
                "pageNo": pageNo ?? 0, "questionNo": questionNo ?? "", "question": question ?? "",
                "answer": answer ?? "", "reasons": reasons ?? [], "tags": tags ?? [],
                "myAnswer": myAnswer ?? "", "mastery": mastery ?? 0, "createdAt": createdAt ?? 0,
                "figures": figures, "figureScale": figureScale ?? 1
            ]
        }
    }

    private struct Library: Decodable {
        let mistakes: [Mistake]
    }

    private struct WorkbenchPage: Decodable {
        let questions: [WorkbenchQuestion]
    }

    // The workbench's display model drops partial grades and requires figure coordinates.
    // Read the platform payload directly so clean figures without a crop box still print.
    private struct WorkbenchQuestion: Decodable {
        struct Figure: Decodable { let cleanAssetPath: String? }
        struct KnowledgePoint: Decodable { let name: String? }
        struct Provenance: Decodable {
            struct Crop: Decodable { let printedPage, pdfPage: Int? }
            let main: [Crop]?
        }
        struct Structured: Decodable {
            struct Solution: Decodable {
                struct Block: Decodable { let type, assetPath: String? }
                let blocks: [Block]?
            }
            let solution: Solution?
        }

        let id, subject: String
        let masteryStatus, latestGradingStatus, mistakeReason: String?
        let revision, progressRevision: Int?
        let gradeStage, sheetTitle, bookId, displayNumber: String?
        let createdAt, examDate: String?
        let passageTitle, passageContent, stem, answerSummary, solution: String?
        let options, questionTags, tags: [String]?
        let knowledgePoints: [KnowledgePoint]?
        let sourceProvenance: Provenance?
        let rawCropAssetPath: String?
        let figures: [Figure]?
        let structured: Structured?

        var isActiveMistake: Bool {
            subject == "数学" && masteryStatus != "mastered" &&
                (masteryStatus == "wrong_active" || masteryStatus == "reviewing"
                 || latestGradingStatus == "wrong" || latestGradingStatus == "partial")
        }

        private var createdMilliseconds: Int64? {
            if let createdAt, let date = (try? Date(createdAt, strategy: .iso8601))
                ?? (try? Date(createdAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) {
                return Int64((date.timeIntervalSince1970 * 1000).rounded())
            }
            guard let examDate, let date = try? Date(examDate + "T00:00:00+08:00", strategy: .iso8601)
            else { return nil }
            return Int64(date.timeIntervalSince1970 * 1000)
        }

        func mistake() -> Mistake? {
            func text(_ value: String?) -> String? {
                guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !value.isEmpty else { return nil }
                return value
            }
            guard let stem = text(stem) else { return nil }
            let passage = [passageTitle, passageContent].compactMap(text).filter { !stem.contains($0) }
            let question = (passage + [stem] + (options ?? [])).joined(separator: "\n")
            let stage = gradeStage ?? ""
            let grade = stage.firstMatch(of: /[一二三四五六]年级/).map { String($0.output) } ?? stage
            let term = stage.contains("上") ? "上册" : stage.contains("下") ? "下册" : ""
            // Match the notebook's workbook name and PDF-to-printed-page offset.
            let xueba = bookId == "book_xuebax3a_sj"
            let source = xueba ? "《学霸》" : text(sheetTitle) ?? "作业台"
            let page = sourceProvenance?.main?.compactMap { crop in
                crop.printedPage ?? (xueba ? crop.pdfPage.map { $0 > 9 ? $0 - 9 : 0 } : nil)
            }.first { $0 > 0 }
            var seen = Set<String>()
            let labels = ((questionTags ?? []) + (tags ?? [])).compactMap(text).filter { seen.insert($0).inserted }
            let diagrams = structured?.solution?.blocks?.filter { $0.type == "figure" }
            return Mistake(
                id: "workbench:" + id, questionId: id, revision: revision, subNumber: 0,
                sample: false, subject: subject, grade: grade, term: term,
                topic: text(knowledgePoints?.first?.name) ?? sheetTitle,
                book: text(bookId) == nil ? nil : source, source: source, questionNo: displayNumber,
                pageNo: page, mastery: masteryStatus == "reviewing" ? 1 : 0,
                question: question, answer: text(answerSummary) ?? text(solution), myAnswer: nil,
                reasons: text(mistakeReason).map { [$0] }, tags: labels, figures: nil,
                figureScale: nil, createdAt: createdMilliseconds,
                figureAssetPaths: figures?.compactMap(\.cleanAssetPath),
                solutionFigureAssetPaths: diagrams?.compactMap(\.assetPath), solutionFigures: nil,
                missingFigure: figures?.contains { $0.cleanAssetPath == nil },
                missingSolutionFigure: diagrams?.contains { $0.assetPath == nil },
                answerShot: nil, answerShotAssetPath: nil, images: nil
            )
        }
    }

    private static func workbenchMistakes(_ pages: [Data], images: inout LibraryImages) throws -> [Mistake] {
        var remaining = 64 * 1024 * 1024
        var order: [String] = []
        var versions: [String: (Int, Int)] = [:]
        var active: [String: Mistake] = [:]
        for page in pages {
            try Task.checkCancellation()
            guard page.count <= remaining else { throw LoadError("作业台题库数据超过 64 MB。") }
            remaining -= page.count
            guard let decoded = try? JSONDecoder().decode(WorkbenchPage.self, from: page) else {
                throw LoadError("作业台题库返回的题目格式不正确，请刷新后重试。")
            }
            for q in decoded.questions {
                try Task.checkCancellation()
                if let crop = q.rawCropAssetPath { images.exclude(crop) }
                guard !q.id.isEmpty, q.subject == "数学" else { continue }
                // A question can move across page boundaries while the bank is being read.
                // A later progress revision can also remove a previously active mistake.
                let version = (q.progressRevision ?? 0, q.revision ?? 0)
                if let old = versions[q.id] {
                    guard version > old else { continue }
                } else {
                    order.append(q.id)
                }
                versions[q.id] = version
                active[q.id] = q.isActiveMistake ? q.mistake() : nil
                guard active.count <= 5_000 else { throw LoadError("作业台题库超过 5000 条错题。") }
            }
        }
        return order.compactMap { active[$0] }
    }

    private struct Batch: Decodable {
        let at: Int64
        var ids: [String]
    }

    /// The host binds both responses and the asset loader to the same current child.
    public static func loadLibrary(
        data: Data, workbenchPages: [Data] = [], notice: String? = nil,
        asset: @Sendable (String) async throws -> Data
    ) async throws -> MathWorksheetSource {
        try Task.checkCancellation()
        guard data.count <= 32 * 1024 * 1024 else { throw LoadError("家庭题库数据超过 32 MB。") }
        guard let library = try? JSONDecoder().decode(Library.self, from: data) else {
            throw LoadError("家庭题库返回的错题格式不正确，请刷新后重试。")
        }
        guard library.mistakes.count <= 5_000 else { throw LoadError("家庭题库超过 5000 条错题。") }

        var images = LibraryImages()
        var order: [String] = []
        var entries: [String: Mistake] = [:]
        for m in library.mistakes {
            try Task.checkCancellation()
            for shot in [m.answerShot, m.answerShotAssetPath].compactMap({ $0 }) + (m.images ?? []) {
                images.exclude(shot)
            }
            guard m.sample != true, m.subject == "数学" else { continue }
            guard let id = m.id, !id.isEmpty, let question = m.question,
                  !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LoadError("家庭题库中有错题缺少编号或题干，请刷新后重试。")
            }
            if let previous = entries[id] {
                guard (m.revision ?? 0) > (previous.revision ?? 0) else { continue }
            } else {
                order.append(id)
            }
            entries[id] = m
        }

        // Only a whole question can represent the same workbench entry. A family's
        // individual parts and independent handwritten entries keep their own identities.
        let workbench: [Mistake]
        let sourceNotice: String?
        do {
            workbench = try workbenchMistakes(workbenchPages, images: &images)
            sourceNotice = notice
        } catch let error as LoadError where !entries.isEmpty {
            workbench = []
            sourceNotice = "当前只展示家庭错题本。" + error.message
        }
        let workbenchIDs = Set(workbench.compactMap(\.questionId))
        let wholeIDs = Set(entries.values.filter { ($0.subNumber ?? 0) == 0 }.compactMap(\.questionId))
        let family = order.compactMap { entries[$0] }
        let extras = workbench.filter { !wholeIDs.contains($0.questionId ?? "") }
        var items: [[String: Any]] = []
        for (index, m) in (family + extras).enumerated() {
            try Task.checkCancellation()
            guard let id = m.id else { continue }
            let figures = try await images.resolve(paths: m.figureAssetPaths, inline: m.figures, asset: asset)
            let solutions = try await images.resolve(
                paths: m.solutionFigureAssetPaths, inline: m.solutionFigures, asset: asset
            )
            var item = m.worksheetItem(id: id, figures: figures.values)
            var libraries = index < family.count ? ["家庭错题本"] : []
            if (m.subNumber ?? 0) == 0, let qid = m.questionId, workbenchIDs.contains(qid) {
                libraries.append("作业台")
            }
            item["libraries"] = libraries
            item["questionId"] = m.questionId
            item["revision"] = m.revision
            item["subNumber"] = m.subNumber ?? 0
            item["solutionFigures"] = solutions.values
            item["missingFigure"] = m.missingFigure == true || figures.missing
            item["missingSolutionFigure"] = m.missingSolutionFigure == true || solutions.missing
                || (solutions.values.isEmpty && m.answer?.contains("见解答图") == true)
            items.append(item)
        }
        try Task.checkCancellation()
        let name = workbenchPages.isEmpty ? "家庭题库" : "数学错题库"
        var payload: [String: Any] = ["name": name, "library": true, "items": items, "batches": []]
        payload["notice"] = sourceNotice
        let result = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        try Task.checkCancellation()
        return MathWorksheetSource(json: String(decoding: result, as: UTF8.self))
    }

    /// Cache and budgets are confined to this request, including failures. No files are written.
    private struct LibraryImages {
        private var blocked = Set<String>()
        private var requested = Set<String>()
        private var cache: [String: String] = [:]
        private var remainingBytes = 32 * 1024 * 1024
        private var remainingPixels = 48_000_000

        private static func assetKey(_ path: String) -> String? {
            guard path.wholeMatch(of: /(?:assets\/)?[0-9a-f]{2}\/[0-9a-f]{64}\.(jpg|jpeg|png)/) != nil else {
                return nil
            }
            return path.hasPrefix("assets/") ? path : "assets/" + path
        }

        mutating func exclude(_ shot: String) {
            guard !shot.isEmpty else { return }
            blocked.insert(shot)
            let prefix = "/api/v1/admin/question-bank/"
            let path = shot.hasPrefix(prefix) ? String(shot.dropFirst(prefix.count)) : shot
            if let key = Self.assetKey(path) { blocked.insert(key) }
        }

        mutating func resolve(
            paths: [String]?, inline: [String]?, asset: @Sendable (String) async throws -> Data
        ) async throws -> (values: [String], missing: Bool) {
            // Linked questions also include admin URLs in figures. These are not device requests.
            let paths = paths ?? []
            let inline = inline ?? []
            let embedded = inline.filter { $0.hasPrefix("data:") }
            let keys = paths.compactMap(Self.assetKey)
            var missing = keys.count < paths.count || (paths.isEmpty && embedded.count < inline.count)
            var values: [String] = []
            var seen = Set<String>()
            for key in keys + embedded {
                try Task.checkCancellation()
                guard !blocked.contains(key), key.utf8.count <= 8 * 1024 * 1024 else {
                    missing = true
                    continue
                }
                if requested.count < 512, requested.insert(key).inserted {
                    if let uri = try await readImage(key, asset: asset), !blocked.contains(uri) {
                        cache[key] = uri
                    }
                }
                guard let uri = cache[key] else { missing = true; continue }
                guard seen.insert(uri).inserted else { continue }
                guard uri.utf8.count <= remainingBytes else {
                    missing = true
                    continue
                }
                values.append(uri)
                remainingBytes -= uri.utf8.count
            }
            return (values, missing)
        }

        private mutating func readImage(
            _ key: String, asset: @Sendable (String) async throws -> Data
        ) async throws -> String? {
            guard remainingBytes > 0, remainingPixels > 0 else { return nil }
            if key.hasPrefix("data:") {
                guard key.utf8.count <= remainingBytes, validInlineFigure(key, remainingPixels: &remainingPixels) else {
                    return nil
                }
                return key
            }
            let data: Data
            do {
                data = try await asset(key)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                return nil
            }
            try Task.checkCancellation()
            let type: UTType = key.hasSuffix(".png") ? .png : .jpeg
            let prefix = type == .png ? "data:image/png;base64," : "data:image/jpeg;base64,"
            guard data.count <= 6 * 1024 * 1024,
                  prefix.utf8.count + ((data.count + 2) / 3) * 4 <= remainingBytes,
                  validImage(data, type: type, remainingPixels: &remainingPixels) else { return nil }
            return prefix + data.base64EncodedString()
        }
    }

    static func load(folder: URL) throws -> MathWorksheetSource {
        guard folder.isFileURL, (folder.host ?? "").isEmpty || folder.host == "localhost" else {
            throw LoadError("请选择本机的错题本文件夹。")
        }
        let selected = folder.standardizedFileURL
        let package: URL
        switch selected.lastPathComponent {
        case "mistakes" where selected.deletingLastPathComponent().lastPathComponent == "db":
            package = selected.deletingLastPathComponent().deletingLastPathComponent()
        case "db": package = selected.deletingLastPathComponent()
        default: package = selected
        }
        // Resolve system aliases like /var once, outside the selected package.
        let root = package.deletingLastPathComponent().resolvingSymlinksInPath()
            .appending(path: package.lastPathComponent)
        let db = root.appending(path: "db")
        let mistakes = db.appending(path: "mistakes")
        let exports = db.appending(path: "exports")
        guard try isDirectory(root), try isDirectory(db), try isDirectory(mistakes) else {
            throw LoadError("没有找到 db/mistakes，请选择错题本文件夹、db 或其中的 mistakes。")
        }

        var budget = 64 * 1024 * 1024
        var remainingPixels = 48_000_000
        var items: [[String: Any]] = []
        var ids = Set<String>()
        for file in try documents(in: mistakes) {
            try Task.checkCancellation()
            let m = try read(Mistake.self, file: file, remaining: &budget)
            guard m.sample != true, m.subject == "数学" else { continue }
            let id = file.deletingPathExtension().lastPathComponent
            let scale = m.figureScale ?? 1
            guard ids.insert(id).inserted,
                  let question = m.question, !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  scale > 0, scale <= 1 else {
                throw LoadError("请检查「\(file.lastPathComponent)」的题目编号、题干和题图比例。")
            }
            let figures = try (m.figures ?? []).filter { figure in
                guard figure != m.answerShot, m.images?.contains(figure) != true,
                      figure.hasPrefix("data:image/jpeg;base64,") || figure.hasPrefix("data:image/png;base64,")
                else { return false }
                guard validInlineFigure(figure, remainingPixels: &remainingPixels) else {
                    throw LoadError("「\(file.lastPathComponent)」的题图损坏或超过尺寸限制。单张上限 1200 万像素，合计上限 4800 万像素。")
                }
                return true
            }
            items.append(m.worksheetItem(id: id, figures: figures))
        }
        guard !items.isEmpty else { throw LoadError("这里没有可组卷的数学错题，示例题不参与组卷。") }

        var batches: [Batch] = []
        if try isDirectory(exports) {
            for file in try documents(in: exports) {
                try Task.checkCancellation()
                var batch = try read(Batch.self, file: file, remaining: &budget)
                batch.ids.removeAll { !ids.contains($0) }
                if !batch.ids.isEmpty { batches.append(batch) }
            }
        }
        batches.sort { $0.at > $1.at }
        let content: [String: Any] = [
            "name": root.lastPathComponent,
            "items": items,
            "batches": batches.map { ["at": $0.at, "ids": $0.ids] as [String: Any] }
        ]
        let data = try JSONSerialization.data(withJSONObject: content, options: [.sortedKeys])
        return MathWorksheetSource(json: String(decoding: data, as: UTF8.self))
    }

    private static func isDirectory(_ url: URL) throws -> Bool {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeDirectory else {
                throw LoadError("「\(url.lastPathComponent)」必须是本机文件夹，不能是链接。")
            }
            return true
        } catch CocoaError.fileReadNoSuchFile {
            return false
        }
    }

    private static func documents(in folder: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ).filter { file in
            guard file.pathExtension.lowercased() == "json" else { return false }
            let values = try file.resourceValues(forKeys: keys)
            return values.isRegularFile == true && values.isSymbolicLink != true
        }
        guard files.count <= 5_000 else { throw LoadError("「\(folder.lastPathComponent)」超过 5000 个文档。") }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func read<T: Decodable>(_ type: T.Type, file: URL, remaining: inout Int) throws -> T {
        // Recheck every path component at open time, not just the leaf from the directory listing.
        let fd = open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw LoadError("无法读取「\(file.lastPathComponent)」，请检查访问权限和文件链接。") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let limit = min(remaining, 8 * 1024 * 1024)
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else {
            throw LoadError("「\(file.lastPathComponent)」超出读取限制。单个文件上限 8 MB，错题本合计上限 64 MB。")
        }
        remaining -= data.count
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw LoadError("「\(file.lastPathComponent)」内容损坏或格式不正确。")
        }
    }

    private static func validInlineFigure(_ value: String, remainingPixels: inout Int) -> Bool {
        let type: UTType
        if value.hasPrefix("data:image/jpeg;base64,") {
            type = .jpeg
        } else if value.hasPrefix("data:image/png;base64,") {
            type = .png
        } else {
            return false
        }
        guard let encoded = value.split(separator: ",", maxSplits: 1).last,
              let data = Data(base64Encoded: String(encoded)) else { return false }
        return validImage(data, type: type, remainingPixels: &remainingPixels)
    }

    private static func validImage(_ data: Data, type: UTType, remainingPixels: inout Int) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == type.identifier,
              CGImageSourceGetCount(source) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(width), (1...8192).contains(height),
              width * height <= min(12_000_000, remainingPixels),
              CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            return false
        }
        remainingPixels -= width * height
        return true
    }
}
