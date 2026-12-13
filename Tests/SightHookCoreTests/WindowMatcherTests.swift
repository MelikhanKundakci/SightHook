import XCTest
@testable import SightHookCore

final class WindowMatcherTests: XCTestCase {
    private let matcher = WindowMatcher()

    func testExactWindowIDWinsOverTitleMatch() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let windows = [
            makeTestWindow(id: 100, title: "Build — zsh"),
            makeTestWindow(id: 200, title: "Build — zsh")
        ]

        XCTAssertEqual(matcher.match(target: target, in: windows)?.id, 100)
    }

    func testBundleAndTitleFallbackAfterWindowRecreation() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let windows = [
            makeTestWindow(id: 200, title: "Build — zsh"),
            makeTestWindow(id: 300, title: "Build — zsh", bundleIdentifier: "com.example.Other", applicationName: "Other")
        ]

        XCTAssertEqual(matcher.match(target: target, in: windows)?.id, 200)
    }

    func testUniqueApplicationWindowAttachesEvenWhenTitleChanges() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let windows = [makeTestWindow(id: 200, title: "Untitled")]

        XCTAssertEqual(matcher.match(target: target, in: windows)?.id, 200)
    }

    func testOffscreenWindowsAreNeverMatched() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let windows = [makeTestWindow(id: 100, title: "Build — zsh", isOnScreen: false)]

        XCTAssertNil(matcher.match(target: target, in: windows))
    }

    func testAmbiguousApplicationWindowsWithoutMatchingTitleDoNotAttach() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let windows = [
            makeTestWindow(id: 201, title: "Notes"),
            makeTestWindow(id: 202, title: "Scratch")
        ]

        XCTAssertNil(matcher.match(target: target, in: windows))
    }

    func testLastKnownFrameBreaksExactTitleTie() {
        let target = WindowTarget(
            windowID: nil,
            bundleIdentifier: "com.example.Terminal",
            applicationName: "Terminal",
            windowTitle: "Build — zsh",
            normalizedCrop: .full,
            lastKnownFrame: ScreenRect(x: 2100, y: 100, width: 800, height: 500)
        )
        let windows = [
            makeTestWindow(id: 201, title: "Build — zsh", frame: ScreenRect(x: 0, y: 100, width: 800, height: 500)),
            makeTestWindow(id: 202, title: "Build — zsh", frame: ScreenRect(x: 2000, y: 100, width: 800, height: 500))
        ]

        XCTAssertEqual(matcher.match(target: target, in: windows)?.id, 202)
    }

    func testDifferentBundleIdentifierDoesNotMatchByApplicationNameAlone() {
        let target = makeWindowTarget(
            windowID: 100,
            title: "Build — zsh",
            bundleIdentifier: "com.example.Terminal"
        )
        let windows = [
            makeTestWindow(
                id: 200,
                title: "Build — zsh",
                bundleIdentifier: "com.example.FakeTerminal",
                applicationName: "Terminal"
            )
        ]

        XCTAssertNil(matcher.match(target: target, in: windows))
    }

    func testClosedWindowDoesNotMatchUnrelatedOffscreenHelperWindow() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let unrelatedHelper = makeTestWindow(
            id: 500,
            title: "Status Item",
            isOnScreen: false,
            isMinimized: true
        )

        XCTAssertFalse(matcher.identityMatches(target: target, window: unrelatedHelper))
        XCTAssertNil(matcher.match(target: target, in: [unrelatedHelper]))
    }

    func testOffscreenWindowWithMatchingTitleStillIdentifiesTarget() {
        let target = makeWindowTarget(windowID: 100, title: "Build — zsh")
        let offscreenTarget = makeTestWindow(
            id: 500,
            title: "Build — zsh",
            isOnScreen: false,
            isMinimized: true
        )

        XCTAssertTrue(matcher.identityMatches(target: target, window: offscreenTarget))
    }

    func testEmptyTargetIdentityNeverMatches() {
        let target = WindowTarget(
            windowID: nil,
            bundleIdentifier: nil,
            applicationName: "",
            windowTitle: "",
            normalizedCrop: .full
        )
        let window = makeTestWindow(
            id: 1,
            title: "Anything",
            bundleIdentifier: nil,
            applicationName: ""
        )

        XCTAssertFalse(matcher.identityMatches(target: target, window: window))
        XCTAssertNil(matcher.match(target: target, in: [window]))
    }
}
