CHECK_SOURCES = Sources/NBar/StatusBarItem.swift Sources/NBar/AccessibilityService.swift \
	Sources/NBar/MenuBarHider.swift Sources/NBar/OverflowShield.swift \
	Sources/NBar/OverflowClickInterceptor.swift Sources/NBar/BrandMark.swift \
	Sources/NBar/MenuBarSnapshot.swift Sources/NBar/MenuBarDisplay.swift Sources/NBar/Preferences.swift

.PHONY: app install dmg check e2e screenshots run clean

## Build build/NBar.app for this Mac.
app:
	scripts/build-app.sh

## Build, install to ~/Applications and launch.
install: app
	scripts/install.sh

## Build a universal app and package build/NBar-<version>.dmg and .zip.
dmg:
	UNIVERSAL=1 scripts/build-app.sh
	scripts/package-dmg.sh

## Run the logic checks.
check:
	@mkdir -p .build
	@xcrun swiftc $(CHECK_SOURCES) Tests/Checks/main.swift \
		-framework AppKit -framework ApplicationServices -o .build/nbar-checks
	@.build/nbar-checks

## Run the end-to-end checks against the installed NBar. Leave the Mac alone
## while they run. ARGS="soak 30" runs only a 30-minute soak test.
e2e:
	@mkdir -p .build/e2e
	@xcrun swiftc Tests/E2E/Helper/main.swift -o .build/e2e/helper
	@xcrun swiftc Sources/NBar/StatusBarItem.swift Sources/NBar/AccessibilityService.swift \
		Sources/NBar/MenuBarSnapshot.swift Sources/NBar/MenuBarDisplay.swift Tests/E2E/main.swift \
		-framework AppKit -framework ApplicationServices -o .build/e2e/nbar-e2e
	@NBAR_E2E_HELPER=.build/e2e/helper .build/e2e/nbar-e2e $(ARGS)

## Render the README screenshots into docs/.
screenshots:
	@mkdir -p .build/screenshots
	@find Sources/NBar -name '*.swift' ! -name main.swift > .build/screenshots/sources.txt
	@xcrun swiftc @.build/screenshots/sources.txt scripts/screenshots/main.swift \
		-framework AppKit -framework SwiftUI -framework ApplicationServices -framework ServiceManagement \
		-o .build/screenshots/render
	@.build/screenshots/render panel && .build/screenshots/render onboarding && .build/screenshots/render settings
	@cp /tmp/nbar-ui-panel-light.png docs/panel-light.png
	@cp /tmp/nbar-ui-panel-dark.png docs/panel-dark.png
	@cp /tmp/nbar-ui-onb-2-light.png docs/onboarding.png
	@cp /tmp/nbar-ui-set-1-light.png docs/settings.png

run:
	open "$(HOME)/Applications/NBar.app"

clean:
	rm -rf .build build
