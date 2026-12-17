//
//  AgentsBridge.swift
//  boringNotch
//
//  The pure part of the Ajanlar tab: reading UmayWorks' `notch.json`
//  (contract v1, docs/umayworks-bridge.md), deciding whether the writer is
//  still alive, and what changed since the last read. No AppKit, SwiftUI
//  or Defaults, so umbarTests compiles this file hostless
//  (membershipExceptions).
//
//  The file is another app's output, so it is untrusted: an unknown
//  version is ignored, an item with an unknown state or a non-UUID id is
//  dropped (the id goes into a URL), and every text is shown verbatim.
//

import Foundation

enum AgentState: String, Codable, Comparable, Sendable {
    case question, working, done, idle

    private var order: Int {
        switch self {
        case .question: 0
        case .working: 1
        case .done: 2
        case .idle: 3
        }
    }

    static func < (a: AgentState, b: AgentState) -> Bool { a.order < b.order }
}

struct AgentItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let index: Int
    let project: String
    let tool: String
    let model: String?
    let state: AgentState
    let detail: String
    let since: Date
}

struct AgentFlash: Codable, Equatable, Sendable {
    let id: UUID
    let text: String
}

struct AgentGauge: Codable, Equatable, Sendable {
    let label: String
    /// Share left, 0...1.
    let remaining: Double
    let tooltip: String?
}

struct AgentQuota: Codable, Equatable, Sendable {
    let title: String
    let gauges: [AgentGauge]
}

/// One read of `notch.json`.
struct AgentsSnapshot: Equatable, Sendable {
    let pid: Int32
    let updatedAt: Date
    let items: [AgentItem]
    let flash: AgentFlash?
    let quotas: [AgentQuota]

    func count(_ state: AgentState) -> Int { items.filter { $0.state == state }.count }

    /// The item the flash is about; nil when the tab is gone.
    var flashItem: AgentItem? { flash.flatMap { f in items.first { $0.id == f.id } } }
}

enum AgentsBridge {
    static let supportedVersion = 1
    /// The writer rewrites at least every 5 s; three missed beats is dead.
    static let staleAfter: TimeInterval = 15
    static let flashDuration: TimeInterval = 5
    static let doneDuration: TimeInterval = 60

    /// `~/Library/Application Support/UmayWorks/notch.json`. umbar is not
    /// sandboxed, so this is the user's real Application Support.
    static func fileURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/UmayWorks/notch.json")
    }

    /// `umayworks://tab/<UUID>`. Built from a UUID, so it is always well formed.
    static func focusURL(_ id: UUID) -> URL {
        URL(string: "umayworks://tab/\(id.uuidString)")!
    }

    /// Nil for unreadable JSON or a version other than 1.
    static func parse(_ data: Data) -> AgentsSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = parseDate(text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "date"))
            }
            return date
        }
        // Version first, on its own: a v2 file may not have v1's shape.
        guard let header = try? decoder.decode(Header.self, from: data),
              header.version == supportedVersion,
              let file = try? decoder.decode(File.self, from: data)
        else { return nil }
        return AgentsSnapshot(
            pid: file.pid, updatedAt: file.updatedAt,
            items: file.items.compactMap(\.value),
            flash: file.flash, quotas: file.quotas ?? []
        )
    }

    /// Whether UmayWorks is running and still writing.
    static func isLive(_ snapshot: AgentsSnapshot, now: Date, pidAlive: (Int32) -> Bool) -> Bool {
        now.timeIntervalSince(snapshot.updatedAt) <= staleAfter && pidAlive(snapshot.pid)
    }

    /// Accepts both `2026-12-17T10:00:00Z` and fractional seconds, whichever the writer emits.
    static func parseDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    private struct Header: Decodable { let version: Int }

    private struct File: Decodable {
        let pid: Int32
        let updatedAt: Date
        let items: [Lossy<AgentItem>]
        let flash: AgentFlash?
        let quotas: [AgentQuota]?
    }

    /// One bad item (unknown state, id not a UUID) drops that item, not the file.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
}

/// What changed between two reads: tabs that just started asking, and a
/// flash that is new. The first live read (launch, or UmayWorks coming
/// back) only seeds, so a question already waiting does not pop the panel.
struct AgentsChangeTracker: Equatable, Sendable {
    private var states: [UUID: AgentState]?
    private var lastFlash: AgentFlash?
    private var events: [UUID: Date] = [:]

    struct Change: Equatable, Sendable {
        var newQuestions: [AgentItem] = []
        var newFlash: AgentFlash?
        var indicator: AgentIndicator?
    }

    mutating func update(_ snapshot: AgentsSnapshot?, now: Date = .now) -> Change {
        guard let snapshot else {
            self = AgentsChangeTracker()
            return Change()
        }
        var change = Change()
        if let states {
            change.newQuestions = snapshot.items.filter { $0.state == .question && states[$0.id] != .question }
            // The heartbeat rewrites the same flash; only a different one announces.
            if let flash = snapshot.flash, flash != lastFlash { change.newFlash = flash }
        }
        // Seed from the writer's state dates. After launch use the local time
        // of a transition, even if the writer kept the task's original date.
        var dates: [UUID: Date] = [:]
        for item in snapshot.items {
            let changed = states != nil && states?[item.id] != item.state
            dates[item.id] = changed || change.newFlash?.id == item.id
                ? now : (events[item.id] ?? min(item.since, now))
        }
        events = dates
        change.indicator = AgentIndicator.current(snapshot, events: dates, now: now)
        states = Dictionary(snapshot.items.map { ($0.id, $0.state) }, uniquingKeysWith: { a, _ in a })
        lastFlash = snapshot.flash
        return change
    }
}

/// One aggregate state and the most recent project in that state. Neither
/// a heartbeat nor reopening the island restarts the colour or done window.
struct AgentIndicator: Equatable, Sendable {
    let state: AgentState
    let project: String
    let activeCount: Int
    let stateCount: Int
    let highlighted: Bool

    static func current(_ snapshot: AgentsSnapshot, events: [UUID: Date], now: Date) -> Self? {
        func date(_ item: AgentItem) -> Date { events[item.id] ?? item.since }
        let visible = snapshot.items.filter {
            $0.state != .idle && ($0.state != .done || now.timeIntervalSince(date($0)) < AgentsBridge.doneDuration)
        }
        guard let first = visible.min(by: { lhs, rhs in
            if lhs.state != rhs.state { return lhs.state < rhs.state }
            if date(lhs) != date(rhs) { return date(lhs) > date(rhs) }
            return lhs.index < rhs.index
        }) else { return nil }
        return Self(state: first.state, project: first.project.isEmpty ? first.tool : first.project,
                    activeCount: visible.filter { $0.state != .done }.count,
                    stateCount: visible.filter { $0.state == first.state }.count,
                    highlighted: first.state == .question || now.timeIntervalSince(date(first)) < AgentsBridge.flashDuration)
    }
}

extension LiveActivity {
    /// Short note on Şimdi. The closed island uses AgentIndicator instead.
    /// The id is per tab, so a quick second flash replaces the first.
    static func agentFlash(item: AgentItem, text: String, now: Date) -> LiveActivity {
        let until = now.addingTimeInterval(AgentsBridge.flashDuration)
        return LiveActivity(
            id: "agent:\(item.id.uuidString)", kind: .agent, phase: item.state == .working ? .running : .finished,
            title: item.project, startedAt: now, stripUntil: until, expiresAt: until, note: text)
    }
}
