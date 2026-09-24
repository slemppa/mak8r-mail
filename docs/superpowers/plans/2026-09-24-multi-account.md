# Useampi tili – toteutussuunnitelma

> Suoritetaan inline (superpowers:executing-plans), testit edellä.

**Spec:** `docs/superpowers/specs/2026-09-24-multi-account-design.md`

## Task 1: Tilitiedot (MailCore)
- `AccountList` (Codable): `emails: [String]`, `active: String?`; `add(_:) -> Bool` (case-insensitive, aktivoi lisätyn), `remove(_:)`, `activate(_:)`.
- `AccountListStore(fileURL:)`: `load() -> AccountList?`, `save(_:)`; `defaultURL = Application Support/Mak8rMail/accounts.json`.
- `KeychainTokenStore.forAccount(_ email:)` → account `google-oauth:<email lowercased>`; `KeychainTokenStore.legacy` = `google-oauth`.
- `ViewsConfigStore.url(for email:)` → `views-<email lowercased>.json`.
- `Draft.account: String?` (vanhat luonnokset dekoodautuvat ilman kenttää).
- Testit: `AccountListTests`, polut, Draft-dekoodaus.

## Task 2: Vanhan tilin siirto (MailCore)
- `AccountMigration.run(legacy: TokenStore, tokenStore: (String) -> TokenStore, accounts: AccountListStore, legacyViewsURL: URL, viewsURL: (String) -> URL, fetchEmail: (TokenStore) async throws -> String) async -> AccountList?`
- Jos `accounts.json` on jo olemassa → palauttaa sen koskematta mihinkään.
- Muuten jos vanha tunniste on olemassa → hakee sähköpostin, kopioi tunnisteen tilikohtaiseksi, siirtää `views.json` → `views-<email>.json`, poistaa vanhan tunnisteen, tallentaa listan.
- Epäonnistunut profiilihaku (esim. offline) → ei muutoksia, palauttaa nil (yritetään seuraavalla käynnistyksellä).
- Testit: `AccountMigrationTests` (siirto, jo siirretty, ei vanhaa tunnistetta, offline).

## Task 3: Tili-istunto (MailCore)
- `AccountSession` (@MainActor): `email`, `auth: GoogleAuth`, `api: GmailAPI`, `store: MailStore`, `monitor: InboxMonitor`, `composer: ComposeController`.
- `GoogleAuth.currentTokens() -> TokenSet?` uuden tilin tunnisteen siirtämiseksi tilikohtaiseen Keychain-kohtaan.

## Task 4: AppModel monelle tilille (Mak8rMail)
- `sessions: [String: AccountSession]`, `accounts: AccountList`, `activeEmail`; `store`/`monitor`/`api`/`composer` = aktiivisen istunnon.
- Käynnistys: migraatio → istunnot kaikille tileille → aktiivinen näkyviin.
- `addAccount()`: kirjautuminen muistiin → sähköposti profiilista → tunniste Keychainiin tilille → istunto → aktiiviseksi.
- `switchAccount(_:)`, `removeAccount(_:)`.
- Päivitys ja ilmoitukset kaikille istunnoille; Dock = yhteismäärä; ilmoituksen `userInfo` sisältää tilin.
- Luonnos: `account` = aktiivinen tili; lähetys tilin istunnolla.

## Task 5: Käyttöliittymä (Mak8rMail)
- Sivupalkin tilirivi → `Menu`: tilit (✓/⚠︎), *Lisää tili*.
- ⌘⌥1…9 tilin vaihto (Näkymä-valikko).
- Kirjoitusikkuna: *Lähettäjä*-rivi.
- Valikkorivi: lukemattomat tileittäin; ilmoituksen alaotsikkona tili.
- Asetukset → Tili: tilit ja *Poista tili*, *Lisää tili*.
- Tarkistus: build, käynnistys, kuvakaappaus.
