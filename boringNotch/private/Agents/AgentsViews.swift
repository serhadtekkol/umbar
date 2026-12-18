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

    var body: some View {
        if let snapshot, !snapshot.items.isEmpty {
            // The rings carry their names beside them: wider than `sideWidth`.
            PageColumns(sideWidth: 224) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    list(snapshot.items, now: now ?? context.date)
                }
            } side: {
                side(snapshot)
            }
        } else {
            empty(running: snapshot != nil)
        }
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
                AgentStateIcon(state: item.state, size: 12)
                VStack(alignment: .leading, spacing: 3) {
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
                        .font(PageTokens.body)
                        .foregroundStyle(asking ? AgentTokens.question : PageTokens.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 6)
                if asking {
                    Text(String(localized: "agents.row.answer", defaultValue: "Answer"))
                        .font(PageTokens.button)
                        .foregroundStyle(AgentTokens.question)
                        .padding(.horizontal, 10)
                        .frame(minHeight: PageTokens.buttonHeight)
                        .fixedSize()
                        .background(AgentTokens.question.opacity(0.16), in: Capsule())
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
            .contentShape(RoundedRectangle(cornerRadius: PageTokens.tileRadius, style: .continuous))
        }
        .buttonStyle(IslandPressStyle())
        .help(String(localized: "agents.row.help", defaultValue: "Open this tab in UmayWorks"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.project), \(AgentsText.tab(item))"))
        .accessibilityValue(Text(verbatim: item.detail))
        .accessibilityHint(String(localized: "agents.row.help", defaultValue: "Open this tab in UmayWorks"))
    }

    /// The asking agent's name is the page's one large line.
    private func projectFont(asking: Bool) -> Font {
        .system(size: asking ? 17 : 14, weight: asking ? .bold : .semibold)
    }

    /// The state that most needs you, large (asking before working before
    /// done), the rest on one quiet line, then each quota as rings.
    private func side(_ snapshot: AgentsSnapshot) -> some View {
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
