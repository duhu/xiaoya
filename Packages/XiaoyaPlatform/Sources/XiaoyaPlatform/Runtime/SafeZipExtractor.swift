import Darwin
import Foundation
import zlib

/// Pre-validating, bounded pure-Swift ZIP extractor that prevents Zip Slip, symlink escapes,
/// encrypted/unsupported archives, and spoofed-header Zip Bombs before any file is written to disk.
enum SafeZipExtractor {
    private struct CentralDirectoryEntry {
        let path: String
        let isDirectory: Bool
        let compressionMethod: UInt16
        let crc32: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    static func extract(
        archiveData: Data,
        into destination: URL,
        maxEntries: Int,
        maxExpandedBytes: Int
    ) throws {
        let entries = try parseAndValidateEntries(
            archiveData: archiveData,
            maxEntries: maxEntries,
            maxExpandedBytes: maxExpandedBytes
        )

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let destReal = destination.resolvingSymlinksInPath().standardizedFileURL
        let destPrefix = destReal.path.hasSuffix("/") ? destReal.path : destReal.path + "/"

        var remainingBudget = maxExpandedBytes
        for entry in entries {
            let parts = entry.path.split(separator: "/")
            if parts.first == "__MACOSX" || parts.last == ".DS_Store" {
                continue
            }

            let targetURL = destReal.appendingPathComponent(entry.path, isDirectory: entry.isDirectory).standardizedFileURL
            guard targetURL.path.hasPrefix(destPrefix) else {
                throw AppInstallError.archiveExtractionFailed("ZIP 条目路径越界：\(entry.path)")
            }

            if entry.isDirectory {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }

            let payload = try extractEntryPayload(
                entry,
                from: archiveData,
                remainingBudget: &remainingBudget
            )
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try payload.write(to: targetURL, options: .atomic)
        }
    }

    private static func parseAndValidateEntries(
        archiveData: Data,
        maxEntries: Int,
        maxExpandedBytes: Int
    ) throws -> [CentralDirectoryEntry] {
        guard let eocdOffset = findEndOfCentralDirectory(in: archiveData) else {
            throw AppInstallError.archiveExtractionFailed("无效的 ZIP 文件（缺少目录尾）。")
        }

        let diskNumber = readUInt16LE(archiveData, at: eocdOffset + 4)
        let cdStartDisk = readUInt16LE(archiveData, at: eocdOffset + 6)
        let diskEntries = readUInt16LE(archiveData, at: eocdOffset + 8)
        let totalEntries = readUInt16LE(archiveData, at: eocdOffset + 10)
        let cdSize = Int(readUInt32LE(archiveData, at: eocdOffset + 12))
        let cdOffset = Int(readUInt32LE(archiveData, at: eocdOffset + 16))

        guard diskNumber == 0, cdStartDisk == 0, diskEntries == totalEntries,
              totalEntries != 0xFFFF, cdSize != Int(UInt32.max), cdOffset != Int(UInt32.max) else {
            throw AppInstallError.archiveExtractionFailed("不支持分卷或 ZIP64 格式的应用包。")
        }
        guard totalEntries > 0, Int(totalEntries) <= maxEntries else {
            throw AppInstallError.archiveExtractionFailed("ZIP 为空或条目数超过 \(maxEntries) 限制。")
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= eocdOffset else {
            throw AppInstallError.archiveExtractionFailed("ZIP 中央目录范围无效。")
        }

        var entries: [CentralDirectoryEntry] = []
        entries.reserveCapacity(Int(totalEntries))
        var seenKeys = Set<String>()
        var directoryKeys = Set<String>()
        var declaredExpandedTotal = 0

        var cursor = cdOffset
        let cdEnd = cdOffset + cdSize
        for _ in 0..<Int(totalEntries) {
            guard cursor + 46 <= cdEnd, readUInt32LE(archiveData, at: cursor) == 0x02014B50 else {
                throw AppInstallError.archiveExtractionFailed("ZIP 中央目录记录损坏。")
            }
            let flags = readUInt16LE(archiveData, at: cursor + 8)
            let method = readUInt16LE(archiveData, at: cursor + 10)
            let crc = readUInt32LE(archiveData, at: cursor + 16)
            let compressedSizeRaw = readUInt32LE(archiveData, at: cursor + 20)
            let uncompressedSizeRaw = readUInt32LE(archiveData, at: cursor + 24)
            let nameLen = Int(readUInt16LE(archiveData, at: cursor + 28))
            let extraLen = Int(readUInt16LE(archiveData, at: cursor + 30))
            let commentLen = Int(readUInt16LE(archiveData, at: cursor + 32))
            let externalAttrs = readUInt32LE(archiveData, at: cursor + 38)
            let localHeaderOffsetRaw = readUInt32LE(archiveData, at: cursor + 42)

            guard compressedSizeRaw != UInt32.max,
                  uncompressedSizeRaw != UInt32.max,
                  localHeaderOffsetRaw != UInt32.max else {
                throw AppInstallError.archiveExtractionFailed("不支持 ZIP64 扩展条目。")
            }

            let nameStart = cursor + 46
            let nextCursor = nameStart + nameLen + extraLen + commentLen
            guard nextCursor <= cdEnd else {
                throw AppInstallError.archiveExtractionFailed("ZIP 条目元数据越界。")
            }

            guard let rawName = String(data: archiveData.subdata(in: nameStart..<(nameStart + nameLen)), encoding: .utf8) else {
                throw AppInstallError.archiveExtractionFailed("ZIP 包含非 UTF-8 文件名。")
            }

            guard (flags & 0x1) == 0, method == 0 || method == 8 else {
                throw AppInstallError.archiveExtractionFailed("ZIP 条目必须使用未加密的 STORED 或 DEFLATED 格式：\(rawName)")
            }

            let isDirectory = rawName.hasSuffix("/")
            let cleanPath = isDirectory ? String(rawName.dropLast()) : rawName
            try validateArchivePath(rawName: rawName, cleanPath: cleanPath)

            let unixFileType = (externalAttrs >> 16) & UInt32(S_IFMT)
            let expectedType = isDirectory ? UInt32(S_IFDIR) : UInt32(S_IFREG)
            guard unixFileType == 0 || unixFileType == expectedType else {
                throw AppInstallError.complianceViolation(["应用包只能包含普通文件和目录（禁止符号链接或特殊文件）：\(cleanPath)"])
            }

            let normalizedKey = cleanPath.precomposedStringWithCanonicalMapping.lowercased()
            guard seenKeys.insert(normalizedKey).inserted else {
                throw AppInstallError.archiveExtractionFailed("ZIP 包内存在重复或仅大小写不同的路径：\(cleanPath)")
            }
            if isDirectory {
                directoryKeys.insert(normalizedKey)
            }

            let uncompressedSize = Int(uncompressedSizeRaw)
            declaredExpandedTotal += uncompressedSize
            guard declaredExpandedTotal <= maxExpandedBytes else {
                throw AppInstallError.archiveExtractionFailed("应用包声明解压大小超过 96 MiB 限制。")
            }

            entries.append(CentralDirectoryEntry(
                path: cleanPath,
                isDirectory: isDirectory,
                compressionMethod: method,
                crc32: crc,
                compressedSize: Int(compressedSizeRaw),
                uncompressedSize: uncompressedSize,
                localHeaderOffset: Int(localHeaderOffsetRaw)
            ))
            cursor = nextCursor
        }

        let fileKeys = seenKeys.subtracting(directoryKeys)
        for entry in entries where !entry.isDirectory {
            let parts = entry.path.precomposedStringWithCanonicalMapping.lowercased().split(separator: "/")
            if parts.count > 1 {
                for index in 1..<parts.count {
                    let parentKey = parts[0..<index].joined(separator: "/")
                    if fileKeys.contains(parentKey) {
                        throw AppInstallError.archiveExtractionFailed("ZIP 包内文件与目录路径冲突：\(entry.path)")
                    }
                }
            }
        }

        return entries
    }

    private static func validateArchivePath(rawName: String, cleanPath: String) throws {
        guard !cleanPath.isEmpty, rawName.count <= 512 else {
            throw AppInstallError.archiveExtractionFailed("ZIP 条目路径为空或过长。")
        }
        guard !rawName.contains("\\"), !rawName.contains(":") else {
            throw AppInstallError.archiveExtractionFailed("ZIP 包含非法路径字符：\(rawName)")
        }
        for scalar in rawName.unicodeScalars {
            if scalar.value < 32 || scalar.value == 127 {
                throw AppInstallError.archiveExtractionFailed("ZIP 路径包含控制字符。")
            }
        }
        let parts = cleanPath.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw AppInstallError.archiveExtractionFailed("ZIP 包含绝对路径或目录穿越段：\(rawName)")
        }
    }

    private static func extractEntryPayload(
        _ entry: CentralDirectoryEntry,
        from archiveData: Data,
        remainingBudget: inout Int
    ) throws -> Data {
        let localOffset = entry.localHeaderOffset
        guard localOffset >= 0, localOffset + 30 <= archiveData.count,
              readUInt32LE(archiveData, at: localOffset) == 0x04034B50 else {
            throw AppInstallError.archiveExtractionFailed("ZIP 本地文件头损坏：\(entry.path)")
        }
        let localNameLen = Int(readUInt16LE(archiveData, at: localOffset + 26))
        let localExtraLen = Int(readUInt16LE(archiveData, at: localOffset + 28))
        let dataStart = localOffset + 30 + localNameLen + localExtraLen
        let dataEnd = dataStart + entry.compressedSize
        guard dataStart >= localOffset + 30, dataEnd <= archiveData.count else {
            throw AppInstallError.archiveExtractionFailed("ZIP 条目数据范围越界：\(entry.path)")
        }

        if entry.compressionMethod == 0 {
            guard entry.compressedSize == entry.uncompressedSize else {
                throw AppInstallError.archiveExtractionFailed("ZIP STORED 条目长度不一致：\(entry.path)")
            }
            remainingBudget -= entry.compressedSize
            guard remainingBudget >= 0 else {
                throw AppInstallError.archiveExtractionFailed("应用包解压后总大小超过 96 MiB 限制。")
            }
            let raw = archiveData.subdata(in: dataStart..<dataEnd)
            let actualCRC = computeCRC32(raw)
            guard actualCRC == entry.crc32 else {
                throw AppInstallError.archiveExtractionFailed("ZIP CRC 校验失败：\(entry.path)")
            }
            return raw
        }

        // DEFLATED (method 8): stream-inflate with strict actual-byte budget.
        let compressed = archiveData.subdata(in: dataStart..<dataEnd)
        let output = try inflateRawDeflate(compressed, entryPath: entry.path, remainingBudget: &remainingBudget)
        let actualCRC = computeCRC32(output)
        guard actualCRC == entry.crc32 else {
            throw AppInstallError.archiveExtractionFailed("ZIP CRC 校验失败：\(entry.path)")
        }
        return output
    }

    private static func inflateRawDeflate(
        _ compressed: Data,
        entryPath: String,
        remainingBudget: inout Int
    ) throws -> Data {
        if compressed.isEmpty {
            return Data()
        }

        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else {
            throw AppInstallError.archiveExtractionFailed("无法初始化 ZIP 解压器。")
        }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = 65_536
        var chunkBuffer = [UInt8](repeating: 0, count: chunkSize)

        try compressed.withUnsafeBytes { rawInput in
            guard let basePtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: basePtr)
            stream.avail_in = uInt(compressed.count)

            while true {
                let produced: Int = try chunkBuffer.withUnsafeMutableBytes { rawOut in
                    guard let outPtr = rawOut.bindMemory(to: Bytef.self).baseAddress else {
                        throw AppInstallError.archiveExtractionFailed("解压缓冲区初始化失败。")
                    }
                    stream.next_out = outPtr
                    stream.avail_out = uInt(chunkSize)

                    let status = zlib.inflate(&stream, Z_NO_FLUSH)
                    let written = chunkSize - Int(stream.avail_out)
                    if status != Z_OK && status != Z_STREAM_END {
                        throw AppInstallError.archiveExtractionFailed("ZIP 数据流损坏：\(entryPath)")
                    }
                    if written > 0 {
                        remainingBudget -= written
                        guard remainingBudget >= 0 else {
                            throw AppInstallError.archiveExtractionFailed("应用包解压后总大小超过 96 MiB 限制。")
                        }
                        output.append(outPtr, count: written)
                    }
                    if status == Z_STREAM_END {
                        return -1
                    }
                    if written == 0 && stream.avail_in == 0 {
                        throw AppInstallError.archiveExtractionFailed("ZIP 数据流提前结束：\(entryPath)")
                    }
                    return written
                }
                if produced == -1 {
                    break
                }
            }
        }

        return output
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        var crc = zlib.crc32(0, nil, 0)
        data.withUnsafeBytes { raw in
            if let ptr = raw.bindMemory(to: Bytef.self).baseAddress, !data.isEmpty {
                crc = zlib.crc32(crc, ptr, uInt(data.count))
            }
        }
        return UInt32(truncatingIfNeeded: crc)
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let minOffset = max(0, data.count - 65_557)
        var offset = data.count - 22
        while offset >= minOffset {
            if readUInt32LE(data, at: offset) == 0x06054B50 {
                let commentLength = Int(readUInt16LE(data, at: offset + 20))
                if offset + 22 + commentLength == data.count {
                    return offset
                }
            }
            offset -= 1
        }
        return nil
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
