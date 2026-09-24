import MailCore
import SwiftUI
import UniformTypeIdentifiers

struct ComposeWindow: View {
    @Environment(AppModel.self) private var app
    let draftID: UUID?
    @State private var session: ComposeSession?
    @State private var resolved = false

    var body: some View {
        Group {
            if let session {
                ComposeView(session: session)
            } else if resolved {
                ContentUnavailableView("Luonnosta ei löytynyt", systemImage: "square.and.pencil")
                    .frame(minWidth: 400, minHeight: 200)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            // Resolve once; the window must not depend on openDrafts afterwards.
            guard !resolved else { return }
            session = draftID.flatMap { app.makeSession(id: $0) }
            resolved = true
        }
        .onDisappear {
            session?.close()
            if let draftID { app.openDrafts[draftID] = nil }
        }
    }
}

struct ComposeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: ComposeSession
    @State private var showBcc = false
    @State private var error: String?
    @State private var importing = false
    @State private var confirmMissingAttachment = false
    @State private var bodySelection: TextSelection?
    @FocusState private var focus: Field?

    private enum Field { case to, body }

    private var draft: Draft {
        get { session.draft }
        nonmutating set { session.draft = newValue }
    }

    private var sending: Bool { session.state == .sending }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                senderRow
                field("Vastaanottaja", text: $session.draft.to)
                    .focused($focus, equals: .to)
                field("Kopio", text: $session.draft.cc, trailing: showBcc ? nil : AnyView(
                    Button("Piilokopio") { showBcc = true }.buttonStyle(.link).font(.caption)
                ))
                if showBcc || !draft.bcc.isEmpty { field("Piilokopio", text: $session.draft.bcc) }
                field("Aihe", text: $session.draft.subject)
            }
            TextEditor(text: $session.draft.body, selection: $bodySelection)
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
        .task(id: session.autosaveKey) {
            // Autosave two seconds after the last edit.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            session.autosave()
        }
    }

    /// The sending account. Replies stay on the thread's account; a new message can pick another.
    private var senderRow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Lähettäjä")
                    .foregroundStyle(.secondary)
                    .frame(width: 92, alignment: .leading)
                if app.accounts.emails.count > 1, session.draft.threadID == nil {
                    Picker("", selection: Binding(
                        get: { session.draft.account ?? app.me ?? "" },
                        set: { switchAccount(to: $0) }
                    )) {
                        ForEach(app.accounts.emails, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } else {
                    Text(session.draft.account ?? app.me ?? "")
                }
                Spacer()
                if !signatures.isEmpty || session.draft.signatureID != nil {
                    Picker("Allekirjoitus", selection: Binding(
                        get: { session.draft.signatureID },
                        set: { id in switchSignature(to: signatures.first { $0.id == id }) }
                    )) {
                        Text("Ei allekirjoitusta").tag(UUID?.none)
                        ForEach(signatures) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            Divider()
        }
    }

    private var accountEmail: String { session.draft.account ?? app.me ?? "" }

    private var signatures: [Signature] { app.settings.account(accountEmail).signatures }

    /// Swaps the signature in the body; an edited one is left alone and the new one goes at the cursor.
    private func switchSignature(to new: Signature?, from account: String? = nil) {
        let oldList = app.settings.account(account ?? accountEmail).signatures
        let old = oldList.first { $0.id == session.draft.signatureID }
        var point: String.Index?
        if case .selection(let range) = bodySelection?.indices {
            point = range.lowerBound.samePosition(in: session.draft.body)
        }
        session.draft.body = SignatureInserter.replace(old, with: new, in: session.draft.body, insertionPoint: point)
        session.draft.signatureID = new?.id
    }

    /// A new message sent from another account takes that account's signature.
    private func switchAccount(to email: String) {
        let previous = accountEmail
        session.draft.account = email
        guard previous != email else { return }
        switchSignature(to: app.settings.account(email).signature(for: .new), from: previous)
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
                if app.settings.app.warnMissingAttachment, AttachmentReminder.shouldWarn(draft) {
                    confirmMissingAttachment = true
                } else {
                    Task { await send() }
                }
            } label: {
                if sending { ProgressView().controlSize(.small) } else { Text("Lähetä") }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(sending)
            .help("Lähetä (⌘↩)")
            .confirmationDialog("Mainitsit liitteen, mutta viestissä ei ole liitettä.", isPresented: $confirmMissingAttachment) {
                Button("Lisää liite") { importing = true }
                Button("Lähetä silti") { Task { await send() } }
                Button("Peru", role: .cancel) {}
            }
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
                session.discard()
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

    private func send() async {
        error = nil
        do {
            try await session.send()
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
