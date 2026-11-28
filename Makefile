SHELL := /bin/bash

SPM_ARGS = --package-path "$(CURDIR)" \
	--cache-path "$(CURDIR)/.build/spm-cache" \
	--config-path "$(CURDIR)/.build/spm-config" \
	--security-path "$(CURDIR)/.build/spm-security" \
	--manifest-cache local \
	--disable-sandbox

.PHONY: help build run install test bench clean

help:
	@printf '%s\n' \
		'make build    Build build/Flyder.app (release)' \
		'make run      Quit, rebuild (debug), and launch the app' \
		'make install  Install Flyder.app in /Applications and the flyder CLI' \
		'make test     Run the Swift test suite' \
		'make bench    Build (release) and measure launch and open speed (F1)'

build:
	Scripts/build-app.sh release

run:
	Scripts/dev.sh

install:
	Scripts/install.zsh

test:
	@mkdir -p .build/module-cache
	SWIFTPM_MODULECACHE_OVERRIDE="$(CURDIR)/.build/module-cache" swift test $(SPM_ARGS)

bench:
	Scripts/bench.sh

clean:
	rm -rf .build build dist
