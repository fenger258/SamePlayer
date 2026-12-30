import SwiftUI

struct PXScriptEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var engine: PXScriptEngine
    @ObservedObject private var store = PXScriptStore.shared
    @ObservedObject private var logBuffer = PXLog.shared

    private let script: PXScript
    @State private var text: String
    @State private var showConsole = false
    @State private var showDiscardAlert = false

    init(script: PXScript) {
        self.script = script
        _text = State(initialValue: script.code)
    }

    private var hasChanges: Bool { text != script.code }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextEditor(text: $text)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Color(.secondarySystemBackground))

                HStack(spacing: 14) {
                    Text("\(text.split(separator: "\n", omittingEmptySubsequences: false).count) 行 · \(text.count) 字符")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        showConsole = true
                    } label: {
                        Label("控制台", systemImage: "terminal")
                            .font(.caption)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.bar)
            }
            .navigationTitle(script.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        if hasChanges { showDiscardAlert = true } else { dismiss() }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            text = PXScriptTemplate.demoCode
                        } label: { Label("插入演示模板", systemImage: "doc.badge.plus") }

                        Button {
                            store.refresh(script)
                            if let updated = store.scripts.first(where: { $0.id == script.id }) {
                                text = updated.code
                            }
                        } label: { Label("从远程重新下载", systemImage: "arrow.down.circle") }

                        Button {
                            store.duplicate(script)
                        } label: { Label("复制一份脚本", systemImage: "doc.on.doc") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }

                    Button {
                        save()
                        PXHUDCenter.shared.show(.success, "已保存")
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .disabled(!hasChanges)

                    Button {
                        save()
                        engine.open(script: currentScript())
                        dismiss()
                    } label: {
                        Image(systemName: "play.circle.fill")
                    }
                }
            }
            .alert("有未保存的更改", isPresented: $showDiscardAlert) {
                Button("保存并关闭") { save(); dismiss() }
                Button("直接关闭", role: .destructive) { dismiss() }
                Button("取消", role: .cancel) { }
            }
            .sheet(isPresented: $showConsole) {
                consoleSheet
            }
        }
    }

    private func currentScript() -> PXScript {
        var copy = script
        copy.code = text
        return copy
    }

    private func save() {
        var copy = script
        copy.code = text
        store.update(copy)
        if PXSettings.shared.currentScriptID == nil {
            PXSettings.shared.currentScriptID = copy.id
        }
        PXHUDCenter.shared.show(.success, "已保存")
    }

    private var consoleSheet: some View {
        NavigationStack {
            List {
                ForEach(Array(logBuffer.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 11, design: .monospaced))
                }
            }
            .listStyle(.plain)
            .navigationTitle("控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showConsole = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { PXLog.shared.clear() }
                }
            }
        }
    }
}

struct PXScriptDocView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Group {
                    Text("脚本入口").font(.headline)
                    Text("""
                    async function iPlayerMain(number, index, page) { … }
                    """)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

                    Text("number 是页面层级（从 1 开始），index 是父级列表点击的索引（从 0 开始），page 是分页页码（从 0 开始）。")
                        .font(.subheadline)
                }

                Group {
                    Text("iUI").font(.headline)
                    docLine("iUI.showHUD('wait'|'succ'|'error'|'info', 文本)")
                    docLine("iUI.clearAllHUD()")
                    docLine("iUI.reloadData({ title, canPlay, data: [ … ] })")
                    docLine("iUI.alert(标题, 内容, ['取消:cancel','删除:destructive','输入框:textField'], 回调(index, 标题, 文本数组))")
                    docLine("iUI.play(url) / iUI.appVersion() / iUI.copy(文本)")
                    docLine("iUI.read(key) / iUI.write(value, key) / iUI.remove(key)")
                }

                Group {
                    Text("iNetwork").font(.headline)
                    docLine("iNetwork.get({ url, headers, timeout }, (err, res, body) => {})")
                    docLine("iNetwork.post({ url, headers, body, timeout }, (err, res, body) => {})")
                }

                Group {
                    Text("iNotify / iCrypto").font(.headline)
                    docLine("iNotify.notify(标题, 副标题, 内容, { 'open-url': 地址, 'media-url': 封面 })")
                    docLine("iCrypto.encrypt(文本, 密钥) / decrypt / hmac")
                }

                Group {
                    Text("列表字段").font(.headline)
                    Text(PXScriptTemplate.readme)
                        .font(.footnote)
                }
            }
            .padding(16)
        }
        .navigationTitle("脚本 API")
    }

    private func docLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
