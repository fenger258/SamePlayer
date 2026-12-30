import Foundation

/// FFmpeg ↔ Swift 的小工具
enum PXFF {
    static func text(_ code: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        av_strerror(code, &buffer, buffer.count)
        return String(cString: buffer)
    }

    static func data(_ pointer: UnsafeMutablePointer<UInt8>?, size: Int32) -> Data? {
        guard let pointer, size > 0 else { return nil }
        return Data(bytes: pointer, count: Int(size))
    }

    static func isStreamURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        return ["rtmp", "rtsp", "rtmps", "rtsps", "mms", "ftp"].contains(scheme)
    }
}
