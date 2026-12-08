import AppKit
import MailCore
import SwiftUI

/// An address field that suggests contacts for the address being typed, like Gmail:
/// ↑↓ move, ↩ or ⇥ picks, esc hides the list until the text changes.
struct RecipientField<F: Hashable>: View {
    let label: String
    @Binding var text: String
    var focus: FocusState<F?>.Binding
    let field: F
    let suggest: (String) -> [MailAddress]
    var trailing: AnyView?

    @State private var list = SuggestionList()

    private var showing: Bool { focus.wrappedValue == field && !list.items.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(label)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 88, alignment: .leading)
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .focused(focus, equals: field)
                if let trailing { trailing }
            }
            .font(Theme.body)
            .padding(.horizontal, 16)
            .frame(height: 34)
            Hairline()
        }
        .overlay(alignment: .topLeading) {
            if showing { popup.offset(x: 104, y: 32) }
        }
        .zIndex(showing ? 1 : 0)
        .onChange(of: text) { update() }
        .onChange(of: focus.wrappedValue == field) { update() }
        .onAppear { list.accept = { pick($0) } }
        .onDisappear { list.setActive(false) }
    }

    private var popup: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(list.items.enumerated()), id: \.element.email) { index, address in
                VStack(alignment: .leading, spacing: 1) {
                    Text(address.displayName).font(Theme.body).lineLimit(1)
                    if address.name?.isEmpty == false {
                        Text(address.email).font(Theme.meta).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(index == list.selected ? Theme.selected : .clear, in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm))
                .contentShape(Rectangle())
                .onHover { if $0 { list.selected = index } }
                .onTapGesture { pick(address) }
            }
        }
        .padding(4)
        .frame(width: 320)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md).stroke(Theme.line))
        .popShadow()
    }

    private func update() {
        let query = RecipientInput.query(in: text)
        let active = focus.wrappedValue == field && list.dismissedQuery != query
        if list.dismissedQuery != query { list.dismissedQuery = nil }
        list.query = query
        list.items = active ? suggest(text) : []
        list.selected = 0
        list.setActive(!list.items.isEmpty)
    }

    private func pick(_ address: MailAddress) {
        text = RecipientInput.complete(text, with: address)
    }
}

/// The visible suggestions and the key monitor that steers them while they show.
@MainActor @Observable
private final class SuggestionList {
    var items: [MailAddress] = []
    var selected = 0
    var query = ""
    /// The query esc was pressed on; the list stays hidden until the query changes.
    var dismissedQuery: String?
    @ObservationIgnored var accept: ((MailAddress) -> Void)?
    @ObservationIgnored private var monitor: Any?

    func setActive(_ active: Bool) {
        if active, monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handle(event)
            }
        } else if !active, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard !items.isEmpty, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
        switch event.keyCode {
        case 125: selected = min(selected + 1, items.count - 1)
        case 126: selected = max(selected - 1, 0)
        case 36, 76, 48: accept?(items[selected])
        case 53:
            dismissedQuery = query
            items = []
            setActive(false)
            return nil
        default: return event
        }
        return nil
    }
}
