import Foundation
import XCTest
@testable import SightHookCore

final class SightHookURLCommandTests: XCTestCase {
    private func parse(_ string: String) -> SightHookURLCommand? {
        guard let url = URL(string: string) else {
            return nil
        }
        return SightHookURLCommand.parse(url)
    }

    func testNewWatcherRoute() {
        XCTAssertEqual(parse("sighthook://new"), .newWatcher)
        XCTAssertEqual(parse("SightHook://new"), .newWatcher)
        XCTAssertEqual(parse("sighthook://new/"), .newWatcher)
    }

    func testInspectorRouteWithOptionalWatcherQuery() {
        XCTAssertEqual(
            parse("sighthook://inspector"),
            .openInspector(watcherQuery: nil)
        )
        XCTAssertEqual(
            parse("sighthook://inspector?watcher=Build%20Watcher"),
            .openInspector(watcherQuery: "Build Watcher")
        )
        XCTAssertEqual(
            parse("sighthook://inspector?watcher=%20%20"),
            .openInspector(watcherQuery: nil)
        )
    }

    func testPauseAndResumeAllRoutes() {
        XCTAssertEqual(parse("sighthook://pause-all"), .pauseAll)
        XCTAssertEqual(parse("sighthook://resume-all"), .resumeAll)
    }

    func testPauseAndResumeWatcherRoutes() {
        XCTAssertEqual(
            parse("sighthook://pause/Build%20Watcher"),
            .pauseWatcher(query: "Build Watcher")
        )
        XCTAssertEqual(
            parse("sighthook://resume/A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2"),
            .resumeWatcher(query: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")
        )
        XCTAssertEqual(
            parse("sighthook://pause/CI%2FBuild"),
            .pauseWatcher(query: "CI/Build")
        )
    }

    func testSnoozeWatcherDefaultsAndClampsMinutes() {
        XCTAssertEqual(
            parse("sighthook://snooze/Build%20Watcher"),
            .snoozeWatcher(query: "Build Watcher", minutes: 15)
        )
        XCTAssertEqual(
            parse("sighthook://snooze/Build%20Watcher?minutes=30"),
            .snoozeWatcher(query: "Build Watcher", minutes: 30)
        )
        XCTAssertEqual(
            parse("sighthook://snooze/Build%20Watcher?minutes=0"),
            .snoozeWatcher(query: "Build Watcher", minutes: 1)
        )
        XCTAssertEqual(
            parse("sighthook://snooze/Build%20Watcher?minutes=99999"),
            .snoozeWatcher(query: "Build Watcher", minutes: 1440)
        )
        XCTAssertEqual(
            parse("sighthook://snooze/Build%20Watcher?minutes=not-a-number"),
            .snoozeWatcher(query: "Build Watcher", minutes: 15)
        )
    }

    func testCheckAndTestActionsRoutes() {
        XCTAssertEqual(
            parse("sighthook://check/Build%20Watcher"),
            .forceCheck(query: "Build Watcher")
        )
        XCTAssertEqual(
            parse("sighthook://test-actions/Build%20Watcher"),
            .testActions(query: "Build Watcher")
        )
    }

    func testInvalidURLsReturnNil() {
        XCTAssertNil(parse("https://new"))
        XCTAssertNil(parse("sighthook://unknown"))
        XCTAssertNil(parse("sighthook://pause"))
        XCTAssertNil(parse("sighthook://pause/"))
        XCTAssertNil(parse("sighthook://snooze"))
        XCTAssertNil(parse("sighthook://test-actions/%20"))
        XCTAssertNil(SightHookURLCommand.parse(URL(fileURLWithPath: "/tmp/file")))
    }
}
