SHELL := /bin/bash

SPM_OPTIONS = --cache-path "$(CURDIR)/.build/spm-cache" \
	--config-path "$(CURDIR)/.build/spm-config" \
	--security-path "$(CURDIR)/.build/spm-security" \
	--manifest-cache local \
	--disable-sandbox
SPM_ARGS = --package-path "$(CURDIR)" $(SPM_OPTIONS)
# The editor is its own package (Packages/FlyderEditor), so its tests run separately.
EDITOR_SPM_ARGS = --package-path "$(CURDIR)/Packages/FlyderEditor" $(SPM_OPTIONS)

VERSION ?= 0.0.0
CODE_SIGNING_IDENTITY ?=
DOTFILES_DIR ?= $(HOME)/Projects/dotfiles

.PHONY: help ci build run install icons test test-release e2e bench docs release release-patch release-minor release-major clean ios-build ios-test ios-dev ios-install

help:
	@printf '%s\n' \
		'make ci       Build the app (debug) and run the tests, as CI does' \
		'make build    Build .build/app/Flyder.app (release)' \
		'make run      Quit, rebuild (debug), and launch the app' \
		'make install  Install Flyder.app in /Applications and the flyder CLI' \
		'make test     Run the Swift test suites (app and editor)' \
		'make test-release  Run the tests optimized (checks speed budgets)' \
		'make e2e      Drive the app with real keystrokes (needs Device Control permission)' \
		'make bench    Build (release) and measure launch and open speed (F1)' \
		'make docs     Write docs/COMMANDS.md and the README settings table' \
		'make icons    Render the Mac and iPhone icons from their SVGs' \
		'make release  Build dist/Flyder-$$VERSION.dmg' \
		'make release-patch|minor|major  Push the next version tag, which publishes the release' \
		'make ios-build    Build the iPhone app for the Simulator' \
		'make ios-test     Run the iPhone app tests in the Simulator' \
		'make ios-dev      Build (debug), install and launch the iPhone app in the Simulator' \
		'make ios-install  Build (release) and install the iPhone app on IOS_DEVICE_UDID'

build:
	Scripts/build-app.sh release

# Not the e2e suite: it needs Accessibility and screen recording permissions, which
# GitHub's machines can't grant.
ci:
	Scripts/build-app.sh debug
	$(MAKE) test

run:
	Scripts/dev.sh

install:
	Scripts/install.zsh

# Tests run in parallel inside each package; the packages run one after the other, as running
# both at once loads the machine enough to break the speed budgets some tests check.
test:
	@mkdir -p .build/module-cache
	SWIFTPM_MODULECACHE_OVERRIDE="$(CURDIR)/.build/module-cache" swift test $(SPM_ARGS) --parallel
	SWIFTPM_MODULECACHE_OVERRIDE="$(CURDIR)/.build/module-cache" swift test $(EDITOR_SPM_ARGS) --parallel

# One test at a time, so the speed budgets are measured on a quiet machine.
test-release:
	@mkdir -p .build/module-cache
	SWIFTPM_MODULECACHE_OVERRIDE="$(CURDIR)/.build/module-cache" swift test $(SPM_ARGS) -c release -Xswiftc -enable-testing
	SWIFTPM_MODULECACHE_OVERRIDE="$(CURDIR)/.build/module-cache" swift test $(EDITOR_SPM_ARGS) -c release -Xswiftc -enable-testing

e2e:
	Scripts/e2e.sh

# The iPhone app (ios/). SIMULATOR_ID picks a Simulator; by default the newest iPhone.
IOS_DERIVED_DATA = $(CURDIR)/ios/.build/DerivedData
IOS_XCODEBUILD = xcodebuild -project ios/FlyderMobile.xcodeproj -scheme FlyderMobile \
	-derivedDataPath "$(IOS_DERIVED_DATA)" CODE_SIGNING_ALLOWED=NO

ios-build:
	$(IOS_XCODEBUILD) -destination 'generic/platform=iOS Simulator' build

# One Simulator, no clones: clones boot extra devices and slow the run down.
ios-test:
	@simulator_id="$(SIMULATOR_ID)"; \
	if [ -z "$$simulator_id" ]; then simulator_id="$$(zsh ios/scripts/simulator-id.zsh)" || exit $$?; fi; \
	$(IOS_XCODEBUILD) -destination "platform=iOS Simulator,id=$$simulator_id" -parallel-testing-enabled NO test

ios-dev:
	@SIMULATOR_ID="$(SIMULATOR_ID)" DERIVED_DATA_PATH="$(IOS_DERIVED_DATA)" zsh ios/scripts/dev-app.zsh

ios-install:
	@IOS_DEVICE_UDID="$(IOS_DEVICE_UDID)" DERIVED_DATA_PATH="$(IOS_DERIVED_DATA)" zsh ios/scripts/install.zsh

bench:
	Scripts/bench.sh

docs:
	Scripts/build-app.sh debug
	Scripts/docs.sh

icons:
	swift "$(DOTFILES_DIR)/lib/make-icons.swift" Resources/Icon/AppIcon.svg --icns Resources/Icon/AppIcon.icns
	swift "$(DOTFILES_DIR)/lib/make-icons.swift" ios/Artwork/AppIcon.svg \
		--ios ios/Resources/Assets.xcassets/AppIcon.appiconset \
		--png 1024:ios/Resources/Assets.xcassets/Logo.imageset/Logo.png

release:
	FLYDER_VERSION="$(VERSION)" CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/build-app.sh release
	"$(DOTFILES_DIR)/lib/mac-release/dmg.zsh" .build/app/Flyder.app dist

release-patch release-minor release-major:
	"$(DOTFILES_DIR)/lib/mac-release/tag.zsh" $(@:release-%=%)

clean:
	rm -rf .build dist
