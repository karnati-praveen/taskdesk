import os
import XCTest

/// Probe (perf/typing-lag-probe, not for master): how slow typing in the reply box gets in a short chat, a long chat,
/// a long chat with its earlier pages loaded, and a long chat that gets new rows while the person types.
/// Each test prints `TYPING <variant> chars=<n> seconds=<s>` and marks its typing window in the unified log
/// (subsystem perfprobe), where the app counts its view body runs (`-perfProbe 1`, PerfProbe in Perf.swift).
/// `TEST_RUNNER_PROBE=0`: no body logging (the profiled pass). `TEST_RUNNER_WAIT=<s>`: a pause before typing, so
/// Instruments can attach to the app.
final class TypingPerfTests: XCTestCase {
    private let longTitle = "Write the v2.5 release notes"
    private let shortTitle = "Check the invoices #1"
    private let log = Logger(subsystem: "perfprobe", category: "test")
    private let line = "This is a short test whether typing stays smooth here. "
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let probe = env["PROBE"] != "0"
        app.launchArguments = ["-demoApp", "1", "-demoLong", "1", "-demoLongCount", "60", "-perfProbe", probe ? "1" : "0"] + extra
        app.launch()
        return app
    }

    private func row(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    private func open(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        if app.launchArguments.contains("-demoOpen") {
            let box = app.textFields["composer-input"]
            XCTAssertTrue(box.waitForExistence(timeout: 40), "reply box")
            sleep(2)
            return box
        }
        let r = row(app, title)
        if !r.waitForExistence(timeout: 30) {
            // The short task is further down the long list.
            for _ in 0 ..< 12 where !r.isHittable { app.windows.firstMatch.swipeUp() }
        }
        XCTAssertTrue(r.waitForExistence(timeout: 10), "row \(title)")
        r.tap()
        let box = app.textFields["composer-input"]
        XCTAssertTrue(box.waitForExistence(timeout: 20), "reply box")
        sleep(2)
        return box
    }

    /// Scrolls up until the chat's earliest rows are loaded (pages of 25), then back to the end.
    private func loadAllPages(_ app: XCUIApplication) {
        let w = app.windows.firstMatch
        for _ in 0 ..< 30 { w.swipeDown(velocity: .fast) }
        sleep(1)
        for _ in 0 ..< 30 { w.swipeUp(velocity: .fast) }
        sleep(1)
    }

    private func type(_ app: XCUIApplication, _ box: XCUIElement, _ variant: String, times: Int = 3) {
        box.tap()
        let cont = app.buttons["Continue"]
        if cont.waitForExistence(timeout: 2) { cont.tap(); Thread.sleep(forTimeInterval: 0.3); box.tap() }
        log.log("READY \(variant, privacy: .public)")
        if let w = env["WAIT"], let s = UInt32(w) { sleep(s) } else { sleep(1) }
        log.log("MARK START \(variant, privacy: .public)")
        var total = 0.0
        for i in 0 ..< times {
            let t0 = Date()
            box.typeText(line)
            let dt = Date().timeIntervalSince(t0)
            total += dt
            print("TYPING \(variant) round=\(i) chars=\(line.count) seconds=\(String(format: "%.2f", dt)) msPerChar=\(String(format: "%.0f", dt * 1000 / Double(line.count)))")
        }
        log.log("MARK END \(variant, privacy: .public)")
        print("TYPING \(variant) total chars=\(line.count * times) seconds=\(String(format: "%.2f", total)) msPerChar=\(String(format: "%.0f", total * 1000 / Double(line.count * times)))")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = variant
        shot.lifetime = .keepAlways
        add(shot)
    }

    func test1Short() {
        let app = launch()
        let box = open(app, shortTitle)
        type(app, box, "short")
    }

    func test2LongFresh() {
        let app = launch()
        let box = open(app, longTitle)
        type(app, box, "long-fresh")
    }

    func test3LongPaged() {
        let app = launch()
        let box = open(app, longTitle)
        loadAllPages(app)
        type(app, box, "long-paged")
    }

    func test5LongBusy() {
        // The agent works the whole time: a tool row every 1.5 s, the list changes, its text streams 10 times a second.
        let app = launch(["-demoBusy", "300", "-demoOpen", "t9"])
        let box = open(app, longTitle)
        type(app, box, "long-busy", times: 4)
    }

    func test6LongBusyPaged() {
        let app = launch(["-demoBusy", "300", "-demoOpen", "t9"])
        let box = open(app, longTitle)
        loadAllPages(app)
        type(app, box, "long-busy-paged", times: 4)
    }

    func test7LongBusyQuotes() {
        // As test5, in a chat where the agent quotes the person's messages (`[Replying to …]` with a `> ` line).
        let app = launch(["-demoBusy", "300", "-demoQuotes", "1", "-demoOpen", "t9"])
        let box = open(app, longTitle)
        type(app, box, "long-busy-quotes", times: 4)
    }

    func test8PagedLazy() {
        let app = launch(["-probeLazy", "1"])
        let box = open(app, longTitle)
        loadAllPages(app)
        type(app, box, "paged-lazy")
    }

    func test9PagedBelow() {
        let app = launch(["-probeBelow", "1"])
        let box = open(app, longTitle)
        loadAllPages(app)
        type(app, box, "paged-below")
    }

    func test4LongIncoming() {
        // New rows at 25, 29 and 33 s after launch: while the person types.
        let app = launch(["-demoIncoming", "25"])
        let box = open(app, longTitle)
        type(app, box, "long-incoming", times: 4)
    }
}
