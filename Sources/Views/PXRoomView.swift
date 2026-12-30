import SwiftUI
import MultipeerConnectivity

/// 局域网同看房间：用 MultipeerConnectivity 在同一 Wi-Fi 下同步播放进度与聊天。
final class PXRoomService: NSObject, ObservableObject {
    static let shared = PXRoomService()

    @Published private(set) var peers: [String] = []
    @Published private(set) var isHosting = false
    @Published private(set) var isSearching = false
    @Published var messages: [String] = []
    @Published var lastError: String?

    private let serviceType = "sameplayer"
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var localPeer: MCPeerID?

    private override init() { super.init() }

    private func makeSession() -> MCSession {
        if let session { return session }
        let peer = MCPeerID(displayName: UIDevice.current.name)
        let new = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        new.delegate = self
        localPeer = peer
        session = new
        return new
    }

    func host() {
        leave(keepMessages: true)
        let session = makeSession()
        advertiser = MCNearbyServiceAdvertiser(peer: session.myPeerID,
                                               discoveryInfo: ["app": "sameplayer"],
                                               serviceType: serviceType)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        isHosting = true
        messages.append("已在局域网广播房间，等待设备加入…")
    }

    func join() {
        leave(keepMessages: true)
        let session = makeSession()
        browser = MCNearbyServiceBrowser(peer: session.myPeerID, serviceType: serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        isSearching = true
        messages.append("正在搜索附近的房间…")
    }

    func leave(keepMessages: Bool = false) {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        session?.disconnect()
        session = nil
        peers = []
        isHosting = false
        isSearching = false
        if !keepMessages { messages.removeAll() }
    }

    private func send(_ payload: [String: Any]) {
        guard let session, !session.connectedPeers.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    func broadcastLoad(title: String, address: String) {
        send(["type": "load", "title": title, "url": address])
    }

    func broadcastPlayback(_ action: String, time: Double = 0) {
        send(["type": action, "t": time])
    }

    func sendChat(_ text: String) {
        let name = localPeer?.displayName ?? "我"
        send(["type": "chat", "text": text, "from": name])
        messages.append("\(name)：\(text)")
    }

    private func handle(_ payload: [String: Any]) {
        guard let type = payload["type"] as? String else { return }
        switch type {
        case "load":
            guard let urlString = payload["url"] as? String, let url = URL(string: urlString) else { return }
            PXPlaybackManager.shared.open(url: url, title: (payload["title"] as? String) ?? "同看")
            messages.append("同步播放：\((payload["title"] as? String) ?? urlString)")
        case "play":
            PXPlaybackManager.shared.resume()
        case "pause":
            PXPlaybackManager.shared.pause()
        case "seek":
            PXPlaybackManager.shared.seek(to: (payload["t"] as? Double) ?? 0)
        case "chat":
            let text = (payload["text"] as? String) ?? ""
            let from = (payload["from"] as? String) ?? "对方"
            messages.append("\(from)：\(text)")
        default:
            break
        }
    }
}

extension PXRoomService: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            self.peers = session.connectedPeers.map { $0.displayName }
            if state == .connected {
                self.messages.append("\(peerID.displayName) 已加入")
            } else if state == .notConnected {
                self.messages.append("\(peerID.displayName) 已离开")
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        DispatchQueue.main.async { self.handle(object) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession,
                 didStartReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID,
                 with progress: Progress) {}

    func session(_ session: MCSession,
                 didFinishReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID,
                 at localURL: URL?,
                 withError error: Error?) {}
}

extension PXRoomService: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser,
                    didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?,
                    invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        guard let session else {
            invitationHandler(false, nil)
            return
        }
        invitationHandler(true, session)
        DispatchQueue.main.async { self.messages.append("接受 \(peerID.displayName) 的加入请求") }
    }
}

extension PXRoomService: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard let session else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 12)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async {
            self.messages.append("\(peerID.displayName) 不可达")
        }
    }
}

struct PXRoomView: View {
    @ObservedObject private var room = PXRoomService.shared
    @ObservedObject private var playback = PXPlaybackManager.shared
    @State private var chatText = ""

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Circle()
                        .fill(room.isHosting ? Color.green : (room.isSearching ? Color.orange : Color.gray))
                        .frame(width: 8, height: 8)
                    Text(room.isHosting ? "正在广播房间" : (room.isSearching ? "搜索中" : "未连接"))
                        .font(.footnote)
                    Spacer()
                    Text("\(room.peers.count) 台设备").font(.caption2).foregroundStyle(.secondary)
                }

                if room.peers.isEmpty {
                    Text("在同一 Wi-Fi 下，一台设备点“创建房间”，另一台点“加入房间”即可同步播放。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(room.peers, id: \.self) { peer in
                        Label(peer, systemImage: "iphone")
                            .font(.footnote)
                    }
                }

                HStack(spacing: 12) {
                    Button("创建房间") { room.host() }
                        .buttonStyle(.borderedProminent)
                    Button("加入房间") { room.join() }
                        .buttonStyle(.bordered)
                    Button("离开") { room.leave() }
                        .buttonStyle(.bordered)
                        .tint(.red)
                }
                .font(.footnote)
            } header: {
                Text("同看")
            }

            Section("同步控制") {
                Button {
                    guard let url = playback.currentURL else {
                        PXHUDCenter.shared.show(.info, "先播放一个视频")
                        return
                    }
                    room.broadcastLoad(title: playback.title, address: url.absoluteString)
                    PXHUDCenter.shared.show(.success, "已推送当前视频")
                } label: {
                    Label("把我的当前视频推给大家", systemImage: "square.and.arrow.up.on.square")
                }
                HStack(spacing: 18) {
                    Button {
                        playback.pause()
                        room.broadcastPlayback("pause")
                    } label: { Image(systemName: "pause.circle") }
                    Button {
                        playback.resume()
                        room.broadcastPlayback("play")
                    } label: { Image(systemName: "play.circle") }
                    Button {
                        room.broadcastPlayback("seek", time: playback.position)
                        PXHUDCenter.shared.show(.success, "已同步进度")
                    } label: { Image(systemName: "arrow.triangle.2.circlepath.circle") }
                }
                .font(.title2)
            }

            Section("聊天") {
                HStack {
                    TextField("说点什么…", text: $chatText)
                    Button("发送") {
                        let text = chatText.trimmed
                        guard !text.isEmpty else { return }
                        room.sendChat(text)
                        chatText = ""
                    }
                }
                ForEach(Array(room.messages.suffix(40).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption)
                }
            }

            Section {
                Text("同看使用系统局域网互联，画面在本机解码，不经过任何服务器，也不会上传播放内容。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("同看房间")
        .onDisappear { room.leave(keepMessages: true) }
    }
}
