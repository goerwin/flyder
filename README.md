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

## Development

```sh
make run    # rebuild and launch
make test   # unit tests
make e2e    # end-to-end tests (drives the real app)
make bench  # launch and open speed
```

See [docs/FEATURES.md](docs/FEATURES.md) for the feature list and [docs/DECISIONS.md](docs/DECISIONS.md) for design choices.
