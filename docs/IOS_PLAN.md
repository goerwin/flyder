# Flyder for iPhone - implementation plan

Handoff for the agent building the iPhone app. Read [AGENTS.md](../AGENTS.md) first: its rules (architecture, testing, commits, plain language) apply here too.

**Goal:** a quick editor for Markdown, JSON and text files in one folder (usually in iCloud Drive), with fast navigation. Open the app, it's on the file you left, type, leave. Nothing is ever lost.

**Mockup:** [docs/ios/mockups.html](ios/mockups.html). Open it in a browser (or serve the folder and open it on an iPhone). The chosen design is **C · Drawer**. A, B and D are rejected alternatives, kept for reference.

## Decisions already made (don't reopen without asking)

| Topic | Decision |
|---|---|
| App | A new iOS app with a new bundle id (`com.goerwin.flyder`, which the Mac app would share if both ship as one App Store product; the name on the home screen is "Flyder"). Not Mac Catalyst. Not an update of the older notes app. Ideas from it may be borrowed. |
| Devices | iPhone only, iOS 26+, portrait first. |
| Editing | Full editing, not a viewer. |
| Navigation | Editor first. A drawer from the left holds the folder tree, Recent files and a filter. Dragging right from anywhere in the left half opens it, following the finger. No search button at the top right. |
| Thumb reach | Every control sits near the bottom: the drawer button bottom-left, voice notes in the middle, file actions (•••) bottom-right, and the drawer's filter / new note / change folder / settings in its bottom row. Short lists are anchored to the bottom. Gestures over top buttons. |
| State | The app reopens on the last file, at the same caret and scroll, after being closed or killed. |
| Saving | Auto-save to the real file about 1 s after typing stops, and right away when the app goes to the background. No Save/Cancel buttons. A small "Editing" / "Saved" mark under the title. |
| History | Local version history for 7 days, in the app's own storage (never in the synced folder), with the same rules as the Mac app (see "History" below). "Revert to opened version" and "Recently Deleted" (7 days). |

## What the Mac app already gives you

Checked by building the shared code for iOS (Xcode 26, iOS 27.2 SDK):

- **`FlyderCore` builds for iOS except one file:** `Search/ProcessRunner.swift` uses `Process`, which iOS doesn't have. It's only used by the `rg`/`fd`/`fzf` adapters (`RipgrepFileLister`, `FdFileLister`, `FzfMatcher`, `RipgrepContentSearcher`).
- **Reusable as is:**
  - `FileFinder` (fuzzy matching, builds with the FuzzyMatch package on iOS)
  - `FileTree`/`FileNode`, `RecentItems`, `TextFile` (encoding, line endings)
  - `DisplayPath`, `FileNaming`
  - `FileSystem`/`LocalFileSystem`, `DiskCheck`
  - all of `History/`: `VersionHistory`, `FileHistory`, `FileHistoryStore`, `LineChanges`
- **The editor's pure logic builds for iOS unchanged:** `Markdown/Markdown.swift`, `CodeSyntax.swift`, `Highlighting.swift`, and everything in `Editing/` (line edits, list continuation in `Newline`, word moves). Most of it is `internal`, so it must become `public` in a shared target to be used from the app.
- **AppKit-only, needs an iOS counterpart:**
  - `SyntaxStyler` (uses `NSFont`/`NSFontManager`, otherwise plain `NSTextStorage` work)
  - `EditorTheme` (`NSColor` dynamic colors)
  - `TextView/*` (the AppKit text view)

## Repo layout

```
Package.swift                 # add .iOS(.v26) to platforms
Sources/FlyderCore/           # shared logic (Mac + iOS)
Packages/FlyderEditor/
  Sources/FlyderText/         # NEW: pure, cross-platform: Markdown, CodeSyntax, Highlighting,
                              #   Editing/*, SyntaxStyler, EditorTheme (moved here, made cross-platform)
  Sources/FlyderEditor/       # AppKit editor (Mac), depends on FlyderText
ios/
  FlyderMobile.xcodeproj      # Xcode project with folder-synchronized groups (no file lists to edit)
  Sources/                    # the app, by feature:
    App/                      #   entry point, scene, dependency wiring, launch/restore
    Folder/                   #   picking a folder, bookmark, listing, file access (coordination, iCloud)
    Editor/                   #   UITextView (TextKit 2) editor, keyboard bar, auto-save
    Drawer/                   #   drawer container + edge pan, tree, Recent, filter, bottom row
    History/                  #   History sheet, Revert, Recently Deleted
    VoiceNotes/               #   recording, speech to text, Recordings
    Settings/                 #   default note, microphone, languages
    UI/                       #   shared presentational views (glass buttons, action sheet, toast)
  Shared/                     # what the app and its widget extension both use
  Widgets/                    # widget extension: Control Center control, Live Activity
  Tests/                      # unit tests (mirror the feature folders; fakes in Support/)
  UITests/                    # XCUITest, finds elements by accessibility label
  scripts/                    # install, dev-app and Simulator scripts, like Daylier's
```

UI framework: UIKit for the container (drawer with `UIScreenEdgePanGestureRecognizer` following the finger) and the editor (`UITextView`, TextKit 2). SwiftUI is fine for list screens (drawer contents, History, Recently Deleted) hosted in `UIHostingController`. Don't fight `UITextView`'s scrolling with SwiftUI gestures.

`make ios-build`, `make ios-test`, `make ios-dev` (Simulator) and `make ios-install` (iPhone, through dotfiles' `lib/install-ios.zsh`, like Financer and Daylier). See [ios/README.md](../ios/README.md).

## Phases

Each phase ends with the Mac suite still green (`make test`, and `make e2e` when Mac code changed) and its own iOS tests passing. Commit per phase (Conventional Commits, no co-author lines).

### Phase 0 - Shared code ready for iOS (Mac behavior unchanged)
1. `Package.swift`: platforms `[.macOS(.v26), .iOS(.v26)]`.
2. Wrap `ProcessRunner` and the `rg`/`fd`/`fzf` adapters in `#if os(macOS)` (with their tests).
3. Add `FileManagerFileLister` to `FlyderCore/Search/`: a `FileLister` made with `FileManager` enumeration (skips hidden files and `.git`; no gitignore support for now). Unit test it on macOS with a temp folder.
4. In `Packages/FlyderEditor`, create the `FlyderText` target. Move the pure files there and make `SyntaxStyler` and `EditorTheme` cross-platform:
   - a small `PlatformFont`/`PlatformColor` shim (`#if canImport(AppKit)` / `UIKit`)
   - bold/italic through font descriptors instead of `NSFontManager`
   - make public only what the apps need

   `FlyderEditor` depends on `FlyderText`. The existing editor tests must pass untouched (move any that test moved code).
5. Add `LineDiff` to `FlyderCore/History/`: the line-by-line diff (kept / added / removed lines) that `LineChanges` counts. Build it on `CollectionDifference`, never an O(n·m) table. The iOS History preview needs it.
6. Add `FileVersion.Reason.deleted` ("the file's text when it was deleted in Flyder").
7. Gate: the shared targets build for iOS (`xcodebuild -scheme FlyderCore -destination 'generic/platform=iOS'`, same for `FlyderText`).

### Phase 1 - App skeleton and folder access
1. Create the Xcode project in `ios/` (bundle id above, iOS 26, iPhone only, automatic signing with the user's Apple Development team).
2. First launch (see mockup "Reset" → onboarding): "Open Folder" opens `UIDocumentPickerViewController(forOpeningContentTypes: [.folder])`.
3. Keep access across launches:
   - Save a bookmark of the folder (`url.bookmarkData()`), and resolve it on launch with `startAccessingSecurityScopedResource()`.
   - Handle stale bookmarks by refreshing them.
   - If the folder is gone, show onboarding with a short message.
4. File access goes through one port (`FolderAccess` or similar) with a real adapter and an in-memory fake for tests:
   - Reads and writes use `NSFileCoordinator`.
   - Files kept only in iCloud: start the download and show "Loading..." until it's there. Never block the main thread (the Mac app had a real freeze bug here, see F22).
5. List the folder with `FileManagerFileLister` + `FileTree`.

### Phase 2 - Editor and auto-save
1. Editor: `UITextView` (TextKit 2) styled by `SyntaxStyler` (Markdown and JSON colors like the Mac app, monospaced system font, a comfortable size, about 15-16 pt).
2. Turn off autocorrect, smart quotes, smart dashes and spellcheck (like the Mac app, F24). Undo/redo work.
3. Keyboard accessory bar: undo, redo and hide keyboard only. Return continues lists and checkboxes, and an empty item ends the list (`Newline`).
4. Auto-save:
   - write ~1 s after typing stops, and on `sceneDidEnterBackground` inside a background task, so a kill right after can't lose text
   - keep the file's line endings and BOM (`TextFile`)
   - the title shows "Editing" / "Saved"
5. Pass-through states: a binary file shows a plain message, not the editor.

### Phase 3 - Navigation (the drawer) and restoring state
1. Drawer, following the mockup:
   - It opens 84% wide from the left, over a dimmed editor. A drag to the right that starts in the left half follows the finger, unless what is under it can still scroll left, or it grabs the caret (`DrawerSwipe`). Letting go past halfway or flicking opens it. A pause before letting go uses the position, not an old flick speed.
   - Dragging it back, or tapping outside, closes it. The bottom-left button opens it too.
   - The editor's own bottom buttons hide while it's open.
2. Drawer contents:
   - The folder name at the top. Below it, the tree (folders expand in place, the current file highlighted by background color only), then Recent (3 files, not the current one) closest to the thumb.
   - The bottom row: Filter (fuzzy across the folder with `FileFinder`, matched letters highlighted), New note (in the current file's folder, then the editor gets focus), Change folder, Settings.
3. Restore state:
   - Saved as JSON in Application Support whenever it changes (debounced) and on background: folder bookmark, current file, caret, scroll, expanded folders, Recent (`RecentItems`).
   - On launch, the last file's text shows as early as possible.
4. ••• (bottom-right) action sheet: History, Revert to opened version, Rename, Share, Delete.

### Phase 4 - History
Same rules as the Mac app (`docs/FEATURES.md` F36), through `VersionHistory` with a `FileHistoryStore` in the app's Application Support. Keep its work off the main thread (like the Mac `HistoryWriter`).
- **What gets kept:**
  - the file as it was before the app first writes over it (`.original`)
  - every auto-save (`.saved`): saves within 5 minutes collapse into one version, and the last save is always kept
  - the current text before Revert or a restore (`.beforeRestore`), and before Delete (`.deleted`)
- **History sheet:** versions grouped by day ("Today", "Yesterday", ...) with +/− line counts. Versions equal to the current text are hidden. Tapping one shows the diff (`LineDiff`): green comes back, red goes away. A bottom "Restore this version" button restores it.
- **Revert to opened version:** brings back the text as it was when the file was opened in this session. It's disabled when there's no change.
- **Delete:** asks first, keeps a `.deleted` version, deletes the file, then opens the most recent other file.
- **Recently Deleted:** a row at the bottom of the drawer, only when there's something to show. It lists the files with history that no longer exist, with a preview and a Restore button. A taken name gets " (restored)".
- History follows renames done in the app (`VersionHistory.moved`).

### Phase 5 - Changes from other devices
- Watch the open file (`NSFilePresenter`, plus a check when the app comes to the foreground).
- If there are no local edits since the last save, reload quietly and keep the caret near its place.
- With local edits, show a simple "Keep mine / Use theirs" choice. Before "Use theirs" replaces local text, keep a `.discarded` version.
- Follow the open file when it's renamed or moved (bookmark or presenter), like F23 on the Mac.

### Phase 6 - Speed and polish
- Measure the time from cold launch to the last file's text on screen on a real iPhone. Target: within 400 ms. Switching files from the drawer should feel instant (text on screen in under 100 ms for normal notes).
- Text is at least 4.5:1 on its background, in light and dark mode: use the accent color and `UI/AppColors.swift` instead of `.secondary`, `.red`, `.green` or `.orange`, and `solidSheet()` for sheets.
- QA in light and dark mode, Increase Contrast and Reduce Transparency.
- Per the user's rule, look-and-feel changes are shown as HTML options before being built.

## Testing

- Logic: plain unit tests in `FlyderCore`/`FlyderText` (run on macOS with `make test`) or `FlyderMobileTests`, with in-memory fakes for the folder port, the clock and the history store. No mocks of the code under test.
- UI: `FlyderMobileUITests` with XCUITest, finding elements by accessibility labels. Batch many checks per launch.
  - **Must cover:** onboarding → pick folder → edit → kill → relaunch on the same file and caret; drawer drag; filter; new note; auto-save on background; History restore; Delete → Recently Deleted → Restore.
  - Use a test folder inside the simulator app's container, injected by a launch argument, so tests never touch real iCloud files.
- Use mutation testing on the history and state-restore rules: break a rule on purpose, and a test must fail.

## Risks and things to verify early

1. **iCloud Drive access on iOS:** check early how dataless (not downloaded) files report themselves through a security-scoped folder, and that coordinated writes from the app and the Mac don't fight. Build a spike in Phase 1.
2. **History keys are absolute paths.** Check that a bookmarked iCloud Drive folder resolves to the same path across launches and reinstalls. If not, key history by path relative to the folder.
3. **Drawer drag vs. the editor:** it must leave scrolling, text selection and dragging the caret alone. It must not break the system's own bottom-edge gestures.
4. **Background kills:** auto-save on background must finish inside the background task. Test it with the simulator's "kill app" right after typing.

## Not in the first version (ask before adding)

- iPad layout, multiple folders at once, tabs.
- Search inside file contents (the Mac's Cmd+Shift+F).
- Share sheet / "Open in Flyder" from other apps.
- Syncing history between devices.

## Voice notes

Talk, and the text goes to one **default note**. Code in `ios/Sources/VoiceNotes`, with the widget extension in `ios/Widgets`.

- **Start and stop:** the mic button at the bottom center (a sheet shows the time and the sound; not the words, because a live preview gets mixed languages wrong), or without opening Flyder: a Control Center control, the Action button, Siri and Shortcuts. A Live Activity shows the time and buttons to save or discard. It closes once the text is in the note, and stays only when something is missing or went wrong. Discarding there can't ask to be sure, so recordings over 10 s keep their audio in Recordings. iOS only allows recording in the background while it shows.
- **Locked iPhone:** the control starts a recording without Face ID. Saving or discarding from the Live Activity asks for it: iOS does that whatever the intent's `authenticationPolicy`, and it also did for a notification with the same buttons.
- **The entry:** `# 2026/12/24 - 15:55`, a blank line, and the text, at the top of the note. The open file stays open. Undo takes the text out again.
- **Speech to text:** on device, offline once downloaded. Settings has a choice of engine, and each recording says which one wrote it.
  - **Apple** (`SpeechAnalyzer`, the default): English and Spanish listen at the same time, and the surer one wins. It steps in when the chosen one isn't downloaded or fails. It can't mix them: of a note that switched languages every sentence, it kept only the English ones.
  - **Parakeet Ultra** (through [FluidAudio](https://github.com/FluidInference/FluidAudio), 630 MB from Hugging Face): fewer mistakes, and mixes its 25 languages in one note. On 60 FLEURS recordings per language it got 3.8% of Spanish words wrong (Apple 5.1%) and 4.8% of English ones (Apple 9.0%). It runs on the processor only: iOS keeps background apps off the GPU, and since iOS 27 off the Neural Engine without an entitlement. An hour of audio took 28 s on an M1 Pro.
  - **Cohere Transcribe 2 Nano** (also through FluidAudio, 455 MB, Apache 2.0): the best at mixing languages, 14 of them. It hears one language per piece of audio and drops the rest, and FluidAudio's 35 s pieces lost 60% of the words of short notes that switched language every sentence. So Flyder has it cut at pauses, into pieces of up to 12 s: it got 8% of the words of those notes wrong (Parakeet 39%), and 5% in 2 min ones (Parakeet 25%). On 20 FLEURS recordings per language it did about as well as Parakeet: 4.7% of Spanish words wrong (Parakeet 5.0%) and 6.9% of English ones (Parakeet 6.3%). Shorter pieces made more mistakes in one language, longer ones dropped more. On the processor like Parakeet, three pieces at a time, 12 min of audio took 15 s on an M1 Pro (Parakeet 9 s).
  - Whisper was left out: large-v3-turbo made about as many mistakes as Parakeet, and was over 20 times slower on the processor.
- **Long recordings:** iOS gives a background app about 30 s to finish. On an iPhone 18 Pro Max, 13 min of audio took Parakeet 29 s. Cohere wasn't timed there; from the M1 Pro numbers, about 8 min should fit. So with Flyder closed, recordings over a limit (5, 10 or 20 min in Settings) only keep the audio: the Live Activity says "Audio saved, tap to finish", and the text is saved once Flyder opens. The same happens when the 30 s run out.
- **Default note:** any text file, picked or made with the system's file sheet, in the open folder or not (kept as a bookmark). It stays when another folder is opened, and renaming it is followed. "Open" only shows for files of the open folder.
- **No default note** (or it's gone): the recording waits, and Flyder asks for one.
- **No words or a failure:** nothing goes in the note, and Recordings says so.
- **Audio:** in the app's own storage for 30 days (longer while its text isn't in a note), as plain AAC, which still opens when the app was killed while recording. The next launch finishes what was left halfway.
- **Recordings** (drawer): tap one for its whole text, play (a ring shows how far it is), share, transcribe again (with Apple's, in a chosen language), delete. Transcribing again replaces the entry, unless it was edited.
- **Settings** (drawer): default note, microphone permission, the speech to text engine, the longest note to finish with Flyder closed, and the state of each download.
- A recording stops and saves by itself after an hour, or when a call comes in.
- **Look:** the app icon, colors and save button in `ios/Shared/VoiceNoteStyle.swift`, the same in the app, on the Lock Screen and in the Dynamic Island.
- UI tests have no microphone: `FLYDER_TEST_SPEECH` is what they "hear" (`ScriptedVoice.swift`).
