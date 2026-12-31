import CommonCrypto
import Foundation

enum CENCDecryptError: LocalizedError {
    case invalidContainer(String)
    case unsupported(String)
    case cryptoFailed(Int32)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidContainer(let message): return "视频容器解析失败：\(message)"
        case .unsupported(let message): return "暂不支持该视频格式：\(message)"
        case .cryptoFailed(let status): return "视频解密失败（\(status)）"
        case .writeFailed(let message): return "视频写入失败：\(message)"
        }
    }
}

/// Decrypts the single-file CENC AES-CTR MP4 streams used by the live source.
/// The encrypted sample tables are parsed locally; sample bytes are decrypted in
/// place and the encryption metadata is turned into ignored `free` boxes so all
/// existing file offsets stay valid.
enum CENCDecryptor {
    private struct Box {
        let type: String
        let offset: Int
        let size: Int
        let headerSize: Int

        var payload: Int { offset + headerSize }
        var end: Int { offset + size }
    }

    private struct SampleEntryPatch {
        let offset: Int
        let originalFormat: String
        let sinfOffset: Int
    }

    private struct SampleTableEntry {
        let firstChunk: Int
        let samplesPerChunk: Int
    }

    private struct TrackPlan {
        let entries: [SampleEntryPatch]
        let boxesToFree: [Int]
        let ivSize: Int
        let ivs: [UInt8]
        let sampleOffsets: [Int]
        let sampleSizes: [Int]
    }

    static func decrypt(input: URL, output: URL, keyHex: String) throws {
        let data: Data
        do {
            data = try Data(contentsOf: input, options: .mappedIfSafe)
        } catch {
            throw CENCDecryptError.writeFailed("无法读取下载文件")
        }
        try decrypt(data: data, output: output, keyHex: keyHex)
    }

    static func decrypt(data: Data, output: URL, keyHex: String) throws {
        guard let key = keyBytes(from: keyHex) else {
            throw CENCDecryptError.unsupported("内容密钥格式错误")
        }

        var bytes = [UInt8](data)
        let topLevel = boxes(in: bytes, start: 0, end: bytes.count)
        guard let moov = topLevel.first(where: { $0.type == "moov" }) else {
            throw CENCDecryptError.invalidContainer("缺少 moov")
        }

        let moovChildren = boxes(in: bytes, start: moov.payload, end: moov.end)
        var plans: [TrackPlan] = []
        for trak in moovChildren where trak.type == "trak" {
            if let plan = try parseTrack(in: bytes, trak: trak) {
                plans.append(plan)
            }
        }
        guard !plans.isEmpty else {
            throw CENCDecryptError.unsupported("没有找到加密轨道")
        }

        for plan in plans {
            for entry in plan.entries {
                writeType(&bytes, at: entry.offset + 4, type: entry.originalFormat)
                writeType(&bytes, at: entry.sinfOffset + 4, type: "free")
            }
            for offset in plan.boxesToFree {
                writeType(&bytes, at: offset + 4, type: "free")
            }
        }
        for child in moovChildren where child.type == "pssh" {
            writeType(&bytes, at: child.offset + 4, type: "free")
        }

        try bytes.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else {
                throw CENCDecryptError.invalidContainer("空文件")
            }
            for plan in plans {
                try decrypt(plan: plan, base: base, key: key)
            }
        }

        do {
            try Data(bytes).write(to: output, options: .atomic)
        } catch {
            throw CENCDecryptError.writeFailed("无法保存解密后的视频")
        }
    }

    private static func parseTrack(in bytes: [UInt8], trak: Box) throws -> TrackPlan? {
        guard let mdia = child("mdia", in: trak, bytes: bytes),
              let minf = child("minf", in: mdia, bytes: bytes),
              let stbl = child("stbl", in: minf, bytes: bytes) else {
            return nil
        }
        let stblChildren = boxes(in: bytes, start: stbl.payload, end: stbl.end)
        guard let stsd = stblChildren.first(where: { $0.type == "stsd" }) else { return nil }

        let entryCount = Int(readU32(bytes, at: stsd.payload + 4))
        var cursor = stsd.payload + 8
        var entryPatches: [SampleEntryPatch] = []
        var ivSize = 0

        for _ in 0..<entryCount {
            guard cursor + 8 <= stsd.end else {
                throw CENCDecryptError.invalidContainer("stsd 条目越界")
            }
            let entrySize = Int(readU32(bytes, at: cursor))
            let entryType = readType(bytes, at: cursor + 4)
            guard entrySize >= 8, cursor + entrySize <= stsd.end else {
                throw CENCDecryptError.invalidContainer("stsd 条目大小无效")
            }

            if entryType == "encv" || entryType == "enca" {
                let childStart = cursor + (entryType == "encv" ? 86 : 36)
                guard childStart <= cursor + entrySize else {
                    throw CENCDecryptError.invalidContainer("样本描述越界")
                }
                let sampleChildren = boxes(in: bytes, start: childStart, end: cursor + entrySize)
                guard let sinf = sampleChildren.first(where: { $0.type == "sinf" }) else {
                    throw CENCDecryptError.invalidContainer("缺少 sinf")
                }
                let sinfChildren = boxes(in: bytes, start: sinf.payload, end: sinf.end)
                guard let frma = sinfChildren.first(where: { $0.type == "frma" }),
                      let schi = sinfChildren.first(where: { $0.type == "schi" }),
                      frma.payload + 4 <= frma.end else {
                    throw CENCDecryptError.invalidContainer("缺少原始编码格式")
                }
                let schiChildren = boxes(in: bytes, start: schi.payload, end: schi.end)
                guard let tenc = schiChildren.first(where: { $0.type == "tenc" }),
                      tenc.payload + 8 <= tenc.end else {
                    throw CENCDecryptError.invalidContainer("缺少 tenc")
                }
                guard bytes[tenc.payload + 6] == 1 else {
                    throw CENCDecryptError.unsupported("tenc 未标记为加密")
                }
                let sampleIVSize = Int(bytes[tenc.payload + 7])
                guard sampleIVSize == 8 || sampleIVSize == 16 else {
                    throw CENCDecryptError.unsupported("不支持的 IV 长度")
                }
                if ivSize == 0 {
                    ivSize = sampleIVSize
                } else if ivSize != sampleIVSize {
                    throw CENCDecryptError.unsupported("同一轨道存在不同 IV 长度")
                }
                entryPatches.append(SampleEntryPatch(
                    offset: cursor,
                    originalFormat: readType(bytes, at: frma.payload),
                    sinfOffset: sinf.offset
                ))
            }
            cursor += entrySize
        }

        guard !entryPatches.isEmpty else { return nil }

        guard let senc = stblChildren.first(where: { $0.type == "senc" }) else {
            throw CENCDecryptError.invalidContainer("缺少 senc")
        }
        let sencFlags = (UInt32(bytes[senc.offset + 9]) << 16)
            | (UInt32(bytes[senc.offset + 10]) << 8)
            | UInt32(bytes[senc.offset + 11])
        guard sencFlags & 1 == 0 else {
            throw CENCDecryptError.unsupported("暂不支持子样本加密")
        }
        let sencCount = Int(readU32(bytes, at: senc.payload + 4))
        let ivStart = senc.payload + 8
        let ivByteCount = sencCount * ivSize
        guard ivStart + ivByteCount <= senc.end else {
            throw CENCDecryptError.invalidContainer("senc 数据越界")
        }
        let ivs = Array(bytes[ivStart..<(ivStart + ivByteCount)])

        guard let stsz = stblChildren.first(where: { $0.type == "stsz" }),
              stsz.payload + 12 <= stsz.end else {
            throw CENCDecryptError.invalidContainer("缺少 stsz")
        }
        let fixedSampleSize = Int(readU32(bytes, at: stsz.payload + 4))
        let sampleCount = Int(readU32(bytes, at: stsz.payload + 8))
        guard sampleCount == sencCount else {
            throw CENCDecryptError.invalidContainer("样本数量与加密信息不一致")
        }
        var sampleSizes: [Int] = []
        if fixedSampleSize > 0 {
            sampleSizes = [Int](repeating: fixedSampleSize, count: sampleCount)
        } else {
            let sizesStart = stsz.payload + 12
            guard sizesStart + sampleCount * 4 <= stsz.end else {
                throw CENCDecryptError.invalidContainer("stsz 数据越界")
            }
            sampleSizes = (0..<sampleCount).map { Int(readU32(bytes, at: sizesStart + $0 * 4)) }
        }

        guard let stsc = stblChildren.first(where: { $0.type == "stsc" }),
              stsc.payload + 8 <= stsc.end else {
            throw CENCDecryptError.invalidContainer("缺少 stsc")
        }
        let stscCount = Int(readU32(bytes, at: stsc.payload + 4))
        let stscStart = stsc.payload + 8
        guard stscStart + stscCount * 12 <= stsc.end else {
            throw CENCDecryptError.invalidContainer("stsc 数据越界")
        }
        let stscEntries: [SampleTableEntry] = (0..<stscCount).map { index in
            let offset = stscStart + index * 12
            return SampleTableEntry(
                firstChunk: Int(readU32(bytes, at: offset)),
                samplesPerChunk: Int(readU32(bytes, at: offset + 4))
            )
        }
        guard !stscEntries.isEmpty else {
            throw CENCDecryptError.invalidContainer("stsc 为空")
        }

        let chunkOffsets: [Int]
        if let stco = stblChildren.first(where: { $0.type == "stco" }) {
            let count = Int(readU32(bytes, at: stco.payload + 4))
            let start = stco.payload + 8
            guard start + count * 4 <= stco.end else {
                throw CENCDecryptError.invalidContainer("stco 数据越界")
            }
            chunkOffsets = (0..<count).map { Int(readU32(bytes, at: start + $0 * 4)) }
        } else if let co64 = stblChildren.first(where: { $0.type == "co64" }) {
            let count = Int(readU32(bytes, at: co64.payload + 4))
            let start = co64.payload + 8
            guard start + count * 8 <= co64.end else {
                throw CENCDecryptError.invalidContainer("co64 数据越界")
            }
            chunkOffsets = (0..<count).map { Int(readU64(bytes, at: start + $0 * 8)) }
        } else {
            throw CENCDecryptError.invalidContainer("缺少块偏移表")
        }

        var sampleOffsets: [Int] = []
        sampleOffsets.reserveCapacity(sampleCount)
        var sampleIndex = 0
        var stscIndex = 0
        for (chunkIndex, chunkOffset) in chunkOffsets.enumerated() {
            let chunkNumber = chunkIndex + 1
            while stscIndex + 1 < stscEntries.count,
                  stscEntries[stscIndex + 1].firstChunk <= chunkNumber {
                stscIndex += 1
            }
            guard stscEntries[stscIndex].firstChunk <= chunkNumber else {
                throw CENCDecryptError.invalidContainer("stsc 起始块无效")
            }
            var sampleOffset = chunkOffset
            for _ in 0..<stscEntries[stscIndex].samplesPerChunk {
                guard sampleIndex < sampleCount else { break }
                sampleOffsets.append(sampleOffset)
                sampleOffset += sampleSizes[sampleIndex]
                guard sampleOffset <= bytes.count else {
                    throw CENCDecryptError.invalidContainer("样本偏移越界")
                }
                sampleIndex += 1
            }
        }
        guard sampleIndex == sampleCount else {
            throw CENCDecryptError.invalidContainer("块表未覆盖全部样本")
        }

        var boxesToFree = stblChildren
            .filter { ["senc", "saiz", "saio"].contains($0.type) }
            .map(\.offset)
        for box in stblChildren where box.type == "sgpd" || box.type == "sbgp" {
            if box.payload + 8 <= box.end, readType(bytes, at: box.payload + 4) == "seig" {
                boxesToFree.append(box.offset)
            }
        }

        return TrackPlan(
            entries: entryPatches,
            boxesToFree: boxesToFree,
            ivSize: ivSize,
            ivs: ivs,
            sampleOffsets: sampleOffsets,
            sampleSizes: sampleSizes
        )
    }

    private static func decrypt(plan: TrackPlan, base: UnsafeMutablePointer<UInt8>, key: [UInt8]) throws {
        let maximumSize = plan.sampleSizes.max() ?? 0
        guard maximumSize > 0 else { return }
        let scratch = UnsafeMutableRawPointer.allocate(byteCount: maximumSize, alignment: 1)
        defer { scratch.deallocate() }

        for index in 0..<plan.sampleSizes.count {
            let sampleSize = plan.sampleSizes[index]
            let ivStart = index * plan.ivSize
            var iv = [UInt8](repeating: 0, count: 16)
            for byteIndex in 0..<plan.ivSize {
                iv[byteIndex] = plan.ivs[ivStart + byteIndex]
            }

            var cryptor: CCCryptorRef?
            let status: CCCryptorStatus = key.withUnsafeBytes { keyBytes in
                iv.withUnsafeBytes { ivBytes in
                    CCCryptorCreateWithMode(
                        CCOperation(kCCEncrypt),
                        CCMode(kCCModeCTR),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCPadding(ccNoPadding),
                        ivBytes.baseAddress,
                        keyBytes.baseAddress,
                        key.count,
                        nil,
                        0,
                        0,
                        CCModeOptions(kCCModeOptionCTR_BE),
                        &cryptor
                    )
                }
            }
            guard status == kCCSuccess, let cryptor else {
                throw CENCDecryptError.cryptoFailed(status)
            }
            defer { CCCryptorRelease(cryptor) }

            let offset = plan.sampleOffsets[index]
            var moved = 0
            let updateStatus = CCCryptorUpdate(
                cryptor,
                base.advanced(by: offset),
                sampleSize,
                scratch,
                sampleSize,
                &moved
            )
            guard updateStatus == kCCSuccess, moved == sampleSize else {
                throw CENCDecryptError.cryptoFailed(updateStatus)
            }
            memcpy(base.advanced(by: offset), scratch, sampleSize)
        }
    }

    private static func keyBytes(from hex: String) -> [UInt8]? {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count == 32 else { return nil }
        var result: [UInt8] = []
        result.reserveCapacity(16)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            result.append(byte)
            index = next
        }
        return result
    }

    private static func child(_ type: String, in parent: Box, bytes: [UInt8]) -> Box? {
        boxes(in: bytes, start: parent.payload, end: parent.end).first { $0.type == type }
    }

    private static func boxes(in bytes: [UInt8], start: Int, end: Int) -> [Box] {
        var result: [Box] = []
        var offset = start
        while offset + 8 <= end {
            let size32 = readU32(bytes, at: offset)
            let type = readType(bytes, at: offset + 4)
            var size = Int(size32)
            var headerSize = 8
            if size32 == 1 {
                guard offset + 16 <= end else { break }
                size = Int(readU64(bytes, at: offset + 8))
                headerSize = 16
            } else if size32 == 0 {
                size = end - offset
            }
            guard size >= headerSize, offset + size <= end else { break }
            result.append(Box(type: type, offset: offset, size: size, headerSize: headerSize))
            offset += size
        }
        return result
    }

    private static func readU32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func readU64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        (UInt64(readU32(bytes, at: offset)) << 32) | UInt64(readU32(bytes, at: offset + 4))
    }

    private static func readType(_ bytes: [UInt8], at offset: Int) -> String {
        String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? "????"
    }

    private static func writeType(_ bytes: inout [UInt8], at offset: Int, type: String) {
        let encoded = Array(type.utf8)
        guard encoded.count == 4, offset >= 0, offset + 4 <= bytes.count else { return }
        bytes[offset] = encoded[0]
        bytes[offset + 1] = encoded[1]
        bytes[offset + 2] = encoded[2]
        bytes[offset + 3] = encoded[3]
    }
}
