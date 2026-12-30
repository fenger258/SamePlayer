import Foundation

/// 调试/自动化辅助：通过启动参数驱动界面，便于 CI 逐页截图与播放验证。
/// 这些参数只在命令行传入时生效，正常启动不受影响。
enum PXDebug {
    /// `-PXTab 3` 启动即选中某个 Tab（0…4）
    static var initialTab: Int {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-PXTab"), args.count > i + 1, let v = Int(args[i + 1]) else { return 0 }
        return max(0, min(v, 4))
    }

    /// `-PXAutoPlay <url>` 启动后直接播放该地址，用于验证播放链路
    static var autoPlayURL: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-PXAutoPlay"), args.count > i + 1 else { return nil }
        return URL(string: args[i + 1])
    }

    /// `-PXStayPortrait 1` 播放器不强制横屏（仅用于截图/录屏自动化）
    static var stayPortrait: Bool {
        ProcessInfo.processInfo.arguments.contains("-PXStayPortrait")
    }

    private static var didAutoPlay = false

    static func autoPlayIfNeeded(_ playback: PXPlaybackManager) {
        guard !didAutoPlay, let url = autoPlayURL else { return }
        didAutoPlay = true
        playback.open(url: url, title: "测试流")
    }
}
