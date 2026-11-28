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
}
