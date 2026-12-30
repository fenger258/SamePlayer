import SwiftUI

struct PXRootView: View {
    @EnvironmentObject private var settings: PXSettings
    @EnvironmentObject private var playback: PXPlaybackManager
    @State private var selection: Int = PXDebug.initialTab

    var body: some View {
        TabView(selection: $selection) {
            PXHomeView()
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(0)
            PXScriptListView()
                .tabItem { Label("脚本", systemImage: "curlybraces") }
                .tag(1)
            PXMatrixView()
                .tabItem { Label("矩阵", systemImage: "square.grid.2x2.fill") }
                .tag(2)
            PXLibraryView()
                .tabItem { Label("媒体库", systemImage: "photo.on.rectangle.angled") }
                .tag(3)
            PXSettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(4)
        }
        .tint(settings.theme.color)
        .onReceive(NotificationCenter.default.publisher(for: .pxSwitchToScriptTab)) { _ in
            selection = 1
        }
        .preferredColorScheme(settings.appearance.colorScheme)
        .overlay(alignment: .top) { PXHUDView() }
        .onAppear { PXDebug.autoPlayIfNeeded(playback) }
        .fullScreenCover(isPresented: $playback.isPresented) {
            PXPlayerScreen()
                .environmentObject(playback)
                .environmentObject(settings)
        }
    }
}

enum PXShare {
    static func present(text: String) {
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = PXAlert.topViewController()?.view
        }
        PXAlert.topViewController()?.present(controller, animated: true)
    }

    static func present(url: URL) {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = PXAlert.topViewController()?.view
        }
        PXAlert.topViewController()?.present(controller, animated: true)
    }
}

struct PXSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

struct PXEmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
