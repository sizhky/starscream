APP_NAME := Codex Halo
APP_BUNDLE := build/$(APP_NAME).app
INSTALL_BUNDLE := $(HOME)/Applications/$(APP_NAME).app
VERSION := 1.2.0
RELEASE_ARCHIVE := release/Codex-Halo-$(VERSION).zip

.PHONY: build test package release install clean

build:
	swift build -c release

test:
	swift test

package: build
	rm -rf "$(APP_BUNDLE)"
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	cp Resources/Info.plist "$(APP_BUNDLE)/Contents/Info.plist"
	cp .build/release/CodexHalo "$(APP_BUNDLE)/Contents/MacOS/"
	cp .build/release/CodexHaloTrigger "$(APP_BUNDLE)/Contents/MacOS/"
	mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	install -m 755 Resources/claude-halo-hook.sh "$(APP_BUNDLE)/Contents/Resources/"
	codesign --force --deep --sign - -r='designated => identifier "com.yeshwanth.CodexHalo"' "$(APP_BUNDLE)"

release: test package
	mkdir -p release
	rm -f "$(RELEASE_ARCHIVE)" "$(RELEASE_ARCHIVE).sha256"
	ditto -c -k --sequesterRsrc --keepParent "$(APP_BUNDLE)" "$(RELEASE_ARCHIVE)"
	shasum -a 256 "$(RELEASE_ARCHIVE)" > "$(RELEASE_ARCHIVE).sha256"

install: test package
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(INSTALL_BUNDLE)"
	ditto "$(APP_BUNDLE)" "$(INSTALL_BUNDLE)"
	"$(INSTALL_BUNDLE)/Contents/MacOS/CodexHaloTrigger" --install-config
	"$(INSTALL_BUNDLE)/Contents/MacOS/CodexHaloTrigger" --install-claude-config
	-pkill -x CodexHalo
	sleep 1
	open "$(INSTALL_BUNDLE)"

clean:
	swift package clean
	rm -rf build
