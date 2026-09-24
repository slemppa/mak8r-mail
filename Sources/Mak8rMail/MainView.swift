import MailCore
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var app
    let store: MailStore

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
        } detail: {
            ThreadListView(store: store)
        }
        .navigationTitle(store.activeTitle)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .overlay(alignment: .top) {
            if store.isOffline {
                Label("Ei yhteyttä – näytetään välimuistissa olevat viestit", systemImage: "wifi.slash")
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                ForEach(app.pendingSends.items) { item in
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text("Lähetetään…")
                        Button("Peru") { app.undoSend(item.id) }
                            .buttonStyle(.link)
                    }
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if let toast = store.toast {
                    Text(toast)
                        .font(.callout)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, 20)
        }
        .animation(.easeOut(duration: 0.2), value: app.pendingSends.items.map(\.id))
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .animation(.easeOut(duration: 0.2), value: store.isOffline)
        .task(id: store.toast) {
            guard store.toast != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            store.toast = nil
        }
        .onChange(of: store.needsSignIn) { _, needs in
            if needs { app.handleExpiredActive() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @State private var leftoverDrafts = 0
    @State private var askRestore = false

    var body: some View {
        Group {
            if app.phase == .ready, let store = app.store {
                MainView(store: store)
            } else {
                LoginView()
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .background(WindowAccessor { app.mainWindow = $0 })
        .onAppear {
            app.openComposeWindow = { id in openWindow(id: "compose", value: id) }
            app.openMainWindow = {
                openWindow(id: "main")
                NSApp.activate()
            }
            KeyboardMonitor.shared.install(app)
        }
        .onChange(of: app.phase) { _, phase in
            guard phase == .ready else { return }
            leftoverDrafts = app.unsentDrafts.count
            askRestore = leftoverDrafts > 0
        }
        .alert(leftoverDrafts == 1 ? "Sinulla on 1 tallentamaton luonnos" : "Sinulla on \(leftoverDrafts) tallentamatonta luonnosta", isPresented: $askRestore) {
            Button("Palauta") { app.restoreDrafts() }
            Button("Hylkää", role: .destructive) { app.discardUnsentDrafts() }
        } message: {
            Text("Ne jäivät kesken edellisellä kerralla.")
        }
    }
}
