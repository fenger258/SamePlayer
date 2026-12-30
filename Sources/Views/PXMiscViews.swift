import SwiftUI
import AVFoundation
import AVKit

enum PXDiagnostics {
    static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url,
                                                             includingPropertiesForKeys: [.fileSizeKey],
                                                             options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    static func cacheSizeText() -> String {
        let cache = directorySize(PXConfig.Directory.captures) + directorySize(PXConfig.Directory.recordings)
        let url = Int64(URLCache.shared.currentDiskUsage)
        return "图片缓存 \(PXFormatter.bytes.string(fromByteCount: url)) · 截图录像 \(PXFormatter.bytes.string(fromByteCount: cache))"
    }

    static func clearURLCache() {
        URLCache.shared.removeAllCachedResponses()
    }

    static func deviceReport() -> String {
        let device = UIDevice.current
        let session = AVAudioSession.sharedInstance()
        return """
        应用：\(PXConfig.displayName) \(PXConfig.version) (\(PXConfig.build))
        Bundle：\(PXConfig.bundleID)
        系统：\(device.systemName) \(device.systemVersion)
        机型：\(device.model) / \(device.name)
        屏幕：\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) @\(UIScreen.main.scale)x
        音频路由：\(session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","))
        画中画：\(AVPictureInPictureController.isPictureInPictureSupported() ? "支持" : "不支持")
        内存：\(ProcessInfo.processInfo.physicalMemory / 1024 / 1024) MB
        """
    }

    static func clearTemporary() {
        clearURLCache()
        let tmp = FileManager.default.temporaryDirectory
        if let items = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
        PXHUDCenter.shared.show(.success, "临时缓存已清理")
    }
}

struct PXDiagnosticsView: View {
    @ObservedObject private var log = PXLog.shared

    @State private var report: String = ""

    var body: some View {
        List {
            Section("设备信息") {
                Text(report)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = report
                    PXHUDCenter.shared.show(.success, "已复制")
                } label: {
                    Label("复制诊断信息", systemImage: "doc.on.doc")
                }
            }

            Section("缓存") {
                Text(PXDiagnostics.cacheSizeText()).font(.footnote).foregroundStyle(.secondary)
                Button {
                    PXDiagnostics.clearURLCache()
                    PXHUDCenter.shared.show(.success, "封面缓存已清理")
                } label: {
                    Label("清理封面缓存", systemImage: "trash")
                }
                Button {
                    PXDiagnostics.clearTemporary()
                } label: {
                    Label("清理临时文件", systemImage: "trash.slash")
                }
            }

            Section("运行日志") {
                ForEach(Array(log.lines.suffix(200).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 10.5, design: .monospaced))
                }
                Button(role: .destructive) {
                    PXLog.shared.clear()
                } label: {
                    Label("清空日志", systemImage: "clear")
                }
            }
        }
        .navigationTitle("诊断")
        .onAppear { report = PXDiagnostics.deviceReport() }
    }
}

struct PXCryptoTestView: View {
    @EnvironmentObject private var settings: PXSettings
    @State private var plain: String = "{\"title\":\"密文源\",\"data\":[]}"
    @State private var key: String = ""

    var body: some View {
        Form {
            Section("输入") {
                TextEditor(text: $plain)
                    .frame(height: 90)
                    .font(.system(.footnote, design: .monospaced))
                TextField("密钥（留空使用设置里的 sign）", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    let pass = key.isEmpty ? settings.signKey : key
                    guard !pass.isEmpty else {
                        PXHUDCenter.shared.show(.error, "请先填写密钥")
                        return
                    }
                    guard let cipher = PXCrypto.encrypt(plain, passphrase: pass) else {
                        PXHUDCenter.shared.show(.error, "加密失败")
                        return
                    }
                    let back = PXCrypto.decrypt(cipher, passphrase: pass) ?? "解密失败"
                    PXAlert.message(title: "密文", message: cipher + "\n\n还原：\n" + back)
                } label: {
                    Label("AES 加密并还原", systemImage: "lock.rotation")
                }

                Button {
                    UIPasteboard.general.string = PXCrypto.hmac(plain, secret: key.isEmpty ? settings.signKey : key)
                    PXHUDCenter.shared.show(.success, "HMAC 已复制")
                } label: {
                    Label("生成 HMAC-SHA256", systemImage: "number")
                }
            } header: {
                Text("结果")
            } footer: {
                Text("加密算法：AES-256-CBC + PKCS7，密钥由口令 SHA256 派生，随机 IV。密文格式为 iv:cipher（十六进制）。")
                    .font(.caption2)
            }
        }
        .navigationTitle("加解密测试")
        .onAppear { key = settings.signKey }
    }
}

struct PXAgreementView: View {
    private let text = """
    《同播 SamePlayer 服务与隐私协议》

    一、产品定位
    1. 同播是一款纯工具类视频播放器，提供本地视频管理、自定义网络地址播放、播放记录与截图录像等本地能力。
    2. 应用不制作、不上传、不分发、不提供任何影视视听内容，也不搭建内容服务器，仅响应用户主动发起的播放请求。
    3. 应用不主动收集、分析、上报用户行为数据，无用户画像与广告追踪。

    二、使用规则
    1. 用户自行输入的播放地址、脚本来源，其合法性与版权归属由用户自行负责。
    2. 严禁使用本应用播放违法违规或侵犯他人著作权的内容。
    3. 应用不保证第三方地址的稳定性、安全性，外部网络服务质量不作承诺。

    三、数据与隐私
    1. 播放记录、收藏、脚本、截图、录像全部保存在本机沙盒内，不上传云端。
    2. 仅在用户主动开启 iCloud 同步时，脚本与播放记录才会写入用户自己的 iCloud 钥匙值域。
    3. 应用不接入任何第三方统计 SDK，不做设备指纹与定位采集。

    四、订阅
    1. 增值功能通过 App Store 内购开通，扣费与退款均由 Apple 官方处理。
    2. 订阅可在系统「设置 → Apple ID → 订阅」中随时取消。

    五、免责
    1. 用户使用本应用产生的全部风险与结果由用户本人承担。
    2. 应用不对用户自行添加的内容承担连带责任。

    六、知识产权
    本应用的界面、图标、代码归开发者所有，未经许可不得二次分发。
    """

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote)
                .padding(16)
                .textSelection(.enabled)
        }
        .navigationTitle("服务与隐私协议")
    }
}

struct PXFeedbackView: View {
    @State private var type: String = "问题反馈"
    @State private var content: String = ""
    @State private var contact: String = ""

    private let types = ["问题反馈", "功能建议", "播放异常", "其他"]

    var body: some View {
        Form {
            Section("反馈类型") {
                Picker("类型", selection: $type) {
                    ForEach(types, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("描述") {
                TextEditor(text: $content)
                    .frame(height: 140)
                TextField("联系方式（选填）", text: $contact)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    let body = """
                    类型：\(type)
                    内容：\(content)
                    联系方式：\(contact.isEmpty ? "未填写" : contact)

                    \(PXDiagnostics.deviceReport())
                    """
                    let encoded = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    if let url = URL(string: "mailto:\(PXConfig.supportEmail)?subject=SamePlayer 反馈&body=\(encoded)") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("发送邮件", systemImage: "paperplane")
                }

                Button {
                    let body = """
                    类型：\(type)
                    内容：\(content)
                    联系方式：\(contact)

                    \(PXDiagnostics.deviceReport())
                    """
                    UIPasteboard.general.string = body
                    PXHUDCenter.shared.show(.success, "反馈全文已复制")
                } label: {
                    Label("复制反馈全文", systemImage: "doc.on.doc")
                }
            } footer: {
                Text("反馈不包含任何播放内容与个人信息，只附带设备型号与版本号。")
            }
        }
        .navigationTitle("意见反馈")
    }
}
