import Foundation
import JavaScriptCore
import UIKit

/// JavaScriptCore 脚本引擎：负责执行 iPlayerMain / iPlayerDidSelectIndexPath，
/// 并把 iUI / iNetwork / iNotify / iCrypto 桥接回原生。
final class PXScriptEngine: NSObject, ObservableObject {
    static let shared = PXScriptEngine()

    @Published private(set) var pages: [PXPage] = []
    @Published private(set) var consoleLines: [String] = []
    @Published var isRunning = false
    @Published var lastError: String?

    private var context: JSContext?
    private var loadedScriptID: String = ""
    private var loadedCode: Int = 0
    private var timers: [Int: Timer] = [:]
    private var workItems: [Int: DispatchWorkItem] = [:]
    private var timerSeq = 0
    private var pendingAppend = false
    private var pendingPageIndex = 0

    private let consoleLimit = 400

    private override init() { super.init() }

    var currentPage: PXPage? { pages.last }
    var canGoBack: Bool { pages.count > 1 }
    var scriptID: String { loadedScriptID }

    // MARK: - 对外入口

    func open(script: PXScript) {
        guard !script.code.trimmed.isEmpty else {
            lastError = "脚本文本为空"
            PXHUDCenter.shared.show(.error, "脚本文本为空")
            return
        }
        teardown()
        pages = []
        do {
            try prepareContext(for: script)
        } catch {
            lastError = error.localizedDescription
            PXHUDCenter.shared.show(.error, error.localizedDescription)
            return
        }
        var page = PXPage(scriptID: script.id, scriptName: script.name, number: 1, index: 0)
        page.isLoading = true
        pages.append(page)
        runMain(number: 1, index: 0, pageIndex: 0, append: false)
    }

    func reloadCurrent() {
        guard let page = pages.last, let script = PXScriptStore.shared.scripts.first(where: { $0.id == page.scriptID }) else {
            if let script = PXScriptStore.shared.current { open(script: script) }
            return
        }
        teardown()
        pages = []
        do {
            try prepareContext(for: script)
        } catch {
            PXHUDCenter.shared.show(.error, error.localizedDescription)
            return
        }
        var first = PXPage(scriptID: script.id, scriptName: script.name, number: page.number, index: page.index)
        first.isLoading = true
        pages.append(first)
        runMain(number: page.number, index: page.index, pageIndex: 0, append: false)
    }

    func loadMore() {
        guard let page = pages.last, !page.isLoading else { return }
        runMain(number: page.number, index: page.index, pageIndex: page.pageIndex + 1, append: true)
    }

    func goBack() {
        guard pages.count > 1 else { return }
        pages.removeLast()
        lastError = nil
    }

    func select(index: Int) {
        guard let page = pages.last, index >= 0, index < page.payload.items.count else { return }
        let item = page.payload.items[index]
        let countBefore = pages.count

        invoke("iPlayerDidSelectIndexPath", argsJSON: "[{\"number\":\(page.number),\"index\":\(index)}]")

        if pages.count != countBefore { return }

        if item.hasAddress, let url = item.playURL {
            PXPlaybackManager.shared.open(url: url,
                                          title: item.name,
                                          headers: [:],
                                          artwork: item.image,
                                          scriptID: page.scriptID)
            PXHistoryStore.shared.record(title: item.name, address: item.address, image: item.image, scriptID: page.scriptID)
            return
        }

        if item.pushNext || !item.hasAddress {
            var next = PXPage(scriptID: page.scriptID, scriptName: page.scriptName, number: page.number + 1, index: index)
            next.isLoading = true
            pages.append(next)
            runMain(number: page.number + 1, index: index, pageIndex: 0, append: false)
        }
    }

    func closePage() {
        goBack()
    }

    func clearConsole() {
        consoleLines.removeAll()
    }

    // MARK: - 执行

    private func prepareContext(for script: PXScript) throws {
        guard let ctx = JSContext() else { throw PXError.message("无法创建 JS 运行环境") }
        ctx.exceptionHandler = { [weak self] _, exception in
            let text = exception?.toString() ?? "未知异常"
            self?.appendConsole("❌ 异常: \(text)")
            self?.lastError = text
        }

        bindBridge(on: ctx, script: script)

        ctx.evaluateScript(Self.bootstrapJS)
        if let exception = ctx.exception {
            throw PXError.message("桥接初始化失败: \(exception.toString() ?? "")")
        }

        if !script.code.trimmed.isEmpty {
            let source = URL(string: "https://sameplayer.local/\(script.id).js")
            ctx.evaluateScript(script.code, withSourceURL: source)
            if let exception = ctx.exception {
                throw PXError.message("脚本语法错误: \(exception.toString() ?? "")")
            }
        }
        if ctx.objectForKeyedSubscript("iPlayerMain")?.isUndefined ?? true {
            throw PXError.message("脚本缺少 iPlayerMain 入口")
        }
        context = ctx
        loadedScriptID = script.id
        loadedCode = script.code.hashValue
    }

    private func runMain(number: Int, index: Int, pageIndex: Int, append: Bool) {
        guard context != nil else { return }
        pendingAppend = append
        pendingPageIndex = pageIndex
        if var page = pages.last {
            page.isLoading = true
            page.pageIndex = pageIndex
            pages[pages.count - 1] = page
        }
        isRunning = true
        PXHUDCenter.shared.show(.wait, "加载中…", autoHide: 0)
        invoke("iPlayerMain", argsJSON: "[\(number),\(index),\(pageIndex)]")
    }

    @discardableResult
    private func invoke(_ function: String, argsJSON: String) -> String {
        guard let ctx = context, let fn = ctx.objectForKeyedSubscript("__invoke") else { return "missing" }
        let result = fn.call(withArguments: [function, argsJSON])
        return result?.toString() ?? "unknown"
    }

    private func teardown() {
        for (_, timer) in timers { timer.invalidate() }
        for (_, item) in workItems { item.cancel() }
        timers.removeAll()
        workItems.removeAll()
        context = nil
        loadedScriptID = ""
        isRunning = false
        PXHUDCenter.shared.clear()
    }

    private func appendConsole(_ text: String) {
        DispatchQueue.main.async {
            self.consoleLines.append(text)
            if self.consoleLines.count > self.consoleLimit {
                self.consoleLines.removeFirst(self.consoleLines.count - self.consoleLimit)
            }
        }
        PXLog.shared.append(text)
    }

    // MARK: - 数据落地

    private func applyReload(_ json: String) {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let root = object as? [String: Any] else {
            finishLoading(error: "reloadData 传入了无法解析的数据")
            return
        }

        var payload = PXPagePayload()
        payload.title = (root["title"] as? String)?.trimmed ?? ""
        payload.canPlay = (root["canPlay"] as? Bool) ?? true
        payload.mutableDuty = (root["mutableDuty"] as? Bool) ?? false

        var items: [PXMediaItem] = []
        if let list = root["data"] as? [[String: Any]] {
            for (index, raw) in list.enumerated() {
                items.append(PXMediaItem.parse(raw, index: index))
            }
        } else if let cipher = root["data"] as? String, !cipher.isEmpty {
            let sign = (root["sign"] as? String) ?? ""
            let key = PXSettings.shared.signKey
            guard !key.isEmpty, sign == key, let plain = PXCrypto.decrypt(cipher, passphrase: key) else {
                finishLoading(error: "密文源解密失败：请检查 sign 与 App 内密钥是否一致")
                return
            }
            if let plainData = plain.data(using: .utf8),
               let list = try? JSONSerialization.jsonObject(with: plainData) as? [[String: Any]] {
                for (index, raw) in list.enumerated() {
                    items.append(PXMediaItem.parse(raw, index: index))
                }
            } else {
                finishLoading(error: "密文内容不是合法列表")
                return
            }
        } else if root["data"] != nil {
            finishLoading(error: "data 字段类型不支持（需要数组或密文字符串）")
            return
        }

        payload.items = items

        guard !pages.isEmpty else { return }
        var page = pages[pages.count - 1]
        if pendingAppend {
            let base = page.payload.items.count
            for (offset, var item) in payload.items.enumerated() {
                item.index = base + offset
                page.payload.items.append(item)
            }
            page.payload.title = payload.title.isEmpty ? page.payload.title : payload.title
        } else {
            page.payload = payload
            page.payload.title = payload.title.isEmpty ? page.scriptName : payload.title
        }
        page.pageIndex = pendingPageIndex
        page.hasMore = payload.items.count > 0
        page.didLoad = true
        page.isLoading = false
        page.errorText = nil
        pages[pages.count - 1] = page
        isRunning = false
        PXHUDCenter.shared.clear()
    }

    private func finishLoading(error: String?) {
        isRunning = false
        PXHUDCenter.shared.clear()
        guard !pages.isEmpty else { return }
        var page = pages[pages.count - 1]
        page.isLoading = false
        page.didLoad = true
        page.errorText = error
        pages[pages.count - 1] = page
        if let error {
            lastError = error
            PXHUDCenter.shared.show(.error, error)
        }
    }

    // MARK: - 桥接绑定

    private func bindBridge(on ctx: JSContext, script: PXScript) {
        let log: @convention(block) (String) -> Void = { [weak self] text in
            self?.appendConsole(text)
        }
        ctx.setObject(unsafeBitCast(log, to: AnyObject.self), forKeyedSubscript: "__log" as NSString)

        let hud: @convention(block) (String, String) -> Void = { style, message in
            let mapped = PXHUDStyle(rawValue: style) ?? .info
            PXHUDCenter.shared.show(mapped, message, autoHide: mapped == .wait ? 0 : 2.2)
        }
        ctx.setObject(unsafeBitCast(hud, to: AnyObject.self), forKeyedSubscript: "__hud" as NSString)

        let clearHUD: @convention(block) () -> Void = {
            PXHUDCenter.shared.clear()
        }
        ctx.setObject(unsafeBitCast(clearHUD, to: AnyObject.self), forKeyedSubscript: "__clearHUD" as NSString)

        let reload: @convention(block) (String) -> Void = { [weak self] json in
            self?.applyReload(json)
        }
        ctx.setObject(unsafeBitCast(reload, to: AnyObject.self), forKeyedSubscript: "__reload" as NSString)

        let alert: @convention(block) (String, String, String, JSValue) -> Void = { title, message, actionsJSON, callback in
            var actions: [String] = []
            if let data = actionsJSON.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data),
               let list = object as? [String] {
                actions = list
            }
            PXAlert.sheet(title: title, message: message, actions: actions) { index, name, texts in
                let args: [Any] = [index, name, texts]
                callback.call(withArguments: args)
            }
        }
        ctx.setObject(unsafeBitCast(alert, to: AnyObject.self), forKeyedSubscript: "__alert" as NSString)

        let play: @convention(block) (String) -> Void = { address in
            guard PXConfig.isPlayable(address), let url = URL(string: address) else {
                PXHUDCenter.shared.show(.error, "播放地址无效")
                return
            }
            PXPlaybackManager.shared.open(url: url, title: address, headers: [:], artwork: "", scriptID: nil)
        }
        ctx.setObject(unsafeBitCast(play, to: AnyObject.self), forKeyedSubscript: "__play" as NSString)

        let version: @convention(block) () -> String = { PXConfig.version }
        ctx.setObject(unsafeBitCast(version, to: AnyObject.self), forKeyedSubscript: "__version" as NSString)

        let namespace = "px_js_\(script.id)_"
        let read: @convention(block) (String) -> String = { key in
            UserDefaults.standard.string(forKey: namespace + key) ?? ""
        }
        ctx.setObject(unsafeBitCast(read, to: AnyObject.self), forKeyedSubscript: "__read" as NSString)

        let write: @convention(block) (String, String) -> Void = { value, key in
            UserDefaults.standard.set(value, forKey: namespace + key)
        }
        ctx.setObject(unsafeBitCast(write, to: AnyObject.self), forKeyedSubscript: "__write" as NSString)

        let remove: @convention(block) (String) -> Void = { key in
            UserDefaults.standard.removeObject(forKey: namespace + key)
        }
        ctx.setObject(unsafeBitCast(remove, to: AnyObject.self), forKeyedSubscript: "__remove" as NSString)

        let net: @convention(block) (String, String, JSValue) -> Void = { method, optionsJSON, callback in
            PXScriptEngine.performNetwork(method: method, optionsJSON: optionsJSON, callback: callback, ctx: ctx)
        }
        ctx.setObject(unsafeBitCast(net, to: AnyObject.self), forKeyedSubscript: "__net" as NSString)

        let notify: @convention(block) (String, String, String, String) -> Void = { title, subtitle, detail, metaJSON in
            PXNotificationCenter.post(title: title, subtitle: subtitle, detail: detail, metaJSON: metaJSON, scriptID: script.id)
        }
        ctx.setObject(unsafeBitCast(notify, to: AnyObject.self), forKeyedSubscript: "__notify" as NSString)

        let setTimer: @convention(block) (Double, Double, JSValue) -> Int = { [weak self] delay, repeatFlag, fn in
            guard let self else { return 0 }
            self.timerSeq += 1
            let identifier = self.timerSeq
            let interval = max(delay, 1) / 1000.0
            if repeatFlag > 0 {
                let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
                    fn.call(withArguments: [])
                }
                RunLoop.main.add(timer, forMode: .common)
                self.timers[identifier] = timer
            } else {
                let item = DispatchWorkItem {
                    fn.call(withArguments: [])
                }
                self.workItems[identifier] = item
                DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: item)
            }
            return identifier
        }
        ctx.setObject(unsafeBitCast(setTimer, to: AnyObject.self), forKeyedSubscript: "__setTimer" as NSString)

        let clearTimer: @convention(block) (Int) -> Void = { [weak self] identifier in
            guard let self else { return }
            self.timers[identifier]?.invalidate()
            self.timers[identifier] = nil
            self.workItems[identifier]?.cancel()
            self.workItems[identifier] = nil
        }
        ctx.setObject(unsafeBitCast(clearTimer, to: AnyObject.self), forKeyedSubscript: "__clearTimer" as NSString)

        let crypto: @convention(block) (String, String) -> String = { action, payload in
            guard let data = payload.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
            let text = (object["text"] as? String) ?? ""
            let key = (object["key"] as? String) ?? PXSettings.shared.signKey
            switch action {
            case "encrypt": return PXCrypto.encrypt(text, passphrase: key) ?? ""
            case "decrypt": return PXCrypto.decrypt(text, passphrase: key) ?? ""
            case "hmac": return PXCrypto.hmac(text, secret: key)
            default: return ""
            }
        }
        ctx.setObject(unsafeBitCast(crypto, to: AnyObject.self), forKeyedSubscript: "__crypto" as NSString)

        let copyBlock: @convention(block) (String) -> Void = { text in
            UIPasteboard.general.string = text
        }
        ctx.setObject(unsafeBitCast(copyBlock, to: AnyObject.self), forKeyedSubscript: "__copy" as NSString)

        let openURL: @convention(block) (String) -> Void = { text in
            guard let url = URL(string: text) else { return }
            UIApplication.shared.open(url)
        }
        ctx.setObject(unsafeBitCast(openURL, to: AnyObject.self), forKeyedSubscript: "__openURL" as NSString)
    }

    // MARK: - 网络

    fileprivate static func performNetwork(method: String, optionsJSON: String, callback: JSValue, ctx: JSContext) {
        guard let data = optionsJSON.data(using: .utf8),
              let options = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            callback.call(withArguments: [JSValue(nullIn: ctx), JSValue(nullIn: ctx), ""])
            return
        }
        guard let urlString = options["url"] as? String, let url = URL(string: urlString) else {
            callback.call(withArguments: ["链接无效", JSValue(nullIn: ctx), ""])
            return
        }

        var headers: [String: String] = [:]
        if let raw = options["headers"] as? [String: Any] {
            for (k, v) in raw { headers[k] = String(describing: v) }
        }
        let timeout = (options["timeout"] as? Double) ?? 20
        var body: Data?
        if method.lowercased() == "post" {
            if let dict = options["body"] as? [String: Any] {
                body = try? JSONSerialization.data(withJSONObject: dict)
                if headers["Content-Type"] == nil { headers["Content-Type"] = "application/json" }
            } else if let string = options["body"] as? String {
                body = string.data(using: .utf8)
            }
        }

        PXNetwork.request(url, method: method, headers: headers, body: body, timeout: timeout) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let response):
                    let res: [String: Any] = ["status": response.status, "headers": response.headers]
                    callback.call(withArguments: [JSValue(nullIn: ctx), res, response.body])
                case .failure(let error):
                    callback.call(withArguments: [error.localizedDescription, JSValue(nullIn: ctx), ""])
                }
            }
        }
    }
}

// MARK: - 启动器

extension PXScriptEngine {
    static let bootstrapJS: String = """
    var __consoleLines = [];

    var console = (function () {
        function joinArgs(args) {
            var out = [];
            for (var i = 0; i < args.length; i++) {
                var v = args[i];
                if (typeof v === 'string') { out.push(v); }
                else { try { out.push(JSON.stringify(v)); } catch (e) { out.push(String(v)); } }
            }
            return out.join(' ');
        }
        return {
            log: function () { __log(joinArgs(arguments)); },
            info: function () { __log(joinArgs(arguments)); },
            warn: function () { __log('[warn] ' + joinArgs(arguments)); },
            error: function () { __log('[error] ' + joinArgs(arguments)); }
        };
    })();

    var iUI = {
        showHUD: function (style, message) { __hud(String(style || 'info'), String(message == null ? '' : message)); },
        clearAllHUD: function () { __clearHUD(); },
        reloadData: function (data) { __reload(JSON.stringify(data || {})); },
        alert: function (title, message, actions, callback) {
            var list = [];
            if (actions && actions.length) { for (var i = 0; i < actions.length; i++) { list.push(String(actions[i])); } }
            __alert(String(title || ''), String(message || ''), JSON.stringify(list), callback || function () {});
        },
        play: function (url) { __play(String(url || '')); },
        appVersion: function () { return String(__version()); },
        read: function (key) {
            var raw = String(__read(String(key)) || '');
            if (!raw) { return null; }
            try { return JSON.parse(raw); } catch (e) { return raw; }
        },
        write: function (value, key) { __write(JSON.stringify(value === undefined ? null : value), String(key)); },
        remove: function (key) { __remove(String(key)); },
        copy: function (text) { __copy(String(text)); },
        openURL: function (url) { __openURL(String(url)); },
        toast: function (message) { __hud('info', String(message)); }
    };

    var iNetwork = {
        get: function (options, callback) { __net('get', JSON.stringify(options || {}), callback || function () {}); },
        post: function (options, callback) { __net('post', JSON.stringify(options || {}), callback || function () {}); }
    };

    var iNotify = {
        notify: function (title, subtitle, detail, extra) {
            __notify(String(title || ''), String(subtitle || ''), String(detail || ''), JSON.stringify(extra || {}));
        }
    };

    var iCrypto = {
        encrypt: function (text, key) { return String(__crypto('encrypt', JSON.stringify({ text: String(text), key: String(key || '') })) || ''); },
        decrypt: function (text, key) { return String(__crypto('decrypt', JSON.stringify({ text: String(text), key: String(key || '') })) || ''); },
        hmac: function (text, key) { return String(__crypto('hmac', JSON.stringify({ text: String(text), key: String(key || '') })) || ''); }
    };

    var iPlayer = { version: function () { return String(__version()); } };

    function setTimeout(fn, ms) { return __setTimer(Number(ms) || 0, 0, fn); }
    function setInterval(fn, ms) { return __setTimer(Number(ms) || 0, 1, fn); }
    function clearTimeout(id) { __clearTimer(Number(id) || 0); }
    function clearInterval(id) { __clearTimer(Number(id) || 0); }
    function requestAnimationFrame(fn) { return setTimeout(function () { fn(Date.now()); }, 16); }

    function __invoke(name, argsJSON) {
        var fn = globalThis[name];
        if (typeof fn !== 'function') { return 'missing'; }
        var args = [];
        try { args = JSON.parse(argsJSON); } catch (e) { args = []; }
        try {
            var result = fn.apply(null, args);
            if (result && typeof result.then === 'function') {
                result.then(null, function (error) {
                    __log('❌ 异步异常: ' + (error && error.message ? error.message : error));
                    __hud('error', '脚本异常: ' + (error && error.message ? error.message : error));
                });
            }
            return 'ok';
        } catch (error) {
            __log('❌ 脚本异常: ' + (error && error.stack ? error.stack : error));
            __hud('error', '脚本异常: ' + (error && error.message ? error.message : error));
            return 'error';
        }
    }
    """
}
