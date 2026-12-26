.PHONY: project build test test-typing open clean unsigned sign install release

# Where `make install` puts the app. Override with PREFIX=/Applications.
PREFIX ?= $(HOME)/Applications
# OPEN=0 installs without launching the app (CI does this).
OPEN ?= 1
# Stable local identity. See scripts/ensure-signing-cert.sh.
SIGN_ID ?= PEA Local
SIGN_KEYCHAIN ?= $(HOME)/Library/Keychains/pea-signing.keychain-db
VERSION := $(shell sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
APP := build/Build/Products/Release/PEA.app
# The input method inside it. Signed first: signing PEA seals it.
INPUT_METHOD := $(APP)/Contents/Resources/PEA No Backspace.app

project:
	xcodegen generate

open: project
	open PEA.xcodeproj

build: project
	xcodebuild -project PEA.xcodeproj -scheme PEA -configuration Release \
		-allowProvisioningUpdates -derivedDataPath build build
	@echo "Built: $(APP)"

# No paid team. CloudKit entitlements need a provisioning profile, so they
# are omitted; iCloud sync stays off.
unsigned: project
	xcodebuild -project PEA.xcodeproj -scheme PEA -configuration Release \
		-derivedDataPath build \
		CODE_SIGNING_ALLOWED=NO CODE_SIGN_ENTITLEMENTS= build

sign: unsigned
	bash scripts/ensure-signing-cert.sh
	codesign --force --sign "$(SIGN_ID)" --keychain "$(SIGN_KEYCHAIN)" --timestamp=none "$(INPUT_METHOD)"
	codesign --force --sign "$(SIGN_ID)" --keychain "$(SIGN_KEYCHAIN)" --timestamp=none "$(APP)"

# Quits a running PEA (SIGTERM makes it save and quit normally), replaces
# the app, and opens the new one.
install: sign
	@if pkill -x -U "$$(id -u)" PEA; then \
		echo "Quitting the running PEA…"; \
		for i in $$(seq 50); do pgrep -x -U "$$(id -u)" PEA >/dev/null || break; sleep 0.1; done; \
		if pgrep -x -U "$$(id -u)" PEA >/dev/null; then echo "PEA didn't quit. Quit it from the menu bar, then run make install again."; exit 1; fi; \
	fi
	mkdir -p "$(PREFIX)"
	rm -rf "$(PREFIX)/PEA.app"
	ditto "$(APP)" "$(PREFIX)/PEA.app"
	codesign --force --sign "$(SIGN_ID)" --keychain "$(SIGN_KEYCHAIN)" --timestamp=none "$(PREFIX)/PEA.app"
	@echo "Installed: $(PREFIX)/PEA.app, signed with \"$(SIGN_ID)\"."
	@if [ "$(OPEN)" = 1 ]; then \
		open "$(PREFIX)/PEA.app" && echo "Opened PEA. Its icon is the paperclip in the menu bar."; \
	fi

# Zip a signed app and publish it. NOTES is the release text.
#   make release NOTES="First release."
release: sign
	@test -n "$(NOTES)" || { echo 'Set NOTES="..." to the release text.'; exit 1; }
	rm -rf build/release
	mkdir -p build/release
	ditto "$(APP)" build/release/PEA.app
	codesign --force --sign "$(SIGN_ID)" --keychain "$(SIGN_KEYCHAIN)" --timestamp=none build/release/PEA.app
	ditto -c -k --keepParent build/release/PEA.app "build/PEA-$(VERSION).zip"
	gh release create "v$(VERSION)" "build/PEA-$(VERSION).zip" \
		--title "PEA $(VERSION)" \
		--notes "$(NOTES)"

test:
	cd Core && swift test

# No Backspace's key handling. Nothing shows on screen.
test-typing: project
	xcodebuild -project PEA.xcodeproj -scheme NoBackspaceTests -derivedDataPath build \
		CODE_SIGNING_ALLOWED=NO test

clean:
	rm -rf build Core/.build PEA.xcodeproj
