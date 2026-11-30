import Foundation
import Testing
@testable import MachineLoad

@Test func verdictThresholds() {
    #expect(verdict(6.9, 10).word == "Calm")
    #expect(verdict(7, 10).word == "Busy")
    #expect(verdict(14.9, 10).word == "Busy")
    #expect(verdict(15, 10).word == "Overloaded")
}

@Test func roundingMatchesJavaScript() {
    #expect(formatLoad(7.25) == "7.3")
    #expect(formatLoad(7.35) == "7.3")
    #expect(formatLoad(7.2) == "7.2")
    #expect(formatLoad(100) == "100")
    #expect(formatLoad(123.6) == "124")
    #expect(formatMem(6400) == "6.3 GB")
    #expect(formatMem(1024) == "1.0 GB")
    #expect(formatMem(1023) == "1023 MB")
    #expect(pct(nil) == "…")
    #expect(pct(77.5) == "78%")
}

@Test func explainAndSlowdownWording() {
    #expect(explain(10) == "Load is how many tasks want the processor at once, averaged over the last minute. Your Mac has 10 cores: up to 10 runs at full speed, and 20 means everything takes twice as long.")
    #expect(slowdown(20, 10) == ("100% slower", "(a 5-min job takes 10 min)"))
    #expect(slowdown(300, 10) == ("2,900% slower", "(a 5-min job takes 150 min)"))
    #expect(slowdown(27.4, 10) == ("174% slower", "(a 5-min job takes 14 min)"))
    #expect(slowdown(10, 10) == ("No slowdown", nil))
    #expect(slowdown(5, 10) == ("No slowdown", nil))
}

@Test func ages() {
    #expect(formatAge(nil) == "")
    #expect(formatAge(59) == "59s")
    #expect(formatAge(60) == "1m")
    #expect(formatAge(3600) == "1h 0m")
    #expect(formatAge(86400 * 2 + 3600) == "2d 1h")
}

@Test func searchFolding() {
    #expect(matches("billing api", "billing-api-worktree"))
    #expect(matches("", "anything"))
    #expect(matches("Feature/Billing", "feature/billing"))
    #expect(matches("billingapi", "Billing API"))
    #expect(!matches("billing mobile", "billing-api"))
    #expect(matches("billing mobile", "billing-api", nil, "mobile"))
}

@Test func arrangeKeepsPlace() {
    let byValue: (Int, Int) -> Double = { Double($1 - $0) }
    let key: (Int) -> String = { "\($0)" }
    #expect(arrange(nil, [1, 3, 2], keyOf: key, compare: byValue, isResort: false) == [3, 2, 1])
    #expect(arrange(["1", "3"], [3, 1, 2], keyOf: key, compare: byValue, isResort: false) == [1, 3, 2])
    #expect(arrange(["1", "3"], [3, 1, 2], keyOf: key, compare: byValue, isResort: true) == [3, 2, 1])
}

@Test func decodesDemoAndRejectsOldShape() throws {
    let url = try #require(Bundle.main.url(forResource: "demo", withExtension: "json"))
    let snap = try #require(SharedFile.decode(try Data(contentsOf: url)))
    #expect(snap.sections.map(\.key) == ["sessions", "detached", "system"])
    #expect(snap.history.count == 180)
    #expect(SharedFile.decode(Data(#"{"snapshot":{"at":1,"load1":1}}"#.utf8)) == nil)
    #expect(SharedFile.decode(Data(#"{"cpuSec":{},"snapshot":\#(String(data: try JSONEncoder().encode(snap), encoding: .utf8)!)}"#.utf8)) == snap)
}

@Test func refreshSetting() {
    #expect(Settings.refreshSeconds(nil) == 10)
    #expect(Settings.refreshSeconds(Data("not json".utf8)) == 10)
    #expect(Settings.refreshSeconds(Data(#"{"refreshSeconds":7}"#.utf8)) == 10)
    #expect(Settings.refreshSeconds(Data(#"{"refreshSeconds":"30"}"#.utf8)) == 10)
    #expect(Settings.refreshSeconds(Data(#"{"refreshSeconds":30,"other":1}"#.utf8)) == 30)
    #expect(Settings.refreshSeconds(Settings.encode(refreshSeconds: 60)) == 60)
    #expect(Settings.staleAfterMs(5) == 30_000)
    #expect(Settings.staleAfterMs(60) == 180_000)
}
