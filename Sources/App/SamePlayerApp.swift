import SwiftUI
import AVFoundation

@main
struct SamePlayerApp: App {
    @UIApplicationDelegateAdaptor(PXAppDelegate.self) private var appDelegate
    @StateObject private var settings = PXSettings.shared
    @StateObject private var engine = PXScriptEngine.shared
    @StateObject private var playback = PXPlaybackManager.shared

    var body: some Scene {
        WindowGroup {
            PXRootView()
                .environmentObject(settings)
                .environmentObject(engine)
                .environmentObject(playback)
                .tint(settings.theme.color)
                .onAppear { PXBootstrap.start() }
        }
    }
}

final class PXAppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        PXAppDelegate.orientationLock
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PXAudioSession.configure()
        return true
    }

    func application(_ app: UIApplication,
                     open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return PXURLOpen.handle(url)
    }
}

enum PXAudioSession {
    static func configure() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            PXLog.shared.append("音频会话初始化失败: \(error.localizedDescription)")
        }
    }

    static func allowRecording(_ allowed: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            if allowed {
                try session.setCategory(.playAndRecord, mode: .videoChat, options: [.allowBluetooth, .defaultToSpeaker])
            } else {
                try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
            }
            try session.setActive(true)
        } catch {
            PXLog.shared.append("音频会话切换失败: \(error.localizedDescription)")
        }
    }
}

enum PXBootstrap {
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        PXSettings.shared.registerDefaults()
        PXLibraryStore.shared.reload()
        PXDownloadManager.shared.reload()
        PXScriptStore.shared.bootstrapIfNeeded()
        PXNowPlaying.shared.activate()
        PXClipboardDaemon.shared.start()
        PXiCloud.shared.startIfEnabled()
        PXOnlineProbe.shared.startAutoRefresh()
    }
}
