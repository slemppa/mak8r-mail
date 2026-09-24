import MailCore
import SwiftUI

struct GeneralSettingsPane: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        Form {
            Section {
                Toggle("Käynnistä kirjautuessa", isOn: Binding(
                    get: { app.launchAtLogin },
                    set: { app.launchAtLogin = $0 }
                ))
                Toggle("Näytä valikkorivillä", isOn: $settings.app.menuBarIcon)
                Text("Sovellus jää valikkoriville, kun ikkuna suljetaan, ja ilmoittaa uusista viesteistä.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Ilmoitukset") {
                Toggle("Lukemattomien määrä Dockissa", isOn: $settings.app.dockBadge)
                Toggle("Ilmoitusääni", isOn: $settings.app.notificationSound)
                Text("Ilmoitukset voi kytkeä pois tileittäin Tilit-välilehdellä.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Versio", value: MailCoreInfo.version)
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}
