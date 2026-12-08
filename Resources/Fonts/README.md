# Fontit

Lähde: `mak8r-brand/fonts/ttf` (Geist ja Geist Mono, SIL OFL 1.1, ks. `OFL.txt`).
Päivitä kopioimalla uudelleen brändipaketista.

Mac-sovellus: `make app` kopioi `.ttf`-tiedostot kohteeseen `Contents/Resources`.
iPhone-sovellus: `iOS/project.yml` lisää ne sovelluksen resursseiksi.
Molemmat rekisteröivät ne käynnistyksessä kutsulla `Mak8rBrand.registerFonts()`.
