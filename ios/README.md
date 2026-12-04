# Flyder for iPhone

A quick editor for the Markdown, JSON and text files of one folder. See the
[plan](../docs/IOS_PLAN.md) and the [mockup](../docs/ios/mockups.html).

Requires Xcode 27 and an iOS 26 or later Simulator. Run from the repo root:

| Command | What it does |
|---|---|
| `make ios-build` | Build for the Simulator |
| `make ios-test` | Run the unit and UI tests in the Simulator |
| `make ios-dev` | Build Debug, install and launch in the Simulator |
| `make ios-install` | Build Release and install on the iPhone in `IOS_DEVICE_UDID` |

`make ios-install` uses the shared install flow in dotfiles (`lib/install-ios.zsh`), like
Financer and Daylier, and is part of dotfiles' `make install-apps APP=flyder PLATFORM=ios`.

UI tests start the app with `-FlyderTestFolder` (a folder of test files in the app's
temporary directory), `-FlyderTestRelaunch` or `-FlyderTestReset`, so they never touch real
files or the saved state. See `Sources/App/LaunchOptions.swift`.

After changing `Artwork/AppIcon.svg`, run `bash ios/scripts/generate-icons.sh`.
