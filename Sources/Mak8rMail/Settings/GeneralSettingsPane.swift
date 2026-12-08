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
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Ilmoitukset") {
                Toggle("Lukemattomien määrä Dockissa", isOn: $settings.app.dockBadge)
                Toggle("Ilmoitusääni", isOn: $settings.app.notificationSound)
                Picker("Ääni", selection: $settings.app.notificationSoundName) {
                    ForEach(AppSettings.notificationSoundChoices, id: \.self) { Text($0).tag($0) }
                }
                .disabled(!settings.app.notificationSound)
                .onChange(of: settings.app.notificationSoundName) { _, name in Notifier.play(name) }
                Text("Ilmoitukset voi kytkeä pois tileittäin Tilit-välilehdellä.")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Versio", value: MailCoreInfo.version)
            }
            Section {
                Mak8rLockup()
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}
