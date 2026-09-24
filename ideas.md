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
