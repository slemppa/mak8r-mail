import MailCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openSettings) private var openSettings
    let store: MailStore
    @State private var query = ""
    @State private var naming = false
    @State private var newViewName = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        List(selection: selection) {
            Section {
                ForEach(Array(store.views.enumerated()), id: \.element.id) { index, view in
                    HStack {
                        Text(view.name)
                        Spacer()
                        if let count = store.unreadCounts[view.id], count > 0 {
                            Text("\(count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(view.id)
                    .help(index < 9 ? "⌘\(index + 1) · \(view.query)" : view.query)
                }
            }
            if let search = store.searchQuery {
                Section("Haku") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(search).lineLimit(2)
                        Button("Tallenna näkymäksi") {
                            newViewName = search
                            naming = true
                        }
                        .buttonStyle(.link)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            TextField("Hae", text: $query, prompt: Text("Hae  /"))
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onSubmit {
                    Task { await store.search(query) }
                    searchFocused = false
                }
                .onExitCommand {
                    searchFocused = false
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                openSettings()
            } label: {
                Label("Uusi näkymä", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
        .onChange(of: app.searchFocusRequest) { searchFocused = true }
        .onChange(of: store.searchQuery) { _, new in if new == nil { query = "" } }
        .alert("Tallenna näkymäksi", isPresented: $naming) {
            TextField("Nimi", text: $newViewName)
            Button("Tallenna") { store.saveSearchAsView(name: newViewName) }
            Button("Peruuta", role: .cancel) {}
        }
    }

    private var selection: Binding<MailView.ID?> {
        Binding(
            get: { store.searchQuery == nil ? store.activeViewID : nil },
            set: { id in
                guard let id else { return }
                Task { await store.selectView(id) }
            }
        )
    }
}
