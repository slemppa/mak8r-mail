import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "envelope")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text("Mak8r Mail")
                .font(.largeTitle.weight(.semibold))
            switch app.phase {
            case .missingConfig:
                Text("OAuth-tunnukset puuttuvat.")
                    .font(.headline)
                Text("Kopioi Config/Secrets.example.xcconfig tiedostoksi Config/Secrets.xcconfig, täytä Google Cloudin Desktop app -tunnukset ja aja `make app` uudelleen.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 420)
            case .signingIn:
                ProgressView()
                Text("Viimeistele kirjautuminen selaimessa.")
                    .foregroundStyle(.secondary)
                Button("Peruuta") { app.cancelSignIn() }
            default:
                Text("Rauhallinen sähköposti Gmail-tilillesi.")
                    .foregroundStyle(.secondary)
                Button("Kirjaudu Googlella") { app.signIn() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                if let error = app.signInError {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
