import XCTest

/// Drives the real app. Every launch gets its own temp folder for the shared files, so the tests never touch
/// ~/.claude/state or the app's saved demo choice.
final class PanelUITests: XCTestCase {
    private var app: XCUIApplication!
    private var dir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        dir = FileManager.default.temporaryDirectory.appending(path: "machine-load-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchEnvironment["MACHINE_LOAD_TEST_DIR"] = dir.path
    }

    override func tearDownWithError() throws {
        if app.state != .notRunning { app.terminate() }
        try? FileManager.default.removeItem(at: dir)
    }

    /// The collapsed choices are passed every time, so Michael's own saved choices never leak into a test.
    private func launch(demo: Bool = true, window: Bool = true, metersCollapsed: Bool = false, diagnosisCollapsed: Bool = false, idleCollapsed: Bool = false) {
        app.launchArguments = ["-isDemo", demo ? "YES" : "NO", "-openPanelWindow", window ? "YES" : "NO",
                               "-isMetersCollapsed", metersCollapsed ? "YES" : "NO",
                               "-isDiagnosisCollapsed", diagnosisCollapsed ? "YES" : "NO",
                               "-isIdleCollapsed", idleCollapsed ? "YES" : "NO"]
        app.launch()
    }

    private func text(_ id: String) -> String {
        let element = app.staticTexts[id]
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(id) is missing")
        return (element.value as? String) ?? element.label
    }

    private var table: XCUIElement { app.outlines["table"] }

    private func openDetails() {
        app.buttons["detailsToggle"].click()
        XCTAssertTrue(table.waitForExistence(timeout: 5))
    }

    /// Rows are found by how their label ends, because toggle rows start with ▸ or ▾.
    private func row(_ name: String) -> XCUIElement {
        table.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@ OR value ENDSWITH %@", name, name)).firstMatch
    }

    private static let billing = "Billing API: invoice export", mobile = "Mobile release 2.4", docs = "Docs site refresh"

    private func sessionOrder() -> [String] {
        [Self.billing, Self.mobile, Self.docs].sorted { row($0).frame.minY < row($1).frame.minY }
    }

    /// The table redraws after the click returns, so an order read at once can still be the old one.
    private func sessionOrder(settlingOn expected: [String]) -> [String] {
        let deadline = Date().addingTimeInterval(5)
        var order = sessionOrder()
        while order != expected && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            order = sessionOrder()
        }
        return order
    }

    private func writeSnapshot(_ edit: (inout [String: Any]) -> Void) throws {
        let demo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../MachineLoad/demo.json")
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: demo)) as? [String: Any])
        var snapshot = try XCTUnwrap(file["snapshot"] as? [String: Any])
        snapshot["at"] = Date().timeIntervalSince1970 * 1000
        edit(&snapshot)
        file["snapshot"] = snapshot
        try JSONSerialization.data(withJSONObject: file).write(to: dir.appending(path: "machine-load-v2.json"))
    }

    func testHeaderShowsLoadVerdictSlowdownAndAverages() {
        launch()
        XCTAssertEqual(text("load"), "27.4")
        XCTAssertEqual(text("verdict"), "Overloaded")
        XCTAssertEqual(text("slowdown"), "174% slower")
        XCTAssertEqual(text("slowdownExample"), "(a 5-min job takes 14 min)")
        XCTAssertEqual(text("loadAverages"), "5 min 21.8 · 15 min 14.2")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Load is how many tasks'")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["chart"].exists)
    }

    func testMeterBoxShowsProcessorMemoryAndGraphics() {
        launch()
        XCTAssertEqual(text("meter.Processor"), "78%")
        XCTAssertEqual(text("meterNote.Processor"), "47% programs, 31% macOS itself")
        XCTAssertEqual(text("meter.Memory"), "69%")
        XCTAssertEqual(text("meterNote.Memory"), "31% free")
        XCTAssertEqual(text("meter.Graphics"), "12%")
        XCTAssertEqual(text("meterNote.Graphics"), "graphics chip busy")
        XCTAssertEqual(text("meterFooter"), "10 cores, 64 programs running right now")
    }

    /// A tile's header is its toggle; its state is read from the accessibility value.
    private func header(_ id: String) -> XCUIElement {
        let element = app.buttons[id]
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(id) is missing")
        return element
    }

    private func isCollapsed(_ id: String) -> Bool { (header(id).value as? String) == "collapsed" }

    func testThisMacTileClosesFromItsHeaderToOneLineAndBack() {
        launch()
        let toggle = header("metersToggle")
        XCTAssertEqual(toggle.label, "This Mac")
        XCTAssertFalse(app.buttons["metersCollapse"].exists)
        toggle.click()
        XCTAssertEqual(toggle.label, "Processor 78%, Memory 69%, Graphics 12%")
        XCTAssertTrue(isCollapsed("metersToggle"))
        XCTAssertFalse(app.staticTexts["meterNote.Processor"].exists)
        XCTAssertFalse(app.staticTexts["meterFooter"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["metersAlert"].exists)
        toggle.click()
        XCTAssertEqual(text("meterNote.Processor"), "47% programs, 31% macOS itself")
        XCTAssertEqual(toggle.label, "This Mac")
    }

    func testThisMacTileOpensTheWayItWasLastLeft() {
        launch(metersCollapsed: true)
        XCTAssertTrue(isCollapsed("metersToggle"))
        XCTAssertFalse(app.staticTexts["meterFooter"].exists)
    }

    func testAlertShowsOnTheClosedTileAndTheDiagnosisIsNestedInTheOpenOne() throws {
        try writeSqueezedSnapshot()
        launch(demo: false)
        XCTAssertTrue(header("diagnosisToggle").exists)
        XCTAssertTrue(app.descendants(matching: .any)["meters"].descendants(matching: .any)["diagnosis"].exists)
        header("metersToggle").click()
        let deadline = Date().addingTimeInterval(5)
        while !isCollapsed("metersToggle") && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        XCTAssertTrue(isCollapsed("metersToggle"), "label=\(header("metersToggle").label) value=\(String(describing: header("metersToggle").value)) frame=\(header("metersToggle").frame)")
        XCTAssertTrue(app.descendants(matching: .any)["metersAlert"].exists)
        XCTAssertFalse(app.buttons["diagnosisToggle"].waitForExistence(timeout: 1))
    }

    func testNoDiagnosisBoxWhenProgramsAreTheBusyPart() {
        launch()
        XCTAssertTrue(app.staticTexts["meterFooter"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["diagnosis"].exists)
    }

    /// Runs a real `sleep` as the program to stop, so the second press is checked against an actual SIGTERM.
    func testDiagnosisStopNeedsASecondPressAndEndsTheProgram() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["300"]
        try sleeper.run()
        defer { if sleeper.isRunning { sleeper.terminate() } }
        let pid = Int(sleeper.processIdentifier)
        let proc: [String: Any] = ["key": "p1", "pid": pid, "label": "Test sleeper", "folder": NSNull(), "cpu": 1, "memMb": 9000,
                                   "ageSec": 5, "containers": []]
        let group: [String: Any] = ["key": "g1", "title": "Billing API", "cpu": 1, "procs": [proc], "containers": []]
        try writeSnapshot {
            $0["cpuPct"] = 90; $0["cpuSystemPct"] = 70; $0["compressedGb"] = 25; $0["memTotalGb"] = 64
            $0["sections"] = [["key": "sessions", "title": "Claude sessions", "cpu": 1, "groups": [group]]]
        }
        launch(demo: false)
        XCTAssertEqual(header("diagnosisToggle").label, "macOS is busy squeezing memory")
        XCTAssertEqual(text("diagnosisDetail"), "25 GB of 64 GB is compressed. Compressing and swapping count as system CPU. It eases only when the biggest holders below quit.")
        let stop = app.buttons["stop.\(pid)"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        XCTAssertEqual(stop.label, "Stop")
        stop.click()
        XCTAssertEqual(stop.label, "Press again to stop")
        XCTAssertTrue(sleeper.isRunning)
        stop.click()
        XCTAssertEqual(text("stopNotice"), "Asked Test sleeper to stop. The load meter updates on the next sample.")
        let deadline = Date().addingTimeInterval(5)
        while sleeper.isRunning && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        XCTAssertFalse(sleeper.isRunning)
    }

    private func startSleeper() throws -> Process {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["300"]
        try sleeper.run()
        return sleeper
    }

    func testIdleBoxListsHowLongAndStopNeedsASecondPress() throws {
        let sleeper = try startSleeper()
        defer { if sleeper.isRunning { sleeper.terminate() } }
        let pid = Int(sleeper.processIdentifier)
        try writeSnapshot { $0["idleSessions"] = [["pid": pid, "name": "Old plan", "folder": "pepper", "idleSec": 13 * 3600, "memMb": 400]] }
        launch(demo: false)
        XCTAssertEqual(header("idleToggle").label, "1 idle Claude sessions hold 0.4 GB")
        XCTAssertEqual(text("idleDetail.\(pid)"), "pepper · idle 13 h 0 min · 400 MB")
        let stop = app.buttons["stopIdle.\(pid)"]
        XCTAssertEqual(stop.label, "Stop")
        stop.click()
        XCTAssertEqual(stop.label, "Press again to stop")
        XCTAssertTrue(sleeper.isRunning)
        stop.click()
        XCTAssertEqual(text("idleNotice"), "Asked \"Old plan\" to stop. Its history is kept; send it a message to pick it up again.")
        let deadline = Date().addingTimeInterval(5)
        while sleeper.isRunning && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        XCTAssertFalse(sleeper.isRunning)
    }

    func testIdleBoxCollapsesToItsHeadlineAndOpensTheWayItWasLeft() throws {
        try writeSnapshot { $0["idleSessions"] = [["pid": 4_000_000, "name": "Old plan", "folder": "pepper", "idleSec": 7200, "memMb": 400]] }
        launch(demo: false)
        XCTAssertEqual(text("idleDetail.4000000"), "pepper · idle 2 h 0 min · 400 MB")
        let toggle = header("idleToggle")
        XCTAssertFalse(app.buttons["idleCollapse"].exists)
        toggle.click()
        XCTAssertTrue(isCollapsed("idleToggle"))
        XCTAssertEqual(toggle.label, "1 idle Claude sessions hold 0.4 GB")
        XCTAssertFalse(app.buttons["stopIdle.4000000"].exists)
        toggle.click()
        XCTAssertTrue(app.buttons["stopIdle.4000000"].waitForExistence(timeout: 5))
        app.terminate()
        launch(demo: false, idleCollapsed: true)
        XCTAssertTrue(isCollapsed("idleToggle"))
    }

    func testIdleBoxFallsBackToTheSessionRegistryForOlderSnapshots() throws {
        let sleeper = try startSleeper()
        defer { if sleeper.isRunning { sleeper.terminate() } }
        let pid = Int(sleeper.processIdentifier)
        let now = Date().timeIntervalSince1970 * 1000
        let sessions = dir.appending(path: "sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        func register(_ pid: Int, _ name: String, _ status: String, minutesAgo: Double) throws {
            let entry: [String: Any] = ["pid": pid, "name": name, "cwd": "/work/pepper", "status": status, "statusUpdatedAt": now - minutesAgo * 60_000]
            try JSONSerialization.data(withJSONObject: entry).write(to: sessions.appending(path: "\(pid).json"))
        }
        try register(pid, "Registry plan", "idle", minutesAgo: 120)
        try register(4_000_001, "Gone", "idle", minutesAgo: 300)
        try register(1, "Busy", "busy", minutesAgo: 600)
        try writeSnapshot { _ in }
        launch(demo: false)
        XCTAssertTrue(header("idleToggle").label.hasPrefix("1 idle Claude sessions hold"))
        XCTAssertTrue(text("idleDetail.\(pid)").hasPrefix("pepper · idle 2 h 0 min · "))
    }

    func testNoIdleBoxWhenNothingHasBeenIdleLongEnough() throws {
        try writeSnapshot { $0["idleSessions"] = [] }
        launch(demo: false)
        XCTAssertTrue(app.staticTexts["load"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["idle"].exists)
    }

    func testCodexChatsAreListedWithWhenTheyWereLastUsedAndNoStop() throws {
        try writeSnapshot { $0["idleSessions"] = []; $0["codexChats"] = [["id": "a", "name": "Recipe ideas", "idleSec": 2 * 86400]] }
        launch(demo: false)
        XCTAssertEqual(header("idleToggle").label, "1 recent Codex chats")
        XCTAssertEqual(text("codexChat.a"), "Recipe ideas · last used 2 d 0 h ago")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stopIdle.'")).firstMatch.exists)
    }

    private func writeSqueezedSnapshot() throws {
        try writeSnapshot { $0["cpuPct"] = 90; $0["cpuSystemPct"] = 20; $0["compressedGb"] = 25; $0["memTotalGb"] = 64 }
    }

    func testDiagnosisBoxCollapsesToItsHeadlineAndBack() throws {
        try writeSqueezedSnapshot()
        launch(demo: false)
        let toggle = header("diagnosisToggle")
        XCTAssertEqual(toggle.label, "Memory is heavily compressed")
        XCTAssertFalse(app.buttons["diagnosisCollapse"].exists)
        toggle.click()
        XCTAssertTrue(isCollapsed("diagnosisToggle"))
        XCTAssertEqual(toggle.label, "Memory is heavily compressed")
        XCTAssertFalse(app.staticTexts["diagnosisDetail"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stop.'")).firstMatch.exists)
        toggle.click()
        XCTAssertTrue(app.staticTexts["diagnosisDetail"].waitForExistence(timeout: 5))
    }

    func testDiagnosisBoxOpensTheWayItWasLastLeft() throws {
        try writeSqueezedSnapshot()
        launch(demo: false, diagnosisCollapsed: true)
        XCTAssertTrue(isCollapsed("diagnosisToggle"))
        XCTAssertFalse(app.staticTexts["diagnosisDetail"].exists)
    }

    /// XCUITest cannot reach menu bar extras (no status items in the app, Control Center or SystemUIServer), so this opens
    /// the pop-out window through the same `openWindow(id: "panel")` the Pop out button calls.
    func testPanelOpensAsAMovableWindow() {
        launch()
        let window = app.windows["panel"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertEqual(window.title, "Machine load")
        XCTAssertTrue(window.buttons["_XCUI:ZoomWindow"].exists)
    }

    func testDetailsToggleOpensAndHidesTableAndFooter() {
        launch()
        openDetails()
        XCTAssertTrue(app.staticTexts["footerNote"].exists)
        XCTAssertEqual(app.buttons["detailsToggle"].label, "Hide details")
        app.buttons["detailsToggle"].click()
        XCTAssertTrue(table.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["footerNote"].exists)
    }

    func testDetailsStartSortedByCpuAndFullyExpanded() {
        launch()
        openDetails()
        XCTAssertEqual(sessionOrder(), [Self.billing, Self.mobile, Self.docs])
        XCTAssertTrue(row("Spotlight indexing").exists)
    }

    func testEachColumnHeaderSortsAndASecondPressReverses() {
        launch()
        openDetails()
        let cases: [(String, [String], [String])] = [
            ("Name", [Self.billing, Self.docs, Self.mobile], [Self.mobile, Self.docs, Self.billing]),
            ("Running", [Self.mobile, Self.billing, Self.docs], [Self.docs, Self.billing, Self.mobile]),
            ("Memory", [Self.billing, Self.mobile, Self.docs], [Self.docs, Self.mobile, Self.billing]),
            ("CPU", [Self.billing, Self.mobile, Self.docs], [Self.docs, Self.mobile, Self.billing]),
        ]
        // SwiftUI's table header reports its buttons as not hittable, so they are clicked by position.
        func press(_ header: String) { table.buttons[header].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click() }
        for (header, first, second) in cases {
            press(header)
            XCTAssertEqual(sessionOrder(settlingOn: first), first, "first press on \(header)")
            press(header)
            XCTAssertEqual(sessionOrder(settlingOn: second), second, "second press on \(header)")
        }
    }

    func testSearchFiltersAndSaysWhenNothingMatches() {
        launch()
        openDetails()
        let search = app.textFields["search"]
        search.click()
        search.typeText("mobile RELEASE")
        XCTAssertTrue(row(Self.mobile).waitForExistence(timeout: 5))
        XCTAssertFalse(row(Self.docs).exists)
        search.typeKey("a", modifierFlags: .command)
        search.typeText("zzz-no-such-job")
        XCTAssertEqual(text("noMatches"), "Nothing running matches “zzz-no-such-job”.")
    }

    // The sessions rows are checked through Docs site refresh: a "from Billing API: ..." container row also ends with the Billing name.
    func testSectionCollapsesAndExpandAllOpensDocker() {
        launch()
        openDetails()
        XCTAssertTrue(row(Self.docs).waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["expandAll"].label, "Collapse all")
        row("Claude sessions (3)").click()
        XCTAssertTrue(row(Self.docs).waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["expandAll"].label, "Expand all")
        app.buttons["expandAll"].click()
        XCTAssertTrue(row(Self.docs).waitForExistence(timeout: 5))
        XCTAssertTrue(row("Spotlight indexing").exists)
        XCTAssertTrue(row("from \(Self.billing)").exists)
        XCTAssertEqual(app.buttons["expandAll"].label, "Collapse all")
        app.buttons["expandAll"].click()
        XCTAssertTrue(row(Self.docs).waitForNonExistence(timeout: 5))
        XCTAssertFalse(row("Spotlight indexing").exists)
        XCTAssertEqual(app.buttons["expandAll"].label, "Expand all")
    }

    func testDockerDrillDownCreditsContainersToSessions() {
        launch()
        openDetails()
        app.buttons["expandAll"].click()
        row("Mac apps and system (1)").click()
        let docker = row("Docker Linux VM (all containers)")
        XCTAssertTrue(docker.waitForExistence(timeout: 5))
        XCTAssertFalse(row("from \(Self.mobile)").exists)
        docker.click()
        XCTAssertTrue(row("from \(Self.mobile)").waitForExistence(timeout: 5))
        XCTAssertTrue(row("from \(Self.billing)").exists)
    }

    func testRefreshPickerWritesTheSharedSettingsFile() throws {
        launch()
        let picker = app.popUpButtons["refreshPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.click()
        app.menuItems["30 s"].click()
        let file = dir.appending(path: "machine-load-settings.json")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: file.path) && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(json["refreshSeconds"] as? Int, 30)
    }

    func testDemoToggleSwitchesBetweenDemoAndSharedFile() throws {
        try writeSnapshot { $0["sections"] = [] }
        launch()
        openDetails()
        XCTAssertTrue(row(Self.billing).waitForExistence(timeout: 5))
        app.checkBoxes["demoToggle"].click()
        XCTAssertTrue(row(Self.billing).waitForNonExistence(timeout: 5))
        app.checkBoxes["demoToggle"].click()
        XCTAssertTrue(row(Self.billing).waitForExistence(timeout: 5))
    }

    func testDetailsSayMeasuringBeforeTheFirstPerProgramSample() throws {
        try writeSnapshot { $0["cpuPct"] = NSNull() }
        launch(demo: false)
        app.buttons["detailsToggle"].click()
        XCTAssertEqual(text("measuring"), "Measuring per-program use; ready after the next sample.")
    }

    func testOldSharedFileShowsHowStaleTheTableIs() throws {
        try writeSnapshot { $0["at"] = Date().timeIntervalSince1970 * 1000 - 120_000 }
        launch(demo: false)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Table last measured 2m ago'")).firstMatch
            .waitForExistence(timeout: 10))
    }

    func testQuitEndsTheApp() {
        launch()
        app.buttons["quit"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }
}
