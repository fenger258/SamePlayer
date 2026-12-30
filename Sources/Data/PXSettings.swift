import SwiftUI

/// 全局设置。键名沿用 px_ 前缀，与脚本、数据库隔离。
final class PXSettings: ObservableObject {
    static let shared = PXSettings()

    private let defaults = UserDefaults.standard

    @Published var theme: PXThemeColor {
        didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
    }
    @Published var appearance: PXAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }
    @Published var columns: Int {
        didSet { defaults.set(columns, forKey: Key.columns) }
    }
    @Published var showCover: Bool {
        didSet { defaults.set(showCover, forKey: Key.showCover) }
    }
    @Published var showHot: Bool {
        didSet { defaults.set(showHot, forKey: Key.showHot) }
    }
    @Published var onlineProbe: Bool {
        didSet { defaults.set(onlineProbe, forKey: Key.onlineProbe) }
    }
    @Published var probeInterval: Double {
        didSet { defaults.set(probeInterval, forKey: Key.probeInterval) }
    }
    @Published var clipboardDetect: Bool {
        didSet { defaults.set(clipboardDetect, forKey: Key.clipboardDetect) }
    }
    @Published var backgroundAudio: Bool {
        didSet { defaults.set(backgroundAudio, forKey: Key.backgroundAudio) }
    }
    @Published var autoPiP: Bool {
        didSet { defaults.set(autoPiP, forKey: Key.autoPiP) }
    }
    @Published var autoResume: Bool {
        didSet { defaults.set(autoResume, forKey: Key.autoResume) }
    }
    @Published var gesturesEnabled: Bool {
        didSet { defaults.set(gesturesEnabled, forKey: Key.gestures) }
    }
    @Published var matrixColumns: Int {
        didSet { defaults.set(matrixColumns, forKey: Key.matrixColumns) }
    }
    @Published var matrixKeepAudio: Bool {
        didSet { defaults.set(matrixKeepAudio, forKey: Key.matrixKeepAudio) }
    }
    @Published var matrixExitAction: String {
        didSet { defaults.set(matrixExitAction, forKey: Key.matrixExit) }
    }
    @Published var iCloudEnabled: Bool {
        didSet {
            defaults.set(iCloudEnabled, forKey: Key.icloud)
            PXiCloud.shared.setEnabled(iCloudEnabled)
        }
    }
    @Published var signKey: String {
        didSet { defaults.set(signKey, forKey: Key.signKey) }
    }
    @Published var maxRecordSeconds: Double {
        didSet { defaults.set(maxRecordSeconds, forKey: Key.maxRecord) }
    }
    @Published var probeCover: Bool {
        didSet { defaults.set(probeCover, forKey: Key.probeCover) }
    }
    @Published var currentScriptID: String? {
        didSet { defaults.set(currentScriptID, forKey: Key.currentScript) }
    }

    private enum Key {
        static let theme = "px_theme"
        static let appearance = "px_appearance"
        static let columns = "px_columns"
        static let showCover = "px_show_cover"
        static let showHot = "px_show_hot"
        static let onlineProbe = "px_online_probe"
        static let probeInterval = "px_probe_interval"
        static let clipboardDetect = "px_clipboard_detect"
        static let backgroundAudio = "px_background_audio"
        static let autoPiP = "px_auto_pip"
        static let autoResume = "px_auto_resume"
        static let gestures = "px_gestures"
        static let matrixColumns = "px_matrix_columns"
        static let matrixKeepAudio = "px_matrix_keep_audio"
        static let matrixExit = "px_matrix_exit"
        static let icloud = "px_icloud"
        static let signKey = "px_sign_key"
        static let maxRecord = "px_max_record"
        static let probeCover = "px_probe_cover"
        static let currentScript = "px_current_script"
    }

    private init() {
        theme = PXThemeColor(rawValue: defaults.string(forKey: Key.theme) ?? "") ?? .blue
        appearance = PXAppearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        let storedColumns = defaults.integer(forKey: Key.columns)
        columns = storedColumns == 0 ? 2 : min(max(storedColumns, 1), 4)
        showCover = defaults.object(forKey: Key.showCover) as? Bool ?? true
        showHot = defaults.object(forKey: Key.showHot) as? Bool ?? true
        onlineProbe = defaults.object(forKey: Key.onlineProbe) as? Bool ?? true
        probeInterval = defaults.double(forKey: Key.probeInterval) == 0 ? 300 : defaults.double(forKey: Key.probeInterval)
        clipboardDetect = defaults.object(forKey: Key.clipboardDetect) as? Bool ?? false
        backgroundAudio = defaults.object(forKey: Key.backgroundAudio) as? Bool ?? true
        autoPiP = defaults.object(forKey: Key.autoPiP) as? Bool ?? false
        autoResume = defaults.object(forKey: Key.autoResume) as? Bool ?? true
        gesturesEnabled = defaults.object(forKey: Key.gestures) as? Bool ?? true
        let matrixColumns = defaults.integer(forKey: Key.matrixColumns)
        self.matrixColumns = matrixColumns == 0 ? 2 : matrixColumns
        matrixKeepAudio = defaults.object(forKey: Key.matrixKeepAudio) as? Bool ?? false
        matrixExitAction = defaults.string(forKey: Key.matrixExit) ?? "destroy"
        iCloudEnabled = defaults.object(forKey: Key.icloud) as? Bool ?? false
        signKey = defaults.string(forKey: Key.signKey) ?? ""
        maxRecordSeconds = defaults.double(forKey: Key.maxRecord) == 0 ? 300 : defaults.double(forKey: Key.maxRecord)
        probeCover = defaults.object(forKey: Key.probeCover) as? Bool ?? false
        currentScriptID = defaults.string(forKey: Key.currentScript)
    }

    func registerDefaults() {
        if currentScriptID == nil, let first = PXScriptStore.shared.scripts.first {
            currentScriptID = first.id
        }
    }

    var colorScheme: ColorScheme? { appearance.colorScheme }
}
