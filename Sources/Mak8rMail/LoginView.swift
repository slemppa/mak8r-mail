import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "envelope")
                .font(.system(size: 44, weight: .light))
                .accessibilityHidden(true)
                .foregroundStyle(Theme.muted)
            Text("Mak8r Mail")
                .font(Mak8rBrand.sans(28, weight: .semibold))
                .tracking(28 * -0.025)
                .accessibilityAddTraits(.isHeader)
            switch app.phase {
            case .missingConfig:
                Text("OAuth-tunnukset puuttuvat.")
                    .font(Theme.title)
                Text("Kopioi Config/Secrets.example.xcconfig tiedostoksi Config/Secrets.xcconfig, täytä Google Cloudin Desktop app -tunnukset ja aja `make app` uudelleen.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: 420)
            case .signingIn:
                ProgressView()
                Text("Viimeistele kirjautuminen selaimessa.")
                    .foregroundStyle(Theme.muted)
                Button("Peruuta") { app.cancelSignIn() }
            default:
                Text(app.accounts.emails.isEmpty ? "Rauhallinen sähköposti Gmail-tilillesi." : "Kirjaudu uudelleen tilille \(app.accounts.active ?? "").")
                    .foregroundStyle(Theme.muted)
                Button("Kirjaudu Googlella") { app.signIn() }
                    .buttonStyle(.inkLarge)
                    .keyboardShortcut(.defaultAction)
                if let error = app.signInError {
                    Text(error).foregroundStyle(Theme.danger)
                }
                let others = app.accounts.emails.filter { $0 != app.accounts.active && !app.expired.contains($0) }
                if !others.isEmpty {
                    VStack(spacing: 6) {
                        Text("tai vaihda tiliin").font(Theme.caption).foregroundStyle(Theme.muted)
                        ForEach(others, id: \.self) { email in
                            Button(email) { app.switchAccount(email) }.buttonStyle(.link)
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            Mak8rLockup().padding(.bottom, 24)
        }
    }
}
