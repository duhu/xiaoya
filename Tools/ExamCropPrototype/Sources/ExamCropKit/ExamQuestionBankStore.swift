import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SQLite3
import UniformTypeIdentifiers

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum ExamQuestionBankError: LocalizedError {
    case openFailed(String)
    case sqlFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "题库数据库打开失败：\(msg)"
        case .sqlFailed(let msg): return "题库数据库操作失败：\(msg)"
        }
    }
}

public struct ExamBankSaveSheetResult: Sendable {
    public let sheetId: String
    public let questionIdBySourceId: [String: String]
    public let savedCount: Int
    public let insertedCount: Int
    public let mergedCount: Int
    public let isReusedSheet: Bool
    public let isReshootSheet: Bool

    public init(
        sheetId: String,
        questionIdBySourceId: [String: String],
        savedCount: Int,
        insertedCount: Int = 0,
        mergedCount: Int = 0,
        isReusedSheet: Bool = false,
        isReshootSheet: Bool = false
    ) {
        self.sheetId = sheetId
        self.questionIdBySourceId = questionIdBySourceId
        self.savedCount = savedCount
        self.insertedCount = insertedCount
        self.mergedCount = mergedCount
        self.isReusedSheet = isReusedSheet
        self.isReshootSheet = isReshootSheet
    }
}

/// Local-first SQLite WAL + SHA-256 file-asset Question Bank store.
/// Automatically persists every scanned question (right, wrong, or ungraded), including original handwritten crops,
/// cleaned figures, clean stems, answers, solutions, and attempt history.
public actor ExamQuestionBankStore {
    public static let shared: ExamQuestionBankStore = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport
            .appending(path: "XiaoyaExamCrop", directoryHint: .isDirectory)
            .appending(path: "QuestionBank", directoryHint: .isDirectory)
        return ExamQuestionBankStore(baseDirectory: dir)
    }()

    public nonisolated let baseDirectory: URL
    private let dbURL: URL
    private let assetsDirectory: URL
    private final class ImageCacheBox: @unchecked Sendable {
        let cache: NSCache<NSString, NSImage> = {
            let c = NSCache<NSString, NSImage>()
            c.countLimit = 120
            return c
        }()
    }

    private nonisolated let imageCache = ImageCacheBox()
    private nonisolated(unsafe) var db: OpaquePointer?

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
        self.dbURL = baseDirectory.appending(path: "question-bank.sqlite")
        self.assetsDirectory = baseDirectory.appending(path: "assets", directoryHint: .isDirectory)
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public nonisolated func assetURL(for relativePath: String) -> URL {
        guard let safe = validatedAssetURL(for: relativePath) else {
            return baseDirectory.appending(path: ".invalid-asset")
        }
        return safe
    }

    private nonisolated func validatedAssetURL(for relativePath: String) -> URL? {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~") else { return nil }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains(".."), !components.contains("") else { return nil }
        let baseResolved = baseDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let candidate = baseDirectory.appending(path: trimmed).standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.path.hasPrefix(baseResolved.path + "/") else { return nil }
        return candidate
    }

    public nonisolated func loadNSImage(relativePath: String?) -> NSImage? {
        guard let relativePath, let url = validatedAssetURL(for: relativePath) else { return nil }
        let key = relativePath as NSString
        if let cached = imageCache.cache.object(forKey: key) {
            return cached
        }
        guard let img = NSImage(contentsOf: url), img.isValid else { return nil }
        imageCache.cache.setObject(img, forKey: key)
        return img
    }

    /// Safely validates and caches a downloaded backend question-bank asset (`assets/<2-hex>/<64-hex>.<ext>`)
    /// inside the local SHA-256 asset directory so both screen renderers and A4 PDF export reuse it offline.
    @discardableResult
    public nonisolated func saveCachedRemoteAsset(_ data: Data, relativePath: String) throws -> NSImage? {
        guard !data.isEmpty,
              let destURL = validatedAssetURL(for: relativePath),
              Self.isValidContentAddressedAssetPath(relativePath) else {
            throw ExamQuestionBankError.openFailed("配图路径格式无效：\(relativePath)")
        }
        guard let decoded = Self.decodeExportImage(data) else { return nil }
        let fm = FileManager.default
        let parent = destURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        // A failed previous download may already occupy this cache key.
        if !fm.fileExists(atPath: destURL.path) || exportImage(at: relativePath) == nil {
            try data.write(to: destURL, options: .atomic)
        }
        let img = NSImage(cgImage: decoded, size: .zero)
        imageCache.cache.setObject(img, forKey: relativePath as NSString)
        return img
    }

    public nonisolated static func isValidContentAddressedAssetPath(_ relativePath: String) -> Bool {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let prefix: String
        let filename: String
        if parts.count == 3 && parts[0] == "assets" {
            prefix = parts[1]
            filename = parts[2]
        } else if parts.count == 2 {
            prefix = parts[0]
            filename = parts[1]
        } else {
            return false
        }
        guard prefix.count == 2, prefix.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return false }
        let nameParts = filename.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard nameParts.count == 2 else { return false }
        let stem = nameParts[0]
        let ext = nameParts[1].lowercased()
        guard stem.count == 64, stem.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return false }
        return ext == "jpg" || ext == "jpeg" || ext == "png"
    }

    // MARK: - Database Setup & Migrations

    private func ensureOpen() throws -> OpaquePointer {
        if let db { return db }
        try FileManager.default.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(dbURL.path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let err = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            if let handle { sqlite3_close(handle) }
            throw ExamQuestionBankError.openFailed(err)
        }
        db = opened
        do {
            try execute("PRAGMA journal_mode = WAL;")
            try execute("PRAGMA foreign_keys = ON;")
            try execute("PRAGMA busy_timeout = 5000;")
            try migrateSchema()
        } catch {
            sqlite3_close(opened)
            db = nil
            throw error
        }
        return opened
    }

    private func migrateSchema() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS media_assets (
            id TEXT PRIMARY KEY,
            sha256 TEXT UNIQUE NOT NULL,
            kind TEXT NOT NULL,
            relative_path TEXT NOT NULL,
            width INTEGER NOT NULL,
            height INTEGER NOT NULL,
            byte_size INTEGER NOT NULL,
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS exam_sheets (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            exam_date TEXT NOT NULL,
            subject TEXT NOT NULL DEFAULT '',
            grade_stage TEXT NOT NULL DEFAULT '',
            preprocessed_image_path TEXT,
            image_sha256 TEXT NOT NULL,
            engine_mode TEXT NOT NULL,
            estimated_cost_fen INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS exam_passages (
            id TEXT PRIMARY KEY,
            sheet_id TEXT NOT NULL REFERENCES exam_sheets(id) ON DELETE CASCADE,
            title TEXT NOT NULL DEFAULT '',
            content TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS exam_questions (
            id TEXT PRIMARY KEY,
            sheet_id TEXT NOT NULL REFERENCES exam_sheets(id) ON DELETE CASCADE,
            passage_id TEXT,
            order_index INTEGER NOT NULL,
            display_number TEXT NOT NULL DEFAULT '',
            subject TEXT NOT NULL DEFAULT '',
            grade_stage TEXT NOT NULL DEFAULT '',
            question_type TEXT NOT NULL DEFAULT '题目',
            stem TEXT NOT NULL,
            options_json TEXT NOT NULL DEFAULT '[]',
            question_bounds_json TEXT,
            continuation_bounds_json TEXT,
            raw_crop_asset_path TEXT,
            figures_json TEXT NOT NULL DEFAULT '[]',
            answer_summary TEXT,
            solution TEXT,
            ocr_raw_json TEXT,
            latest_grading_status TEXT,
            answer_marks_json TEXT NOT NULL DEFAULT '[]',
            mastery_status TEXT NOT NULL DEFAULT 'normal',
            wrong_count INTEGER NOT NULL DEFAULT 0,
            practice_count INTEGER NOT NULL DEFAULT 0,
            mistake_reason TEXT,
            tags_json TEXT NOT NULL DEFAULT '[]',
            user_edited INTEGER NOT NULL DEFAULT 0,
            is_archived INTEGER NOT NULL DEFAULT 0,
            revision INTEGER NOT NULL DEFAULT 1,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS exam_attempts (
            id TEXT PRIMARY KEY,
            question_id TEXT NOT NULL REFERENCES exam_questions(id) ON DELETE CASCADE,
            attempt_no INTEGER NOT NULL,
            source_crop_asset_path TEXT,
            handwritten_text TEXT,
            grading_status TEXT NOT NULL DEFAULT 'ungraded',
            answer_marks_json TEXT NOT NULL DEFAULT '[]',
            mistake_reason TEXT,
            graded_by TEXT NOT NULL DEFAULT 'ungraded',
            attempted_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS bank_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_exam_questions_sheet ON exam_questions(sheet_id);
        CREATE INDEX IF NOT EXISTS idx_exam_questions_subject ON exam_questions(subject);
        CREATE INDEX IF NOT EXISTS idx_exam_questions_mastery ON exam_questions(mastery_status);
        CREATE INDEX IF NOT EXISTS idx_exam_questions_status ON exam_questions(latest_grading_status);
        CREATE INDEX IF NOT EXISTS idx_exam_attempts_question ON exam_attempts(question_id);
        """)

        // Book catalog & hierarchical node tree (optional overlay for canonical workbooks)
        try execute("""
        CREATE TABLE IF NOT EXISTS book_sources (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            publisher TEXT NOT NULL DEFAULT '',
            edition TEXT NOT NULL DEFAULT '',
            subject TEXT NOT NULL DEFAULT '',
            grade_stage TEXT NOT NULL DEFAULT '',
            semester TEXT NOT NULL DEFAULT '',
            main_pdf_sha256 TEXT,
            answer_pdf_sha256 TEXT,
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS book_nodes (
            id TEXT PRIMARY KEY,
            book_id TEXT NOT NULL REFERENCES book_sources(id) ON DELETE CASCADE,
            parent_id TEXT,
            node_type TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0,
            title TEXT NOT NULL,
            printed_page_start INTEGER,
            printed_page_end INTEGER,
            answer_page_start INTEGER,
            answer_page_end INTEGER
        );
        CREATE INDEX IF NOT EXISTS idx_book_nodes_book ON book_nodes(book_id, sort_order);
        """)

        // Idempotent incremental migrations for existing databases
        let sheetColumns = try tableColumnNames(table: "exam_sheets")
        if !sheetColumns.contains("source_image_sha256") {
            try execute("ALTER TABLE exam_sheets ADD COLUMN source_image_sha256 TEXT;")
        }
        if !sheetColumns.contains("source_kind") {
            try execute("ALTER TABLE exam_sheets ADD COLUMN source_kind TEXT NOT NULL DEFAULT 'student_scan';")
        }
        if !sheetColumns.contains("book_id") {
            try execute("ALTER TABLE exam_sheets ADD COLUMN book_id TEXT;")
        }
        if !sheetColumns.contains("book_node_id") {
            try execute("ALTER TABLE exam_sheets ADD COLUMN book_node_id TEXT;")
        }
        if !sheetColumns.contains("printed_pages_json") {
            try execute("ALTER TABLE exam_sheets ADD COLUMN printed_pages_json TEXT;")
        }
        try execute("CREATE INDEX IF NOT EXISTS idx_exam_sheets_source_sha ON exam_sheets(source_image_sha256);")

        let existingColumns = try tableColumnNames(table: "exam_questions")
        if !existingColumns.contains("structured_json") {
            try execute("ALTER TABLE exam_questions ADD COLUMN structured_json TEXT;")
        }
        if !existingColumns.contains("structured_source") {
            try execute("ALTER TABLE exam_questions ADD COLUMN structured_source TEXT NOT NULL DEFAULT 'deterministic_l2';")
        }
        if !existingColumns.contains("canonical_hash") {
            try execute("ALTER TABLE exam_questions ADD COLUMN canonical_hash TEXT;")
        }
        if !existingColumns.contains("text_simhash") {
            try execute("ALTER TABLE exam_questions ADD COLUMN text_simhash TEXT;")
        }
        if !existingColumns.contains("figure_dhashes_json") {
            try execute("ALTER TABLE exam_questions ADD COLUMN figure_dhashes_json TEXT NOT NULL DEFAULT '[]';")
        }
        if !existingColumns.contains("source_kind") {
            try execute("ALTER TABLE exam_questions ADD COLUMN source_kind TEXT NOT NULL DEFAULT 'student_scan';")
        }
        if !existingColumns.contains("book_id") {
            try execute("ALTER TABLE exam_questions ADD COLUMN book_id TEXT;")
        }
        if !existingColumns.contains("book_node_id") {
            try execute("ALTER TABLE exam_questions ADD COLUMN book_node_id TEXT;")
        }
        if !existingColumns.contains("item_role") {
            try execute("ALTER TABLE exam_questions ADD COLUMN item_role TEXT NOT NULL DEFAULT 'exercise';")
        }
        if !existingColumns.contains("difficulty_tier") {
            try execute("ALTER TABLE exam_questions ADD COLUMN difficulty_tier INTEGER;")
        }
        if !existingColumns.contains("source_provenance_json") {
            try execute("ALTER TABLE exam_questions ADD COLUMN source_provenance_json TEXT;")
        }
        if !existingColumns.contains("qa_status") {
            try execute("ALTER TABLE exam_questions ADD COLUMN qa_status TEXT;")
        }
        try execute("CREATE INDEX IF NOT EXISTS idx_exam_questions_canonical ON exam_questions(canonical_hash);")
        try execute("CREATE INDEX IF NOT EXISTS idx_exam_questions_source_kind ON exam_questions(source_kind);")
        try execute("CREATE INDEX IF NOT EXISTS idx_exam_questions_book_node ON exam_questions(book_node_id);")

        // One-time safe deduplication & fingerprint backfill for legacy databases
        try deduplicateExistingBankIfNeeded()
    }

    private func getMetaValue(_ key: String) throws -> String? {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM bank_meta WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return columnText(stmt, 0)
        }
        return nil
    }

    private func setMetaValue(_ key: String, value: String) throws {
        try runStatement("INSERT INTO bank_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;") { stmt in
            bindText(stmt, 1, key)
            bindText(stmt, 2, value)
        }
    }

    /// One-time safe migration: backfills multi-feature fingerprints (canonical_hash, SimHash, figure dHash)
    /// for all existing active questions, clusters duplicates using `ExamQuestionFingerprint.match`,
    /// keeps the richest record per unique question (merging tags/solution/attempts), archives duplicate shells,
    /// and removes orphaned empty sheets.
    private func deduplicateExistingBankIfNeeded() throws {
        if (try? getMetaValue("dedup_v2_done")) == "1" {
            return
        }
        let allActive = try fetchQuestionsInternal(sheetIdFilter: nil)
        guard !allActive.isEmpty else {
            try setMetaValue("dedup_v2_done", value: "1")
            return
        }

        // 1. Compute complete fingerprints (including figure dHashes from saved clean PNGs on disk)
        var fpById: [String: ExamQuestionFingerprint] = [:]
        for q in allActive {
            let dHashes: [UInt64]
            if !q.figureDHashes.isEmpty {
                dHashes = q.figureDHashes
            } else {
                dHashes = q.figures.compactMap { fig -> UInt64? in
                    guard let rel = fig.cleanAssetPath,
                          let cg = loadCGImage(relativePath: rel) else { return nil }
                    return ExamQuestionFingerprint.computeDHash(for: cg)
                }
            }
            fpById[q.id] = ExamQuestionFingerprint(
                stem: q.stem,
                options: q.options,
                precomputedFigureDHashes: dHashes
            )
        }

        // 2. Cluster duplicates (order richest first so each cluster's anchor is already the highest-quality keeper)
        func richnessScore(_ q: ExamBankQuestion) -> Int {
            var s = 0
            if q.userEdited { s += 200 }
            if let sol = q.solution, !sol.isEmpty { s += 80 }
            if let ans = q.answerSummary, !ans.isEmpty { s += 40 }
            if q.latestGradingStatus == .wrong || q.latestGradingStatus == .correct { s += 30 }
            if q.masteryStatus == .mastered { s += 25 }
            if q.rawCropAssetPath != nil { s += 15 }
            s += min(12, q.figures.count * 3)
            if q.structured != nil { s += 5 }
            return s
        }

        let sortedByRichness = allActive.sorted { lhs, rhs in
            let ls = richnessScore(lhs)
            let rs = richnessScore(rhs)
            if ls != rs { return ls > rs }
            return lhs.updatedAt > rhs.updatedAt
        }

        struct Cluster {
            let keeper: ExamBankQuestion
            let keeperFP: ExamQuestionFingerprint
            var duplicates: [ExamBankQuestion] = []
        }

        var clusters: [Cluster] = []
        for q in sortedByRichness {
            guard let fp = fpById[q.id] else { continue }
            var matchedIdx: Int?
            var bestScore: Double = 0
            for (cIdx, cluster) in clusters.enumerated() {
                // Only merge across same subject when both subjects are known
                if !q.subject.isEmpty && !cluster.keeper.subject.isEmpty && q.subject != cluster.keeper.subject {
                    continue
                }
                let res = ExamQuestionFingerprint.match(fp, cluster.keeperFP)
                if res.isMatch && res.score > bestScore {
                    bestScore = res.score
                    matchedIdx = cIdx
                }
            }
            if let idx = matchedIdx {
                clusters[idx].duplicates.append(q)
            } else {
                clusters.append(Cluster(keeper: q, keeperFP: fp))
            }
        }

        let nowISO = Self.isoString(Date())
        try inTransaction {
            for cluster in clusters {
                let keeper = cluster.keeper
                let fp = cluster.keeperFP
                let dHashHexes = fp.figureDHashes.map { ExamQuestionFingerprint.encodeUInt64Hex($0) }

                // Merge any missing metadata from duplicates into keeper
                var mergedTags = keeper.tags
                var mergedMistake = keeper.mistakeReason
                var mergedAnswer = keeper.answerSummary
                var mergedSolution = keeper.solution
                var mergedRawCrop = keeper.rawCropAssetPath
                var mergedGrading = keeper.latestGradingStatus
                var mergedWrongCount = keeper.wrongCount
                var mergedMastery = keeper.masteryStatus

                for dup in cluster.duplicates {
                    for t in dup.tags where !mergedTags.contains(t) { mergedTags.append(t) }
                    if mergedMistake == nil { mergedMistake = dup.mistakeReason }
                    if mergedAnswer == nil { mergedAnswer = dup.answerSummary }
                    if mergedSolution == nil { mergedSolution = dup.solution }
                    if mergedRawCrop == nil { mergedRawCrop = dup.rawCropAssetPath }
                    if mergedGrading == nil { mergedGrading = dup.latestGradingStatus }
                    mergedWrongCount = max(mergedWrongCount, dup.wrongCount)
                    if dup.masteryStatus == .mastered { mergedMastery = .mastered }
                    else if mergedMastery == .normal && dup.masteryStatus == .wrongActive { mergedMastery = .wrongActive }
                }

                let rebuiltKeeperStructured = ExamQuestionStructurer.structure(
                    displayNumber: keeper.displayNumber,
                    questionType: keeper.questionType,
                    stem: keeper.stem,
                    options: keeper.options,
                    passageTitle: keeper.passageTitle,
                    passageContent: keeper.passageContent,
                    questionBox: keeper.questionBounds,
                    figureBoxes: keeper.figures.map(\.box),
                    answerMarks: keeper.answerMarks,
                    answerSummary: mergedAnswer,
                    solution: mergedSolution,
                    source: keeper.userEdited ? .userEdited : .deterministicL2
                ).encodeJSONString()

                try runStatement("""
                UPDATE exam_questions SET
                    canonical_hash = ?,
                    text_simhash = ?,
                    figure_dhashes_json = ?,
                    tags_json = ?,
                    mistake_reason = ?,
                    answer_summary = ?,
                    solution = ?,
                    structured_json = COALESCE(?, structured_json),
                    raw_crop_asset_path = ?,
                    latest_grading_status = ?,
                    wrong_count = ?,
                    mastery_status = ?,
                    updated_at = ?
                WHERE id = ?;
                """) { stmt in
                    bindText(stmt, 1, fp.canonicalHash)
                    bindText(stmt, 2, ExamQuestionFingerprint.encodeUInt64Hex(fp.textSimHash))
                    bindText(stmt, 3, encodeJSON(dHashHexes, fallback: "[]"))
                    bindText(stmt, 4, encodeJSON(mergedTags, fallback: "[]"))
                    bindOptionalText(stmt, 5, mergedMistake)
                    bindOptionalText(stmt, 6, mergedAnswer)
                    bindOptionalText(stmt, 7, mergedSolution)
                    bindOptionalText(stmt, 8, rebuiltKeeperStructured)
                    bindOptionalText(stmt, 9, mergedRawCrop)
                    bindOptionalText(stmt, 10, mergedGrading?.rawValue)
                    sqlite3_bind_int(stmt, 11, Int32(mergedWrongCount))
                    bindText(stmt, 12, mergedMastery.rawValue)
                    bindText(stmt, 13, nowISO)
                    bindText(stmt, 14, keeper.id)
                }

                // Preserve any manual redo attempts from archived duplicates on the surviving keeper
                var nextAttemptNo = max(1, (keeper.attempts.map(\.attemptNo).max() ?? 1)) + 1
                for dup in cluster.duplicates {
                    for att in dup.attempts where att.gradedBy == "parent_redo" || att.attemptNo > 1 {
                        try runStatement("""
                        UPDATE exam_attempts SET question_id = ?, attempt_no = ? WHERE id = ?;
                        """) { stmt in
                            bindText(stmt, 1, keeper.id)
                            sqlite3_bind_int(stmt, 2, Int32(nextAttemptNo))
                            bindText(stmt, 3, att.id)
                        }
                        nextAttemptNo += 1
                    }
                    try runStatement("UPDATE exam_questions SET is_archived = 1, updated_at = ? WHERE id = ?;") { stmt in
                        bindText(stmt, 1, nowISO)
                        bindText(stmt, 2, dup.id)
                    }
                }
            }

            // Clean up orphaned empty sheets that now have zero active questions
            try execute("DELETE FROM exam_sheets WHERE id NOT IN (SELECT DISTINCT sheet_id FROM exam_questions WHERE is_archived = 0);")
            try setMetaValue("dedup_v2_done", value: "1")
        }
    }

    private func loadCGImage(relativePath: String) -> CGImage? {
        let url = assetURL(for: relativePath)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    // A URL-backed CGImage can reopen its file on the next draw. The export draft
    // must keep its own data when a cache entry disappears after preview.
    private nonisolated func exportImage(at path: String) -> CGImage? {
        guard let url = validatedAssetURL(for: path),
              let bytes = try? Data(contentsOf: url),
              let image = Self.decodeExportImage(bytes) else {
            imageCache.cache.removeObject(forKey: path as NSString)
            return nil
        }
        return image
    }

    private nonisolated static func decodeExportImage(_ bytes: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
              ), CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return nil }
        return image
    }

    private func findSheetId(bySourceImageSha256 sha: String) throws -> String? {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT id FROM exam_sheets WHERE source_image_sha256 = ? ORDER BY updated_at DESC LIMIT 1;",
            -1, &stmt, nil
        ) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, sha)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return columnText(stmt, 0)
        }
        return nil
    }

    private func tableColumnNames(table: String) throws -> Set<String> {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ExamQuestionBankError.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        var cols: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = columnText(stmt, 1) {
                cols.insert(name)
            }
        }
        return cols
    }

    // MARK: - Auto-Save Scanned Sheet (Idempotent Upsert)

    /// Automatically saves an entire scanned/graded exam sheet and EVERY question (right, wrong, or ungraded),
    /// preserving the dewarped page, per-question handwritten original crop, cleaned figures, clean stem,
    /// answer/solution, and attempt #1. Re-running on the same `sheetId` upserts cleanly without creating duplicates.
    public func saveScannedSheet(
        sheetId: String,
        title: String,
        page: ExamCropPage,
        regions: [ExamRegion],
        document: ExamExtractedDocument,
        existingQuestionIdBySourceId: [String: String] = [:],
        sourceImageSha256: String? = nil
    ) throws -> ExamBankSaveSheetResult {
        _ = try ensureOpen()
        let nowISO = Self.isoString(Date())
        let todayDate = Self.localDateString(Date())

        // Decode full-resolution upright/dewarped image ONCE for this sheet
        let fullImage = page.image
        let pageAsset = try storeImageAsset(fullImage, kind: "sheet_preprocessed", format: .jpeg(quality: 0.85))
        let resolvedSourceSha = sourceImageSha256 ?? page.sourceImageSha256
        let subject = document.subjectName ?? ""
        let gradeStage = document.departmentName ?? ""
        let costFen = Int(((document.estimatedCostYuan ?? 0) * 100.0).rounded())

        // Step A: Sheet-level exact dedup via original pre-dewarp photo SHA-256
        let matchedSheetBySourceSha: String? = try resolvedSourceSha.flatMap { try findSheetId(bySourceImageSha256: $0) }
        let existingSheetExists = (try queryInt("SELECT COUNT(*) FROM exam_sheets WHERE id = ?;", textParam: sheetId)) > 0
        let isSameSourcePhoto = (matchedSheetBySourceSha != nil) || existingSheetExists
        let effectiveSheetId = matchedSheetBySourceSha ?? sheetId

        // Load existing questions in this sheet AND across the whole bank for multi-feature fingerprint deduplication
        let allActiveQuestions = try fetchQuestionsInternal(sheetIdFilter: nil)
        let existingInSheet = allActiveQuestions.filter { $0.sheetId == effectiveSheetId }
        let existingFPById: [String: ExamQuestionFingerprint] = Dictionary(
            uniqueKeysWithValues: allActiveQuestions.map { eq in
                (
                    eq.id,
                    ExamQuestionFingerprint(
                        stem: eq.stem,
                        options: eq.options,
                        storedCanonicalHash: eq.canonicalHash,
                        storedSimHash: eq.textSimHash,
                        storedFigureDHashes: eq.figureDHashes
                    )
                )
            }
        )

        var matchedExistingIds: Set<String> = []
        var idMapping: [String: String] = [:]

        // Pre-render all per-question raw handwritten crops, cleaned figures, and perceptual dHashes before opening SQLite transaction
        struct PreparedQuestionRow {
            let sourceId: String
            let bankId: String
            let existing: ExamBankQuestion?
            let isCrossPhotoAttempt: Bool
            let fingerprint: ExamQuestionFingerprint
            let orderIndex: Int
            let question: ExamExtractedQuestion
            let region: ExamRegion?
            let rawCropPath: String?
            let figures: [ExamBankFigureAsset]
        }

        var preparedRows: [PreparedQuestionRow] = []
        var crossSheetHitCounts: [String: Int] = [:]

        for (idx, q) in document.questions.enumerated() {
            let matchedRegion: ExamRegion? = {
                if let rIdx = ExamRegionMatcher.matchRegionIndex(for: q, in: regions, allQuestions: document.questions) {
                    return regions[rIdx]
                }
                if let box = q.questionBox {
                    return ExamRegion(
                        number: ExamRegionMatcher.leadingQuestionNumber(from: q.number) ?? (idx + 1),
                        bounds: box.cgRect
                    )
                }
                return nil
            }()

            // Crop original handwritten question image (preserves student work + teacher marks!)
            var rawCropPath: String?
            if let r = matchedRegion {
                rawCropPath = try autoreleasepool {
                    guard let cropImg = Self.cropRegionImage(r, from: fullImage) else { return nil }
                    return try storeImageAsset(cropImg, kind: "question_raw_crop", format: .jpeg(quality: 0.88)).relativePath
                }
            }

            // Crop, whiten, and compute perceptual dHash for each associated figure
            var figAssets: [ExamBankFigureAsset] = []
            var figDHashes: [UInt64] = []
            for box in q.figureBoxes {
                let (cleanPath, dHash): (String?, UInt64?) = try autoreleasepool {
                    guard let rawFig = ExamDocumentExporter.cropFigure(box, from: fullImage) else { return (nil, nil) }
                    let cleaned = ExamFigureCleaner.clean(
                        rawFig,
                        options: ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: true, autoTrimWhiteMargins: true)
                    )
                    let hash = ExamQuestionFingerprint.computeDHash(for: cleaned)
                    let path = try storeImageAsset(cleaned, kind: "figure_clean", format: .png).relativePath
                    return (path, hash)
                }
                if let dHash { figDHashes.append(dHash) }
                figAssets.append(ExamBankFigureAsset(box: box, cleanAssetPath: cleanPath))
            }

            let fp = ExamQuestionFingerprint(
                stem: q.stem,
                options: q.options,
                precomputedFigureDHashes: figDHashes
            )

            // Match order: (1) explicit id mapping, (2) same-sheet overlap/fingerprint, (3) cross-bank multi-feature fingerprint
            var matchedExisting: ExamBankQuestion?
            var matchedInSameSheet = false

            if let mappedId = existingQuestionIdBySourceId[q.id],
               let found = allActiveQuestions.first(where: { $0.id == mappedId && !matchedExistingIds.contains($0.id) }) {
                matchedExisting = found
                matchedInSameSheet = (found.sheetId == effectiveSheetId)
            }
            if matchedExisting == nil, !existingInSheet.isEmpty {
                // First try fingerprint match inside the same sheet
                var bestSameSheet: (ExamBankQuestion, Double)?
                for cand in existingInSheet where !matchedExistingIds.contains(cand.id) {
                    if let candFP = existingFPById[cand.id] {
                        let m = ExamQuestionFingerprint.match(fp, candFP)
                        if m.isMatch, bestSameSheet == nil || m.score > bestSameSheet!.1 {
                            bestSameSheet = (cand, m.score)
                        }
                    }
                }
                if let bestSameSheet {
                    matchedExisting = bestSameSheet.0
                    matchedInSameSheet = true
                } else if let qBox = q.questionBox?.cgRect {
                    matchedExisting = existingInSheet
                        .filter { !matchedExistingIds.contains($0.id) }
                        .compactMap { cand -> (ExamBankQuestion, CGFloat)? in
                            guard let cBox = cand.questionBounds?.cgRect else { return nil }
                            let score = ExamRegionMatcher.overlapScore(between: qBox, and: cBox)
                            return score >= 0.35 ? (cand, score) : nil
                        }
                        .max(by: { $0.1 < $1.1 })?.0
                    matchedInSameSheet = (matchedExisting != nil)
                }
            }
            if matchedExisting == nil, isSameSourcePhoto, idx < existingInSheet.count {
                let fallback = existingInSheet[idx]
                if !matchedExistingIds.contains(fallback.id) && existingInSheet.count == document.questions.count {
                    matchedExisting = fallback
                    matchedInSameSheet = true
                }
            }

            // Step B: Cross-bank multi-feature fingerprint matching (handles camera re-shoots & repeated questions across papers!)
            if matchedExisting == nil {
                var bestCross: (ExamBankQuestion, Double)?
                for cand in allActiveQuestions where !matchedExistingIds.contains(cand.id) {
                    if !subject.isEmpty && !cand.subject.isEmpty && subject != cand.subject {
                        continue
                    }
                    guard let candFP = existingFPById[cand.id] else { continue }
                    let m = ExamQuestionFingerprint.match(fp, candFP)
                    if m.isMatch, bestCross == nil || m.score > bestCross!.1 {
                        bestCross = (cand, m.score)
                    }
                }
                if let bestCross {
                    matchedExisting = bestCross.0
                    matchedInSameSheet = (bestCross.0.sheetId == effectiveSheetId)
                    crossSheetHitCounts[bestCross.0.sheetId, default: 0] += 1
                }
            }

            let bankId = matchedExisting?.id ?? UUID().uuidString
            matchedExistingIds.insert(bankId)
            idMapping[q.id] = bankId

            // If we matched an existing bank question from a DIFFERENT source photo, record a new redo/re-shoot attempt!
            let isCrossPhotoAttempt = (matchedExisting != nil) && !isSameSourcePhoto && !matchedInSameSheet

            preparedRows.append(PreparedQuestionRow(
                sourceId: q.id,
                bankId: bankId,
                existing: matchedExisting,
                isCrossPhotoAttempt: isCrossPhotoAttempt,
                fingerprint: fp,
                orderIndex: idx,
                question: q,
                region: matchedRegion,
                rawCropPath: rawCropPath ?? matchedExisting?.rawCropAssetPath,
                figures: figAssets.isEmpty ? (matchedExisting?.figures ?? []) : figAssets
            ))
        }

        // Step C: Whole-sheet re-shoot detection (>= 60% of questions match one existing sheet)
        let totalQ = preparedRows.count
        let topCrossSheet = crossSheetHitCounts.max(by: { $0.value < $1.value })
        let isReshootSheet: Bool = {
            guard !isSameSourcePhoto, totalQ > 0, let top = topCrossSheet else { return false }
            let ratio = Double(top.value) / Double(totalQ)
            if totalQ <= 2 { return top.value == totalQ }
            return top.value >= 2 && ratio >= 0.60
        }()

        let insertedCount = preparedRows.filter { $0.existing == nil }.count
        let mergedCount = preparedRows.count - insertedCount
        let needsSheetUpsert = isSameSourcePhoto || insertedCount > 0 || !isReshootSheet

        // Write atomically in a single SQLite transaction
        try inTransaction {
            // 1. Upsert exam_sheets (skip creating an empty duplicate sheet shell if 100% of questions merged into existing bank questions)
            if needsSheetUpsert {
                try runStatement("""
                INSERT INTO exam_sheets (
                    id, title, exam_date, subject, grade_stage, preprocessed_image_path,
                    image_sha256, source_image_sha256, engine_mode, estimated_cost_fen, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    subject = CASE WHEN excluded.subject != '' THEN excluded.subject ELSE exam_sheets.subject END,
                    grade_stage = CASE WHEN excluded.grade_stage != '' THEN excluded.grade_stage ELSE exam_sheets.grade_stage END,
                    preprocessed_image_path = excluded.preprocessed_image_path,
                    image_sha256 = excluded.image_sha256,
                    source_image_sha256 = COALESCE(excluded.source_image_sha256, exam_sheets.source_image_sha256),
                    engine_mode = excluded.engine_mode,
                    estimated_cost_fen = MAX(exam_sheets.estimated_cost_fen, excluded.estimated_cost_fen),
                    updated_at = excluded.updated_at;
                """) { stmt in
                    bindText(stmt, 1, effectiveSheetId)
                    bindText(stmt, 2, title)
                    bindText(stmt, 3, todayDate)
                    bindText(stmt, 4, subject)
                    bindText(stmt, 5, gradeStage)
                    bindOptionalText(stmt, 6, pageAsset.relativePath)
                    bindText(stmt, 7, pageAsset.sha256)
                    bindOptionalText(stmt, 8, resolvedSourceSha)
                    bindText(stmt, 9, document.modelId)
                    sqlite3_bind_int(stmt, 10, Int32(costFen))
                    bindText(stmt, 11, nowISO)
                    bindText(stmt, 12, nowISO)
                }
            }

            // 2. Upsert passages for this sheet
            var passageIdMap: [String: String] = [:]
            if needsSheetUpsert {
                for p in document.passages {
                    let scopedId = "\(effectiveSheetId)_\(p.id)"
                    passageIdMap[p.id] = scopedId
                    try runStatement("""
                    INSERT INTO exam_passages (id, sheet_id, title, content)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET title = excluded.title, content = excluded.content;
                    """) { stmt in
                        bindText(stmt, 1, scopedId)
                        bindText(stmt, 2, effectiveSheetId)
                        bindText(stmt, 3, p.title)
                        bindText(stmt, 4, p.content)
                    }
                }
            }

            // 3. Upsert every question & its attempt record
            for row in preparedRows {
                let q = row.question
                let existing = row.existing
                let preserveManualText = (existing?.userEdited == true)
                let targetSheetId = existing?.sheetId ?? effectiveSheetId

                let finalNumber = preserveManualText ? (existing?.displayNumber ?? q.number) : q.number
                let finalType = preserveManualText ? (existing?.questionType ?? q.type) : q.type
                let finalStem = preserveManualText ? (existing?.stem ?? q.stem) : q.stem
                let finalOptions = preserveManualText ? (existing?.options ?? q.options) : q.options
                let finalAnswerSummary = q.answerSummary ?? existing?.answerSummary
                let finalSolution = q.solution ?? existing?.solution
                let finalGrading = q.gradingStatus ?? existing?.latestGradingStatus
                let finalMarks = q.answerMarks.isEmpty ? (existing?.answerMarks ?? []) : q.answerMarks
                let finalOCR = q.ocrRawJSON ?? existing?.ocrRawJSON
                let scopedPassageId = q.passageId.flatMap { passageIdMap[$0] } ?? existing?.passageId

                let mastery: ExamMasteryStatus
                if row.isCrossPhotoAttempt, let newGrading = q.gradingStatus {
                    if newGrading == .correct && existing?.masteryStatus == .wrongActive {
                        mastery = .mastered
                    } else if newGrading == .wrong {
                        mastery = .wrongActive
                    } else {
                        mastery = existing?.masteryStatus ?? .normal
                    }
                } else if let existing, existing.masteryStatus == .mastered {
                    mastery = .mastered
                } else if finalGrading == .wrong {
                    mastery = .wrongActive
                } else {
                    mastery = existing?.masteryStatus ?? .normal
                }

                let wrongCount: Int
                if let existing {
                    if row.isCrossPhotoAttempt && q.gradingStatus == .wrong {
                        wrongCount = existing.wrongCount + 1
                    } else {
                        wrongCount = (finalGrading == .wrong && existing.wrongCount == 0) ? 1 : existing.wrongCount
                    }
                } else {
                    wrongCount = (finalGrading == .wrong) ? 1 : 0
                }

                let practiceCount: Int = {
                    guard let existing else { return 0 }
                    return row.isCrossPhotoAttempt ? (existing.practiceCount + 1) : existing.practiceCount
                }()

                let qBounds = row.region.map { ExamNormalizedBox(rect: $0.bounds) } ?? q.questionBox ?? existing?.questionBounds
                let contBounds = row.region?.continuationBounds.map { ExamNormalizedBox(rect: $0) } ?? existing?.continuationBounds

                let passageMeta = q.passageId.flatMap { pid in document.passages.first(where: { $0.id == pid }) }
                let structuredSource: ExamStructuredSource = preserveManualText
                    ? .userEdited
                    : (q.structured?.source ?? .deterministicL2)
                let finalStructured = ExamQuestionStructurer.structure(
                    displayNumber: finalNumber,
                    sectionTitle: q.sectionTitle,
                    questionType: finalType,
                    stem: finalStem,
                    options: finalOptions,
                    passageTitle: passageMeta?.title ?? existing?.passageTitle,
                    passageContent: passageMeta?.content ?? existing?.passageContent,
                    questionBox: qBounds,
                    figureBoxes: row.figures.map(\.box),
                    answerMarks: finalMarks,
                    answerSummary: finalAnswerSummary,
                    solution: finalSolution,
                    source: structuredSource
                )
                let finalStructuredJSON = finalStructured.encodeJSONString()
                let finalDHashes = row.fingerprint.figureDHashes.isEmpty
                    ? (existing?.figureDHashes ?? [])
                    : row.fingerprint.figureDHashes
                let dHashHexes = finalDHashes.map { ExamQuestionFingerprint.encodeUInt64Hex($0) }

                try runStatement("""
                INSERT INTO exam_questions (
                    id, sheet_id, passage_id, order_index, display_number, subject, grade_stage,
                    question_type, stem, options_json, question_bounds_json, continuation_bounds_json,
                    raw_crop_asset_path, figures_json, answer_summary, solution, ocr_raw_json,
                    structured_json, structured_source,
                    canonical_hash, text_simhash, figure_dhashes_json,
                    latest_grading_status, answer_marks_json, mastery_status, wrong_count, practice_count,
                    mistake_reason, tags_json, user_edited, is_archived, revision, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    passage_id = COALESCE(excluded.passage_id, exam_questions.passage_id),
                    display_number = excluded.display_number,
                    subject = CASE WHEN excluded.subject != '' THEN excluded.subject ELSE exam_questions.subject END,
                    grade_stage = CASE WHEN excluded.grade_stage != '' THEN excluded.grade_stage ELSE exam_questions.grade_stage END,
                    question_type = excluded.question_type,
                    stem = excluded.stem,
                    options_json = excluded.options_json,
                    question_bounds_json = COALESCE(excluded.question_bounds_json, exam_questions.question_bounds_json),
                    continuation_bounds_json = COALESCE(excluded.continuation_bounds_json, exam_questions.continuation_bounds_json),
                    raw_crop_asset_path = COALESCE(excluded.raw_crop_asset_path, exam_questions.raw_crop_asset_path),
                    figures_json = CASE WHEN excluded.figures_json != '[]' THEN excluded.figures_json ELSE exam_questions.figures_json END,
                    answer_summary = COALESCE(excluded.answer_summary, exam_questions.answer_summary),
                    solution = COALESCE(excluded.solution, exam_questions.solution),
                    ocr_raw_json = COALESCE(excluded.ocr_raw_json, exam_questions.ocr_raw_json),
                    structured_json = excluded.structured_json,
                    structured_source = excluded.structured_source,
                    canonical_hash = excluded.canonical_hash,
                    text_simhash = excluded.text_simhash,
                    figure_dhashes_json = CASE WHEN excluded.figure_dhashes_json != '[]' THEN excluded.figure_dhashes_json ELSE exam_questions.figure_dhashes_json END,
                    latest_grading_status = COALESCE(excluded.latest_grading_status, exam_questions.latest_grading_status),
                    answer_marks_json = CASE WHEN excluded.answer_marks_json != '[]' THEN excluded.answer_marks_json ELSE exam_questions.answer_marks_json END,
                    mastery_status = excluded.mastery_status,
                    wrong_count = excluded.wrong_count,
                    practice_count = excluded.practice_count,
                    revision = exam_questions.revision + 1,
                    updated_at = excluded.updated_at;
                """) { stmt in
                    bindText(stmt, 1, row.bankId)
                    bindText(stmt, 2, targetSheetId)
                    bindOptionalText(stmt, 3, scopedPassageId)
                    sqlite3_bind_int(stmt, 4, Int32(existing?.orderIndex ?? row.orderIndex))
                    bindText(stmt, 5, finalNumber)
                    bindText(stmt, 6, subject)
                    bindText(stmt, 7, gradeStage)
                    bindText(stmt, 8, finalType)
                    bindText(stmt, 9, finalStem)
                    bindText(stmt, 10, encodeJSON(finalOptions, fallback: "[]"))
                    bindOptionalText(stmt, 11, qBounds.flatMap { encodeOptionalJSON($0) })
                    bindOptionalText(stmt, 12, contBounds.flatMap { encodeOptionalJSON($0) })
                    bindOptionalText(stmt, 13, row.rawCropPath)
                    bindText(stmt, 14, encodeJSON(row.figures, fallback: "[]"))
                    bindOptionalText(stmt, 15, finalAnswerSummary)
                    bindOptionalText(stmt, 16, finalSolution)
                    bindOptionalText(stmt, 17, finalOCR)
                    bindOptionalText(stmt, 18, finalStructuredJSON)
                    bindText(stmt, 19, finalStructured.source.rawValue)
                    bindText(stmt, 20, row.fingerprint.canonicalHash)
                    bindText(stmt, 21, ExamQuestionFingerprint.encodeUInt64Hex(row.fingerprint.textSimHash))
                    bindText(stmt, 22, encodeJSON(dHashHexes, fallback: "[]"))
                    bindOptionalText(stmt, 23, finalGrading?.rawValue)
                    bindText(stmt, 24, encodeJSON(finalMarks, fallback: "[]"))
                    bindText(stmt, 25, mastery.rawValue)
                    sqlite3_bind_int(stmt, 26, Int32(wrongCount))
                    sqlite3_bind_int(stmt, 27, Int32(practiceCount))
                    bindOptionalText(stmt, 28, existing?.mistakeReason)
                    bindText(stmt, 29, encodeJSON(existing?.tags ?? [], fallback: "[]"))
                    sqlite3_bind_int(stmt, 30, preserveManualText ? 1 : 0)
                    sqlite3_bind_int(stmt, 31, Int32(existing?.revision ?? 1))
                    bindText(stmt, 32, nowISO)
                    bindText(stmt, 33, nowISO)
                }

                // 4. Attempt handling:
                // - Same source photo re-scan -> upsert Attempt #1 in place (no inflated attempt count)
                // - Different source photo matching an existing question (camera re-shoot / redo) -> append Attempt #N!
                if row.isCrossPhotoAttempt {
                    let nextNo = try queryInt("SELECT COALESCE(MAX(attempt_no), 0) + 1 FROM exam_attempts WHERE question_id = ?;", textParam: row.bankId)
                    let attemptStatus = q.gradingStatus?.rawValue ?? "ungraded"
                    let gradedBy = q.gradingStatus == nil ? "reshoot_ungraded" : document.modelId
                    try runStatement("""
                    INSERT INTO exam_attempts (
                        id, question_id, attempt_no, source_crop_asset_path, handwritten_text,
                        grading_status, answer_marks_json, mistake_reason, graded_by, attempted_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?, ?);
                    """) { stmt in
                        bindText(stmt, 1, UUID().uuidString)
                        bindText(stmt, 2, row.bankId)
                        sqlite3_bind_int(stmt, 3, Int32(nextNo))
                        bindOptionalText(stmt, 4, row.rawCropPath)
                        bindOptionalText(stmt, 5, q.handwrittenText)
                        bindText(stmt, 6, attemptStatus)
                        bindText(stmt, 7, encodeJSON(q.answerMarks, fallback: "[]"))
                        bindText(stmt, 8, gradedBy)
                        bindText(stmt, 9, nowISO)
                    }
                } else {
                    let attemptId = "\(row.bankId)_attempt_1"
                    let attemptStatus = finalGrading?.rawValue ?? "ungraded"
                    let gradedBy = finalGrading == nil ? "ungraded" : document.modelId
                    try runStatement("""
                    INSERT INTO exam_attempts (
                        id, question_id, attempt_no, source_crop_asset_path, handwritten_text,
                        grading_status, answer_marks_json, mistake_reason, graded_by, attempted_at
                    ) VALUES (?, ?, 1, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        source_crop_asset_path = COALESCE(excluded.source_crop_asset_path, exam_attempts.source_crop_asset_path),
                        handwritten_text = COALESCE(excluded.handwritten_text, exam_attempts.handwritten_text),
                        grading_status = CASE WHEN excluded.grading_status != 'ungraded' THEN excluded.grading_status ELSE exam_attempts.grading_status END,
                        answer_marks_json = CASE WHEN excluded.answer_marks_json != '[]' THEN excluded.answer_marks_json ELSE exam_attempts.answer_marks_json END,
                        graded_by = CASE WHEN excluded.graded_by != 'ungraded' THEN excluded.graded_by ELSE exam_attempts.graded_by END;
                    """) { stmt in
                        bindText(stmt, 1, attemptId)
                        bindText(stmt, 2, row.bankId)
                        bindOptionalText(stmt, 3, row.rawCropPath)
                        bindOptionalText(stmt, 4, q.handwrittenText)
                        bindText(stmt, 5, attemptStatus)
                        bindText(stmt, 6, encodeJSON(finalMarks, fallback: "[]"))
                        bindOptionalText(stmt, 7, existing?.mistakeReason)
                        bindText(stmt, 8, gradedBy)
                        bindText(stmt, 9, nowISO)
                    }
                }
            }
        }

        return ExamBankSaveSheetResult(
            sheetId: isReshootSheet ? (topCrossSheet?.key ?? effectiveSheetId) : effectiveSheetId,
            questionIdBySourceId: idMapping,
            savedCount: preparedRows.count,
            insertedCount: insertedCount,
            mergedCount: mergedCount,
            isReusedSheet: isSameSourcePhoto,
            isReshootSheet: isReshootSheet
        )
    }

    // MARK: - Incremental Updates (Single-Question Grading, Manual Grading, Edits, Redo Practice)

    public func updateQuestionGrading(
        questionId: String,
        gradingStatus: ExamGradingStatus,
        answerMarks: [ExamAnswerMark],
        answerSummary: String?,
        solution: String?,
        gradedBy: String,
        additionalCostFen: Int = 0
    ) throws {
        _ = try ensureOpen()
        let nowISO = Self.isoString(Date())
        let mastery: ExamMasteryStatus = (gradingStatus == .wrong) ? .wrongActive : .normal

        let existing = try fetchQuestionByIdInternal(questionId)
        let refreshedStructuredJSON: String? = existing.map { q in
            ExamQuestionStructurer.structure(
                displayNumber: q.displayNumber,
                questionType: q.questionType,
                stem: q.stem,
                options: q.options,
                passageTitle: q.passageTitle,
                passageContent: q.passageContent,
                questionBox: q.questionBounds,
                figureBoxes: q.figures.map(\.box),
                answerMarks: answerMarks.isEmpty ? q.answerMarks : answerMarks,
                answerSummary: answerSummary ?? q.answerSummary,
                solution: solution ?? q.solution,
                source: q.userEdited ? .userEdited : .deterministicL2
            ).encodeJSONString()
        } ?? nil

        try inTransaction {
            try runStatement("""
            UPDATE exam_questions SET
                latest_grading_status = ?,
                answer_marks_json = CASE WHEN ? != '[]' THEN ? ELSE answer_marks_json END,
                answer_summary = COALESCE(?, answer_summary),
                solution = COALESCE(?, solution),
                structured_json = COALESCE(?, structured_json),
                mastery_status = CASE WHEN mastery_status = 'mastered' AND ? != 'wrong' THEN 'mastered' ELSE ? END,
                wrong_count = CASE WHEN ? = 'wrong' AND wrong_count = 0 THEN 1 ELSE wrong_count END,
                revision = revision + 1,
                updated_at = ?
            WHERE id = ?;
            """) { stmt in
                let marksStr = encodeJSON(answerMarks, fallback: "[]")
                bindText(stmt, 1, gradingStatus.rawValue)
                bindText(stmt, 2, marksStr)
                bindText(stmt, 3, marksStr)
                bindOptionalText(stmt, 4, answerSummary)
                bindOptionalText(stmt, 5, solution)
                bindOptionalText(stmt, 6, refreshedStructuredJSON)
                bindText(stmt, 7, gradingStatus.rawValue)
                bindText(stmt, 8, mastery.rawValue)
                bindText(stmt, 9, gradingStatus.rawValue)
                bindText(stmt, 10, nowISO)
                bindText(stmt, 11, questionId)
            }

            let attemptId = "\(questionId)_attempt_1"
            try runStatement("""
            UPDATE exam_attempts SET
                grading_status = ?,
                answer_marks_json = CASE WHEN ? != '[]' THEN ? ELSE answer_marks_json END,
                graded_by = ?
            WHERE id = ?;
            """) { stmt in
                let marksStr = encodeJSON(answerMarks, fallback: "[]")
                bindText(stmt, 1, gradingStatus.rawValue)
                bindText(stmt, 2, marksStr)
                bindText(stmt, 3, marksStr)
                bindText(stmt, 4, gradedBy)
                bindText(stmt, 5, attemptId)
            }

            if additionalCostFen > 0 {
                try runStatement("""
                UPDATE exam_sheets SET
                    estimated_cost_fen = estimated_cost_fen + ?,
                    updated_at = ?
                WHERE id = (SELECT sheet_id FROM exam_questions WHERE id = ?);
                """) { stmt in
                    sqlite3_bind_int(stmt, 1, Int32(additionalCostFen))
                    bindText(stmt, 2, nowISO)
                    bindText(stmt, 3, questionId)
                }
            }
        }
    }

    public func updateMistakeReason(questionId: String, reason: String?) throws {
        _ = try ensureOpen()
        let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (trimmed?.isEmpty == true) ? nil : trimmed
        try runStatement("""
        UPDATE exam_questions SET mistake_reason = ?, revision = revision + 1, updated_at = ?
        WHERE id = ?;
        """) { stmt in
            bindOptionalText(stmt, 1, normalized)
            bindText(stmt, 2, Self.isoString(Date()))
            bindText(stmt, 3, questionId)
        }
    }

    public func updateQuestionEdits(
        questionId: String,
        displayNumber: String,
        questionType: String,
        stem: String,
        options: [String],
        answerSummary: String?,
        solution: String?,
        mistakeReason: String?,
        tags: [String]
    ) throws {
        _ = try ensureOpen()
        let nowISO = Self.isoString(Date())
        let existing = try fetchQuestionByIdInternal(questionId)
        let rebuiltStructured = ExamQuestionStructurer.structure(
            displayNumber: displayNumber,
            questionType: questionType,
            stem: stem,
            options: options,
            passageTitle: existing?.passageTitle,
            passageContent: existing?.passageContent,
            questionBox: existing?.questionBounds,
            figureBoxes: existing?.figures.map(\.box) ?? [],
            answerMarks: existing?.answerMarks ?? [],
            answerSummary: answerSummary,
            solution: solution,
            source: .userEdited
        )
        let rebuiltJSON = rebuiltStructured.encodeJSONString()
        let updatedFP = ExamQuestionFingerprint(
            stem: stem,
            options: options,
            precomputedFigureDHashes: existing?.figureDHashes ?? []
        )

        try runStatement("""
        UPDATE exam_questions SET
            display_number = ?,
            question_type = ?,
            stem = ?,
            options_json = ?,
            answer_summary = ?,
            solution = ?,
            structured_json = ?,
            structured_source = ?,
            canonical_hash = ?,
            text_simhash = ?,
            mistake_reason = ?,
            tags_json = ?,
            user_edited = 1,
            revision = revision + 1,
            updated_at = ?
        WHERE id = ?;
        """) { stmt in
            bindText(stmt, 1, displayNumber)
            bindText(stmt, 2, questionType)
            bindText(stmt, 3, stem)
            bindText(stmt, 4, encodeJSON(options, fallback: "[]"))
            bindOptionalText(stmt, 5, answerSummary)
            bindOptionalText(stmt, 6, solution)
            bindOptionalText(stmt, 7, rebuiltJSON)
            bindText(stmt, 8, ExamStructuredSource.userEdited.rawValue)
            bindText(stmt, 9, updatedFP.canonicalHash)
            bindText(stmt, 10, ExamQuestionFingerprint.encodeUInt64Hex(updatedFP.textSimHash))
            bindOptionalText(stmt, 11, mistakeReason)
            bindText(stmt, 12, encodeJSON(tags, fallback: "[]"))
            bindText(stmt, 13, nowISO)
            bindText(stmt, 14, questionId)
        }
    }

    /// Records a redo practice attempt from the Question Bank (e.g. child redid a wrong question and mastered it!).
    public func recordRedoAttempt(
        questionId: String,
        isCorrect: Bool,
        mistakeReason: String? = nil
    ) throws {
        _ = try ensureOpen()
        let nowISO = Self.isoString(Date())
        try inTransaction {
            let nextNo = try queryInt("SELECT COALESCE(MAX(attempt_no), 0) + 1 FROM exam_attempts WHERE question_id = ?;", textParam: questionId)
            let newStatus: ExamGradingStatus = isCorrect ? .correct : .wrong
            let newMastery: ExamMasteryStatus = isCorrect ? .mastered : .wrongActive

            try runStatement("""
            INSERT INTO exam_attempts (
                id, question_id, attempt_no, source_crop_asset_path, handwritten_text,
                grading_status, answer_marks_json, mistake_reason, graded_by, attempted_at
            ) VALUES (?, ?, ?, NULL, NULL, ?, '[]', ?, 'parent_redo', ?);
            """) { stmt in
                bindText(stmt, 1, UUID().uuidString)
                bindText(stmt, 2, questionId)
                sqlite3_bind_int(stmt, 3, Int32(nextNo))
                bindText(stmt, 4, newStatus.rawValue)
                bindOptionalText(stmt, 5, mistakeReason)
                bindText(stmt, 6, nowISO)
            }

            try runStatement("""
            UPDATE exam_questions SET
                latest_grading_status = ?,
                mastery_status = ?,
                wrong_count = wrong_count + ?,
                practice_count = practice_count + 1,
                mistake_reason = COALESCE(?, mistake_reason),
                revision = revision + 1,
                updated_at = ?
            WHERE id = ?;
            """) { stmt in
                bindText(stmt, 1, newStatus.rawValue)
                bindText(stmt, 2, newMastery.rawValue)
                sqlite3_bind_int(stmt, 3, isCorrect ? 0 : 1)
                bindOptionalText(stmt, 4, mistakeReason)
                bindText(stmt, 5, nowISO)
                bindText(stmt, 6, questionId)
            }
        }
    }

    public func deleteQuestion(id: String) throws {
        _ = try ensureOpen()
        try runStatement("UPDATE exam_questions SET is_archived = 1, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, Self.isoString(Date()))
            bindText(stmt, 2, id)
        }
    }

    // MARK: - Queries & Cross-Sheet A4 Export Bridge

    public func loadStats(includeUnpracticedWorkbook: Bool = false) throws -> ExamBankStats {
        _ = try ensureOpen()
        let scope = includeUnpracticedWorkbook ? "1=1" : "(source_kind != 'workbook_canonical' OR practice_count > 0)"
        let total = try queryInt("SELECT COUNT(*) FROM exam_questions WHERE is_archived = 0 AND \(scope);")
        let wrongActive = try queryInt("SELECT COUNT(*) FROM exam_questions WHERE is_archived = 0 AND \(scope) AND mastery_status = 'wrong_active';")
        let correct = try queryInt("SELECT COUNT(*) FROM exam_questions WHERE is_archived = 0 AND \(scope) AND latest_grading_status = 'correct';")
        let ungraded = try queryInt("SELECT COUNT(*) FROM exam_questions WHERE is_archived = 0 AND \(scope) AND (latest_grading_status IS NULL OR latest_grading_status = 'unanswered');")
        let mastered = try queryInt("SELECT COUNT(*) FROM exam_questions WHERE is_archived = 0 AND \(scope) AND mastery_status = 'mastered';")
        let sheets = try queryInt("SELECT COUNT(DISTINCT sheet_id) FROM exam_questions WHERE is_archived = 0 AND \(scope);")

        var subjects: [String] = []
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT DISTINCT subject FROM exam_questions WHERE is_archived = 0 AND \(scope) AND subject != '' ORDER BY subject;",
            -1, &stmt, nil
        ) == SQLITE_OK, let stmt else {
            return ExamBankStats(
                totalQuestions: total,
                wrongActiveCount: wrongActive,
                correctCount: correct,
                ungradedCount: ungraded,
                masteredCount: mastered,
                sheetCount: sheets,
                subjects: []
            )
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let s = columnText(stmt, 0), !s.isEmpty {
                subjects.append(s)
            }
        }

        return ExamBankStats(
            totalQuestions: total,
            wrongActiveCount: wrongActive,
            correctCount: correct,
            ungradedCount: ungraded,
            masteredCount: mastered,
            sheetCount: sheets,
            subjects: subjects
        )
    }

    public func loadBookSources() throws -> [ExamBookSource] {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT id, title, publisher, edition, subject, grade_stage, semester, main_pdf_sha256, answer_pdf_sha256, created_at FROM book_sources ORDER BY created_at DESC;",
            -1, &stmt, nil
        ) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var list: [ExamBookSource] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            list.append(ExamBookSource(
                id: columnText(stmt, 0) ?? "",
                title: columnText(stmt, 1) ?? "",
                publisher: columnText(stmt, 2) ?? "",
                edition: columnText(stmt, 3) ?? "",
                subject: columnText(stmt, 4) ?? "",
                gradeStage: columnText(stmt, 5) ?? "",
                semester: columnText(stmt, 6) ?? "",
                mainPdfSha256: columnText(stmt, 7),
                answerPdfSha256: columnText(stmt, 8),
                createdAt: Self.parseISO(columnText(stmt, 9)) ?? Date()
            ))
        }
        return list
    }

    public func loadBookNodes(bookId: String) throws -> [ExamBookNode] {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "SELECT id, book_id, parent_id, node_type, sort_order, title, printed_page_start, printed_page_end, answer_page_start, answer_page_end FROM book_nodes WHERE book_id = ? ORDER BY sort_order ASC;",
            -1, &stmt, nil
        ) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, bookId)
        var list: [ExamBookNode] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            func optInt(_ idx: Int32) -> Int? {
                sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, idx))
            }
            list.append(ExamBookNode(
                id: columnText(stmt, 0) ?? "",
                bookId: columnText(stmt, 1) ?? "",
                parentId: columnText(stmt, 2),
                nodeType: columnText(stmt, 3) ?? "lesson",
                sortOrder: Int(sqlite3_column_int(stmt, 4)),
                title: columnText(stmt, 5) ?? "",
                printedPageStart: optInt(6),
                printedPageEnd: optInt(7),
                answerPageStart: optInt(8),
                answerPageEnd: optInt(9)
            ))
        }
        return list
    }

    public func queryQuestions(filter: ExamBankFilter = ExamBankFilter()) throws -> [ExamBankQuestion] {
        _ = try ensureOpen()
        var all = try fetchQuestionsInternal(sheetIdFilter: nil)

        let browsingBook = (filter.bookId != nil) || (filter.bookNodeId != nil) || filter.includeUnpracticedWorkbook
        if !browsingBook {
            all = all.filter { $0.sourceKind != .workbookCanonical || $0.practiceCount > 0 }
        }
        if let bookId = filter.bookId, !bookId.isEmpty {
            all = all.filter { $0.bookId == bookId }
        }
        if let bookNodeId = filter.bookNodeId, !bookNodeId.isEmpty {
            all = all.filter { $0.bookNodeId == bookNodeId }
        }
        if let tier = filter.difficultyTier {
            all = all.filter { $0.difficultyTier == tier }
        }

        switch filter.gradingFilter {
        case .all:
            break
        case .wrongActive:
            all = all.filter { $0.masteryStatus == .wrongActive || $0.latestGradingStatus == .wrong }
        case .ungraded:
            all = all.filter { $0.latestGradingStatus == nil || $0.latestGradingStatus == .unanswered }
        case .correct:
            all = all.filter { $0.latestGradingStatus == .correct }
        case .mastered:
            all = all.filter { $0.masteryStatus == .mastered }
        }

        if let subject = filter.subject, !subject.isEmpty {
            all = all.filter { $0.subject == subject }
        }

        let needle = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !needle.isEmpty {
            all = all.filter { q in
                q.stem.lowercased().contains(needle)
                    || q.sheetTitle.lowercased().contains(needle)
                    || q.questionType.lowercased().contains(needle)
                    || (q.answerSummary?.lowercased().contains(needle) ?? false)
                    || (q.solution?.lowercased().contains(needle) ?? false)
                    || (q.mistakeReason?.lowercased().contains(needle) ?? false)
                    || q.tags.contains(where: { $0.lowercased().contains(needle) })
            }
        }
        return all
    }

    /// Loads `ExamCropPage` for a bank question's source sheet (used for on-demand single-question grading from the bank).
    public func loadPageForQuestion(_ question: ExamBankQuestion) throws -> ExamCropPage? {
        guard let relPath = question.preprocessedPagePath else { return nil }
        let url = assetURL(for: relPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try ExamCropDetector.loadFast(url)
    }

    /// Converts any multi-sheet selection of Question Bank items directly into `ExportSheetInput`
    /// so `ExamWorksheetPreviewSheet` can generate cross-day A4 Mistake Redo worksheets out of the box!
    public func buildExportInputs(for questions: [ExamBankQuestion]) throws -> [ExamDocumentExporter.ExportSheetInput] {
        guard !questions.isEmpty else { return [] }
        // Only combine neighbours. Selecting A1, B1, A2 must not move A2 ahead of B1.
        var remaining = questions[...]
        var firstRun: [String: Int] = [:]
        var pages: [String: ExamCropPage] = [:]
        var decodedPages: [String: CGImage] = [:]
        var outputs: [ExamDocumentExporter.ExportSheetInput] = []
        while let first = remaining.first {
            try Task.checkCancellation()
            let items = remaining.prefix { $0.sheetId == first.sheetId }
            remaining = remaining.dropFirst(items.count)
            if firstRun[first.sheetId] == nil { firstRun[first.sheetId] = outputs.count }
            let page: ExamCropPage
            if let path = first.preprocessedPagePath, let cached = pages[path] {
                page = cached
            } else if let original = try? loadPageForQuestion(first) {
                page = original
                if let path = first.preprocessedPagePath { pages[path] = original }
            } else {
                // Pure text and cached workbook figures do not require a scanned page.
                guard let blank = Self.makeBlankCGImage() else { throw CocoaError(.fileReadUnknown) }
                page = ExamCropPage(image: blank, regions: [], elapsed: 0)
            }

            var passages: [ExamExtractedPassage] = []
            var seenPassageIds: Set<String> = []
            for item in items {
                if let pid = item.passageId, let content = item.passageContent, !seenPassageIds.contains(pid) {
                    seenPassageIds.insert(pid)
                    passages.append(ExamExtractedPassage(id: pid, title: item.passageTitle ?? "", content: content))
                }
            }

            let doc = ExamExtractedDocument(
                modelName: "我的题库",
                modelId: "QuestionBank",
                durationMs: 0,
                passages: passages,
                questions: items.map { $0.toExtractedQuestion() },
                subjectName: first.subject.isEmpty ? nil : first.subject,
                departmentName: first.gradeStage.isEmpty ? nil : first.gradeStage
            )
            var input = ExamDocumentExporter.ExportSheetInput(title: first.sheetTitle, page: page, document: doc)
            input.bankSourceIndex = firstRun[first.sheetId]
            for item in items where !item.figures.isEmpty {
                try Task.checkCancellation()
                input.bankFigures[item.id] = try item.figures.map { figure in
                    if let path = figure.cleanAssetPath, !path.isEmpty {
                        guard let image = exportImage(at: path) else {
                            throw ExamDocumentExporter.MissingFigure(number: item.displayNumber)
                        }
                        return .clean(image)
                    }
                    // Never crop a placeholder or another scan from the same workbook.
                    guard let path = item.preprocessedPagePath, !item.matchedCanonicalWorkbook else {
                        throw ExamDocumentExporter.MissingFigure(number: item.displayNumber)
                    }
                    if decodedPages[path] == nil {
                        decodedPages[path] = exportImage(at: path)
                    }
                    guard let source = decodedPages[path],
                          let crop = ExamDocumentExporter.cropFigure(figure.box, from: source) else {
                        throw ExamDocumentExporter.MissingFigure(number: item.displayNumber)
                    }
                    return .crop(crop)
                }
            }
            outputs.append(input)
        }
        return outputs
    }

    // MARK: - Internal SQL Fetchers

    private func fetchQuestionByIdInternal(_ questionId: String) throws -> ExamBankQuestion? {
        try fetchQuestionsInternal(sheetIdFilter: nil, questionIdFilter: questionId).first
    }

    private func fetchQuestionsInternal(sheetIdFilter: String?, questionIdFilter: String? = nil) throws -> [ExamBankQuestion] {
        let db = try ensureOpen()
        var sql = """
        SELECT
            q.id, q.sheet_id, s.title, s.exam_date, q.order_index, q.display_number,
            q.subject, q.grade_stage, q.question_type, q.stem, q.options_json,
            q.passage_id, p.title, p.content, q.question_bounds_json, q.continuation_bounds_json,
            q.raw_crop_asset_path, s.preprocessed_image_path, q.figures_json,
            q.answer_summary, q.solution, q.ocr_raw_json, q.structured_json,
            q.canonical_hash, q.text_simhash, q.figure_dhashes_json,
            q.latest_grading_status,
            q.answer_marks_json, q.mastery_status, q.wrong_count, q.practice_count,
            q.mistake_reason, q.tags_json, q.user_edited, q.revision, q.created_at, q.updated_at,
            q.source_kind, q.book_id, q.book_node_id, q.item_role, q.difficulty_tier, q.qa_status
        FROM exam_questions q
        JOIN exam_sheets s ON s.id = q.sheet_id
        LEFT JOIN exam_passages p ON p.id = q.passage_id
        WHERE q.is_archived = 0
        """
        if questionIdFilter != nil {
            sql += " AND q.id = ? LIMIT 1;"
        } else if sheetIdFilter != nil {
            sql += " AND q.sheet_id = ? ORDER BY q.order_index ASC;"
        } else {
            sql += " ORDER BY s.exam_date DESC, q.created_at DESC, q.order_index ASC;"
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ExamQuestionBankError.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let questionIdFilter {
            bindText(stmt, 1, questionIdFilter)
        } else if let sheetIdFilter {
            bindText(stmt, 1, sheetIdFilter)
        }

        var results: [ExamBankQuestion] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, 0) ?? UUID().uuidString
            let sheetId = columnText(stmt, 1) ?? ""
            let sheetTitle = columnText(stmt, 2) ?? ""
            let examDate = columnText(stmt, 3) ?? ""
            let orderIndex = Int(sqlite3_column_int(stmt, 4))
            let displayNumber = columnText(stmt, 5) ?? ""
            let subject = columnText(stmt, 6) ?? ""
            let gradeStage = columnText(stmt, 7) ?? ""
            let questionType = columnText(stmt, 8) ?? "题目"
            let stem = columnText(stmt, 9) ?? ""
            let options = decodeJSON([String].self, from: columnText(stmt, 10)) ?? []
            let passageId = columnText(stmt, 11)
            let passageTitle = columnText(stmt, 12)
            let passageContent = columnText(stmt, 13)
            let qBounds = decodeJSON(ExamNormalizedBox.self, from: columnText(stmt, 14))
            let contBounds = decodeJSON(ExamNormalizedBox.self, from: columnText(stmt, 15))
            let rawCropPath = columnText(stmt, 16)
            let prePagePath = columnText(stmt, 17)
            let figures = decodeJSON([ExamBankFigureAsset].self, from: columnText(stmt, 18)) ?? []
            let answerSummary = columnText(stmt, 19)
            let solution = columnText(stmt, 20)
            let ocrRawJSON = columnText(stmt, 21)
            let storedStructured = ExamStructuredQuestion.decodeJSONString(columnText(stmt, 22))
            let canonicalHash = columnText(stmt, 23)
            let textSimHash = ExamQuestionFingerprint.decodeUInt64Hex(columnText(stmt, 24))
            let dHashStrings = decodeJSON([String].self, from: columnText(stmt, 25)) ?? []
            let figureDHashes = dHashStrings.compactMap { ExamQuestionFingerprint.decodeUInt64Hex($0) }
            let grading = columnText(stmt, 26).flatMap(ExamGradingStatus.init(rawValue:))
            let marks = decodeJSON([ExamAnswerMark].self, from: columnText(stmt, 27)) ?? []
            let mastery = columnText(stmt, 28).flatMap(ExamMasteryStatus.init(rawValue:)) ?? .normal
            let wrongCount = Int(sqlite3_column_int(stmt, 29))
            let practiceCount = Int(sqlite3_column_int(stmt, 30))
            let mistakeReason = columnText(stmt, 31)
            let tags = decodeJSON([String].self, from: columnText(stmt, 32)) ?? []
            let userEdited = sqlite3_column_int(stmt, 33) != 0
            let revision = Int(sqlite3_column_int(stmt, 34))
            let createdAt = Self.parseISO(columnText(stmt, 35)) ?? Date()
            let updatedAt = Self.parseISO(columnText(stmt, 36)) ?? Date()
            let sourceKind = columnText(stmt, 37).flatMap(ExamQuestionSourceKind.init(rawValue:)) ?? .studentScan
            let bookId = columnText(stmt, 38)
            let bookNodeId = columnText(stmt, 39)
            let itemRole = columnText(stmt, 40).flatMap(ExamQuestionItemRole.init(rawValue:)) ?? .exercise
            let difficultyTier: Int? = sqlite3_column_type(stmt, 41) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 41))
            let qaStatus = columnText(stmt, 42)

            let resolvedStructured = storedStructured ?? ExamQuestionStructurer.structure(
                displayNumber: displayNumber,
                questionType: questionType,
                stem: stem,
                options: options,
                passageTitle: passageTitle,
                passageContent: passageContent,
                questionBox: qBounds,
                figureBoxes: figures.map(\.box),
                answerMarks: marks,
                answerSummary: answerSummary,
                solution: solution,
                source: userEdited ? .userEdited : .deterministicL2
            )

            results.append(ExamBankQuestion(
                id: id,
                sheetId: sheetId,
                sheetTitle: sheetTitle,
                examDate: examDate,
                orderIndex: orderIndex,
                displayNumber: displayNumber,
                subject: subject,
                gradeStage: gradeStage,
                questionType: questionType,
                stem: stem,
                options: options,
                passageId: passageId,
                passageTitle: passageTitle,
                passageContent: passageContent,
                questionBounds: qBounds,
                continuationBounds: contBounds,
                rawCropAssetPath: rawCropPath,
                preprocessedPagePath: prePagePath,
                figures: figures,
                answerSummary: answerSummary,
                solution: solution,
                ocrRawJSON: ocrRawJSON,
                structured: resolvedStructured,
                canonicalHash: canonicalHash,
                textSimHash: textSimHash,
                figureDHashes: figureDHashes,
                latestGradingStatus: grading,
                answerMarks: marks,
                masteryStatus: mastery,
                wrongCount: wrongCount,
                practiceCount: practiceCount,
                mistakeReason: mistakeReason,
                tags: tags,
                userEdited: userEdited,
                revision: revision,
                sourceKind: sourceKind,
                bookId: bookId,
                bookNodeId: bookNodeId,
                itemRole: itemRole,
                difficultyTier: difficultyTier,
                qaStatus: qaStatus,
                createdAt: createdAt,
                updatedAt: updatedAt,
                attempts: []
            ))
        }

        // Attach attempts in one pass (scoped to single questionId when fetching 1 row!)
        let attemptsMap = try fetchAllAttemptsMap(questionIdFilter: questionIdFilter)
        for idx in results.indices {
            results[idx].attempts = attemptsMap[results[idx].id] ?? []
        }
        return results
    }

    private func fetchAllAttemptsMap(questionIdFilter: String? = nil) throws -> [String: [ExamBankAttempt]] {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        let sql: String
        if questionIdFilter != nil {
            sql = """
            SELECT id, question_id, attempt_no, source_crop_asset_path, handwritten_text,
                   grading_status, answer_marks_json, mistake_reason, graded_by, attempted_at
            FROM exam_attempts
            WHERE question_id = ?
            ORDER BY attempt_no ASC;
            """
        } else {
            sql = """
            SELECT id, question_id, attempt_no, source_crop_asset_path, handwritten_text,
                   grading_status, answer_marks_json, mistake_reason, graded_by, attempted_at
            FROM exam_attempts
            ORDER BY attempt_no ASC;
            """
        }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [:] }
        defer { sqlite3_finalize(stmt) }
        if let questionIdFilter {
            bindText(stmt, 1, questionIdFilter)
        }

        var map: [String: [ExamBankAttempt]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, 0) ?? UUID().uuidString
            let qid = columnText(stmt, 1) ?? ""
            let attemptNo = Int(sqlite3_column_int(stmt, 2))
            let cropPath = columnText(stmt, 3)
            let handwritten = columnText(stmt, 4)
            let status = columnText(stmt, 5) ?? "ungraded"
            let marks = decodeJSON([ExamAnswerMark].self, from: columnText(stmt, 6)) ?? []
            let reason = columnText(stmt, 7)
            let gradedBy = columnText(stmt, 8) ?? "ungraded"
            let attemptedAt = Self.parseISO(columnText(stmt, 9)) ?? Date()

            let attempt = ExamBankAttempt(
                id: id,
                questionId: qid,
                attemptNo: attemptNo,
                sourceCropAssetPath: cropPath,
                handwrittenText: handwritten,
                gradingStatus: status,
                answerMarks: marks,
                mistakeReason: reason,
                gradedBy: gradedBy,
                attemptedAt: attemptedAt
            )
            map[qid, default: []].append(attempt)
        }
        return map
    }

    // MARK: - Content-Addressed Media Asset Storage

    private enum AssetFormat {
        case jpeg(quality: CGFloat)
        case png

        var ext: String {
            switch self {
            case .jpeg: return "jpg"
            case .png: return "png"
            }
        }
    }

    private struct StoredAsset {
        let id: String
        let sha256: String
        let relativePath: String
    }

    private func storeImageAsset(_ image: CGImage, kind: String, format: AssetFormat) throws -> StoredAsset {
        let encoded: Data
        let buffer = NSMutableData()
        switch format {
        case .jpeg(let quality):
            guard let dest = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw ExamCropError.exportFailed("无法编码题库图片")
            }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                throw ExamCropError.exportFailed("无法写入题库图片")
            }
            encoded = buffer as Data
        case .png:
            guard let dest = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil) else {
                throw ExamCropError.exportFailed("无法编码题库配图")
            }
            CGImageDestinationAddImage(dest, image, nil)
            guard CGImageDestinationFinalize(dest) else {
                throw ExamCropError.exportFailed("无法写入题库配图")
            }
            encoded = buffer as Data
        }

        let digest = SHA256.hash(data: encoded)
        let sha256 = digest.map { String(format: "%02x", $0) }.joined()
        let prefix = String(sha256.prefix(2))
        let relativePath = "assets/\(prefix)/\(sha256).\(format.ext)"
        let fullURL = assetURL(for: relativePath)

        let fm = FileManager.default
        if !fm.fileExists(atPath: fullURL.path) {
            try fm.createDirectory(at: fullURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoded.write(to: fullURL, options: .atomic)
        }

        let assetId = "asset_\(sha256.prefix(16))"
        try runStatement("""
        INSERT OR IGNORE INTO media_assets (id, sha256, kind, relative_path, width, height, byte_size, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """) { stmt in
            bindText(stmt, 1, assetId)
            bindText(stmt, 2, sha256)
            bindText(stmt, 3, kind)
            bindText(stmt, 4, relativePath)
            sqlite3_bind_int(stmt, 5, Int32(image.width))
            sqlite3_bind_int(stmt, 6, Int32(image.height))
            sqlite3_bind_int(stmt, 7, Int32(encoded.count))
            bindText(stmt, 8, Self.isoString(Date()))
        }

        return StoredAsset(id: assetId, sha256: sha256, relativePath: relativePath)
    }

    private static func cropRegionImage(_ region: ExamRegion, from image: CGImage) -> CGImage? {
        let tempPage = ExamCropPage(image: image, regions: [], elapsed: 0)
        return tempPage.crop(region)
    }

    private static func makeBlankCGImage() -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        return ctx.makeImage()
    }

    // MARK: - SQLite Primitives

    private func inTransaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE;")
        do {
            try body()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func execute(_ sql: String) throws {
        let db = try ensureOpen()
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite error \(rc)"
            sqlite3_free(errMsg)
            throw ExamQuestionBankError.sqlFailed(msg)
        }
    }

    private func runStatement(_ sql: String, bind: (OpaquePointer) -> Void) throws {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ExamQuestionBankError.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw ExamQuestionBankError.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func queryInt(_ sql: String, textParam: String? = nil) throws -> Int {
        let db = try ensureOpen()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ExamQuestionBankError.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let textParam {
            bindText(stmt, 1, textParam)
        }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(stmt, 0))
    }

    private func bindText(_ stmt: OpaquePointer, _ idx: Int32, _ value: String) {
        sqlite3_bind_text(stmt, idx, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer, _ idx: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, idx, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func columnText(_ stmt: OpaquePointer, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: cStr)
    }

    private func encodeJSON<T: Encodable>(_ value: T, fallback: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else { return fallback }
        return str
    }

    private func encodeOptionalJSON<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from text: String?) -> T? {
        guard let text, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func isoString(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func parseISO(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        return ISO8601DateFormatter().date(from: raw)
    }

    private static func localDateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
