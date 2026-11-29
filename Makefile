SHELL := /bin/bash

SPM_OPTIONS = --cache-path "$(CURDIR)/.build/spm-cache" \
	--config-path "$(CURDIR)/.build/spm-config" \
	--security-path "$(CURDIR)/.build/spm-security" \
	--manifest-cache local \
	--disable-sandbox
SPM_ARGS = --package-path "$(CURDIR)" $(SPM_OPTIONS)
# The editor is its own package (Packages/FlyderEditor), so its tests run separately.
EDITOR_SPM_ARGS = --package-path "$(CURDIR)/Packages/FlyderEditor" $(SPM_OPTIONS)

.PHONY: help build run install test test-release e2e bench docs clean

help:
	@printf '%s\n' \
		'make build    Build build/Flyder.app (release)' \
		'make run      Quit, rebuild (debug), and launch the app' \
		'make install  Install Flyder.app in /Applications and the flyder CLI' \
		'make test     Run the Swift test suites (app and editor)' \
		'make test-release  Run the tests optimized (checks speed budgets)' \
		'make e2e      Drive the app with real keystrokes (needs Device Control permission)' \
		'make bench    Build (release) and measure launch and open speed (F1)' \
		'make docs     Write docs/COMMANDS.md from the app menus'

build:
	Scripts/build-app.sh release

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

bench:
	Scripts/bench.sh

docs:
	Scripts/build-app.sh debug
	build/Flyder.app/Contents/MacOS/Flyder --print-commands > docs/COMMANDS.md

clean:
	rm -rf .build build dist
