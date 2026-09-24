# Ideat

Tulevia ominaisuuksia, joita ei ole vielä suunniteltu tai aloitettu.

## Lähetä eTaskuun

Kuitit sähköpostista suoraan eTaskuun yhdellä näppäimellä.

**Miten eTasku vastaanottaa kuitteja** (tarkistettu 23.9.2026):
- Kuitti välitetään osoitteeseen **oma@etasku.fi**.
- Kuitti kelpaa PDF- tai JPG-liitteenä tai suoraan viestin sisältönä (HTML).
- eTasku ohjaa kuitin tilille lähettäjän osoitteen perusteella. Lähettäjän pitää olla eTaskuun rekisteröity osoite tai eTaskun verkkopalvelussa hyväksytty lisäosoite (*Omat tiedot → oma@etasku.fi*).
- Viestin aiheeseen ja runkoon voi lisätä kuitin tiedot (ostopaikka, summa, ALV, lisätiedot) eTaskun kenttänimillä. Tämä on vapaaehtoista.
- Ohje: https://intercom.help/etasku-solutions-oy/fi/articles/5140653-tositteen-valittaminen-sahkopostista-etaskuun

**Toteutusidea:**
- Uusi toiminto "Lähetä eTaskuun", jolle tulee oma pikanäppäin. Toiminto välittää valitun ketjun viimeisimmän viestin liitteineen osoitteeseen oma@etasku.fi ilman kirjoitusikkunaa.
- Pohjana toimii nykyinen välitystoiminto (`ComposeFactory.forward` ja `ComposeController`), koska ne välittävät jo alkuperäiset liitteet.
- Lähetetty ketju merkitään esimerkiksi Gmail-tunnisteella "eTasku", jotta näkee, että kuitti on jo lähetetty. Merkintä myös estää lähettämästä samaa kuittia kahdesti.
- Myöhemmin mahdollisesti automaattisesti: tietyn näkymän (esim. "Kuitit") uudet viestit lähtevät itsestään.

**Avoimet kysymykset:**
- Onko `sami@mak8r.fi` rekisteröity eTaskuun, vai pitääkö se lisätä hyväksytyksi lähettäjäksi?
- Mikä pikanäppäin?
- Tuleeko jokaisesta liitteestä oma kuitti, jos viestissä on useita liitteitä? eTaskun ohje ei kerro tätä, joten se pitää kokeilla.

**Hylätty vaihtoehto:** eTaskun oma rajapinta (API). Se on olemassa, mutta julkista dokumentaatiota tai ohjetta käyttöoikeuden saamiseen ei löytynyt. Nykyiset API-integraatiot vievät tietoa eTaskusta kirjanpitoon eivätkä toisinpäin.

## Tekoäly: luokittelu, tiivistelmät ja vastausluonnokset

Viestien automaattinen luokittelu ja muu apu kielimallilla, kuten Notion Mailin tekoälytunnisteet.

**Käyttökohteet:**
- **Automaattiset tunnisteet ja näkymät:** *Kuitit*, *Laskut*, *Vaatii vastauksen*, *Uutiskirjeet*, *Ilmoitukset*.
- **Kuittien tunnistus**, joka yhdistyy *Lähetä eTaskuun* -ideaan: tunnistettu kuitti välitetään automaattisesti osoitteeseen oma@etasku.fi. Tästä kannattaa aloittaa, koska hyöty on välitön.
- **Tiivistelmä** pitkistä ketjuista sivupaneelin yläosaan.
- **Vastausluonnos** kirjoituskorttiin yhdellä näppäimellä.

**Mallivaihtoehdot:**
1. **Applen laitteella toimiva malli** (Foundation Models, macOS 26). Ilmainen, toimii ilman verkkoa, ja posti ei lähde koneelta. Malli on pieni ja sen tekstimäärä rajallinen, mutta yksittäisen viestin luokitteluun se riittää.
   - *Tilanne tällä Macilla (tarkistettu 24.9.2026):* Apple Intelligence ei ole päällä (`appleIntelligenceNotEnabled`).
   - Tuettuja kieliä on 23, esimerkiksi englanti, ruotsi, tanska ja norja, mutta **ei suomea**. Käyttöönotto vaatii todennäköisesti, että Macin tai Sirin kieleksi vaihdetaan tuettu kieli.
   - Englanninkieliset kuitit ja ilmoitukset luokittuisivat hyvin. Suomenkielisten viestien laatu on epävarma, tai malli voi kieltäytyä.
2. **Claude API.** Toimii myös suomeksi ja on tarkin vaihtoehto. Viestien sisältö kuitenkin lähetetään Anthropicin palvelimille, käytöstä tulee pieni kulu, ja tarvitaan oma API-avain.
3. **Yhdistelmä:** ensin Applen malli, ja jos se ei tue viestin kieltä tai ei ole käytettävissä, käytetään Claudea.

**Avoimet kysymykset:**
- Otetaanko Apple Intelligence käyttöön englanninkielisenä, vai käytetäänkö Claudea?
- Luokitellaanko vain Inboxin uudet viestit (halvin) vai myös vanhat?
- Tallennetaanko luokitus Gmail-tunnisteeksi, jolloin se näkyy myös Gmailissa ja puhelimessa, vai vain sovellukseen?

## Siri ja Pikakomennot

Äänikomennot ja Pikakomennot-sovelluksen toiminnot, esimerkiksi "näytä lukemattomat", "arkistoi uutiskirjeet" tai "uusi viesti Matille". Tämä toteutetaan Applen App Intents -rajapinnalla, eikä se vaadi kielimallia eikä Apple Intelligenceä.
