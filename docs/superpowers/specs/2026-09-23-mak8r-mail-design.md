# Mak8r Mail – suunnitteludokumentti

Päivämäärä: 2026-09-23
Tila: Hyväksytty keskustelussa, odottaa speksin katselmointia

## 1. Tausta ja tavoite

Notion Mail lopetti toimintansa 22.9.2026. Tavoitteena on korvata se omalla,
yhtä yksinkertaisella sähköpostisovelluksella, joka on tehty vain yhdelle
käyttäjälle (Sami, Gmail-tili `sami.kiias@gmail.com`).

**Käyttäjän sanomat tärkeimmät asiat:**
- Selkeä ja rauhallinen käyttöliittymä
- Omat näkymät ja suodattimet
- Pikanäppäimet ja nopeus

**Käyttäjän vaatimukset:**
- Itsenäinen, natiivi Mac-sovellus. Ei web-versiota.
- Ensimmäisessä versiossa pitää pystyä lukemaan, arkistoimaan ja
  tähdittämään viestejä, vastaamaan ja kirjoittamaan uusia viestejä,
  käsittelemään liitteitä ja hakemaan viestejä.

**Oletukset (käyttäjä ei korjannut):**
- Sovelluksessa on yksi Gmail-tili.
- Tekoälyominaisuuksia ei tarvita.

**Onnistumisen kriteeri:** Sami käyttää sovellusta päivittäin Gmailin
web-käyttöliittymän sijaan. Tavalliset toimet, eli postilaatikon läpikäynti,
arkistointi, vastaaminen, haku ja liitteet, onnistuvat näppäimistöltä
ilman viiveitä, jotka turhauttavat.

## 2. Arkkitehtuuri

Natiivi macOS-sovellus: SwiftUI, Swift 6 (strict concurrency) ja
macOS 26 -minimiversio. Sovelluksella ei ole palvelinta, tietokantaa eikä
kolmannen osapuolen kirjastoja. Se käyttää vain Apple SDK:ta ja Gmail REST
API:a (`https://gmail.googleapis.com/gmail/v1`) URLSessionin kautta.
Gmail on ainoa tietolähde: se hoitaa tallennuksen, haun, labelit ja
synkronoinnin.

### 2.1 Osat

| Osa | Tehtävä | Riippuu |
|---|---|---|
| `GoogleAuth` | OAuth 2.0 -kirjautuminen työpöytäsovelluksille: järjestelmäselain, loopback-uudelleenohjaus osoitteeseen `127.0.0.1:<satunnainen portti>` ja PKCE. Refresh token tallennetaan Keychainiin, ja access token uusitaan automaattisesti. | Keychain, URLSession |
| `GmailClient` | Protokolla ja sen toteutus. Async-kääre kutsuille `threads.list` (q, labelIds, pageToken), `threads.get`, `threads.modify`, `threads.trash`/`untrash`, `messages.send`, `messages.attachments.get`, `labels.list` ja `labels.get` (lukemattomien määrät). | GoogleAuth |
| `MIME` | Jäsennin: Gmailin `payload` muutetaan malliksi `Message` (from, to, cc, date, subject, textBody, htmlBody, attachments), ja sen pitää käsitellä multipart/alternative-, multipart/mixed- ja RFC 2047 -koodatut otsakkeet sekä base64url-muodon. Koostaja: RFC 5322 -viestin rakentaminen liitteineen (multipart/mixed), UTF-8-otsakkeet sekä `In-Reply-To`, `References` ja `threadId` vastauksille. | – |
| `MailStore` | `@Observable @MainActor` -tila: näkymät, aktiivinen näkymä, ketjulista ja sivutus, valittu ketju, välimuisti muistissa (`threadId` → `Thread`), kumoamispino ja virheilmoitukset. Muutokset tehdään ensin käyttöliittymään ja perutaan, jos Gmail palauttaa virheen. | GmailClient (protokolla) |
| `ViewsConfig` | Omat näkymät: `[{ id, name, query }]` JSON-tiedostossa `~/Library/Application Support/Mak8rMail/views.json`. Jos tiedostoa ei ole, luodaan oletusnäkymät. | FileManager |
| UI | `NavigationSplitView` (kolme palstaa), kirjoitusikkuna (`WindowGroup`), asetukset (`Settings`), komentovalikot ja pikanäppäimet. | MailStore |

### 2.2 Oletusnäkymät

| Nimi | Gmail-hakulauseke |
|---|---|
| Inbox | `in:inbox` |
| Tärkeät | `in:inbox is:important -category:promotions -category:social` |
| Uutiskirjeet | `category:promotions OR category:updates` |
| Tähdellä | `is:starred` |
| Lähetetyt | `in:sent` |
| Kaikki | `in:anywhere -in:trash -in:spam` |

Lukemattomien määrä lasketaan kyselyllä
`threads.list(q: "<näkymän kysely> is:unread")`, joka palauttaa arvon
`resultSizeEstimate`. Määrä näytetään näkymän kohdalla. Inboxin määrä
haetaan tarkkana arvona tiedosta `labels.get(INBOX).threadsUnread`.

### 2.3 Tietovirta

1. Käyttäjä valitsee näkymän, jolloin kutsutaan `MailStore.load(view)` ja
   sen kautta `GmailClient.listThreads(q:)`. Listan rivit (lähettäjä, aihe,
   alku viestistä, aika, liitteet, luettu-tila) haetaan kutsulla
   `threads.get(format: metadata)`. Kutsut tehdään rinnakkain enintään
   10 kerrallaan. Seuraava sivu haetaan, kun listaa vieritetään alas.
2. Kun ketju avataan, haetaan `threads.get(format: full)`, tiedot
   jäsennetään `MIME`-osalla ja tallennetaan välimuistiin. Jos ketjussa on
   lukemattomia viestejä, sille tehdään `threads.modify(removeLabelIds: [UNREAD])`.
3. Toiminnot `e`, `s` ja `#` muuttavat ensin paikallisen tilan (rivi
   poistuu tai tähti vaihtuu), sitten API-kutsu tehdään taustalla.
   Onnistunut toiminto lisätään kumoamispinoon. Epäonnistunut toiminto
   perutaan ja näytetään ilmoitus.
4. Päivitys tehdään, kun ikkuna aktivoituu, 60 sekunnin välein sovelluksen
   ollessa auki ja painamalla `⌘R`.

### 2.4 Tietoturva

- Refresh token tallennetaan vain Keychainiin, eikä sitä tallenneta
  levylle tai lokeihin.
- Käyttöoikeutena on vain `https://www.googleapis.com/auth/gmail.modify`.
  Se ei salli viestien pysyvää poistamista.
- HTML-viestit näytetään `WKWebView`:ssä, jossa JavaScript on pois päältä.
  Etäresurssit estetään oletuksena `WKContentRuleList`-säännöillä, joten
  seurantapikselit eivät lataudu. Jokaisessa viestissä on
  "Näytä kuvat" -painike. Linkit avataan oletusselaimessa.
- OAuth-tunnukset (client ID ja secret) ovat tiedostossa
  `Config/Secrets.xcconfig`, jota ei viedä gitiin. Repossa on
  `Secrets.example.xcconfig`.

## 3. Käyttöliittymä

### 3.1 Pääikkuna

Kolme palstaa:
- **Vasen palsta:** hakukenttä, näkymät ja niiden lukemattomien määrät
  sekä "+ Uusi näkymä".
- **Keskipalsta:** ketjulista. Rivillä on lähettäjä, aihe, alku viestistä,
  aika ja 📎-merkki, jos viestissä on liite. Lukemattomat viestit on
  lihavoitu. Listaa ladataan lisää vieritettäessä.
- **Oikea palsta:** ketju. Viestit ovat allekkain. Uusin viesti on auki ja
  vanhemmat pienennettyinä, ja ne avautuvat klikkaamalla. Liitteet näkyvät
  viestin alla: klikkaus avaa Quick Look -esikatselun ja kontekstivalikosta
  voi tallentaa liitteen. Alareunassa ovat painikkeet Vastaa, Kaikille ja
  Välitä.

Ulkoasussa käytetään järjestelmän fonttia ja runsaasti tyhjää tilaa, ja
vaalea tai tumma tila seuraa järjestelmää. Bannereita tai ylimääräisiä
painikkeita ei ole.

### 3.2 Haku

`/` tai `⌘F` siirtää kohdistuksen hakukenttään. Haku käyttää Gmailin
syntaksia sellaisenaan. Tulokset näytetään väliaikaisena näkymänä
"Haku: <lauseke>", jonka voi tallentaa omaksi näkymäkseen painikkeella
"Tallenna näkymäksi".

### 3.3 Kirjoitusikkuna

- Omaan ikkunaansa avautuvassa kirjoitusikkunassa ovat kentät
  vastaanottaja, kopio, piilokopio (piilotettu oletuksena), aihe ja itse
  viesti. Viesti on pelkkää tekstiä.
- Vastauksessa vastaanottajat ja aihe (`Re:`) täytetään valmiiksi, ja
  alkuperäinen viesti lainataan alle muodossa
  `> ` + "Pe 23.9.2026 klo 10.42 Matti kirjoitti:".
- Eteenpäin välitettäessä aiheeksi tulee `Fwd:`, alkuperäinen viesti
  lisätään viestin loppuun ja alkuperäiset liitteet liitetään mukaan.
- Liitteitä voi lisätä raahaamalla tai tiedostovalitsimella (`⌘⇧A`).
  Gmail-API:n kokoraja on 35 Mt. Jos raja ylittyy, sovellus näyttää
  virheen jo ennen lähetystä.
- Keskeneräinen viesti tallennetaan 2 sekunnin välein paikallisesti
  tiedostoon `Application Support/Mak8rMail/drafts/<uuid>.json`. Tiedosto
  poistetaan, kun viesti on lähetetty tai hylätty. Jos sovellus käynnistyy
  ja keskeneräisiä viestejä on tallessa, sovellus tarjoaa niiden
  palauttamista.

### 3.4 Pikanäppäimet

Pikanäppäimet toimivat, kun kohdistus ei ole tekstikentässä. Kaikki ne
näkyvät myös valikkorivillä.

| Näppäin | Toiminto |
|---|---|
| `j` / `k` | seuraava / edellinen ketju |
| `↩` / `o` | avaa ketju |
| `esc` / `u` | takaisin listaan |
| `e` | arkistoi |
| `s` | tähti päälle/pois |
| `#` | roskakoriin |
| `⇧U` | merkitse lukemattomaksi |
| `r` | vastaa |
| `a` | vastaa kaikille |
| `f` | välitä eteenpäin |
| `c` | uusi viesti |
| `/`, `⌘F` | haku |
| `⌘1…9` | vaihda näkymää |
| `⌘R` | päivitä |
| `⌘Z` | kumoa edellinen toiminto (arkistointi, tähti, roskakori, lukemattomaksi) |
| `⌘↩` | lähetä (kirjoitusikkunassa) |
| `⌘⇧A` | lisää liite (kirjoitusikkunassa) |

Kun ketju arkistoidaan tai siirretään roskakoriin, valinta siirtyy
seuraavaan ketjuun samaan tapaan kuin Gmailissa.

## 4. Virhetilanteet

| Tilanne | Käsittely |
|---|---|
| Access token vanhenee (401) | Token uusitaan ja pyyntö yritetään kerran uudelleen. |
| Tokenia ei voi uusia (`invalid_grant`) | Tunnukset poistetaan Keychainista ja käyttäjälle näytetään "Kirjaudu uudelleen". |
| Ei verkkoyhteyttä | Näytetään huomaamaton ilmoitus, ja välimuistissa olevat ketjut pysyvät luettavissa. Toimintoja ei laiteta jonoon. |
| Arkistointi, tähti tai roskakori epäonnistuu | Muutos perutaan käyttöliittymässä ja näytetään lyhyt ilmoitus. |
| Lähetys epäonnistuu | Kirjoitusikkuna pysyy auki sisältöineen ja näyttää virheen. Luonnostiedosto säilyy. |
| 429 tai 5xx | Pyyntö yritetään uudelleen enintään 3 kertaa pidentäen odotusta joka kerralla (0,5 s, 1 s, 2 s + satunnaisuus). |
| MIME-jäsennys epäonnistuu | Näytetään viestin `snippet` ja linkki "Avaa Gmailissa". |

## 5. Testaus

Testit tehdään Swift Testingillä (`@Test`).

- **MIME:** Testeissä käytetään oikeita, anonymisoituja Gmailin
  JSON-vastauksia: text/plain, multipart/alternative, sisäkkäiset
  multipart-rakenteet, liitteet, RFC 2047 -otsakkeet (ääkköset) ja
  base64url. Koostajalta testataan vastausotsakkeet, UTF-8-aihe,
  liitteiden rajat ja pyöräytys (koostettu viesti jäsennetään takaisin
  ja sisällön pitää säilyä samana).
- **MailStore:** Testeissä käytetään valekäyttöistä `GmailClient`-toteutusta.
  Testataan näkymän lataus ja sivutus, välitön päivitys ja sen peruminen
  virheessä, kumoamispino sekä valinnan siirtyminen arkistoinnin jälkeen.
- **ViewsConfig:** oletusnäkymien luonti, tallennus ja luku sekä
  rikkinäinen JSON (jolloin palataan oletuksiin ja rikkinäinen tiedosto
  tallennetaan varmuuskopioksi).
- **GoogleAuth:** PKCE-arvojen laskenta, token-vastausten jäsennys ja
  vanhenemisen käsittely. Keychain-käsittely on abstrahoitu, jotta sen voi
  korvata testeissä.
- **Käsin testaus omalla tilillä:** kirjautuminen, jokainen pikanäppäin,
  vastaaminen ketjuun (ketju pysyy yhtenä Gmailissa), liitteiden lähetys ja
  vastaanotto sekä haku.
- Automaattisia käyttöliittymätestejä ei tehdä ensimmäiseen versioon.

## 6. Käyttöönotto

### 6.1 Google Cloud (kerran)

1. Luodaan Google Cloud -projekti ja otetaan Gmail API käyttöön.
2. OAuth-kirjautumisnäkymä: tyyppi "External", käyttöoikeutena
   `gmail.modify` ja julkaisutilana **"In production"** (Testing-tilassa
   refresh token vanhenee 7 päivässä). Google ei tarkasta sovellusta, joten
   ensimmäisellä kirjautumisella näkyy varoitus vahvistamattomasta
   sovelluksesta, ja se hyväksytään kerran.
3. OAuth-tunnuksen tyypiksi valitaan "Desktop app". Client ID ja secret
   kopioidaan tiedostoon `Config/Secrets.xcconfig`.

### 6.2 Käännös

- Projekti on Swift Package (`Package.swift`): kirjasto `MailCore` (logiikka,
  testattava), suoritettava `Mak8rMail` (SwiftUI-käyttöliittymä) ja testikohde
  `MailCoreTests`. Xcodessa: `open Package.swift`.
- `make test` ajaa `swift test`.
- `make app` kokoaa `build/Mak8r Mail.app` -paketin (Info.plist, OAuth-tunnukset
  tiedostosta `Config/Secrets.xcconfig`, ad-hoc-allekirjoitus).
- `make install` kopioi sovelluksen polkuun `/Applications/Mak8r Mail.app`.
  App Storea tai Applen notarisointia ei tarvita.

## 7. Rajattu pois ensimmäisestä versiosta

Useampi tili, luonnosten synkronointi Gmailiin, muotoiltu teksti,
ilmoitukset, offline-jono, tekoälyominaisuudet, viestien torkutus, labelien
hallinta, allekirjoitukset ja iOS-versio. Arkkitehtuuri ei estä näiden
lisäämistä myöhemmin. Paikallinen välimuisti (SQLite) on luonteva
jatkoaskel, jos Gmail API:n viive tuntuu liian suurelta.
