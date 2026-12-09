#!/bin/zsh
# Rakentaa Mak8r Mailin julkaisuversion ja ladattavan DMG:n.
#
#   scripts/release-dmg.sh            (tai: make dmg)
#
# 1. Kääntää universal-version (Apple Silicon + Intel) ja kokoaa .app-paketin `make app` -kohteella.
# 2. Allekirjoittaa Developer ID Application -varmenteella, jos sellainen on Avainnipussa.
#    Muuten paikallisella varmenteella, eikä tulos käy jakeluun (Gatekeeper estää sen muilla koneilla).
# 3. Tekee DMG:n (sovellus + pikakuvake Ohjelmat-kansioon) ja allekirjoittaa sen.
# 4. Notarisoi ja nitoo lipun DMG:hen vain, jos NOTARY_PROFILE on annettu ja varmenne on Developer ID.
#    Ilman profiilia Applelle ei lähetetä mitään.
#
# Ympäristömuuttujat:
#   NOTARY_PROFILE         notarytoolin Avainnippu-profiilin nimi (ks. README, kohta Julkaisu)
#   ARCHS                  oletus "arm64 x86_64"
#   ALLOW_MISSING_SECRETS  1 = salli käännös ilman Config/Secrets.xcconfigia (vain kokeiluun;
#                          sovellus ei silloin pysty kirjautumaan)
set -euo pipefail

cd "${0:A:h}/.."

APP_NAME="Mak8r Mail"
APP="build/$APP_NAME.app"
ARCHS="${ARCHS:-arm64 x86_64}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

step() { print -P "%B==> $1%b"; }
fail() { print -u2 "Virhe: $1"; exit 1; }

if [[ ! -f Config/Secrets.xcconfig && "${ALLOW_MISSING_SECRETS:-0}" != 1 ]]; then
  fail "Config/Secrets.xcconfig puuttuu, joten sovellus ei osaisi kirjautua. Ks. README, kohta Tunnukset."
fi

version=$(sed -n 's|.*<key>CFBundleShortVersionString</key><string>\(.*\)</string>.*|\1|p' Resources/Info.plist.template)
build_number=$(sed -n 's|.*<key>CFBundleVersion</key><string>\(.*\)</string>.*|\1|p' Resources/Info.plist.template)
[[ -n "$version" ]] || fail "versiota ei löytynyt Resources/Info.plist.template-tiedostosta"

identity=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)
distributable=1
if [[ -z "$identity" ]]; then
  distributable=0
  identity=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)
  print -u2 "Varoitus: Developer ID Application -varmennetta ei löytynyt. DMG käy vain omaan kokeiluun."
fi

# Aikaleima haetaan Applen palvelimelta, joten sitä käytetään vain oikeassa julkaisussa.
ts_flag=""
(( distributable )) && ts_flag="--timestamp"

arch_flags=()
for arch in ${=ARCHS}; do arch_flags+=(--arch "$arch"); done

step "Käännetään $APP_NAME $version ($build_number), arkkitehtuurit: $ARCHS"
make app SIGN_IDENTITY="$identity" SWIFT_FLAGS="${arch_flags[*]}" CODESIGN_FLAGS="$ts_flag"

step "Tarkistetaan allekirjoitus"
codesign --verify --deep --strict --verbose=2 "$APP"
lipo -archs "$APP/Contents/MacOS/Mak8rMail"

dmg="build/Mak8rMail-$version.dmg"
staging="build/dmg"
step "Tehdään $dmg"
rm -rf "$staging" "$dmg"
mkdir -p "$staging"
cp -R "$APP" "$staging/"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$staging" -fs APFS -format ULMO -ov "$dmg"
rm -rf "$staging"
if [[ -n "$identity" ]]; then
  codesign --force ${ts_flag:+$ts_flag} --sign "$identity" "$dmg"
fi

if (( distributable )) && [[ -n "$NOTARY_PROFILE" ]]; then
  step "Notarisoidaan (profiili $NOTARY_PROFILE)"
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
  notarized=1
else
  notarized=0
fi

# Sivun latauslinkki osoittaa aina samaan nimeen: /download/Mak8rMail.dmg.
cp "$dmg" build/Mak8rMail.dmg
shasum -a 256 "$dmg" > "$dmg.sha256"

size=$(stat -f %z "$dmg")
print
print "Valmis: $dmg ($(( size / 1024 / 1024 )) MiB, $size tavua)"
print "Kopio latauslinkin nimellä: build/Mak8rMail.dmg"
print "SHA-256: $(cut -d' ' -f1 "$dmg.sha256")"
if (( ! distributable )); then
  print "Ei jakelukelpoinen: allekirjoitettu ${identity:-ad hoc}, ei Developer ID:llä. Ks. README, kohta Julkaisu."
elif (( ! notarized )); then
  print "Ei notarisoitu: anna NOTARY_PROFILE. Ilman notarisointia macOS estää avaamisen muilla koneilla."
  print "Profiilin luonti (kerran, kysyy tunnukset itse ja tallentaa ne Avainnippuun):"
  print "  xcrun notarytool store-credentials mak8r-notary --apple-id <Apple ID> --team-id <Team ID>"
  print "Sen jälkeen: NOTARY_PROFILE=mak8r-notary make dmg"
else
  print "Notarisoitu ja nidottu. Valmis julkaistavaksi."
fi
