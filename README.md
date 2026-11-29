# Flyder

A fast, lightweight macOS editor for Markdown and plain text files.

- Opens instantly and hides instead of quitting, so it's always ready.
- Tabs, a folder sidebar, Cmd+P to open files, and Cmd+Shift+F to search a folder.
- Unsaved changes are never lost: they're kept across hides and restarts.

## Requirements

macOS 26 and Xcode 26 (Swift 6).

## Usage

```sh
make install          # Flyder.app in /Applications, plus the `flyder` command
flyder notes/         # open a folder
flyder notes/a.md     # open a file
flyder --quit         # quit for real
```

## Settings

Cmd+, opens `~/.config/flyder/config.json`. Add only what you want to change; saving applies it.

```json
{
  "fontFamily": "Menlo",
  "fontSize": 16,
  "wrap": true,
  "tabWidth": 4,
  "lineNumbers": false,
  "statusBar": true,
  "includeIgnoredFiles": false,
  "launchAtLogin": true,
  "shortcuts": { "Edit: Move Line Up": "ctrl+shift+u", "File: New Tab": "" }
}
```

Without `tabWidth`, files that aren't indented yet use 2 spaces in Markdown and 4 elsewhere. Every command, its shortcut and the key names are in [docs/COMMANDS.md](docs/COMMANDS.md).

## Development

```sh
make run    # rebuild and launch
make test   # unit tests (app and editor package)
make e2e    # end-to-end tests (drives the real app)
make bench  # launch and open speed
make docs   # regenerate docs/COMMANDS.md from the app menus
```

See [docs/FEATURES.md](docs/FEATURES.md) for the feature list and [docs/DECISIONS.md](docs/DECISIONS.md) for design choices.
