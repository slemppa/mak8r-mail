APP_NAME := Mak8r Mail
BUILD_DIR := build
APP := $(BUILD_DIR)/$(APP_NAME).app
SECRETS := Config/Secrets.xcconfig
CLIENT_ID := $(shell [ -f $(SECRETS) ] && sed -n 's/^GOOGLE_CLIENT_ID *= *//p' $(SECRETS))
CLIENT_SECRET := $(shell [ -f $(SECRETS) ] && sed -n 's/^GOOGLE_CLIENT_SECRET *= *//p' $(SECRETS))
# A stable identity keeps the Keychain sign-in valid across rebuilds; ad-hoc signatures change every build.
SIGN_IDENTITY ?= $(shell security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)
# Julkaisukäännös (scripts/release-dmg.sh) antaa näihin universal-arkkitehtuurin ja aikaleiman.
SWIFT_FLAGS ?=
CODESIGN_FLAGS ?=

.PHONY: test app run install clean icon ios dmg

test:
	swift test

app:
	swift build -c release --product Mak8rMail $(SWIFT_FLAGS)
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c release $(SWIFT_FLAGS) --show-bin-path)/Mak8rMail" "$(APP)/Contents/MacOS/Mak8rMail"
	cp Resources/Icon/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	cp Resources/Fonts/*.ttf "$(APP)/Contents/Resources/"
	sed -e 's|__CLIENT_ID__|$(CLIENT_ID)|' -e 's|__CLIENT_SECRET__|$(CLIENT_SECRET)|' \
		Resources/Info.plist.template > "$(APP)/Contents/Info.plist"
	plutil -lint "$(APP)/Contents/Info.plist"
	@if [ -n "$(SIGN_IDENTITY)" ]; then \
		echo "Allekirjoitetaan: $(SIGN_IDENTITY)"; \
		codesign --force --options runtime $(CODESIGN_FLAGS) --sign "$(SIGN_IDENTITY)" "$(APP)"; \
	else \
		echo "Varoitus: ei Apple Development -varmennetta, allekirjoitetaan ad hoc (kirjautuminen katoaa joka käännöksessä)"; \
		codesign --force --sign - "$(APP)"; \
	fi

run: app
	open "$(APP)"

install: app
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(APP)" "/Applications/$(APP_NAME).app"
	@echo "Asennettu: /Applications/$(APP_NAME).app"

# Ladattava DMG suoraa jakelua varten: ks. README, kohta Julkaisu.
dmg:
	scripts/release-dmg.sh

# iPhone-sovellus: luo Xcode-projektin (vaatii `brew install xcodegen`) ja avaa sen.
ios:
	cd iOS && xcodegen generate
	open iOS/Mak8rMail.xcodeproj

icon:
	rm -rf build/AppIcon.iconset
	swift Resources/Icon/AppIcon.swift build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o Resources/Icon/AppIcon.icns
	cp build/AppIcon.iconset/icon_512x512@2x.png Resources/Icon/AppIcon-1024.png

clean:
	rm -rf $(BUILD_DIR) .build
