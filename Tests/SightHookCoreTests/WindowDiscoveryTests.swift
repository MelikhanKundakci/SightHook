import Foundation
import XCTest
@testable import SightHookCore

final class WindowDiscoveryTests: XCTestCase {
    func testExcludesSightHookByBundleIdentifier() {
        let discovery = WindowDiscovery()
        let window = makeTestWindow(
            id: 1,
            title: "Region Overlay",
            bundleIdentifier: "com.melikhankundakci.sighthook",
            applicationName: "SightHook",
            processIdentifier: 999
        )

        XCTAssertFalse(discovery.isCandidate(window))
    }

    func testExcludesSightHookOwnProcessEvenIfBundleDiffers() {
        let discovery = WindowDiscovery()
        let window = makeTestWindow(
            id: 2,
            title: "Floating Overlay",
            bundleIdentifier: nil,
            applicationName: "Unexpected",
            processIdentifier: ProcessInfo.processInfo.processIdentifier
        )

        XCTAssertFalse(discovery.isCandidate(window))
    }

    func testIncludesNormalApplicationWindow() {
        let discovery = WindowDiscovery()
        let window = makeTestWindow(
            id: 3,
            title: "Build — zsh",
            bundleIdentifier: "com.apple.Terminal",
            applicationName: "Terminal",
            processIdentifier: 999
        )

        XCTAssertTrue(discovery.isCandidate(window))
    }

    func testExcludesTinyUtilityWindows() {
        let discovery = WindowDiscovery()
        let window = makeTestWindow(
            id: 4,
            title: "Tiny",
            bundleIdentifier: "com.example.Tool",
            applicationName: "Tool",
            processIdentifier: 999,
            frame: ScreenRect(x: 0, y: 0, width: 40, height: 30)
        )

        XCTAssertFalse(discovery.isCandidate(window))
    }

    func testExcludesNonZeroWindowLayerSurfaces() {
        let discovery = WindowDiscovery()

        for layer in [1, 2, 25, 1000] {
            let window = makeTestWindow(
                id: 5,
                title: "System Surface",
                bundleIdentifier: "com.apple.WindowServer",
                applicationName: "Window Server",
                processIdentifier: 999,
                windowLayer: layer
            )
            XCTAssertFalse(
                discovery.isCandidate(window),
                "Layer \(layer) should not be a capture candidate"
            )
        }
    }

    func testIncludesNormalLayerZeroWindow() {
        let discovery = WindowDiscovery()
        let window = makeTestWindow(
            id: 6,
            title: "Normal Window",
            bundleIdentifier: "com.example.App",
            applicationName: "App",
            processIdentifier: 999,
            windowLayer: 0
        )

        XCTAssertTrue(discovery.isCandidate(window))
    }
}
