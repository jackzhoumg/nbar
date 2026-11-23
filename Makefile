CHECK_SOURCES = Sources/NBar/StatusBarItem.swift Sources/NBar/AccessibilityService.swift \
	Sources/NBar/MenuBarHider.swift Sources/NBar/OverflowShield.swift \
	Sources/NBar/OverflowClickInterceptor.swift Sources/NBar/BrandMark.swift

.PHONY: app install dmg check run clean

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

run:
	open "$(HOME)/Applications/NBar.app"

clean:
	rm -rf .build build
