import SwiftUI

/// Placeholder until the thread list lands.
struct MailboxView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            Text(app.me ?? "")
                .navigationTitle("Saapuneet")
        }
    }
}
