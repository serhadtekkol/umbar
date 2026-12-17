//
//  AgentsBridgeTests.swift
//  umbarTests
//
//  Reading UmayWorks' notch.json (contract v1): parsing, the version gate,
//  staleness, the focus URL and what counts as a new question or flash.
//  Inline JSON only; no file is read and nothing is opened.
//

import Foundation
import Testing

private let idA = "11111111-1111-1111-1111-111111111111"
private let idB = "22222222-2222-2222-2222-222222222222"

private func json(version: Int = 1, updatedAt: String = "2026-12-17T10:00:00Z",
                  states: [(String, String)] = [(idA, "question"), (idB, "working")],
                  flash: String = "null", extra: String = "") -> Data {
    let items = states.enumerated().map { offset, entry in
        """
        {"id": "\(entry.0)", "index": \(offset + 1), "project": "p\(offset)", "tool": "Claude",
         "model": \(offset == 0 ? "\"Opus 5.5\"" : "null"), "state": "\(entry.1)",
         "detail": "**not markdown**", "since": "2026-12-17T09:58:00Z", "future": 1}
        """
    }.joined(separator: ",")
    return Data("""
    {"version": \(version), "pid": 4242, "updatedAt": "\(updatedAt)", "items": [\(items)],
     "flash": \(flash), "quotas": [{"title": "Claude", "gauges": [{"label": "5 saat", "remaining": 0.42, "tooltip": "t"}]}]\(extra)}
    """.utf8)
}

private let t0 = AgentsBridge.parseDate("2026-12-17T10:00:00Z")!

@Suite("AgentsBridge", .timeLimit(.minutes(1)))
struct AgentsBridgeTests {
    @Test func parsesTheContractExample() throws {
        let snapshot = try #require(AgentsBridge.parse(json(extra: #", "unknownTopLevel": {"a": 1}"#)))
        #expect(snapshot.pid == 4242)
        #expect(snapshot.updatedAt == t0)
        #expect(snapshot.items.map(\.state) == [.question, .working])
        #expect(snapshot.items[0].model == "Opus 5.5")
        #expect(snapshot.items[1].model == nil)
        #expect(snapshot.items[0].detail == "**not markdown**")
        #expect(snapshot.quotas.first?.gauges.first?.remaining == 0.42)
        #expect(snapshot.flash == nil)
        #expect(snapshot.count(.question) == 1)
    }

    @Test func flashMayBeAbsentOrPresent() throws {
        let absent = Data(#"{"version":1,"pid":1,"updatedAt":"2026-12-17T10:00:00Z","items":[]}"#.utf8)
        #expect(try #require(AgentsBridge.parse(absent)).flash == nil)
        let present = try #require(AgentsBridge.parse(json(flash: #"{"id": "\#(idB)", "text": "bitti"}"#)))
        #expect(present.flash == AgentFlash(id: UUID(uuidString: idB)!, text: "bitti"))
        #expect(present.flashItem?.index == 2)
    }

    @Test func fiveSecondPanelNoteDoesNotDuplicateClosedStatus() throws {
        let snapshot = try #require(AgentsBridge.parse(json()))
        let done = LiveActivity.agentFlash(item: snapshot.items[0], text: "bitti", now: t0)
        #expect(done.kind == .agent && done.phase == .finished)
        #expect(done.title == "p0")
        #expect(done.note == "bitti")
        #expect(done.stripUntil == t0.addingTimeInterval(AgentsBridge.flashDuration))
        #expect(done.expiresAt == done.stripUntil)
        #expect(LiveActivityRanking.stripItems([done], now: t0.addingTimeInterval(4.9)).isEmpty)
        #expect(LiveActivityRanking.panelItems([done], now: t0.addingTimeInterval(4.9)) == [done])
        #expect(LiveActivityRanking.panelItems([done], now: t0.addingTimeInterval(5)).isEmpty)
        // A working tab "started": the live phase.
        #expect(LiveActivity.agentFlash(item: snapshot.items[1], text: "başladı", now: t0).phase == .running)
    }

    @Test func fractionalSecondsAreAccepted() {
        #expect(AgentsBridge.parse(json(updatedAt: "2026-12-17T10:00:00.123Z"))?.updatedAt.timeIntervalSince(t0) ?? 0 > 0.1)
    }

    @Test(arguments: [0, 2, 99])
    func otherVersionsAreIgnored(_ version: Int) {
        #expect(AgentsBridge.parse(json(version: version)) == nil)
    }

    @Test func aVersionTwoFileOfAnotherShapeIsIgnoredNotACrash() {
        #expect(AgentsBridge.parse(Data(#"{"version": 2, "tabs": "x"}"#.utf8)) == nil)
        #expect(AgentsBridge.parse(Data("not json".utf8)) == nil)
    }

    @Test func aBadItemDropsOnlyThatItem() throws {
        let snapshot = try #require(AgentsBridge.parse(json(states: [(idA, "sleeping"), ("not-a-uuid", "done"), (idB, "idle")])))
        #expect(snapshot.items.map(\.id) == [UUID(uuidString: idB)!])
    }

    @Test func staleWhenOldOrThePidIsGone() throws {
        let snapshot = try #require(AgentsBridge.parse(json()))
        #expect(AgentsBridge.isLive(snapshot, now: t0.addingTimeInterval(15), pidAlive: { _ in true }))
        #expect(!AgentsBridge.isLive(snapshot, now: t0.addingTimeInterval(15.1), pidAlive: { _ in true }))
        #expect(!AgentsBridge.isLive(snapshot, now: t0, pidAlive: { _ in false }))
    }

    @Test func focusURLNamesTheTab() {
        let id = UUID(uuidString: idA)!
        #expect(AgentsBridge.focusURL(id).absoluteString == "umayworks://tab/\(idA)")
        #expect(AgentsBridge.focusURL(id).scheme == "umayworks")
    }

    @Test func fileLivesInUmayWorksApplicationSupport() {
        let url = AgentsBridge.fileURL(home: URL(fileURLWithPath: "/Users/x"))
        #expect(url.path == "/Users/x/Library/Application Support/UmayWorks/notch.json")
    }
}

@Suite("AgentsChangeTracker", .timeLimit(.minutes(1)))
struct AgentsChangeTrackerTests {
    private func snap(_ states: [(String, String)], flash: String = "null") -> AgentsSnapshot {
        AgentsBridge.parse(json(states: states, flash: flash))!
    }

    @Test func theFirstReadOnlySeeds() {
        var tracker = AgentsChangeTracker()
        let change = tracker.update(snap([(idA, "question")], flash: #"{"id": "\#(idA)", "text": "başladı"}"#))
        #expect(change.newQuestions.isEmpty)
        #expect(change.newFlash == nil)
    }

    @Test func aTabThatStartsAskingIsReportedOnce() {
        var tracker = AgentsChangeTracker()
        _ = tracker.update(snap([(idA, "working"), (idB, "idle")]))
        let change = tracker.update(snap([(idA, "question"), (idB, "idle")]))
        #expect(change.newQuestions.map(\.id) == [UUID(uuidString: idA)!])
        #expect(tracker.update(snap([(idA, "question"), (idB, "idle")])).newQuestions.isEmpty)
    }

    @Test func aNewTabThatOpensAskingIsReported() {
        var tracker = AgentsChangeTracker()
        _ = tracker.update(snap([(idA, "working")]))
        #expect(tracker.update(snap([(idA, "working"), (idB, "question")])).newQuestions.count == 1)
    }

    @Test func theHeartbeatDoesNotReflash() {
        var tracker = AgentsChangeTracker()
        _ = tracker.update(snap([(idA, "working")]))
        let flash = #"{"id": "\#(idA)", "text": "bitti"}"#
        #expect(tracker.update(snap([(idA, "done")], flash: flash)).newFlash?.text == "bitti")
        #expect(tracker.update(snap([(idA, "done")], flash: flash)).newFlash == nil)
    }

    @Test func goingStaleReseeds() {
        var tracker = AgentsChangeTracker()
        _ = tracker.update(snap([(idA, "working")]))
        _ = tracker.update(nil)
        #expect(tracker.update(snap([(idA, "question")])).newQuestions.isEmpty)
    }

    @Test func statusSettlesRecoloursAndExpiresWithoutAnotherWrite() {
        var tracker = AgentsChangeTracker()
        _ = tracker.update(snap([]), now: t0)
        let running = snap([(idA, "working")])
        #expect(tracker.update(running, now: t0).indicator?.highlighted == true)
        #expect(tracker.update(running, now: t0.addingTimeInterval(5)).indicator?.highlighted == false)
        #expect(tracker.update(running, now: t0.addingTimeInterval(100)).indicator?.state == .working)
        let done = snap([(idA, "done")])
        let end = t0.addingTimeInterval(101)
        let check = tracker.update(done, now: end).indicator
        #expect(check?.state == .done)
        #expect(check?.highlighted == true)
        #expect(check?.activeCount == 0)
        #expect(tracker.update(done, now: end.addingTimeInterval(59)).indicator?.highlighted == false)
        #expect(tracker.update(done, now: end.addingTimeInterval(60)).indicator == nil)
    }

    @Test func questionsStayBrightAndCountIncludesWorkers() {
        var tracker = AgentsChangeTracker()
        let mixed = snap([(idA, "working"), (idB, "question")])
        let pending = tracker.update(mixed, now: t0).indicator
        #expect(pending?.project == "p1")
        #expect(pending?.activeCount == 2)
        #expect(pending?.stateCount == 1)
        #expect(tracker.update(mixed, now: t0.addingTimeInterval(90)).indicator?.highlighted == true)
        let answered = snap([(idA, "done"), (idB, "working")])
        #expect(tracker.update(answered, now: t0.addingTimeInterval(91)).indicator?.state == .working)
        #expect(tracker.update(nil, now: t0.addingTimeInterval(92)).indicator == nil)
        #expect(tracker.update(snap([(idA, "done")]), now: t0.addingTimeInterval(93)).indicator == nil)
    }

    @Test func newFlashInSameStateRecoloursOnlyOnce() {
        var tracker = AgentsChangeTracker()
        let states = [(idA, "working")]
        #expect(tracker.update(snap(states), now: t0).indicator?.highlighted == false)
        let event = snap(states, flash: #"{"id": "\#(idA)", "text": "başladı"}"#)
        #expect(tracker.update(event, now: t0).indicator?.highlighted == true)
        #expect(tracker.update(event, now: t0.addingTimeInterval(5)).indicator?.highlighted == false)
    }
}
