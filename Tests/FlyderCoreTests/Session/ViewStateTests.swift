import XCTest
import FlyderCore

final class ViewStateTests: XCTestCase {
    func testZoomAndWrapApplyOnTopOfTheConfig() {
        var editor = EditorConfig()
        editor.fontSize = 15
        editor.wrap = false
        let applied = ViewState(fontZoom: 2, wrap: true).applied(to: editor)
        XCTAssertEqual(applied.fontSize, 17)
        XCTAssertTrue(applied.wrap)
        XCTAssertFalse(ViewState().applied(to: editor).wrap, "no toggle: the config decides")
    }

    func testZoomStopsAtTheAllowedSizes() {
        var view = ViewState()
        for _ in 0..<100 { view.zoom(by: -1, base: 15) }
        XCTAssertEqual(view.applied(to: EditorConfig()).fontSize, Config.fontSizes.lowerBound)
        view.zoom(by: 1, base: 15)
        XCTAssertEqual(view.applied(to: EditorConfig()).fontSize, Config.fontSizes.lowerBound + 1, "zooming back in works right away")
    }

    func testWindowZoomStepsOnTopOfTheConfigWithinTheAllowedRange() {
        var view = ViewState()
        for _ in 0..<3 { view.zoomWindow(by: 0.1, base: 1) }
        XCTAssertEqual(view.windowZoom(base: 1), 1.3)
        XCTAssertEqual(view.windowZoom(base: 1.5), 1.8, "on top of the config, which can change")
        for _ in 0..<100 { view.zoomWindow(by: -0.1, base: 1) }
        XCTAssertEqual(view.windowZoom(base: 1), Config.windowZooms.lowerBound)
        view.zoomWindow(by: 0.1, base: 1)
        XCTAssertEqual(view.windowZoom(base: 1), 0.6, "zooming back in works right away")
        for _ in 0..<4 { view.zoomWindow(by: 0.1, base: 1) }
        XCTAssertNil(view.windowZoom, "back at the config's zoom: nothing added")
    }

    func testSessionsSavedBeforeWindowZoomStillLoad() throws {
        let view = try JSONDecoder().decode(ViewState.self, from: Data(#"{"fontZoom": 2}"#.utf8))
        XCTAssertEqual(view.windowZoom(base: 1.2), 1.2)
    }
}
