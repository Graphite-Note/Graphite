#if os(macOS)
import XCTest
import GraphiteTestSupport
@testable import GraphiteUI

/// AppKit takes the Metal renderer setting only as a Boolean: the text "NO" left the
/// renderer on and opening a note kept its 170 MB peak.
final class MacViewDrawingTests: XCTestCase {
    func testTheMetalRendererIsTurnedOffWithABooleanThatSetValuesStillOverride() throws {
        let defaults = try IsolatedDeviceState.make(prefix: "MacViewDrawingTests", for: self).preferences

        MacViewDrawing.drawLargeViewsWithoutTheMetalRenderer(in: defaults)

        let registeredValue = defaults.object(forKey: MacViewDrawing.metalRendererDefaultsKey)
        XCTAssertEqual(registeredValue as? Bool, false)
        XCTAssertFalse(registeredValue is String)
        defaults.set(true, forKey: MacViewDrawing.metalRendererDefaultsKey)
        XCTAssertEqual(defaults.object(forKey: MacViewDrawing.metalRendererDefaultsKey) as? Bool, true)
    }
}
#endif
