import Foundation
import AVFoundation
import VideoToolbox

/// H.264 → VideoToolbox 硬解 → CVPixelBuffer（IOSurface 零拷贝），交给显示层直接渲染。
/// 对应原版的 demux → video_dec → VideoToolbox 这段链路。
final class PXFMVideoDecoder {

    private var session: VTDecompressionSession?
    private var formatDescription: CMFormatDescription?
    private var nalLengthSize: Int = 4
    private var onFrame: ((CVPixelBuffer, CMTime) -> Void)?
    private(set) var width: Int32 = 0
    private(set) var height: Int32 = 0

    var isReady: Bool { session != nil && formatDescription != nil }

    /// 用 extradata（avcC 或 Annex-B）建立解码会话
    func prepare(extradata: Data?, onFrame: @escaping (CVPixelBuffer, CMTime) -> Void) -> Bool {
        guard let fd = makeFormatDescription(extradata: extradata) else { return false }
        formatDescription = fd
        self.onFrame = onFrame
        width = CMVideoFormatDescriptionGetDimensions(fd).width
        height = CMVideoFormatDescriptionGetDimensions(fd).height

        var record = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { refcon, _, status, _, imageBuffer, pts, _ in
                if status != noErr {
                    PXLog.shared.append("PXFM 解码回调失败 status=\(status)")
                }
                guard status == noErr, let refcon, let imageBuffer else { return }
                let decoder = Unmanaged<PXFMVideoDecoder>.fromOpaque(refcon).takeUnretainedValue()
                decoder.deliver(imageBuffer, pts: pts)
            },
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )

        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]

        PXLog.shared.append("PXFM 建立 VT 会话前：nalLength=\(nalLengthSize)")
        let status = VTDecompressionSessionCreate(allocator: kCFAllocatorDefault,
                                                  formatDescription: fd,
                                                  decoderSpecification: nil,
                                                  imageBufferAttributes: attributes as CFDictionary,
                                                  outputCallback: &record,
                                                  decompressionSessionOut: &session)
        return status == noErr && session != nil
    }

    func reset() {
        if let session {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
        }
        session = nil
        formatDescription = nil
        onFrame = nil
    }

    func flush() {
        if let session { VTDecompressionSessionWaitForAsynchronousFrames(session) }
    }

    /// 送入一帧（AVCC 或 Annex-B 均可）
    func decode(payload: Data, pts: CMTime, isKeyframe: Bool) {
        guard let session, let fd = formatDescription, !payload.isEmpty else { return }

        let avcc = Self.isAnnexB(payload) ? Self.annexBToAVCC(payload, lengthSize: nalLengthSize) : payload
        guard !avcc.isEmpty else { return }

        var blockBuffer: CMBlockBuffer?
        let length = avcc.count
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
                                                        memoryBlock: nil,
                                                        blockLength: length,
                                                        blockAllocator: kCFAllocatorDefault,
                                                        customBlockSource: nil,
                                                        offsetToData: 0,
                                                        dataLength: length,
                                                        flags: 0,
                                                        blockBufferOut: &blockBuffer)
        guard status == kCMBlockBufferNoErr, let bb = blockBuffer else { return }

        status = avcc.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: bb, offsetIntoDestination: 0, dataLength: length)
        }
        guard status == kCMBlockBufferNoErr else { return }

        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: pts,
                                        decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        var sizes: [Int] = [length]
        status = CMSampleBufferCreateReady(allocator: kCFAllocatorDefault,
                                           dataBuffer: bb,
                                           formatDescription: fd,
                                           sampleCount: 1,
                                           sampleTimingEntryCount: 1,
                                           sampleTimingArray: &timing,
                                           sampleSizeEntryCount: 1,
                                           sampleSizeArray: &sizes,
                                           sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sample = sampleBuffer else { return }

        if !isKeyframe, let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }

        VTDecompressionSessionDecodeFrame(session,
                                          sampleBuffer: sample,
                                          flags: [._EnableAsynchronousDecompression],
                                          frameRefcon: nil,
                                          infoFlagsOut: nil)
    }

    // MARK: - 私有

    private func deliver(_ buffer: CVImageBuffer, pts: CMTime) {
        guard let onFrame else { return }
        onFrame(buffer, pts)
    }

    private func makeFormatDescription(extradata: Data?) -> CMFormatDescription? {
        guard let extra = extradata, extra.count > 8, !extra.isEmpty else { return nil }
        let bytes = [UInt8](extra)
        var sps: Data?
        var pps: Data?

        if bytes[0] == 1 {
            nalLengthSize = Int(bytes[4] & 0x03) + 1
            var index = 5
            let spsCount = Int(bytes[index] & 0x1F)
            index += 1
            for _ in 0..<spsCount {
                guard index + 2 <= bytes.count else { return nil }
                let len = Int(bytes[index]) << 8 | Int(bytes[index + 1])
                index += 2
                guard index + len <= bytes.count else { return nil }
                if sps == nil { sps = Data(bytes[index..<index + len]) }
                index += len
            }
            guard index < bytes.count else { return nil }
            let ppsCount = Int(bytes[index])
            index += 1
            for _ in 0..<ppsCount {
                guard index + 2 <= bytes.count else { return nil }
                let len = Int(bytes[index]) << 8 | Int(bytes[index + 1])
                index += 2
                guard index + len <= bytes.count else { return nil }
                if pps == nil { pps = Data(bytes[index..<index + len]) }
                index += len
            }
        } else {
            nalLengthSize = 4
            for nal in Self.splitAnnexB(extra) {
                guard let first = nal.first else { continue }
                switch first & 0x1F {
                case 7: if sps == nil { sps = nal }
                case 8: if pps == nil { pps = nal }
                default: break
                }
            }
        }

        guard let spsData = sps, let ppsData = pps, !spsData.isEmpty, !ppsData.isEmpty else { return nil }
        return Self.makeFormat(sps: spsData, pps: ppsData, nalLengthSize: nalLengthSize)
    }

    private static func makeFormat(sps: Data, pps: Data, nalLengthSize: Int) -> CMFormatDescription? {
        var description: CMFormatDescription?
        sps.withUnsafeBytes { spsRaw in
            pps.withUnsafeBytes { ppsRaw in
                guard let spsBase = spsRaw.bindMemory(to: UInt8.self).baseAddress,
                      let ppsBase = ppsRaw.bindMemory(to: UInt8.self).baseAddress else { return }
                let pointers: [UnsafePointer<UInt8>] = [spsBase, ppsBase]
                let sizes: [Int] = [sps.count, pps.count]
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault,
                                                                       parameterSetCount: 2,
                                                                       parameterSetPointers: pointers,
                                                                       parameterSetSizes: sizes,
                                                                       nalUnitHeaderLength: Int32(nalLengthSize),
                                                                       formatDescriptionOut: &description)
            }
        }
        return description
    }

    private static func isAnnexB(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let head = [UInt8](data.prefix(4))
        return (head[0] == 0 && head[1] == 0 && head[2] == 0 && head[3] == 1)
            || (head[0] == 0 && head[1] == 0 && head[2] == 1)
    }

    /// Annex-B → 长度前缀（AVCC）
    private static func annexBToAVCC(_ data: Data, lengthSize: Int) -> Data {
        let nals = splitAnnexB(data)
        guard !nals.isEmpty else { return data }
        var out = Data()
        for nal in nals {
            var length = UInt32(nal.count).bigEndian
            withUnsafeBytes(of: &length) { raw in
                if lengthSize == 4 {
                    out.append(contentsOf: raw)
                } else if lengthSize == 2 {
                    out.append(contentsOf: raw.suffix(2))
                } else {
                    out.append(contentsOf: raw.suffix(1))
                }
            }
            out.append(nal)
        }
        return out
    }

    private static func splitAnnexB(_ data: Data) -> [Data] {
        let bytes = [UInt8](data)
        var starts: [Int] = []
        var i = 0
        while i + 2 < bytes.count {
            if bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 {
                starts.append(i + 3)
                i += 3
            } else {
                i += 1
            }
        }
        guard !starts.isEmpty else { return [data] }

        var result: [Data] = []
        var begin = starts[0]
        for index in 1..<starts.count {
            var end = starts[index] - 3
            while end > begin, bytes[end - 1] == 0 { end -= 1 }
            if end > begin { result.append(Data(bytes[begin..<end])) }
            begin = starts[index]
        }
        if begin < bytes.count { result.append(Data(bytes[begin..<bytes.count])) }
        return result
    }
}
