# Mak8r Mail

Rauhallinen, oma Gmail-sovellus Macille ja iPhonelle. Natiivi SwiftUI-sovellus ilman palvelinta
tai tietokantaa: posti luetaan ja käsitellään suoraan Gmail API:n kautta.

- Kolme palstaa: näkymät, ketjulista, luettava ketju
- Omat näkymät tallennettuina Gmail-hakuina
- Gmail-tyyliset pikanäppäimet
- Etäkuvat ja seurantapikselit estetty oletuksena

Mak8r Mail jaetaan lähdekoodina: jokainen kääntää sen itse ja kirjautuu omalla
Google Cloud -asiakkaallaan. Valmista allekirjoitettua latausta ei ole.

## Rakenna itse

Vaatimukset: macOS 26 ja Xcode 26 tai uudempi (Swift 6.2). Lisäksi tarvitaan
Google-tili ja oma Google Cloud -projekti, jossa Gmail API on päällä.
Applen maksullista kehittäjäjäsenyyttä ei tarvita.

### 1. Lähdekoodi

```sh
git clone https://github.com/slemppa/mak8r-mail.git
cd mak8r-mail
```

### 2. Oma Google Cloud OAuth -asiakas (kerran, noin 10 min)

Sovellus puhuu suoraan Gmail API:n kanssa sinun omilla OAuth-tunnuksillasi.

1. Avaa [Google Cloud Console](https://console.cloud.google.com/) ja luo uusi
   projekti, esimerkiksi `mak8r-mail`.
2. **APIs & Services → Library** → hae *Gmail API* → **Enable**.
3. **Google Auth Platform** (OAuth consent screen):
   - **Branding**: sovelluksen nimi, esimerkiksi `Mak8r Mail`, ja oma sähköpostisi.
   - **Audience**: tyyppi *External*, julkaisutila *Testing*. Lisää kohtaan
     **Test users** se Gmail-osoite, jolla kirjaudut. Testing-tilassa vain
     listatut testikäyttäjät voivat kirjautua, eikä Googlen tarkastusta tarvita.
   - **Data access**: lisää scope `https://www.googleapis.com/auth/gmail.modify`.
4. **Clients → Create client** → tyyppi **Desktop app** → luo. Kopioi client ID
   ja client secret.

Kirjautuessa Google varoittaa vahvistamattomasta sovelluksesta. Tämä on oma
asiakkaasi, joten valitse *Continue*. Testing-tilassa Google vanhentaa
kirjautumisen 7 päivän välein, ja sovellus pyytää silloin kirjautumaan uudelleen.

### 3. Tunnukset tiedostoon

```sh
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
```

Täytä tiedostoon `Config/Secrets.xcconfig`:

```
GOOGLE_CLIENT_ID = <client ID, päättyy .apps.googleusercontent.com>
GOOGLE_CLIENT_SECRET = <client secret, alkaa GOCSPX->
```

Muut rivit koskevat vain iPhonea. Tiedosto on `.gitignore`-listalla, eikä
sitä viedä gitiin. Tunnukset upotetaan käännöksessä vain omaan
`Info.plist`iisi.

### 4. Allekirjoitus

Valitse toinen:

- **Apple Development -varmenne (suositus).** Ilmainen Apple ID riittää.
  Xcode → Settings → Accounts → lisää Apple ID → Manage Certificates → + →
  *Apple Development*. `make` löytää varmenteen itse. Koska allekirjoitus
  pysyy samana käännöksestä toiseen, Avainnippu muistaa kirjautumisen.
- **Ad hoc -allekirjoitus**, ilman Apple ID:tä: lisää komentoihin
  `SIGN_IDENTITY=`, esimerkiksi `make install SIGN_IDENTITY=`. Sovellus
  toimii omalla koneella, mutta macOS kysyy jokaisen uuden käännöksen jälkeen
  lupaa Avainnipun käyttöön, ja joskus kirjautuminen pitää tehdä uudelleen.

### 5. Käännös ja asennus

```sh
make test      # ajaa testit
make run       # kokoaa build/Mak8r Mail.app ja käynnistää sen
make install   # asentaa /Applications/Mak8r Mail.app
```

Kun macOS kysyy lupaa Avainnipun käyttöön, valitse *Always Allow*. Koodia voi
muokata Xcodessa: `open Package.swift`.

`make dmg` tekee lisäksi levykuvan `build/Mak8rMail-<versio>.dmg` omaan
käyttöön, esimerkiksi toiselle omalle Macille siirtämistä varten. Se
allekirjoitetaan samalla varmenteella, eikä sitä ole tarkoitettu jakeluun.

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
