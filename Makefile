APP_NAME := Mak8r Mail
BUILD_DIR := build
APP := $(BUILD_DIR)/$(APP_NAME).app
SECRETS := Config/Secrets.xcconfig
CLIENT_ID := $(shell [ -f $(SECRETS) ] && sed -n 's/^GOOGLE_CLIENT_ID *= *//p' $(SECRETS))
CLIENT_SECRET := $(shell [ -f $(SECRETS) ] && sed -n 's/^GOOGLE_CLIENT_SECRET *= *//p' $(SECRETS))

.PHONY: test app run install clean

test:
	swift test

app:
	swift build -c release --product Mak8rMail
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c release --show-bin-path)/Mak8rMail" "$(APP)/Contents/MacOS/Mak8rMail"
	sed -e 's|__CLIENT_ID__|$(CLIENT_ID)|' -e 's|__CLIENT_SECRET__|$(CLIENT_SECRET)|' \
		Resources/Info.plist.template > "$(APP)/Contents/Info.plist"
	plutil -lint "$(APP)/Contents/Info.plist"
	codesign --force --sign - "$(APP)"

run: app
	open "$(APP)"

install: app
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(APP)" "/Applications/$(APP_NAME).app"
	@echo "Asennettu: /Applications/$(APP_NAME).app"

clean:
	rm -rf $(BUILD_DIR) .build
