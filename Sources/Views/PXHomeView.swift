import SwiftUI

struct PXHomeView: View {
    @EnvironmentObject private var engine: PXScriptEngine
    @EnvironmentObject private var settings: PXSettings
    @ObservedObject private var scripts = PXScriptStore.shared
    @ObservedObject private var probe = PXOnlineProbe.shared

    @State private var showScriptMenu = false
    @State private var showLinkInput = false
    @State private var linkText = ""

    private var page: PXPage? { engine.currentPage }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: max(1, min(settings.columns, 4)))
    }

    private var items: [PXMediaItem] { page?.payload.items ?? [] }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(titleText)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
        }
        .task { loadIfNeeded() }
        .onChange(of: items) { newItems in
            if settings.onlineProbe {
                probe.probe(newItems.map { $0.address })
            }
        }
        .sheet(isPresented: $showLinkInput) {
            linkInputSheet
        }
    }

    private var titleText: String {
        if let title = page?.payload.title, !title.isEmpty {
            return title
        }
        return scripts.current?.name ?? "首页"
    }

    @ViewBuilder
    private var content: some View {
        if scripts.scripts.isEmpty {
            PXEmptyState(icon: "curlybraces",
                         title: "还没有片源脚本",
                         message: "脚本是本应用的“片单来源”，支持远程 js 链接或本地编写。",
                         actionTitle: "去添加脚本") {
                NotificationCenter.default.post(name: .pxSwitchToScriptTab, object: nil)
            }
        } else if let page, page.payload.items.isEmpty {
            if page.isLoading {
                VStack(spacing: 14) {
                    ProgressView()
                    Text("正在执行脚本…").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = page.errorText {
                PXEmptyState(icon: "exclamationmark.triangle",
                             title: "这一页加载失败",
                             message: error,
                             actionTitle: "重试") {
                    engine.reloadCurrent()
                }
            } else {
                PXEmptyState(icon: "film",
                             title: "脚本没有返回内容",
                             message: "可以在脚本里调用 iUI.reloadData 返回列表，或换一个脚本。",
                             actionTitle: "重新执行") {
                    engine.reloadCurrent()
                }
            }
        } else if page == nil {
            VStack(spacing: 14) {
                ProgressView()
                Text("正在准备脚本…").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let page {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(page.payload.items.enumerated()), id: \.offset) { pair in
                        PXHomeCell(item: pair.element,
                                   status: probe.status(for: pair.element.address),
                                   showCover: settings.showCover)
                            .contentShape(Rectangle())
                            .onTapGesture { engine.select(index: pair.offset) }
                            .contextMenu {
                                Button {
                                    engine.select(index: pair.offset)
                                } label: { Label("播放", systemImage: "play.fill") }

                                if pair.element.hasAddress {
                                    Button {
                                        PXDownloadManager.shared.start(title: pair.element.name, urlString: pair.element.address)
                                    } label: { Label("下载到本地", systemImage: "arrow.down.circle") }

                                    Button {
                                        UIPasteboard.general.string = pair.element.address
                                        PXHUDCenter.shared.show(.success, "地址已复制")
                                    } label: { Label("复制地址", systemImage: "doc.on.doc") }

                                    Button {
                                        PXShare.present(text: pair.element.address)
                                    } label: { Label("分享", systemImage: "square.and.arrow.up") }

                                    Button {
                                        PXMatrixEngine.shared.loadFromHome(title: pair.element.name, address: pair.element.address)
                                    } label: { Label("加入矩阵", systemImage: "square.grid.2x2") }

                                    Button {
                                        PXLibraryStore.shared.addRemoteLink(name: pair.element.name, address: pair.element.address, image: pair.element.image)
                                    } label: { Label("收藏到媒体库", systemImage: "star") }
                                }
                            }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                if page.hasMore && !page.isLoading {
                    Button {
                        engine.loadMore()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle")
                            Text("加载更多")
                        }
                        .font(.footnote)
                        .padding(.vertical, 10)
                    }
                }

                if page.isLoading {
                    ProgressView().padding(.vertical, 16)
                }
            }
            .refreshable {
                engine.reloadCurrent()
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HStack(spacing: 12) {
                if engine.canGoBack {
                    Button {
                        engine.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                }
                Menu {
                    ForEach(scripts.scripts) { script in
                        Button {
                            PXSettings.shared.currentScriptID = script.id
                            engine.open(script: script)
                        } label: {
                            if script.id == scripts.current?.id {
                                Label(script.name, systemImage: "checkmark")
                            } else {
                                Text(script.name)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "rectangle.stack.badge.play")
                }
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    engine.reloadCurrent()
                } label: { Label("重新执行脚本", systemImage: "arrow.clockwise") }

                Button {
                    showLinkInput = true
                } label: { Label("添加播放地址", systemImage: "link.badge.plus") }

                Divider()

                ForEach(1...4, id: \.self) { count in
                    Button {
                        settings.columns = count
                    } label: {
                        if settings.columns == count {
                            Label("\(count) 列", systemImage: "checkmark")
                        } else {
                            Text("\(count) 列")
                        }
                    }
                }

                Divider()

                Toggle(isOn: Binding(get: { settings.showCover }, set: { settings.showCover = $0 })) {
                    Label("显示封面", systemImage: "photo")
                }
                Toggle(isOn: Binding(get: { settings.onlineProbe }, set: { settings.onlineProbe = $0 })) {
                    Label("在线状态检测", systemImage: "wifi")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    private func loadIfNeeded() {
        guard engine.currentPage == nil else { return }
        scripts.bootstrapIfNeeded()
        guard let script = scripts.current else { return }
        engine.open(script: script)
    }

    private var linkInputSheet: some View {
        NavigationStack {
            Form {
                Section("播放地址") {
                    TextField("https:// 或 rtmp://", text: $linkText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
            }
            .navigationTitle("添加播放地址")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showLinkInput = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        let address = linkText.trimmed
                        showLinkInput = false
                        linkText = ""
                        guard PXConfig.isPlayable(address) else {
                            PXHUDCenter.shared.show(.error, "地址无法播放")
                            return
                        }
                        PXLibraryStore.shared.addRemoteLink(name: "自定义地址", address: address)
                    }
                }
            }
        }
        .presentationDetents([.height(220)])
        .onAppear { }
    }
}

extension Notification.Name {
    static let pxSwitchToScriptTab = Notification.Name("pxSwitchToScriptTab")
}
