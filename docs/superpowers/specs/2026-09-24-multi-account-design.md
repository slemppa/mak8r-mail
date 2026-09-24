# Useampi tili – suunnitteludokumentti

Päivämäärä: 2026-09-24 · Tila: hyväksytty keskustelussa

## Tavoite

Sami käyttää sovellusta kahdella Gmail-tilillä (`sami@mak8r.fi` ja
`sami.kiias@gmail.com`). Yksi tili näkyy kerrallaan, ja tiliä vaihdetaan
sivupalkin ylälaidan tilivalikosta (kuten Notion Mailissa). Molempien tilien uusista
viesteistä tulee ilmoitukset.

## Päätökset

- **Tilinvaihtaja**, ei yhdistettyä Inboxia.
- **Tilikohtainen istunto** (`AccountSession`): jokaisella tilillä oma `GoogleAuth`,
  `LiveGmailClient`, `MailStore`, `InboxMonitor` ja näkymät. Olemassa oleva logiikka
  toimii istunnon sisällä sellaisenaan.
- **Näkymät tilikohtaisia**: `views-<email>.json`. Uusi tili saa oletusnäkymät.

## Osat

| Osa | Tehtävä |
|---|---|
| `KeychainTokenStore(account:)` | Tunniste Keychainissa tilikohtaisesti: `google-oauth:<email>`. |
| `AccountList` | Tilien järjestys ja aktiivinen tili; `accounts.json`. Lisäys ei tee kaksoiskappaletta (kirjainkoko ei merkitse), poisto siirtää aktiivisuuden seuraavalle. |
| `AccountMigration` | Ensimmäisellä käynnistyksellä vanha `google-oauth`-tunniste ja `views.json` siirretään ensimmäisen tilin nimiin (sähköposti haetaan Gmailin profiilista). |
| `AccountSession` | Yhden tilin kokonaisuus (auth, api, store, monitor). |
| `AppModel` | Istunnot, aktiivinen tili, tilin lisäys/poisto/vaihto, päivitys ja ilmoitukset kaikille tileille. |
| `Draft.account` | Luonnos muistaa lähettäjätilin; lähetys käyttää sen tilin istuntoa. |

## Käyttöliittymä

- Sivupalkin tilirivi on valikko: tilit (✓ aktiivinen, ⚠︎ jos kirjautuminen
  vanhentunut), *Lisää tili*. ⌘⌥1…9 vaihtaa tiliä.
- Kirjoitusikkunassa *Lähettäjä*-rivi (aktiivinen tili uudelle viestille; vastaukset
  ketjun tililtä).
- Valikkorivi ja Dock: lukemattomien yhteismäärä; valikko listaa lukemattomat tileittäin.
- Ilmoituksen alaotsikkona tili; klikkaus vaihtaa tiliin ja avaa viestin.
- Asetukset → Tili: tilit listana, *Poista tili* (kirjaa ulos, poistaa tunnisteen).

## Virhetilanteet

- Vanhentunut kirjautuminen koskee vain kyseistä tiliä: tili merkitään, ja sen
  valitseminen näyttää kirjautumisnäkymän kyseiselle tilille. Muut tilit toimivat.
- Kirjautuminen tilillä, joka on jo lisätty: päivittää sen tunnisteen, ei kaksoiskappaletta.

## Testaus

Yksikkötestit: `AccountList` (lisäys, kaksoiskappale, vaihto, poisto),
`AccountMigration` (siirto, ei tee mitään jos jo siirretty, epäonnistunut profiilihaku),
tilikohtainen `ViewsConfigStore`-polku, `Draft.account`-dekoodaus vanhoista luonnoksista.
Käsin: kaksi oikeaa tiliä, vaihto, ilmoitus kummastakin, vastaus oikealta tililtä.
