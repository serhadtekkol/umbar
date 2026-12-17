//
//  LiveActivityViews.swift
//  boringNotch
//
//  F19 live activities in the notch:
//  - `LiveActivityClosedStrip`: up to two rows inside the closed island.
//  - `LiveActivityList`: the lines under Today on the open panel's Şimdi page.
//
//  Self-contained on purpose (no shared island components yet): colours are
//  the design-language §3.1 token values, spelled out until UmbarTokens lands.
//

import AppKit
import Defaults
import SwiftUI

// TODO(emrullah): replace with UmbarTokens once #6 adds it (design-language §3).
private enum LiveTokens {
    static let textPrimary = Color(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF7 / 255)
    static let textSecondary = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255)
    static let track = Color(red: 0x7C / 255, green: 0x7C / 255, blue: 0x80 / 255)
    static let raised = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    /// Amber means "live" only, always with a shape (rule 3).
    static let live = Color(red: 0xFF / 255, green: 0xC3 / 255, blue: 0x5C / 255)
    static let success = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
}

// MARK: - Text

/// The words and numbers for one activity. Shared by the strip, the row and
/// the VoiceOver label so all three say the same thing.
enum LiveActivityText {
    static func title(_ a: LiveActivity) -> String {
        switch a.kind {
        case .download, .airDrop:
            return a.title.isEmpty
                ? String(localized: "liveActivity.download.unnamed", defaultValue: "Downloading…")
                : a.title
        case .timeMachine:
            return String(localized: "liveActivity.timeMachine.title", defaultValue: "Time Machine")
        case .charging:
            return String(localized: "liveActivity.charging.title", defaultValue: "Charging")
        case .bluetooth, .agent:
            return a.title
        }
    }

    static func detail(_ a: LiveActivity) -> String {
        switch (a.kind, a.phase) {
        case (.download, .running):
            var parts: [String] = []
            if let fraction = a.fraction {
                parts.append(fraction.formatted(.percent.precision(.fractionLength(0))))
            } else if let bytes = a.bytesSoFar {
                parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            }
            if let rate = a.bytesPerSecond, rate > 0 {
                let size = ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file)
                parts.append(String(localized: "liveActivity.download.speed", defaultValue: "\(size)/s"))
            }
            return parts.joined(separator: " · ")
        case (.download, .finished):
            return String(localized: "liveActivity.download.finished", defaultValue: "Downloaded")
        case (.airDrop, _):
            return String(localized: "liveActivity.airDrop.received", defaultValue: "Received via AirDrop")
        case (.timeMachine, _):
            return String(localized: "liveActivity.timeMachine.finished", defaultValue: "Backup finished")
        case (.charging, _):
            let percent = (Double(a.percent ?? 0) / 100).formatted(.percent.precision(.fractionLength(0)))
            guard let minutes = a.minutesRemaining else {
                return String(localized: "liveActivity.charging.estimating", defaultValue: "\(percent) · estimating time to full")
            }
            let duration = Self.duration.string(from: TimeInterval(minutes * 60)) ?? ""
            return String(localized: "liveActivity.charging.timeToFull", defaultValue: "\(percent) · full in \(duration)")
        case (.bluetooth, _):
            guard let battery = a.battery else {
                return String(localized: "liveActivity.bluetooth.connected", defaultValue: "Connected")
            }
            return BTBatteryText.levels(battery, includeCase: false)
        case (.agent, _):
            return a.note ?? ""
        }
    }

    static func symbol(_ a: LiveActivity) -> String {
        switch (a.kind, a.phase) {
        case (.download, .running): return "arrow.down.circle"
        case (.download, .finished): return "checkmark.circle"
        case (.airDrop, _): return "dot.radiowaves.left.and.right"
        case (.timeMachine, _): return "clock.arrow.circlepath"
        case (.charging, _): return "bolt.fill"
        case (.bluetooth, _): return BTBatteryText.symbol(a.title, battery: a.battery)
        case (.agent, .running): return "terminal"
        case (.agent, .finished): return "checkmark.circle"
        }
    }

    /// "1 h 12 min" in the user's language.
    private static let duration: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute]
        f.unitsStyle = .abbreviated
        f.zeroFormattingBehavior = .dropAll
        return f
    }()
}

// MARK: - Closed island strip

/// Keep observing across panel and HUD changes. Only mounted network
/// chips subscribe to the rate sampler.
struct ClosedStripSources: ViewModifier {
    @Binding var items: [ClosedStripItem]
    let reduceMotion: Bool
    @ObservedObject private var center = LiveActivityCenter.shared
    @ObservedObject private var agents = AgentsMonitor.shared
    @ObservedObject private var privacy = PrivacyIndicatorMonitor.shared
    @ObservedObject private var awake = CaffeinateService.shared
    @ObservedObject private var timer = TimerService.shared
    @ObservedObject private var focus = FocusTimerService.shared
    @Default(.agentsTabEnabled) private var agentsEnabled
    @Default(.timerEnabled) private var timerEnabled
    @Default(.netMonitorEnabled) private var netEnabled
    @Default(.netMonitorShowInClosedNotch) private var showNetwork

    init(items: Binding<[ClosedStripItem]>, reduceMotion: Bool) {
        _items = items
        self.reduceMotion = reduceMotion
    }

    private var sources: [ClosedStripItem] {
        var result = center.stripItems.sorted { $0.startedAt > $1.startedAt }.map(ClosedStripItem.activity)
        if privacy.usage.isActive { result.append(.privacy(privacy.usage)) }
        if agentsEnabled, let value = agents.indicator {
            result.append(.agents(value))
        }
        switch LeadingTimeEarPolicy.owner(focusActive: !focus.state.isIdle, timer: timer.state,
                                          alerting: timer.isAlerting, timerEnabled: timerEnabled) {
        case .timer: result.append(.timer(timer.state, alerting: timer.isAlerting))
        case .focus: result.append(.focus(focus.state))
        case .none: break
        }
        if awake.isActive { result.append(.awake) }
        if netEnabled && showNetwork { result.append(.network) }
        return result
    }

    func body(content: Content) -> some View {
        content.onChange(of: sources, initial: true) { _, incoming in
            let next = ClosedStripItem.ordered(incoming, replacing: items)
            let oldIDs = Set(items.map(\.id))
            let arrival = next.contains { !oldIDs.contains($0.id) }
            let motion = arrival ? UmbarMotion.ear(reduce: reduceMotion) : UmbarMotion.close(reduce: reduceMotion)
            withAnimation(next.map(\.id) == items.map(\.id) ? nil : motion) { items = next }
        }
    }
}

struct LiveActivityClosedStrip: View {
    let layout: ClosedStripLayout
    let reduceMotion: Bool

    var body: some View {
        let rows = layout.rows
        let extra = layout.extra
        VStack(spacing: 0) {
            if layout.band == .camera {
                if let agent = layout.ears {
                    AgentsClosedChip(content: agent, reduceMotion: reduceMotion, cameraWidth: layout.notch.width)
                        .frame(height: layout.notch.height)
                        .transition(.opacity)
                } else {
                    Color.clear.frame(height: layout.notch.height)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                let top = layout.band == .free && index == 0
                HStack(spacing: 4) {
                    ForEach(row) { item in
                        if case .activity(let activity) = item {
                            LiveActivityLine(activity: activity, extraCount: 0, compact: true)
                                .padding(.horizontal, 4)
                                .frame(maxWidth: 264)
                        } else if case .agents(let value) = item {
                            AgentsClosedChip(content: value, reduceMotion: reduceMotion)
                                .frame(width: item.chipWidth, height: 24)
                        } else {
                            chip(item)
                                .frame(width: item.chipWidth, height: top ? 20 : 24)
                                .background(.white.opacity(row.count > 1 ? 0.09 : 0), in: Capsule())
                        }
                    }
                    if extra > 0 && index == rows.count - 1 {
                        Text(verbatim: "+\(extra)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(PageTokens.textSecondary)
                            .fixedSize()
                    }
                }
                .frame(width: layout.width, height: top ? max(24, layout.notch.height) : 28)
                .transition(.opacity)
            }
        }
        .frame(width: layout.width)
        .padding(.bottom, rows.count > (layout.band == .free ? 1 : 0) ? 4 : 0)
    }

    @ViewBuilder private func chip(_ item: ClosedStripItem) -> some View {
        switch item {
        case .activity, .agents: EmptyView()
        case .privacy(let usage): PrivacyClosedChip(usage: usage)
        case .awake: CaffeinateClosedChip()
        case .network: NetMonitorClosedChip()
        case .timer(let state, let alerting): TimerClosedChip(state: state, alerting: alerting)
        case .focus(let state): FocusTimerClosedChip(state: state)
        }
    }
}

#if DEBUG
/// Same strip and silhouette as the app, without starting any services.
struct ClosedStripFixture: View {
    let notch: CGSize
    let items: [ClosedStripItem]
    var band: ClosedStripLayout.Band = .camera

    var body: some View {
        LiveActivityClosedStrip(layout: ClosedStripLayout(items: items, notch: notch, band: band),
                                reduceMotion: true)
            .padding(.horizontal, cornerRadiusInsets.closed.bottom)
            .background(.black, in: NotchShape())
    }
}
#endif

// MARK: - "Şimdi" page row

/// A one-line list of what is live, below the music and calendar columns.
/// Draws nothing when nothing is live.
struct LiveActivityList: View {
    let items: [LiveActivity]
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let shown = Array(items.prefix(limit))
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                // The count of the ones that did not fit goes on the last line.
                LiveActivityLine(activity: item, extraCount: index == shown.count - 1 ? items.count - shown.count : 0, compact: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(LiveTokens.raised, in: Capsule())
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "liveActivity.row.label", defaultValue: "Live activities"))
    }
}

// MARK: - Shared line

private struct LiveActivityLine: View {
    let activity: LiveActivity
    let extraCount: Int
    let compact: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: LiveActivityText.symbol(activity))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(glyphColor)
                .frame(width: 14)
            Text(LiveActivityText.title(activity))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(LiveTokens.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: compact ? 44 : 64, alignment: .leading)
            Spacer(minLength: 0)
            Text(LiveActivityText.detail(activity))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(LiveTokens.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            if extraCount > 0 {
                Text(verbatim: "+\(extraCount)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(LiveTokens.textSecondary)
                    .fixedSize()
            }
            if !compact, let url = activity.fileURL {
                Button {
                    LiveActivityCenter.shared.addToShelf(url)
                } label: {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 11))
                        .foregroundStyle(LiveTokens.textPrimary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "liveActivity.addToShelf", defaultValue: "Add to shelf"))
                .accessibilityLabel(String(localized: "liveActivity.addToShelf", defaultValue: "Add to shelf"))
            }
        }
        .overlay(alignment: .bottom) {
            if let fraction = activity.fraction, activity.phase == .running {
                ProgressTrack(fraction: fraction)
                    .offset(y: compact ? 6 : 4)
            }
        }
        .contentShape(Rectangle())
        // Drag a finished file straight onto the shelf, Finder or any app.
        .conditionalOnDrag(url: activity.fileURL)
        .help(LiveActivityText.title(activity))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(LiveActivityText.title(activity)), \(LiveActivityText.detail(activity))")
    }

    private var glyphColor: Color {
        switch activity.phase {
        case .running: return LiveTokens.live
        case .finished: return activity.kind == .timeMachine || activity.kind == .download || activity.kind == .agent
            ? LiveTokens.success : LiveTokens.textPrimary
        }
    }
}

/// 2 pt track with a primary-colour fill (design-language §3.1: fill on
/// `track`, 3.82:1).
private struct ProgressTrack: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LiveTokens.track)
                Capsule().fill(LiveTokens.textPrimary)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

private extension View {
    @ViewBuilder
    func conditionalOnDrag(url: URL?) -> some View {
        if let url {
            onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        } else {
            self
        }
    }
}
