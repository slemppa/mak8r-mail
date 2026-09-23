import MailCore
import SwiftUI
import UniformTypeIdentifiers

struct ComposeWindow: View {
    @Environment(AppModel.self) private var app
    let draftID: UUID?

    var body: some View {
        if let draftID, let draft = app.draft(id: draftID) {
            ComposeView(initial: draft)
        } else {
            ContentUnavailableView("Luonnosta ei löytynyt", systemImage: "square.and.pencil")
                .frame(minWidth: 400, minHeight: 200)
        }
    }
}

struct ComposeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Draft
    @State private var showBcc: Bool
    @State private var sending = false
    @State private var error: String?
    @State private var importing = false
    @State private var finished = false
    @FocusState private var focus: Field?

    private enum Field { case to, body }

    init(initial: Draft) {
        _draft = State(initialValue: initial)
        _showBcc = State(initialValue: !initial.bcc.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                field("Vastaanottaja", text: $draft.to)
                    .focused($focus, equals: .to)
                field("Kopio", text: $draft.cc, trailing: showBcc ? nil : AnyView(
                    Button("Piilokopio") { showBcc = true }.buttonStyle(.link).font(.caption)
                ))
                if showBcc { field("Piilokopio", text: $draft.bcc) }
                field("Aihe", text: $draft.subject)
            }
            TextEditor(text: $draft.body)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .focused($focus, equals: .body)
            if !draft.attachments.isEmpty {
                attachmentChips
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: 560, minHeight: 440)
        .navigationTitle(draft.subject.isEmpty ? "Uusi viesti" : draft.subject)
        .dropDestination(for: URL.self) { urls, _ in
            addFiles(urls)
            return true
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addFiles(urls) }
        }
        .onAppear { focus = draft.to.isEmpty ? .to : .body }
        .task(id: draft) {
            // Autosave two seconds after the last edit.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            persist()
        }
        .onDisappear {
            guard !finished else { return }
            if draft.isEmpty { app.discardDraft(draft.id) } else { persist() }
        }
    }

    private func field(_ label: String, text: Binding<String>, trailing: AnyView? = nil) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(label)
                    .foregroundStyle(.secondary)
                    .frame(width: 92, alignment: .leading)
                TextField("", text: text)
                    .textFieldStyle(.plain)
                if let trailing { trailing }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            Divider()
        }
    }

    private var attachmentChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(draft.attachments) { attachment in
                    HStack(spacing: 6) {
                        Image(systemName: "paperclip")
                        Text(attachment.filename).lineLimit(1)
                        Button {
                            draft.attachments.removeAll { $0.id == attachment.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.quaternary, in: Capsule())
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Button {
                Task { await send() }
            } label: {
                if sending { ProgressView().controlSize(.small) } else { Text("Lähetä") }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(sending)
            .help("Lähetä (⌘↩)")
            Button {
                importing = true
            } label: {
                Label("Liite", systemImage: "paperclip")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .help("Lisää liite (⌘⇧A)")
            if let error {
                Text(error).foregroundStyle(.red).font(.callout).lineLimit(2)
            }
            Spacer()
            Button("Hylkää", role: .destructive) {
                finished = true
                app.discardDraft(draft.id)
                dismiss()
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func addFiles(_ urls: [URL]) {
        let existing = Set(draft.attachments.map(\.id))
        for url in urls where url.isFileURL {
            let item = DraftAttachment.file(url)
            if !existing.contains(item.id) { draft.attachments.append(item) }
        }
    }

    private func persist() {
        guard !draft.isEmpty else { return }
        draft.updatedAt = Date()
        app.saveDraft(draft)
    }

    private func send() async {
        error = nil
        sending = true
        defer { sending = false }
        do {
            try await app.send(draft)
            finished = true
            dismiss()
        } catch ComposeError.noRecipients {
            error = "Lisää vähintään yksi vastaanottaja."
        } catch ComposeError.invalidAddress(let address) {
            error = "Virheellinen osoite: \(address)"
        } catch ComposeError.tooLarge {
            error = "Viesti on liian suuri (yli 35 Mt)."
        } catch GmailError.offline {
            error = "Ei yhteyttä. Viesti on tallessa luonnoksena."
        } catch {
            self.error = "Lähetys epäonnistui. Viesti on tallessa luonnoksena."
        }
    }
}
