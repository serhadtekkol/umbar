//
//  AgentsViews.swift
//  boringNotch
//
//  The Ajanlar page (UmayWorks' agent tabs), the closed agent indicator
//  and the Settings section.
//
//  The page is the list on the left, the totals and quotas in a narrow
//  column on the right, like Ayna's preview and status. Every state has
//  its own shape (dot, spinner, check, ring) as well as its colour, and a
//  question row also says "Yanıtla". Project, detail and model come from
//  another app's file and are drawn verbatim, never as markdown.
//

import AppKit
import Defaults
import SwiftUI

/// Agent state colours. Ratios on black / `raised` / `raisedStrong`:
/// question 10.2 / 8.3 / 6.8, working 12.2 / 9.9 / 8.1, done 10.4 / 8.4 / 6.9.
enum AgentTokens {
    /// systemOrange, dark.
    static let question = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)
    /// systemCyan, dark.
    static let working = Color(red: 0x64 / 255, green: 0xD2 / 255, blue: 0xFF / 255)
    /// systemGreen, dark.
    static let done = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    /// A question row: `raised` warmed toward orange. Every text on it is over 6:1.

    static func color(_ state: AgentState) -> Color {
        switch state {
        case .question: question
        case .working: working
        case .done: done
        case .idle: PageTokens.textSecondary
        }
    }
}

enum AgentsText {
    static func count(_ state: AgentState, _ n: Int) -> String {
        let format = switch state {
        case .question: String(localized: "agents.count.question", defaultValue: "%lld asking")
        case .working: String(localized: "agents.count.working", defaultValue: "%lld working")
        case .done: String(localized: "agents.count.done", defaultValue: "%lld done")
        case .idle: String(localized: "agents.count.idle", defaultValue: "%lld idle")
        }
        return String(format: format, n)
    }

    static func elapsed(since: Date, now: Date, state: AgentState) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(since) / 60))
        if minutes < 1 { return String(localized: "agents.elapsed.now", defaultValue: "now") }
        let text = minutes < 60
            ? String(format: String(localized: "agents.elapsed.minutes", defaultValue: "%lld min"), minutes)
            : String(format: String(localized: "agents.elapsed.hours", defaultValue: "%lld h"), minutes / 60)
        return state == .done
            ? String(format: String(localized: "agents.elapsed.ago", defaultValue: "%@ ago"), text)
            : text
    }

    static func tab(_ item: AgentItem) -> String {
        String(format: String(localized: "agents.row.tab", defaultValue: "Tab %1$lld · %2$@"), item.index, item.tool)
    }
}

// MARK: - State glyph

/// Dot for a question, spinner while working, check when done, ring when idle.
struct AgentStateIcon: View {
    let state: AgentState
    var size: CGFloat = 10
    var still = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch state {
            case .question:
                Circle().fill(AgentTokens.question).frame(width: size * 0.85, height: size * 0.85)
            case .working:
                AgentSpinner(size: size, reduce: reduceMotion || still)
                    .id(reduceMotion || still)
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(AgentTokens.done)
            case .idle:
                Circle().strokeBorder(PageTokens.textSecondary, lineWidth: 1.5).frame(width: size * 0.8, height: size * 0.8)
            }
        }
        .frame(width: size + 2, height: size + 2)
        .accessibilityHidden(true)
    }
}

/// A turning arc; a still one under Reduce Motion.
private struct AgentSpinner: View {
    let size: CGFloat
    let reduce: Bool
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(AgentTokens.working, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(reduce ? nil : .linear(duration: 1).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = !reduce }
    }
}

// MARK: - Page

struct AgentsPageLive: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var monitor = AgentsMonitor.shared

    var body: some View {
        AgentsPageContent(snapshot: monitor.snapshot) { id in
            NSWorkspace.shared.open(AgentsBridge.focusURL(id))
            vm.close()
        }
    }
}

/// Values in, view out, so the offscreen render can draw it from a fixture.
struct AgentsPageContent: View {
    /// Nil: UmayWorks is not running.
    let snapshot: AgentsSnapshot?
    let onSelect: (UUID) -> Void
    /// Render only: a fixed clock, so elapsed times read the same every run.
    var now: Date? = nil

    private static let rowHeight: CGFloat = 44
    private static let rowGap = PageTokens.tileGap
    /// Read here and handed to the parts below (`pageTile`, `PageColumns`).
    private let style = PageStyle.launch

    var body: some View {
        Group {
            if let snapshot, !snapshot.items.isEmpty {
                // A's rings and B's pills carry their labels beside or inside: 40 pt more.
                PageColumns(sideWidth: style == .classic ? PageTokens.sideWidth : 224) {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        list(snapshot.items, now: now ?? context.date)
                    }
                } side: {
                    switch style {
                    case .quiet: quietSide(snapshot)
                    case .classic, .vivid: side(snapshot)
                    }
                }
            } else {
                empty(running: snapshot != nil)
            }
        }
        .environment(\.pageStyle, style)
    }

    private func list(_ items: [AgentItem], now: Date) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: Self.rowGap) {
                ForEach(items) { row($0, now: now) }
            }
        }
        .frame(maxHeight: 3 * Self.rowHeight + 2 * Self.rowGap, alignment: .top)
        .scrollIndicators(.automatic)
    }

    private func row(_ item: AgentItem, now: Date) -> some View {
        let asking = item.state == .question
        return Button { onSelect(item.id) } label: {
            HStack(spacing: 12) {
                stateMark(item.state)
                VStack(alignment: .leading, spacing: style == .classic ? 4 : 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: item.project)
                            .font(projectFont(asking: asking))
                            .foregroundStyle(PageTokens.textPrimary)
                            .lineLimit(1)
                        // Whole, so a long project name truncates instead of the tab number.
                        Text(verbatim: [AgentsText.tab(item), item.model].compactMap { $0 }.joined(separator: " · "))
                            .font(PageTokens.caption)
                            .foregroundStyle(PageTokens.textSecondary)
                            .lineLimit(1)
                            .frame(maxWidth: 172, alignment: .leading)
                    }
                    Text(verbatim: item.detail)
                        .font(style == .classic ? PageTokens.caption : PageTokens.body)
                        .foregroundStyle(asking ? AgentTokens.question : PageTokens.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 6)
                if asking {
                    Text(String(localized: "agents.row.answer", defaultValue: "Answer"))
                        .font(PageTokens.button)
                        // B: solid, black on orange 10.2:1.
                        .foregroundStyle(style == .vivid ? Color.black : AgentTokens.question)
                        .padding(.horizontal, 10)
                        .frame(minHeight: PageTokens.buttonHeight)
                        .fixedSize()
                        .background(AgentTokens.question.opacity(style == .vivid ? 1 : 0.16), in: Capsule())
                } else {
                    Text(verbatim: AgentsText.elapsed(since: item.since, now: now, state: item.state))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(PageTokens.textSecondary)
                }
            }
            .padding(.horizontal, PageTokens.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.rowHeight)
            .pageTile(tint: asking ? AgentTokens.question : nil)
            .contentShape(RoundedRectangle(cornerRadius: style.tileRadius, style: .continuous))
        }
        .buttonStyle(IslandPressStyle())
        .help(String(localized: "agents.row.help", defaultValue: "Open this tab in UmayWorks"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.project), \(AgentsText.tab(item))"))
        .accessibilityValue(Text(verbatim: item.detail))
        .accessibilityHint(String(localized: "agents.row.help", defaultValue: "Open this tab in UmayWorks"))
    }

    /// Classic and A: the bare glyph. B: the glyph on a disc of its colour.
    @ViewBuilder private func stateMark(_ state: AgentState) -> some View {
        switch style {
        case .classic: AgentStateIcon(state: state)
        case .quiet: AgentStateIcon(state: state, size: 12)
        case .vivid:
            AgentStateIcon(state: state, size: 12)
                .frame(width: 28, height: 28)
                .background(AgentTokens.color(state).opacity(0.18), in: Circle())
        }
    }

    /// A: the asking agent's name is the page's one large line.
    private func projectFont(asking: Bool) -> Font {
        switch style {
        case .classic: PageTokens.sectionTitle
        case .quiet: .system(size: asking ? 17 : 14, weight: asking ? .bold : .semibold)
        case .vivid: .system(size: 14, weight: .semibold)
        }
    }

    /// A: the state that most needs you, large (asking before working
    /// before done), the rest on one quiet line, then each quota as rings.
    private func quietSide(_ snapshot: AgentsSnapshot) -> some View {
        let states = [AgentState.question, .working, .done, .idle].filter { snapshot.count($0) > 0 }
        return VStack(alignment: .leading, spacing: PageTokens.l) {
            VStack(alignment: .leading, spacing: 2) {
                if let lead = states.first {
                    HStack(spacing: 8) {
                        AgentStateIcon(state: lead, size: 16)
                        Text(verbatim: AgentsText.count(lead, snapshot.count(lead)))
                            .font(.system(size: 22, weight: .bold).monospacedDigit())
                            .foregroundStyle(AgentTokens.color(lead))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Text(verbatim: states.dropFirst().map { AgentsText.count($0, snapshot.count($0)) }.joined(separator: " · "))
                    .font(PageTokens.caption.monospacedDigit())
                    .foregroundStyle(PageTokens.textSecondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: states.map { AgentsText.count($0, snapshot.count($0)) }.joined(separator: ", ")))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: PageTokens.m, alignment: .leading),
                                GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: PageTokens.s + 2) {
                ForEach(snapshot.quotas.prefix(4), id: \.title) { quotaRings($0) }
            }
        }
    }

    /// Up to two gauges as concentric rings (first outside), name and
    /// percentages beside them. Under a quarter left: orange, in the ring
    /// and in its number.
    private func quotaRings(_ quota: AgentQuota) -> some View {
        let gauges = Array(quota.gauges.prefix(2))
        return HStack(spacing: PageTokens.s) {
            ZStack {
                ForEach(Array(gauges.enumerated()), id: \.offset) { index, gauge in
                    ring(gauge).padding(CGFloat(index) * 7)
                }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: quota.title)
                    .font(PageTokens.caption.weight(.semibold))
                    .foregroundStyle(PageTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                HStack(spacing: 4) {
                    ForEach(gauges, id: \.label) { gauge in
                        let share = max(0, min(1, gauge.remaining))
                        Text(verbatim: share.formatted(.percent.precision(.fractionLength(0))))
                            .foregroundStyle(share < 0.25 ? AgentTokens.question : PageTokens.textSecondary)
                    }
                }
                .font(.system(size: 10).monospacedDigit())
                .lineLimit(1)
                .accessibilityHidden(true)
            }
        }
    }

    private func ring(_ gauge: AgentGauge) -> some View {
        let share = max(0, min(1, gauge.remaining))
        let low = share < 0.25
        return ZStack {
            Circle().stroke(PageTokens.raisedStrong, lineWidth: 4)
            Circle()
                .trim(from: 0, to: share)
                .stroke(low ? AgentTokens.question : PageTokens.textPrimary,
                        style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(2)
        .gaugeAccessibility(gauge, share: share)
    }

    /// Totals on one line (each state's glyph and count), then each quota's
    /// gauges, scrolling if there are more quotas than the page is tall. A
    /// gauge under a quarter left turns orange and its number says so too.
    private func side(_ snapshot: AgentsSnapshot) -> some View {
        let states = [AgentState.question, .working, .done, .idle].filter { snapshot.count($0) > 0 }
        return VStack(alignment: .leading, spacing: PageTokens.m) {
            HStack(spacing: style == .vivid ? 6 : 10) {
                ForEach(states, id: \.self) { state in
                    HStack(spacing: 4) {
                        AgentStateIcon(state: state, size: 10)
                        Text(verbatim: "\(snapshot.count(state))")
                            .foregroundStyle(AgentTokens.color(state))
                    }
                    // B: each count is a chip of its state's colour.
                    .padding(.horizontal, style == .vivid ? 8 : 0)
                    .frame(height: style == .vivid ? 22 : nil)
                    .background { if style == .vivid { Capsule().fill(AgentTokens.color(state).opacity(0.16)) } }
                    .help(AgentsText.count(state, snapshot.count(state)))
                }
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: states.map { AgentsText.count($0, snapshot.count($0)) }.joined(separator: ", ")))
            // No scroll: a scroll in the panel is taken as the close gesture.
            // One compact row per provider, its gauges side by side, fits four.
            VStack(alignment: .leading, spacing: 6) {
                ForEach(snapshot.quotas.prefix(4), id: \.title) { quota in
                    HStack(alignment: .center, spacing: 8) {
                        Text(verbatim: quota.title)
                            .font(PageTokens.caption.weight(.semibold))
                            .foregroundStyle(PageTokens.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(width: 52, alignment: .leading)
                        ForEach(quota.gauges.prefix(2), id: \.label) { gauge in
                            if style == .vivid { pillGauge(gauge) } else { self.gauge(gauge) }
                        }
                    }
                }
            }
        }
    }

    /// B: the gauge is a pill that fills from the left, its label and share
    /// inside. The fill is a tint, not white, so the text on it stays over
    /// 5:1: primary on white 22 % 10.8, orange on orange 35 % 5.1.
    private func pillGauge(_ gauge: AgentGauge) -> some View {
        let share = max(0, min(1, gauge.remaining))
        let low = share < 0.25
        return HStack(spacing: 4) {
            Text(verbatim: gauge.label).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Text(verbatim: share.formatted(.percent.precision(.fractionLength(0)))).fixedSize()
        }
        .font(.system(size: 10, weight: .semibold).monospacedDigit())
        .foregroundStyle(low ? AgentTokens.question : PageTokens.textPrimary)
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(alignment: .leading) {
            GeometryReader { geo in
                Capsule().fill(PageTokens.raisedStrong)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(low ? AgentTokens.question.opacity(0.35) : Color.white.opacity(0.22))
                            .frame(width: geo.size.width * share)
                    }
            }
        }
        .gaugeAccessibility(gauge, share: share)
    }

    private func gauge(_ gauge: AgentGauge) -> some View {
        let share = max(0, min(1, gauge.remaining))
        let low = share < 0.25
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: gauge.label)
                    .foregroundStyle(PageTokens.textSecondary)
                Spacer(minLength: 4)
                Text(verbatim: share.formatted(.percent.precision(.fractionLength(0))))
                    .foregroundStyle(low ? AgentTokens.question : PageTokens.textPrimary)
                    .fixedSize()
            }
            .font(.system(size: 10).monospacedDigit())
            .lineLimit(1)
            Capsule()
                .fill(PageTokens.raisedStrong)
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule()
                            .fill(low ? AgentTokens.question : PageTokens.textPrimary)
                            .frame(width: geo.size.width * share)
                    }
                }
        }
        .gaugeAccessibility(gauge, share: share)
    }

    private func empty(running: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 24))
                .foregroundStyle(PageTokens.textSecondary)
                .accessibilityHidden(true)
            Text(running
                 ? String(localized: "agents.empty.noTabs", defaultValue: "No agent tabs open")
                 : String(localized: "agents.empty.notRunning", defaultValue: "UmayWorks is not running"))
                .font(PageTokens.sectionTitle)
                .foregroundStyle(PageTokens.textPrimary)
            Text(running
                 ? String(localized: "agents.empty.noTabs.detail", defaultValue: "Claude and Antigravity tabs you open in UmayWorks show up here.")
                 : String(localized: "agents.empty.notRunning.detail", defaultValue: "Open UmayWorks to see its agent tabs here."))
                .font(PageTokens.caption)
                .foregroundStyle(PageTokens.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func gaugeAccessibility(_ gauge: AgentGauge, share: Double) -> some View {
        help(gauge.tooltip ?? "")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: gauge.label))
            .accessibilityValue(Text(verbatim: String(format: String(localized: "agents.quota.a11y", defaultValue: "%lld percent left"),
                                                      Int((share * 100).rounded()))))
    }
}

// MARK: - Closed indicator

struct AgentsClosedChip: View {
    let content: AgentIndicator
    let reduceMotion: Bool
    var cameraWidth: CGFloat = 0

    var body: some View {
        let split = cameraWidth > 0
        let ear = ClosedStripLayout.earWidth
        let titleWidth: CGFloat = split ? ear - 28 : 108
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "terminal")
                Text(verbatim: "\(content.activeCount)")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(AgentTokens.color(content.state))
            .frame(width: split ? ear : 44)
            Color.clear.frame(width: split ? cameraWidth : 6)
            HStack(spacing: 6) {
                AgentStateIcon(state: content.state, size: 10, still: reduceMotion)
                // Let short names take their natural width so the entire
                // group stays centred. Only overflow needs a marquee.
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: content.project)
                        .umbarFont(.display, size: 12)
                        .foregroundStyle(Color.white.opacity(0.9))
                        .lineLimit(1)
                        .fixedSize()
                    ClosedSongTitle(title: content.project, reduceMotion: reduceMotion, width: titleWidth)
                        .frame(width: titleWidth)
                        .id(content.project)
                }
            }
            .frame(width: split ? ear : nil)
        }
        .saturation(content.highlighted ? 1 : 0)
        .opacity(content.highlighted ? 1 : 0.6)
        .animation(reduceMotion ? nil : UmbarMotion.ear(), value: content.highlighted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(content.project), \(AgentsText.count(content.state, content.stateCount))"))
        .help(content.project)
    }
}

// MARK: - Settings

struct AgentsSettingsSection: View {
    @Default(.agentsTabEnabled) private var enabled

    var body: some View {
        Section {
            Defaults.Toggle(key: .agentsTabEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "agents.settings.enabled", defaultValue: "Agents tab in the panel"))
                    Text(String(localized: "agents.settings.enabled.detail",
                                defaultValue: "Shows open UmayWorks tabs and their status in the closed island. Only data published by UmayWorks is read. Nothing is sent anywhere."))
                        .font(.subheadline)
                        .foregroundStyle(permissionMutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Defaults.Toggle(key: .agentsOpenOnQuestion) {
                Text(String(localized: "agents.settings.openOnQuestion", defaultValue: "Open the panel when an agent asks"))
            }
            .disabled(!enabled)
        } header: {
            Text(String(localized: "agents.settings.header", defaultValue: "Agents"))
        }
    }
}
