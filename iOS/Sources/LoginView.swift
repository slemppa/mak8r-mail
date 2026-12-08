import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "envelope")
                .font(.system(size: 52, weight: .light))
                .accessibilityHidden(true)
                .foregroundStyle(Theme.muted)
            Text("Mak8r Mail")
                .font(Mak8rBrand.sans(28, weight: .semibold))
                .tracking(28 * -0.025)
                .accessibilityAddTraits(.isHeader)
            switch app.phase {
            case .missingConfig:
                Text("OAuth-tunnus puuttuu.")
                    .font(Theme.title)
                Text("Lisää Google Cloudin iOS-asiakkaan client ID tiedostoon Config/Secrets.xcconfig avaimella GOOGLE_IOS_CLIENT_ID ja käännä uudelleen.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.muted)
            case .signingIn:
                ProgressView()
                Text("Viimeistele kirjautuminen.")
                    .foregroundStyle(Theme.muted)
                Button("Peruuta") { app.cancelSignIn() }
            default:
                Text(app.accounts.emails.isEmpty ? "Rauhallinen sähköposti Gmail-tilillesi." : "Kirjaudu uudelleen tilille \(app.accounts.active ?? "").")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.muted)
                Button("Kirjaudu Googlella") { app.signIn() }
                    .buttonStyle(.inkLarge)
                if let error = app.signInError {
                    Text(error).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
                }
                let others = app.accounts.emails.filter { $0 != app.accounts.active && !app.expired.contains($0) }
                if !others.isEmpty {
                    VStack(spacing: 6) {
                        Text("tai vaihda tiliin").font(Theme.caption).foregroundStyle(Theme.muted)
                        ForEach(others, id: \.self) { email in
                            Button(email) { app.switchAccount(email) }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            Mak8rLockup().padding(.bottom, 24)
        }
    }
}
