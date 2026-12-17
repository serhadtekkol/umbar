//
//  AgentsMonitor.swift
//  boringNotch
//
//  Watches UmayWorks' `notch.json` for the Ajanlar tab and the closed ear.
//  A 1 s timer, not a file-system source: staleness has to be noticed when
//  the file stops changing (a crashed writer), and the folder may not
//  exist yet. The file is parsed only when its modification date moves.
//

import Combine
import Defaults
import Foundation
import os

extension Defaults.Keys {
    /// The Ajanlar tab and the closed-notch agent ear. On by default; with
    /// it off nothing is read.
    static let agentsTabEnabled = Key<Bool>("agentsTabEnabled", default: true)
    /// A tab that starts asking opens the panel on Ajanlar for a few seconds.
    static let agentsOpenOnQuestion = Key<Bool>("agentsOpenOnQuestion", default: true)
}

@MainActor
final class AgentsMonitor: ObservableObject {
    static let shared = AgentsMonitor()

    /// The latest read while UmayWorks is live; nil when it is not running.
    @Published private(set) var snapshot: AgentsSnapshot?
    @Published private(set) var indicator: AgentIndicator?
    /// Called for each tab that just started asking.
    var onNewQuestion: ((AgentItem) -> Void)?

    private let log = Logger(subsystem: "umbar", category: "Agents")
    private let url = AgentsBridge.fileURL()
    private var timer: Timer?
    private var enabledObserver: AnyCancellable?
    private var lastModified: Date?
    private var lastRead: AgentsSnapshot?
    private var tracker = AgentsChangeTracker()

    private init() {}

    /// Call once at launch. With the setting off there is no timer.
    func start() {
        guard enabledObserver == nil else { return }
        enabledObserver = Defaults.publisher(.agentsTabEnabled)
            .map(\.newValue)
            .removeDuplicates()
            .sink { [weak self] enabled in
                MainActor.assumeIsolated { self?.setRunning(enabled) }
            }
    }

    private func setRunning(_ running: Bool) {
        timer?.invalidate()
        timer = nil
        guard running else {
            lastModified = nil
            lastRead = nil
            publish(nil)
            return
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        // attributesOfItem, not URL.resourceValues: the latter caches on the URL.
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        if modified != lastModified {
            lastModified = modified
            lastRead = modified == nil ? nil : (try? Data(contentsOf: url)).flatMap(AgentsBridge.parse)
        }
        let live = lastRead.flatMap { AgentsBridge.isLive($0, now: Date(), pidAlive: Self.isAlive) ? $0 : nil }
        publish(live)
    }

    private func publish(_ live: AgentsSnapshot?) {
        let now = Date()
        let change = tracker.update(live, now: now)
        if live != snapshot { snapshot = live }
        // The existing one-second liveness check also settles and expires
        // the indicator when no new file has arrived.
        if indicator != change.indicator { indicator = change.indicator }
        if let new = change.newFlash, let item = live?.items.first(where: { $0.id == new.id }) {
            LiveActivityCenter.shared.flash(.agentFlash(item: item, text: new.text, now: now))
        }
        for item in change.newQuestions {
            log.debug("question from tab \(item.index, privacy: .public)")
            onNewQuestion?(item)
        }
    }

    #if DEBUG
    func showIndicatorFixture(_ item: AgentItem?, age: TimeInterval = 0) {
        guard let item else { indicator = nil; return }
        let sample = AgentsSnapshot(pid: 1, updatedAt: item.since, items: [item], flash: nil, quotas: [])
        indicator = AgentIndicator.current(sample, events: [:], now: item.since.addingTimeInterval(age))
    }
    #endif

    /// `kill(pid, 0)`: EPERM still means the process exists.
    private static func isAlive(_ pid: Int32) -> Bool {
        pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
    }
}
