//
//  LiveActivityModel.swift
//  boringNotch
//
//  F19 live activities: the value the notch renders, and the rule for which
//  one the closed island shows when several are live at once.
//
//  Foundation-only for umbarTests. Text is formatted in the view.
//

import Foundation

enum LiveActivityKind: String, CaseIterable, Sendable {
    case download
    case airDrop
    case timeMachine
    case charging
    /// F24: a Bluetooth device just connected (name and battery, ~3 s).
    case bluetooth
    /// A UmayWorks agent tab started or finished (project and its word, 5 s).
    case agent
}

/// One thing that is happening (or just happened) worth a glance.
struct LiveActivity: Identifiable, Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case running
        case finished
    }

    /// Stable across updates of the same activity (the download's entry name,
    /// "charging", ...), so SwiftUI animates value changes instead of
    /// replacing the row.
    let id: String
    let kind: LiveActivityKind
    var phase: Phase
    /// File name for downloads and AirDrop; empty for the others.
    var title: String
    /// 0...1 when known.
    var fraction: Double?
    var bytesSoFar: Int64?
    var bytesPerSecond: Double?
    /// Charging only.
    var percent: Int?
    var minutesRemaining: Int?
    /// The finished file, for drag-to-shelf.
    var fileURL: URL?
    var startedAt: Date
    /// When the closed island stops showing it. Nil = for as long as it runs.
    var stripUntil: Date?
    /// When it leaves the panel row too. Nil = for as long as it runs.
    var expiresAt: Date?
    /// Bluetooth only: the levels the device reported on connect.
    var battery: QuickBattery? = nil
    /// Agent only: the word UmayWorks sent ("bitti", "başladı").
    var note: String? = nil
}

enum LiveActivityRanking {
    /// How long a "finished" item (download done, AirDrop received, backup
    /// done) stays on screen. Long enough to notice and drag the file to the
    /// shelf, short enough not to sit under the notch.
    static let finishedLinger: TimeInterval = 8
    /// The open panel keeps finished items a while longer so the user who
    /// missed the closed strip can still find the file.
    static let finishedPanelLinger: TimeInterval = 120
    /// Charging appears under the notch only briefly after the charger is
    /// connected (product decision pending, see F19 hand-off); the panel row
    /// shows it the whole time it charges.
    static let chargingStripLinger: TimeInterval = 8

    /// Lower sorts first.
    static func priority(_ a: LiveActivity) -> Int {
        switch (a.kind, a.phase) {
        // A connect glance lasts 3 s and answers "did it connect, how full
        // is it" right as the user puts AirPods in; a download can wait.
        case (.bluetooth, _): return -1
        // Five seconds, and only on a change the user is waiting for.
        case (.agent, _): return -1
        case (.download, .running): return 0
        case (.airDrop, _): return 1
        case (.download, .finished): return 2
        case (.timeMachine, _): return 3
        case (.charging, _): return 4
        }
    }

    /// Items still alive at `now`, in display order: by priority, then newest
    /// first, then by id so equal items never swap places between frames.
    static func panelItems(_ items: [LiveActivity], now: Date) -> [LiveActivity] {
        items.filter { $0.expiresAt.map { $0 > now } ?? true }.sorted(by: order)
    }

    /// Activities eligible to share the closed strip with persistent indicators.
    static func stripItems(_ items: [LiveActivity], now: Date) -> [LiveActivity] {
        panelItems(items, now: now).filter { item in
            item.kind != .agent && (item.stripUntil.map { $0 > now } ?? true)
        }
    }

    /// The earliest moment a visible item will disappear, so the owner can
    /// schedule a single refresh instead of ticking.
    static func nextExpiry(_ items: [LiveActivity], after now: Date) -> Date? {
        items.flatMap { [$0.stripUntil, $0.expiresAt] }
            .compactMap { $0 }
            .filter { $0 > now }
            .min()
    }

    private static func order(_ l: LiveActivity, _ r: LiveActivity) -> Bool {
        let pl = priority(l), pr = priority(r)
        if pl != pr { return pl < pr }
        if l.startedAt != r.startedAt { return l.startedAt > r.startedAt }
        return l.id < r.id
    }
}

// MARK: - Closed island

/// Identity belongs to the source, so a changing clock or byte count
/// never displaces a more recent arrival.
enum ClosedStripItem: Identifiable, Equatable {
    case activity(LiveActivity)
    case agents(AgentIndicator)
    case privacy(PrivacyUsage)
    case awake, network
    case timer(TimerState, alerting: Bool)
    case focus(FocusTimerState)

    enum ID: Hashable {
        case activity(String, Date)
        case agents, awake, network, alert, timer, focus
        case privacy(camera: Bool, microphone: Bool)
    }

    var id: ID {
        switch self {
        case .activity(let item): .activity(item.id, item.startedAt)
        case .agents: .agents
        case .privacy(let usage): .privacy(camera: usage.camera, microphone: usage.microphone)
        case .awake: .awake
        case .network: .network
        case .timer(_, let alerting): alerting ? .alert : .timer
        case .focus: .focus
        }
    }

    /// Chip widths include the inset. A notification gets the whole row.
    var chipWidth: CGFloat? {
        switch self {
        case .activity: nil
        case .agents: 184
        case .privacy(let usage): usage.camera && usage.microphone ? 52 : 32
        case .awake: 32
        case .network: 116
        case .timer(_, let alerting): alerting ? 112 : 92
        case .focus: 76
        }
    }

    static func ordered(_ incoming: [Self], replacing previous: [Self]) -> [Self] {
        let oldIDs = Set(previous.map(\.id))
        let fresh = incoming.filter { !oldIDs.contains($0.id) }
        let current = Dictionary(uniqueKeysWithValues: incoming.map { ($0.id, $0) })
        return fresh + previous.compactMap { current[$0.id] }
    }

    /// Reserve space for overflow only on the last row. Chips are never
    /// split, and a notification always keeps its title and detail together.
    static func rows(_ items: [ClosedStripItem], width: CGFloat) -> [[ClosedStripItem]] {
        var rows: [[ClosedStripItem]] = []
        var rest = items[...]
        while rows.count < 2, let first = rest.popFirst() {
            var row = [first]
            if var used = first.chipWidth {
                while let next = rest.first, let size = next.chipWidth {
                    let reserve: CGFloat = rows.count == 1 && rest.count > 1 ? 36 : 0
                    guard used + 4 + size + reserve <= width else { break }
                    used += 4 + size
                    row.append(rest.removeFirst())
                }
            }
            rows.append(row)
        }
        return rows
    }
}

/// The view and the chin use the same width. A physical camera gets a
/// protected gap, a music/battery row owns its band, and an unobstructed
/// menu bar can use the first packed row directly.
struct ClosedStripLayout {
    enum Band { case camera, occupied, free }
    let band: Band
    let notch: CGSize
    let ears: AgentIndicator?
    let rows: [[ClosedStripItem]]
    let extra: Int
    let width: CGFloat
    static let earWidth: CGFloat = 112

    init(items: [ClosedStripItem], notch: CGSize, band: Band) {
        self.band = band
        self.notch = notch
        var remaining = items
        var agent: AgentIndicator?
        if let index = remaining.firstIndex(where: { $0.id == .agents }),
           case .agents(let value) = remaining.remove(at: index) {
            if band == .camera {
                agent = value
            } else {
                // Keep the live status visible even when two downloads arrive.
                remaining.insert(.agents(value), at: 0)
            }
        }
        ears = agent
        let base = max(0, notch.width - 20)
        let capacity = band == .free ? max(base, 320) : max(base, 224)
        let packed = ClosedStripItem.rows(remaining, width: capacity)
        rows = packed
        let overflow = remaining.count - packed.flatMap { $0 }.count
        extra = overflow
        var required = agent == nil ? base : notch.width + 2 * Self.earWidth
        for (index, row) in packed.enumerated() {
            let chips = row.compactMap(\.chipWidth)
            let line = chips.isEmpty ? min(252, capacity) : chips.reduce(0, +) + CGFloat(chips.count - 1) * 4
            let more: CGFloat = index == packed.count - 1 && overflow > 0 ? 36 : 0
            required = max(required, min(capacity, line + more))
        }
        width = required
    }
}
