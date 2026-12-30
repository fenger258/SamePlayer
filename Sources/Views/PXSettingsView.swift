import SwiftUI

struct PXSettingsView: View {
    @EnvironmentObject private var settings: PXSettings
    @ObservedObject private var scripts = PXScriptStore.shared
    @ObservedObject private var store = PXStore.shared
    @ObservedObject private var cloud = PXiCloud.shared
    @ObservedObject private var matrix = PXMatrixEngine.shared

    @State private var showResetAlert = false
    @State private var cacheText = "计算中…"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(settings.theme.color.gradient)
                            .frame(width: 44, height: 44)
                            .overlay(Image(systemName: "play.tv.fill").foregroundStyle(.white))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(PXConfig.displayName).font(.headline)
                            Text("版本 \(PXConfig.version)（\(PXConfig.build)）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("本地")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(settings.theme.color.opacity(0.15), in: Capsule())
                            .foregroundStyle(settings.theme.color)
                    }
                    .padding(.vertical, 4)
                }

                Section("外观") {
                    NavigationLink {
                        PXThemeSettingsView()
                    } label: {
                        HStack {
                            Text("主题颜色")
                            Spacer()
                            Circle().fill(settings.theme.color).frame(width: 16, height: 16)
                            Text(settings.theme.title).foregroundStyle(.secondary).font(.footnote)
                        }
                    }

                    Picker("外观模式", selection: $settings.appearance) {
                        ForEach(PXAppearance.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Stepper(value: $settings.columns, in: 1...4) {
                        Text("首页列数：\(settings.columns)")
                    }

                    Toggle("显示封面", isOn: $settings.showCover)
                    Toggle("显示热度", isOn: $settings.showHot)
                }

                Section("播放") {
                    Toggle("后台继续播放", isOn: $settings.backgroundAudio)
                    Toggle("进入后台自动画中画", isOn: $settings.autoPiP)
                    Toggle("断点续播", isOn: $settings.autoResume)
                    Toggle("手势控制", isOn: $settings.gesturesEnabled)
                    Stepper(value: $settings.maxRecordSeconds, in: 30...1800, step: 30) {
                        Text("最长录像：\(Int(settings.maxRecordSeconds)) 秒")
                    }
                }

                Section("网络与脚本") {
                    Toggle("在线状态检测", isOn: $settings.onlineProbe)
                    Picker("重检间隔", selection: $settings.probeInterval) {
                        Text("5 分钟").tag(300.0)
                        Text("10 分钟").tag(600.0)
                        Text("30 分钟").tag(1800.0)
                        Text("1 小时").tag(3600.0)
                    }
                    Toggle("剪贴板自动识别链接", isOn: $settings.clipboardDetect)
                    NavigationLink {
                        PXScriptKeyView()
                    } label: {
                        HStack {
                            Text("密文源密钥")
                            Spacer()
                            Text(settings.signKey.isEmpty ? "未设置" : "已设置")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        PXScriptStore.shared.refreshAll()
                    } label: {
                        Label("刷新全部脚本", systemImage: "arrow.triangle.2.circlepath")
                    }
                    NavigationLink {
                        PXRoomView()
                    } label: {
                        Label("局域网同看房间", systemImage: "person.2.wave.2")
                    }
                }

                Section("矩阵") {
                    Picker("默认屏数", selection: Binding(get: { matrix.layout }, set: { matrix.setLayout($0) })) {
                        Text("1 屏").tag(1)
                        Text("2 屏").tag(2)
                        Text("4 屏").tag(4)
                    }
                    Toggle("保留矩阵音频", isOn: $settings.matrixKeepAudio)
                    Text("矩阵会同时保持多路解码，设备发热与耗电会增加，属于正常现象。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("同步") {
                    Toggle("iCloud 同步", isOn: $settings.iCloudEnabled)
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(cloud.statusText).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("订阅") {
                    NavigationLink {
                        PXSubscriptionView()
                    } label: {
                        HStack {
                            Text("解锁全部功能")
                            Spacer()
                            Text(store.unlocked ? "已解锁" : "未开通")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("高级") {
                    NavigationLink {
                        PXCryptoTestView()
                    } label: {
                        Label("加解密测试", systemImage: "lock.shield")
                    }
                    NavigationLink {
                        PXDiagnosticsView()
                    } label: {
                        Label("运行诊断与日志", systemImage: "stethoscope")
                    }
                    Button {
                        PXLibraryStore.shared.reload()
                        PXDownloadManager.shared.reload()
                        PXHUDCenter.shared.show(.success, "已刷新本地索引")
                    } label: {
                        Label("重新扫描本地文件", systemImage: "arrow.clockwise")
                    }
                }

                Section("关于") {
                    NavigationLink {
                        PXAgreementView()
                    } label: {
                        Label("服务与隐私协议", systemImage: "doc.text")
                    }
                    NavigationLink {
                        PXFeedbackView()
                    } label: {
                        Label("意见反馈", systemImage: "envelope")
                    }
                    HStack {
                        Text("开发者")
                        Spacer()
                        Text("SamePlayer").foregroundStyle(.secondary)
                    }
                    Button(role: .destructive) {
                        showResetAlert = true
                    } label: {
                        Label("恢复默认设置", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle("设置")
            .alert("恢复默认设置？", isPresented: $showResetAlert) {
                Button("取消", role: .cancel) { }
                Button("恢复", role: .destructive) {
                    settings.theme = .blue
                    settings.appearance = .system
                    settings.columns = 2
                    settings.showCover = true
                    settings.onlineProbe = true
                    settings.clipboardDetect = false
                    PXHUDCenter.shared.show(.success, "已恢复默认")
                }
            } message: {
                Text("只会重置界面与播放偏好，不会删除脚本和本地视频。")
            }
            .onAppear {
                cacheText = PXDiagnostics.cacheSizeText()
            }
        }
    }
}

struct PXThemeSettingsView: View {
    @EnvironmentObject private var settings: PXSettings

    private let columns = [GridItem(.adaptive(minimum: 62), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(PXThemeColor.allCases) { item in
                    Button {
                        settings.theme = item
                        PXHaptics.light()
                    } label: {
                        VStack(spacing: 6) {
                            Circle()
                                .fill(item.color.gradient)
                                .frame(width: 42, height: 42)
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(settings.theme == item ? 0.9 : 0), lineWidth: 2)
                                )
                                .overlay(
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.white)
                                        .opacity(settings.theme == item ? 1 : 0)
                                )
                            Text(item.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("主题颜色")
    }
}

struct PXSubscriptionView: View {
    @ObservedObject private var store = PXStore.shared

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("解锁全部潜能").font(.headline)
                    Text("订阅仅解锁本机增值功能，不涉及任何云端服务与内容提供。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("可选方案") {
                if store.products.isEmpty {
                    ForEach(PXStore.Tier.allCases) { tier in
                        HStack {
                            Text(tier.title)
                            Spacer()
                            Text("等待配置").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    ForEach(store.products, id: \.id) { product in
                        Button {
                            store.purchase(product)
                        } label: {
                            HStack {
                                Text(product.displayName)
                                Spacer()
                                Text(product.displayPrice).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section {
                Button {
                    store.restore()
                } label: {
                    Label("恢复购买", systemImage: "arrow.clockwise")
                }
                Button {
                    store.load()
                } label: {
                    Label("重新加载商品", systemImage: "arrow.down.circle")
                }
                if let message = store.message {
                    Text(message).font(.caption2).foregroundStyle(.secondary)
                }
            } footer: {
                Text("订阅由 App Store 扣费，可在系统「设置 → Apple ID → 订阅」中随时取消。")
            }
        }
        .navigationTitle("订阅")
        .onAppear { store.load() }
    }
}
