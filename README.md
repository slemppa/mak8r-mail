# Mak8r Mail

Rauhallinen, oma Gmail-sovellus Macille ja iPhonelle. Natiivi SwiftUI-sovellus ilman palvelinta
tai tietokantaa: posti luetaan ja käsitellään suoraan Gmail API:n kautta.

- Kolme palstaa: näkymät, ketjulista, luettava ketju
- Omat näkymät tallennettuina Gmail-hakuina
- Gmail-tyyliset pikanäppäimet
- Etäkuvat ja seurantapikselit estetty oletuksena

Vaatii macOS 26:n ja Xcode 27:n (Swift 6).

## Käyttöönotto

### 1. Google Cloud (kerran, noin 10 min)

1. Avaa [Google Cloud Console](https://console.cloud.google.com/) ja luo uusi
   projekti, esimerkiksi `mak8r-mail`.
2. **APIs & Services → Library** → hae *Gmail API* → **Enable**.
3. **Google Auth Platform** (OAuth consent screen):
   - **Branding**: sovelluksen nimi `Mak8r Mail` ja oma sähköpostisi.
   - **Audience**: tyyppi *External*. Paina **Publish app**, jolloin tila on
     *In production*. Testing-tilassa kirjautuminen vanhenee 7 päivän välein.
   - **Data access**: lisää scope `https://www.googleapis.com/auth/gmail.modify`.
4. **Clients → Create client** → tyyppi **Desktop app** → luo. Kopioi client ID
   ja client secret talteen.

Koska sovellusta ei ole lähetetty Googlen tarkastettavaksi, ensimmäisellä
kirjautumisella näkyy varoitus vahvistamattomasta sovelluksesta. Valitse
*Advanced → Go to Mak8r Mail (unsafe)*. Tämä tehdään vain kerran.

### 2. Tunnukset

```sh
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
```

Täytä tiedostoon `GOOGLE_CLIENT_ID` ja `GOOGLE_CLIENT_SECRET`. Tiedosto on
`.gitignore`-listalla.

### 3. Käännös ja asennus

```sh
make test      # ajaa testit
make run       # kokoaa build/Mak8r Mail.app ja käynnistää sen
make install   # asentaa /Applications/Mak8r Mail.app
```

Koodia voi muokata Xcodessa: `open Package.swift`.

Sovellus allekirjoitetaan vain paikallisesti, joten macOS saattaa uuden
käännöksen jälkeen kysyä kerran lupaa Keychainin käyttöön. Valitse *Always Allow*.

## Julkaisu (ladattava DMG)

Mac-versio jaetaan suorana latauksena sivulta mail.mak8r.fi. `make dmg`
(`scripts/release-dmg.sh`) kääntää universal-version (Apple Silicon + Intel),
allekirjoittaa sen, tekee DMG:n ja notarisoi sen, kun kaikki tarvittava on paikallaan.
Ilman Developer ID -varmennetta tai notarisointiprofiilia skripti tekee DMG:n vain
omaan kokeiluun ja kertoo lopuksi, mitä puuttuu. Applelle ei lähetetä mitään
ilman profiilia.

### Kerran ennen ensimmäistä julkaisua

1. **Developer ID Application -varmenne.** Vaatii Apple Developer Programin.
   Xcode → Settings → Accounts → Manage Certificates → + → *Developer ID Application*.
   Tarkista: `security find-identity -v -p codesigning` näyttää rivin
   `Developer ID Application: …`.
2. **Notarisointiprofiili Avainnippuun.** Luo ensin appleid.apple.comissa
   sovelluskohtainen salasana ja aja sitten:

   ```sh
   xcrun notarytool store-credentials mak8r-notary --apple-id <Apple ID> --team-id <Team ID>
   ```

   Komento kysyy salasanan itse ja tallentaa sen Avainnippuun. Tunnuksia ei
   kirjoiteta repoon eikä skriptiin.
3. **Google-kirjautuminen muille käyttäjille.** `Config/Secrets.xcconfig`
   upotetaan sovellukseen. Google Cloudin OAuth-näkymä pitää siirtää
   *Testing*-tilasta tuotantoon. Gmailin rajatut oikeudet vaativat Googlen
   tarkastuksen. Testing-tilassa kirjautua voivat vain listatut testikäyttäjät,
   ja kirjautuminen vanhenee viikossa.

### Jokainen julkaisu

1. Nosta `CFBundleShortVersionString` ja `CFBundleVersion` tiedostossa
   `Resources/Info.plist.template` ja commitoi.
2. `make test`
3. `NOTARY_PROFILE=mak8r-notary make dmg`. Lopputulos tallentuu tiedostoon
   `build/Mak8rMail-<versio>.dmg` ja sen tarkistussumma tiedostoon `.sha256`. Kopio
   tallentuu myös latauslinkin nimellä `build/Mak8rMail.dmg`. Skripti tarkistaa
   lopuksi `spctl`:llä, että Gatekeeper hyväksyy DMG:n.
4. Kokeile toisella käyttäjätilillä tai koneella: avaa DMG, raahaa sovellus
   Ohjelmiin, käynnistä ja kirjaudu.
5. Julkaise tiedosto osoitteeseen `https://mail.mak8r.fi/download/Mak8rMail.dmg`.
   Sivun painike osoittaa aina tähän osoitteeseen, joten vain tiedoston sijainti vaihtuu:
   - pieni DMG (nyt noin 3 MiB, sivuston tiedostoraja 25 MiB): kopioi se
     tiedostoksi `site/download/Mak8rMail.dmg`, tai
   - tiedosto muualla, esimerkiksi GitHub Releasesissa: lisää `site/vercel.json`iin
     uudelleenohjaus `/download/Mak8rMail.dmg` → tiedoston osoite.
6. Vaihda tiedostossa `site/index.html` `data-download="soon"` arvoon
   `data-download="live"`. Silloin "Tulossa pian" -merkin tilalle tulee
   *Lataa Macille* -painike. Julkaise sivu.

## iPhone

Sama logiikka (`MailCore`) ja sovellusmalli (`AppModel`) kuin Macissa; iPhonella on oma
SwiftUI-käyttöliittymä kansiossa `iOS/`. Vaatii iOS 26:n.

### 1. Google Cloud: iOS-asiakas

Samaan projektiin kuin Mac-versio: **Clients → Create client** → tyyppi **iOS**,
bundle ID `fi.mak8r.mail.ios`. iOS-asiakkaalla ei ole client secretiä. Kopioi client ID
tiedostoon `Config/Secrets.xcconfig`:

```
GOOGLE_IOS_CLIENT_ID = 1234567890-xyz.apps.googleusercontent.com
DEVELOPMENT_TEAM = ABCDE12345
```

`DEVELOPMENT_TEAM` on Apple Developer -tiimisi tunnus (developer.apple.com → Membership).

### 2. Käännös ja asennus

```sh
brew install xcodegen   # kerran
make ios                # luo iOS/Mak8rMail.xcodeproj ja avaa sen Xcodessa
```

Kytke iPhone kaapelilla (tai samaan verkkoon), valitse se Xcodessa kohteeksi ja paina ▶.
Ensimmäisellä kerralla iPhonessa pitää sallia kehittäjätila (*Asetukset → Tietosuoja ja
turvallisuus → Kehittäjätila*). Maksullisella Apple Developer -tilillä asennus on
voimassa vuoden; TestFlightin kautta (*Product → Archive → Distribute*) päivitykset
tulevat ilman kaapelia.

Xcode-projekti luodaan aina `project.yml`:stä, eikä sitä viedä gitiin. Aja `make ios`
uudelleen, kun lisäät tiedostoja.

### Erot Mac-versioon

- Pyyhkäisyt: vasemmalle arkistoi / roskakoriin, oikealle luettu / tähti. *Valitse*
  valitsee useita.
- Tilit, näkymät ja asetukset ovat vasemman yläkulman valikossa.
- Liitteet aukeavat Quick Lookissa; jakopainikkeella ne tallentuvat Tiedostoihin.
- Uudet viestit tarkistetaan taustalla silloin, kun iOS sen sallii (yleensä harvemmin
  kuin kerran vartissa). Välittömiä ilmoituksia varten tarvittaisiin palvelin, jota
  sovelluksessa ei ole. Jos iOS on sulkenut sovelluksen kokonaan, ensimmäinen
  taustatarkistus vain kirjaa nykytilan eikä ilmoita.
- Peruutusviivettä odottavat viestit lähetetään heti, kun sovellus siirtyy taustalle.

## Pikanäppäimet

Toimivat pääikkunassa, kun et kirjoita tekstikenttään. Yhden näppäimen pikanäppäimiä voi vaihtaa kohdassa Asetukset → Pikanäppäimet.

| Näppäin | Toiminto | Näppäin | Toiminto |
|---|---|---|---|
| `j` / `k` | seuraava / edellinen ketju | `r` | vastaa |
| `↩` / `o` | avaa ketju | `a` | vastaa kaikille |
| `esc` / `u` | takaisin listaan | `f` | välitä eteenpäin |
| `e` | arkistoi | `c` | uusi viesti |
| `s` | tähti päälle/pois | `/`, `⌘F` | haku |
| `#` | roskakoriin | `⌘↩` | lähetä |
| `⇧U` | merkitse lukemattomaksi | `⌘Z` | kumoa edellinen toiminto |
| `⌥1…9` | vaihda näkymää | `⌘R` | päivitä |
| `⌘1…9` | vaihda tiliä | `x` / `⌘A` | valitse / valitse kaikki |
| `⌘N` | uusi viesti | `⌘⇧A` | lisää liite |

## Asetukset

Asetuksissa (⌘,) ovat allekirjoitukset tileittäin (oma tai Gmailista tuotu), lähetyksen peruutus, liitevaroitus, etäkuvat, luetuksi merkitseminen, arkistoinnin jälkeinen valinta, ilmoitukset tileittäin sekä muokattavat pikanäppäimet.

## Tiedostot

| Mitä | Missä |
|---|---|
| Näkymät | `~/Library/Application Support/Mak8rMail/views-<tili>.json` |
| Asetukset | `~/Library/Application Support/Mak8rMail/settings.json` ja `settings-<tili>.json` |
| Keskeneräiset viestit | `~/Library/Application Support/Mak8rMail/drafts/` |
| Esikatsellut liitteet | `~/Library/Caches/Mak8rMail/attachments/` |
| Kirjautuminen | Keychain, palvelu `fi.mak8r.mail` |

## Rakenne

- `Sources/MailCore` – logiikka (OAuth, Gmail API, MIME, tila). Kaikki testattu.
- `Sources/Mak8rMail` – Macin SwiftUI-käyttöliittymä. `AppModel`, `Theme`, `Notifier`,
  `ThreadWebView` ja `RelativeDate` ovat yhteisiä iPhonen kanssa.
- `iOS/` – iPhone-sovellus: `project.yml` (XcodeGen) ja iPhonen näkymät.
- `Tests/MailCoreTests` – Swift Testing -testit.
- `docs/superpowers/` – suunnitelma ja speksi.
