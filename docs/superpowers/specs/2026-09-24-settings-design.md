# Asetukset – suunnitteludokumentti

Päivämäärä: 2026-09-24 · Tila: hyväksytty keskustelussa

## Tavoite

Asetuksiin yleisimmät sähköpostiohjelman valinnat: allekirjoitukset tileittäin (oma
tai Gmailista tuotu), kirjoittaminen, lukeminen, ilmoitukset ja muokattavat
pikanäppäimet. Pieni ja käytännöllinen joukko, ei Gmailin kaikkia asetuksia.

## Riippuvuus

Rakentuu usean tilin tuen päälle (`2026-09-24-multi-account-design.md`).
Allekirjoitukset ja ilmoitukset ovat tilikohtaisia. Toteutus aloitetaan, kun usean
tilin tuki on valmis.

## Päätökset

- **Tallennus JSON-tiedostoihin** `SettingsStore`n kautta (sama malli kuin
  `ViewsConfigStore`), ei `UserDefaults`/`@AppStorage`-avaimia.
- **Useita nimettyjä allekirjoituksia tiliä kohden**, erikseen oletus uusille
  viesteille ja vastauksille. Allekirjoitusta voi vaihtaa kirjoitusikkunassa.
- **Viestit pysyvät pelkkänä tekstinä.** Gmailin HTML-allekirjoitus muunnetaan tekstiksi.
- **Gmailiin ei kirjoiteta.** Allekirjoituksen tuonti käyttää `users.settings.sendAs.list`
  -kutsua, joka toimii nykyisellä `gmail.modify`-oikeudella. Uutta oikeutta ei tarvita.
- **Pikanäppäimistä vain yhden näppäimen komennot ovat muokattavissa.**
  ⌘-yhdistelmät muutetaan macOS:n asetuksista.

## Tietomalli (MailCore)

### `AppSettings` – `settings.json`

| Kenttä | Arvot | Oletus |
|---|---|---|
| `undoSendSeconds` | 0 (pois), 5, 10, 20 | 10 |
| `warnMissingAttachment` | Bool | true |
| `remoteImages` | `block`, `allowFromSenders`, `always` | `block` |
| `markRead` | `immediately`, `afterDelay` (2 s), `never` | `immediately` |
| `afterArchive` | `next`, `previous`, `list` | `next` |
| `openFirstThread` | Bool | false (arvo siirretään vanhasta `UserDefaults`-avaimesta) |
| `notificationSound` | Bool | true |
| `dockBadge` | Bool | true |
| `menuBarIcon` | Bool | true |
| `shortcuts` | `[String: MailCommand]` | nykyinen `ShortcutMap`-kartta |

### `AccountSettings` – `settings-<email>.json`

| Kenttä | Arvot | Oletus |
|---|---|---|
| `signatures` | `[Signature]` (`id`, `name`, `text`) | tyhjä |
| `defaultForNew` | `Signature.ID?` | nil = ei allekirjoitusta |
| `defaultForReplies` | `Signature.ID?` | nil = ei allekirjoitusta |
| `notificationsEnabled` | Bool | true |
| `trustedImageSenders` | `[String]` (sähköpostiosoitteet, kirjainkoko ei merkitse) | tyhjä |

Dekoodaus on sallivaa: puuttuva kenttä saa oletusarvon. Jos tiedosto puuttuu tai on
rikki, käytetään oletusasetuksia. Rikkinäisen tiedoston päälle ei kirjoiteta, ennen
kuin käyttäjä muuttaa jotain asetusta.

Jos `defaultForNew` tai `defaultForReplies` viittaa poistettuun allekirjoitukseen,
se tulkitaan arvoksi nil.

## Osat

| Osa | Tehtävä |
|---|---|
| `AppSettings`, `AccountSettings`, `Signature` | Codable-mallit ja oletusarvot. |
| `SettingsStore` | Lataa ja tallentaa asetukset (sovellus + tilikohtaiset), `@Observable`. |
| `SignatureInserter` | Lisää allekirjoituksen luonnoksen runkoon tai vaihtaa sen. |
| `AttachmentReminder` | Tunnistaa, mainitseeko runko liitteen. |
| `PendingSend` | Lähetyksen viive: peruutus, viiveen päättyminen, välitön lähetys sulkemisen yhteydessä. |
| `GmailSignatureImport` | `sendAs.list` → `[Signature]` (HTML muunnetaan tekstiksi `HTMLText`-apurilla). |
| `ShortcutMap` | Hakee komennot annetusta kartasta. Pitää oletuskartan ja käsittelee päällekkäiset näppäimet. |
| `SettingsView` (Mak8rMail) | Välilehdet (alla). |

## Välilehdet

| Välilehti | Sisältö |
|---|---|
| **Yleiset** | Käynnistä kirjautuessa, Dock-merkki, valikkorivin kuvake, ilmoitusääni. |
| **Tilit** | Tililista. Valitulle tilille: allekirjoitukset (lista, +/−, nimi ja teksti, *Tuo Gmailista*), oletus uusille viesteille ja vastauksille, ilmoitukset päälle/pois, *Poista tili*. |
| **Kirjoittaminen** | Lähetyksen peruutus (pois / 5 / 10 / 20 s), liitevaroitus. |
| **Lukeminen** | Etäkuvat, luetuksi merkitseminen, mitä avautuu arkistoinnin jälkeen, avaa ensimmäinen ketju. |
| **Näkymät** | Nykyinen editori sellaisenaan. |
| **Pikanäppäimet** | Komento ja näppäin rivi kerrallaan. Näppäin vaihdetaan klikkaamalla ja painamalla uutta näppäintä. Komento ilman näppäintä näytetään varoituksena. *Palauta oletukset*. Alla ohje ⌘-yhdistelmien vaihtamiseen macOS:n asetuksista. |

## Toiminta

### Allekirjoitus

- Uusi viesti: runko `\n\n-- \n<allekirjoitus>` (`defaultForNew`).
- Vastaus ja välitys: allekirjoitus tulee ennen lainausta (`defaultForReplies`):
  `\n\n-- \n<allekirjoitus>\n\n<päiväys> <nimi> kirjoitti:\n> …`.
- Allekirjoitus tulee luonnoksen lähettäjätilin (`Draft.account`) asetuksista.
- `Draft` saa kentän `signatureID` (nil vanhoissa luonnoksissa).
- Kirjoitusikkunassa on valikko *Allekirjoitus: [nimi ▾]* (sisältää myös "Ei allekirjoitusta").
  Allekirjoituksen vaihto korvaa aiemmin lisätyn allekirjoituksen, jos sen teksti
  (`-- \n<teksti>`) löytyy rungosta sellaisenaan. Muuten uusi allekirjoitus lisätään
  kursorin kohdalle, eikä mitään poisteta.
- Lähettäjätilin vaihtaminen kirjoitusikkunassa vaihtaa allekirjoituksen uuden tilin
  oletukseen samalla säännöllä.

### Tuo Gmailista

`sendAs.list`: jokaisesta lähetysosoitteesta, jolla on allekirjoitus, tulee
allekirjoitus, jonka nimi on osoite. Tuonti lisää allekirjoituksen eikä korvaa
vanhoja. Jos samanniminen ja -sisältöinen allekirjoitus on jo olemassa, sitä ei
lisätä uudelleen. Jos yhdelläkään osoitteella ei ole allekirjoitusta, näytetään
"Gmailissa ei ole allekirjoitusta".

### Lähetyksen peruutus

- Kun `undoSendSeconds > 0`: *Lähetä* sulkee ikkunan, ja pääikkunaan tulee
  ilmoitus "Lähetetään… **Peru**" viiveen ajaksi.
- *Peru* avaa luonnoksen uudelleen kirjoitusikkunaan.
- Luonnos pysyy `DraftStore`ssa, kunnes lähetys onnistuu.
- Jos sovellus suljetaan viiveen aikana, odottavat viestit lähetetään heti ennen
  sulkemista (`applicationShouldTerminate` odottaa).
- Jos lähetys epäonnistuu, luonnos jää talteen ja näytetään virheilmoitus kuten nyt.

### Liitevaroitus

- Kun `warnMissingAttachment` on päällä, runko ei sisällä liitteitä ja siinä on
  jokin sanoista *liite, liitteen, liitteenä, liitteet, liitteessä, ohessa, attached,
  attachment, enclosed* (kirjainkoko ei merkitse, sanan alku riittää), näytetään
  ennen lähetystä kysymys "Mainitsit liitteen, mutta viestissä ei ole liitettä."
  → *Lisää liite* / *Lähetä silti*.
- Lainatut rivit (`>`-alkuiset), välitetyn viestin osuus ja allekirjoitus
  (`-- `-rivistä eteenpäin ennen lainausta) jätetään huomiotta.

### Lukeminen

- `markRead = afterDelay`: ketju merkitään luetuksi 2 s:n kuluttua, jos sama ketju on
  yhä auki. `never`: luetuksi merkitään vain käsin.
- `afterArchive` ohjaa `selectAfterRemoval`-kohtaa: seuraava ketju, edellinen ketju tai
  paluu listaan ilman valintaa. Sama koskee roskakoriin siirtoa.
- `remoteImages`:
  - `block`: kuten nyt ("Näytä kuvat" -painike).
  - `allowFromSenders`: lisäksi *Salli aina lähettäjältä x@y*, joka lisää lähettäjän
    tilin `trustedImageSenders`-listaan. Luotetun lähettäjän kuvat näytetään heti.
    Ketjussa lähettäjäksi lasketaan viimeisimmän vastaanotetun viestin lähettäjä.
  - `always`: kuvat näytetään aina.

### Ilmoitukset

- Kun `notificationsEnabled = false`: tilin uusia viestejä seurataan yhä, ja lukemattomat
  lasketaan Dockin merkkiin ja valikkoriville, mutta ilmoitusta ei näytetä.
- `notificationSound`, `dockBadge` ja `menuBarIcon` toimivat heti ilman
  uudelleenkäynnistystä (`MenuBarExtra(isInserted:)`).

### Pikanäppäimet

- Muokattavissa ovat yhden merkin näppäimet ilman ⌘-, ⌃- tai ⌥-näppäintä (Shift
  sallittu, esim. `U`, `#`).
- Kiinteitä ovat Enter/Return (avaa), Esc (takaisin), nuolinäppäimet ja ⌘Z.
- Jos uusi näppäin on jo toisen komennon käytössä, se siirretään ja vanha komento jää
  ilman näppäintä.

## Virhetilanteet

- Asetustiedoston luku epäonnistuu → oletusasetukset, virhe lokiin.
- Gmail-tuonti epäonnistuu (verkko, vanhentunut kirjautuminen) → ilmoitus
  "Allekirjoituksen tuonti epäonnistui". Allekirjoituksiin ei tule muutoksia.
- Lähetys epäonnistuu viiveen jälkeen → luonnos säilyy, virheilmoitus kuten nyt.

## Testaus

Yksikkötestit (MailCore):
- `SettingsStore`: oletukset, tallennus ja uudelleenlataus, puuttuvat kentät, rikkinäinen
  tiedosto, tilikohtainen polku, poistettuun allekirjoitukseen viittaava oletus.
- `SignatureInserter`/`ComposeFactory`: uusi viesti, vastaus (allekirjoitus ennen
  lainausta), välitys, ei allekirjoitusta, vaihto (löytyy / muokattu → lisäys kursoriin).
- `AttachmentReminder`: osumat, taivutusmuodot, lainaus ja allekirjoitus ohitetaan,
  liite olemassa → ei varoitusta.
- `PendingSend`: peruutus, viiveen päättyminen, välitön lähetys sulkemisen yhteydessä,
  0 s = lähetys heti.
- `GmailSignatureImport`: HTML → teksti, osoitteet ilman allekirjoitusta ohitetaan,
  kaksoiskappaleet ohitetaan.
- `ShortcutMap`: oletuskartta, mukautettu kartta, siirto päällekkäisestä näppäimestä,
  kiinteät näppäimet.
- `MailStore`: `afterArchive`-vaihtoehdot, `markRead`-vaihtoehdot.

Käsin: allekirjoituksen tuonti oikealta tililtä, lähetyksen peruutus, liitevaroitus,
etäkuvat luotetulta lähettäjältä, ilmoitukset pois toiselta tililtä, pikanäppäimen vaihto.
