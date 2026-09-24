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
        VStack(alignment: .leading, spacing: 0) {
            account
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .padding(.bottom, 10)
            search
                .padding(.horizontal, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    sectionTitle("Näkymät")
                    ForEach(store.views) { view in
                        row(view, count: store.unreadCounts[view.id])
                    }
                    if let search = store.searchQuery {
                        SidebarRow(icon: "magnifyingglass", title: search, count: nil, selected: true) {}
                        Button("Tallenna näkymäksi") {
                            newViewName = search
                            naming = true
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                        .padding(.leading, 38)
                        .padding(.vertical, 2)
                    }
                    SidebarRow(icon: "plus", title: "Uusi näkymä", count: nil, selected: false, muted: true) {
                        openSettings()
                    }
                    sectionTitle("Posti")
                    ForEach(MailView.folders) { folder in
                        row(folder, count: nil)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            Spacer(minLength: 0)
            SidebarRow(icon: "gearshape", title: "Asetukset", count: nil, selected: false, muted: true) {
                openSettings()
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
        .onChange(of: app.searchFocusRequest) { searchFocused = true }
        .onChange(of: store.searchQuery) { _, new in if new == nil { query = "" } }
        .alert("Tallenna näkymäksi", isPresented: $naming) {
            TextField("Nimi", text: $newViewName)
            Button("Tallenna") { store.saveSearchAsView(name: newViewName) }
            Button("Peruuta", role: .cancel) {}
        }
    }

    private var account: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(app.accounts.emails, id: \.self) { email in
                    Button {
                        app.switchAccount(email)
                    } label: {
                        if email == app.accounts.active {
                            Label(email, systemImage: "checkmark")
                        } else if app.expired.contains(email) {
                            Label(email, systemImage: "exclamationmark.triangle")
                        } else {
                            Text(email)
                        }
                    }
                }
                Divider()
                Button("Lisää tili…") { app.signIn() }
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(.quaternary)
                        .frame(width: 28, height: 28)
                        .overlay(Text(initial).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary))
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Text(displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        Text(app.me ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Vaihda tiliä")
            Spacer(minLength: 4)
            Button {
                app.openCompose(.new)
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 15))
            }
            .buttonStyle(.borderless)
            .help("Uusi viesti (c)")
        }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).frame(width: 18)
            TextField("Hae", text: $query, prompt: Text("Hae"))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit {
                    Task { await store.search(query) }
                    searchFocused = false
                }
                .onExitCommand { searchFocused = false }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(searchFocused ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.tertiary)
            .padding(.leading, 8)
            .padding(.top, 18)
            .padding(.bottom, 4)
    }

    private func row(_ view: MailView, count: Int?) -> some View {
        SidebarRow(
            icon: view.icon ?? "line.3.horizontal.decrease",
            title: view.name,
            count: count,
            selected: store.searchQuery == nil && store.activeViewID == view.id
        ) {
            Task { await store.selectView(view.id) }
        }
        .help(view.query)
    }

    private var displayName: String {
        guard let me = app.me else { return "" }
        let local = me.split(separator: "@").first.map(String.init) ?? me
        return local.split(separator: ".").map { $0.capitalized }.joined(separator: " ")
    }

    private var initial: String { String(displayName.prefix(1)) }
}

struct SidebarRow: View {
    let icon: String
    let title: String
    let count: Int?
    let selected: Bool
    var muted = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(muted ? .tertiary : .secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .medium : .regular))
                    .foregroundStyle(muted ? .secondary : .primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(
                selected ? AnyShapeStyle(.quaternary) : hovering ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 6)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
