import XCTest
import FlyderCore

final class ConfigTests: XCTestCase {
    private func parse(_ json: String) throws(ConfigError) -> Config { try Config.parse(Data(json.utf8)) }

    private func error(_ json: String) -> String? {
        do { _ = try parse(json); return nil } catch { return error.message }
    }

    func testAnEmptyFileMeansDefaults() throws {
        XCTAssertEqual(try parse(""), Config())
        XCTAssertEqual(try parse("{}\n"), Config())
        XCTAssertEqual(Config().editor.fontSize, 15)
        XCTAssertTrue(Config().editor.wrap)
        XCTAssertFalse(Config().editor.lineNumbers)
        XCTAssertTrue(Config().statusBar)
        XCTAssertFalse(try parse(#"{"statusBar": false}"#).statusBar)
        XCTAssertFalse(Config().launchAtLogin)
    }

    func testOverridesOnlyChangeTheirOwnKeys() throws {
        let config = try parse(#"{"fontSize": 18, "wrap": false, "tabWidth": 2, "fontFamily": "Menlo", "includeIgnoredFiles": true, "lineNumbers": true}"#)
        XCTAssertTrue(config.editor.lineNumbers)
        XCTAssertEqual(config.editor.fontSize, 18)
        XCTAssertFalse(config.editor.wrap)
        XCTAssertEqual(config.editor.tabWidth, 2)
        XCTAssertEqual(config.editor.fontFamily, "Menlo")
        XCTAssertTrue(config.includeIgnoredFiles)
        XCTAssertFalse(config.launchAtLogin)
    }

    func testMistakesGetPlainMessages() {
        XCTAssertEqual(error(#"{"fontSize": 15"#)?.hasPrefix("It isn't valid JSON"), true)
        XCTAssertEqual(error(#"{"fontSize": tru"#)?.contains(". around"), false, "one sentence: \(error(#"{"fontSize": tru"#) ?? "")")
        XCTAssertNil(error(#"{"fontSize": 15,}"#), "a trailing comma is forgiven")
        XCTAssertEqual(error("[1]"), "It must be a JSON object: { ... }.")
        XCTAssertEqual(error(#"{"fontsize": 15}"#), #"Unknown setting "fontsize"."#)
        XCTAssertEqual(error(#"{"fontSize": "big"}"#), #""fontSize" must be a number."#)
        XCTAssertEqual(error(#"{"fontSize": true}"#), #""fontSize" must be a number."#)
        XCTAssertEqual(error(#"{"fontSize": 200}"#), #""fontSize" must be between 6 and 72."#)
        XCTAssertEqual(error(#"{"wrap": 1}"#), #""wrap" must be true or false."#)
        XCTAssertEqual(error(#"{"tabWidth": 2.5}"#), #""tabWidth" must be a whole number from 1 to 16."#)
    }

    func testAppearance() throws {
        XCTAssertEqual(Config().appearance, AppearanceConfig())
        XCTAssertEqual(Config().appearance.layout, .cards)
        let config = try parse(##"{"layout": "glow", "tint": 0.4, "accentDetails": true, "windowOpacity": 1, "editorOpacity": 0.5, "accentColor": "#2DD4BF"}"##)
        XCTAssertEqual(config.appearance.layout, .glow)
        XCTAssertEqual(config.appearance.tint, 0.4)
        XCTAssertTrue(config.appearance.accentDetails)
        XCTAssertEqual(config.appearance.windowOpacity, 1)
        XCTAssertEqual(config.appearance.editorOpacity, 0.5)
        let teal = RGBColor(red: 0x2D / 255.0, green: 0xD4 / 255.0, blue: 0xBF / 255.0)
        XCTAssertEqual(config.appearance.accent, ThemeColor(light: teal, dark: teal))
        let modes = try parse(##"{"accentColor": {"light": "#000000", "dark": "ffffff"}}"##).appearance.accent
        XCTAssertEqual(modes, ThemeColor(light: RGBColor(red: 0, green: 0, blue: 0), dark: RGBColor(red: 1, green: 1, blue: 1)))
    }

    func testAppearanceMistakes() {
        XCTAssertEqual(error(#"{"layout": "boxes"}"#), #""layout" must be one of "cards", "flush", "editorCard", "glow"."#)
        XCTAssertEqual(error(#"{"tint": 2}"#), #""tint" must be between 0 and 1."#)
        XCTAssertEqual(error(#"{"windowOpacity": -0.1}"#), #""windowOpacity" must be between 0 and 1."#)
        XCTAssertEqual(error(#"{"editorOpacity": 1.5}"#), #""editorOpacity" must be between 0 and 1."#)
        XCTAssertNotNil(error(##"{"accentColor": "#12345"}"##))
        XCTAssertNotNil(error(##"{"accentColor": {"dark": "#123456"}}"##))
    }

    func testShortcutTextReadsBack() throws {
        for text in ["cmd+shift+p", "alt+up", "ctrl+tab", "f2", "cmd+alt+shift+left", "cmd+]", "cmd+enter", "alt+z"] {
            XCTAssertEqual(try Shortcut(text).text, text)
        }
        XCTAssertEqual(try Shortcut("shift+cmd+P").text, "cmd+shift+p")
        XCTAssertNotNil(error(#"{"shortcuts": {"File: Save": "f21"}}"#))
    }

    func testShortcuts() throws {
        let config = try parse(#"{"shortcuts": {"Edit: Move Line Up": "ctrl+shift+K", "File: New Tab": "", "View: Zoom In": "cmd++"}}"#)
        XCTAssertEqual(config.shortcuts["Edit: Move Line Up"], [Shortcut(key: "k", modifiers: [.control, .shift])])
        XCTAssertEqual(config.shortcuts["File: New Tab"], [], "empty removes the shortcut")
        XCTAssertEqual(config.shortcuts["View: Zoom In"], [Shortcut(key: "+", modifiers: [.command])])
        XCTAssertEqual(try Shortcut("alt+up"), Shortcut(key: "\u{F700}", modifiers: [.option]))
        XCTAssertEqual(error(#"{"shortcuts": {"X: Y": "hyper+k"}}"#), #""hyper+k" isn't a shortcut. Write it like "cmd+shift+p", "alt+k" or "ctrl+up"."#)
        XCTAssertNotNil(error(#"{"shortcuts": {"X: Y": "cmd+"}}"#))
    }

    func testACommandCanHaveSeveralShortcuts() throws {
        let config = try parse(#"{"shortcuts": {"File: Save": ["cmd+s", "ctrl+s"], "File: New Tab": []}}"#)
        XCTAssertEqual(config.shortcuts["File: Save"], [Shortcut(key: "s", modifiers: [.command]), Shortcut(key: "s", modifiers: [.control])])
        XCTAssertEqual(config.shortcuts["File: New Tab"], [], "an empty list removes the shortcut")
        XCTAssertEqual(error(#"{"shortcuts": {"File: Save": ["cmd+s", 1]}}"#), #""shortcuts.File: Save" must be text in quotes."#)
        XCTAssertEqual(error(#"{"shortcuts": {"File: Save": ["cmd+s", "hyper+s"]}}"#), #""hyper+s" isn't a shortcut. Write it like "cmd+shift+p", "alt+k" or "ctrl+up"."#)
    }

    func testTwoCommandsInTheConfigCantShareAShortcut() throws {
        XCTAssertEqual(
            error(#"{"shortcuts": {"Tab: Next Tab": ["ctrl+tab", "cmd+l"], "Edit: Select Line": "cmd+l"}}"#),
            #""cmd+l" is set for both "Edit: Select Line" and "Tab: Next Tab". Give each command its own keys."#
        )
        XCTAssertNoThrow(try parse(#"{"shortcuts": {"Tab: Next Tab": ["cmd+l", "cmd+l"], "Edit: Select Line": ""}}"#), "one command can repeat a key")
    }

    func testTheCaretCanHaveItsOwnColorAndWidth() throws {
        XCTAssertNil(Config().editor.caretColor)
        XCTAssertEqual(Config().editor.caretWidth, 2)
        let config = try parse(##"{"caretColor": "#ffff00", "caretWidth": 3}"##)
        XCTAssertEqual(config.editor.caretColor?.dark, RGBColor(hex: "#ffff00"))
        XCTAssertEqual(config.editor.caretWidth, 3)
        XCTAssertEqual(error(##"{"caretWidth": 9}"##), #""caretWidth" must be between 1 and 8."#)
        XCTAssertEqual(error(##"{"caretWidth": 0.5}"##), #""caretWidth" must be between 1 and 8."#)
    }

    func testWindowZoom() throws {
        XCTAssertEqual(Config().windowZoom, 1)
        XCTAssertEqual(try parse(##"{"windowZoom": 1.25}"##).windowZoom, 1.25)
        XCTAssertEqual(error(##"{"windowZoom": 4}"##), #""windowZoom" must be between 0.5 and 3 (1 is 100%)."#)
        XCTAssertEqual(error(##"{"windowZoom": 0.4}"##), #""windowZoom" must be between 0.5 and 3 (1 is 100%)."#)
    }
}
