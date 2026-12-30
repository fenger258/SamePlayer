import SwiftUI

struct PXScriptListView: View {
    @ObservedObject private var store = PXScriptStore.shared
    @EnvironmentObject private var settings: PXSettings
    @EnvironmentObject private var engine: PXScriptEngine

    @State private var showAddSheet = false
    @State private var addURL = ""
    @State private var addName = ""
    @State private var editing: PXScript?
    @State private var showKeySheet = false
    @State private var isEditing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.scripts) { script in
                        row(script)
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            store.delete(store.scripts[index])
                        }
                    }
                    .onMove { source, destination in
                        store.move(from: source, to: destination)
                    }
                } header: {
                    Text("脚本列表（长按可拖动排序）")
                } footer: {
                    Text("脚本只是“片单来源”，应用本身不提供任何影视内容。")
                }

                Section("操作") {
                    Button {
                        showAddSheet = true
                    } label: {
                        Label("添加脚本", systemImage: "plus.circle")
                    }

                    Button {
                        store.refreshAll()
                    } label: {
                        Label("刷新全部远程脚本", systemImage: "arrow.triangle.2.circlepath")
                    }

                    Button {
                        showKeySheet = true
                    } label: {
                        Label("密文源密钥", systemImage: "key")
                    }

                    NavigationLink {
                        PXScriptDocView()
                    } label: {
                        Label("脚本 API 说明", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }
            .environment(\.editMode, .constant(isEditing ? .active : .inactive))
            .navigationTitle("脚本")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(isEditing ? "完成" : "编辑") {
                        withAnimation { isEditing.toggle() }
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) { addSheet }
            .sheet(item: $editing) { script in
                PXScriptEditorView(script: script)
                    .environmentObject(engine)
            }
            .sheet(isPresented: $showKeySheet) { PXScriptKeyView() }
        }
    }

    private func row(_ script: PXScript) -> some View {
        Button {
            editing = script
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(script.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    if settings.currentScriptID == script.id {
                        Text("当前")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(settings.theme.color.opacity(0.16), in: Capsule())
                            .foregroundStyle(settings.theme.color)
                    }
                    if store.refreshingID == script.id {
                        ProgressView().scaleEffect(0.6)
                    }
                }
                Text(script.url.isEmpty ? "本地脚本 · \(script.code.count) 字符" : script.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.vertical, 2)
        }
        .swipeActions(edge: .leading) {
            Button {
                PXSettings.shared.currentScriptID = script.id
                engine.open(script: script)
                PXHUDCenter.shared.show(.success, "已切换到 \(script.name)")
            } label: {
                Label("启用", systemImage: "checkmark.circle")
            }
            .tint(settings.theme.color)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.delete(script)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                store.refresh(script)
            } label: {
                Label("更新", systemImage: "arrow.clockwise")
            }
            .tint(.orange)
        }
    }

    private var addSheet: some View {
        NavigationStack {
            Form {
                Section("远程地址") {
                    TextField("https://example.com/script.js", text: $addURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("脚本名称（可留空）", text: $addName)
                }

                Section {
                    Button {
                        let url = addURL.trimmed
                        showAddSheet = false
                        addURL = ""
                        addName = ""
                        if url.isEmpty {
                            let script = store.add(name: "本地脚本", code: PXScriptTemplate.demoCode)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editing = script }
                        } else {
                            store.addFromRemote(url)
                        }
                    } label: {
                        Label(addURL.trimmed.isEmpty ? "新建空白脚本" : "下载并添加", systemImage: "arrow.down.circle")
                    }
                } footer: {
                    Text("留空地址则创建一个可直接编辑的本地脚本。")
                }
            }
            .navigationTitle("添加脚本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAddSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct PXScriptKeyView: View {
    @EnvironmentObject private var settings: PXSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var testText: String = "{\"hello\":\"sameplayer\"}"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("留空表示不使用密文源", text: $draft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        draft = PXCrypto.generateSignKey()
                    } label: {
                        Label("生成随机密钥", systemImage: "wand.and.stars")
                    }
                    Button {
                        settings.signKey = draft.trimmed
                        PXHUDCenter.shared.show(.success, draft.isEmpty ? "已关闭密文源" : "密钥已保存")
                    } label: {
                        Label("保存", systemImage: "checkmark.circle")
                    }
                } header: {
                    Text("密文源密钥 sign")
                } footer: {
                    Text("脚本里把 data 写成密文字符串，并附带 sign 字段，取值与本密钥一致时才会解密渲染。")
                }

                Section("自测") {
                    TextEditor(text: $testText)
                        .frame(height: 70)
                        .font(.system(.footnote, design: .monospaced))
                    Button {
                        guard !draft.isEmpty else { return }
                        if let cipher = PXCrypto.encrypt(testText, passphrase: draft) {
                            let plain = PXCrypto.decrypt(cipher, passphrase: draft) ?? "解密失败"
                            PXAlert.message(title: "密文", message: cipher + "\n\n解密结果：\n" + plain)
                        }
                    } label: {
                        Label("加密并验证", systemImage: "lock.rotation")
                    }
                }
            }
            .navigationTitle("密文源与密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear { draft = settings.signKey }
        }
    }
}
