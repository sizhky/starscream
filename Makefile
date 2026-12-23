# Starscream.app: the Swift app plus the built card page.
# The page uses the answer view, question form and editor of Sutragana, so a build needs a Sutragana checkout. The app does not.
SUTRAGANA ?= $(HOME)/Code/Personal/sutragana
BUNDLE := build/Starscream.app
INSTALLED := /Applications/Starscream.app
IDENTIFIER := com.yeshwanth.Starscream

.PHONY: links web test bundle install

links:
	@[ -d "$(SUTRAGANA)/frontend/node_modules" ] || { echo "Set SUTRAGANA to a Sutragana checkout with frontend/node_modules"; exit 1; }
	@ln -sfn "$(SUTRAGANA)/frontend/node_modules" web/node_modules
	@ln -sfn "$(SUTRAGANA)/frontend/src" web/sutragana

web: links
	cd web && node_modules/.bin/tsc -p . && node_modules/.bin/vite build --logLevel warn

test: links
	swift test
	node --test web/*.test.ts

bundle: web
	swift build -c release
	mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources"
	cp Resources/Info.plist "$(BUNDLE)/Contents/Info.plist"
	cp .build/release/Starscream "$(BUNDLE)/Contents/MacOS/Starscream"
	install -m 755 Resources/*.sh "$(BUNDLE)/Contents/Resources/"
	rsync -a --delete build/web/ "$(BUNDLE)/Contents/Resources/web/"
	@# The fixed requirement keeps the login item and the permissions of an app that has no developer certificate.
	codesign --force --sign - -r='designated => identifier "$(IDENTIFIER)"' "$(BUNDLE)"

# Quits the running app, installs the bundle, connects the hooks and opens the app.
install: bundle
	@osascript -e 'if application id "$(IDENTIFIER)" is running then tell application id "$(IDENTIFIER)" to quit' >/dev/null 2>&1 || true
	@for i in $$(seq 1 40); do pgrep -xq Starscream || break; sleep 0.25; done
	rsync -a --delete "$(BUNDLE)/" "$(INSTALLED)/"
	"$(INSTALLED)/Contents/Resources/connect-hooks.sh" claude connect
	"$(INSTALLED)/Contents/Resources/connect-hooks.sh" codex connect
	open "$(INSTALLED)"
	@for i in $$(seq 1 40); do curl -sf http://127.0.0.1:19422/health && echo && exit 0; sleep 0.25; done; echo "Starscream did not answer on port 19422"; exit 1
