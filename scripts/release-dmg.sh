#!/bin/zsh
# Kokoaa Mak8r Mailista levykuvan omaan käyttöön (esim. siirtoon toiselle omalle Macille).
#
#   scripts/release-dmg.sh            (tai: make dmg)
#
# Kääntää universal-version (Apple Silicon + Intel) `make app` -kohteella. Allekirjoitus on
# sama kuin `make app`issa: Apple Development -varmenne, tai ad hoc, kun SIGN_IDENTITY= on tyhjä.
# Levykuvaa ei notarisoida, eikä sitä ole tarkoitettu jakeluun.
#
# Ympäristömuuttujat:
#   ARCHS                  oletus "arm64 x86_64"
#   SIGN_IDENTITY          ohittaa Makefilen oletusvarmenteen; tyhjä = ad hoc
#   ALLOW_MISSING_SECRETS  1 = salli käännös ilman Config/Secrets.xcconfigia (sovellus ei silloin
#                          pysty kirjautumaan)
set -euo pipefail

cd "${0:A:h}/.."

APP_NAME="Mak8r Mail"
APP="build/$APP_NAME.app"
ARCHS="${ARCHS:-arm64 x86_64}"

step() { print -P "%B==> $1%b"; }
fail() { print -u2 "Virhe: $1"; exit 1; }

if [[ ! -f Config/Secrets.xcconfig && "${ALLOW_MISSING_SECRETS:-0}" != 1 ]]; then
  fail "Config/Secrets.xcconfig puuttuu, joten sovellus ei osaisi kirjautua. Ks. README, kohta Rakenna itse."
fi

version=$(sed -n 's|.*<key>CFBundleShortVersionString</key><string>\(.*\)</string>.*|\1|p' Resources/Info.plist.template)
[[ -n "$version" ]] || fail "versiota ei löytynyt Resources/Info.plist.template-tiedostosta"

arch_flags=()
for arch in ${=ARCHS}; do arch_flags+=(--arch "$arch"); done

step "Käännetään $APP_NAME $version, arkkitehtuurit: $ARCHS"
make_args=(SWIFT_FLAGS="${arch_flags[*]}")
[[ -v SIGN_IDENTITY ]] && make_args+=(SIGN_IDENTITY="$SIGN_IDENTITY")
make app "${make_args[@]}"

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

size=$(stat -f %z "$dmg")
print
print "Valmis: $dmg ($(( size / 1024 / 1024 )) MiB). Omaan käyttöön, ei notarisoitu."
