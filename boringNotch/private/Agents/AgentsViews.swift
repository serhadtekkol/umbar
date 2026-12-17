//
//  AgentsViews.swift
//  boringNotch
//
//  The Ajanlar page (UmayWorks' agent tabs), the closed-notch agent ear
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
    static let questionRow = Color(red: 0x2A / 255, green: 0x1E / 255, blue: 0x0C / 255)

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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch state {
            case .question:
                Circle().fill(AgentTokens.question).frame(width: size * 0.85, height: size * 0.85)
            case .working:
                AgentSpinner(size: size, reduce: reduceMotion)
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

    private static let sideWidth: CGFloat = 150

    var body: some View {
        if let snapshot, !snapshot.items.isEmpty {
            HStack(alignment: .top, spacing: PageTokens.l) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    list(snapshot.items, now: now ?? context.date)
                }
                side(snapshot)
                    .frame(width: Self.sideWidth, alignment: .topLeading)
            }
        } else {
            empty(running: snapshot != nil)
        }
    }

    private func list(_ items: [AgentItem], now: Date) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: 4) {
                ForEach(items) { row($0, now: now) }
            }
        }
        .scrollIndicators(.automatic)
    }

    private func row(_ item: AgentItem, now: Date) -> some View {
        let asking = item.state == .question
        return Button { onSelect(item.id) } label: {
            HStack(spacing: 10) {
                AgentStateIcon(state: item.state)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(verbatim: item.project)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(PageTokens.textPrimary)
                            .lineLimit(1)
                        // Whole, so a long project name truncates instead of the tab number.
                        Text(verbatim: [AgentsText.tab(item), item.model].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 10.5))
                            .foregroundStyle(PageTokens.textSecondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text(verbatim: item.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(asking ? AgentTokens.question : PageTokens.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 6)
                if asking {
                    Text(String(localized: "agents.row.answer", defaultValue: "Answer"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AgentTokens.question, in: Capsule())
                } else {
                    Text(verbatim: AgentsText.elapsed(since: item.since, now: now, state: item.state))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(PageTokens.textSecondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(asking ? AgentTokens.questionRow : PageTokens.raised,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(IslandPressStyle())
        .help(String(localized: "agents.row.help", defaultValue: "Open this tab in UmayWorks"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.project), \(AgentsText.tab(item))"))
        .accessibilityValue(Text(verbatim: item.detail))
        .accessibilityHint(String(localized: "agents.row.help", defaultValue: "Open this tab in UmayWorks"))
    }

    /// Totals on one line (each state's glyph and count), then each quota's
    /// gauges, scrolling if there are more quotas than the page is tall. A
    /// gauge under a quarter left turns orange and its number says so too.
    private func side(_ snapshot: AgentsSnapshot) -> some View {
        let states = [AgentState.question, .working, .done, .idle].filter { snapshot.count($0) > 0 }
        return VStack(alignment: .leading, spacing: PageTokens.s) {
            HStack(spacing: 10) {
                ForEach(states, id: \.self) { state in
                    HStack(spacing: 4) {
                        AgentStateIcon(state: state, size: 8)
                        Text(verbatim: "\(snapshot.count(state))")
                            .foregroundStyle(AgentTokens.color(state))
                    }
                    .help(AgentsText.count(state, snapshot.count(state)))
                }
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: states.map { AgentsText.count($0, snapshot.count($0)) }.joined(separator: ", ")))
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: PageTokens.s) {
                    ForEach(snapshot.quotas, id: \.title) { quota in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: quota.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(PageTokens.textPrimary)
                            ForEach(quota.gauges, id: \.label) { gauge($0) }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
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
            }
            .font(.system(size: 10).monospacedDigit())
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
        .help(gauge.tooltip ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: gauge.label))
        .accessibilityValue(Text(verbatim: String(format: String(localized: "agents.quota.a11y", defaultValue: "%lld percent left"),
                                                  Int((share * 100).rounded()))))
    }

    private func empty(running: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "terminal")
                .font(.system(size: 22))
                .foregroundStyle(PageTokens.textSecondary)
                .accessibilityHidden(true)
            Text(running
                 ? String(localized: "agents.empty.noTabs", defaultValue: "No agent tabs open")
                 : String(localized: "agents.empty.notRunning", defaultValue: "UmayWorks is not running"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PageTokens.textPrimary)
            Text(running
                 ? String(localized: "agents.empty.noTabs.detail", defaultValue: "Claude and Antigravity tabs you open in UmayWorks show up here.")
                 : String(localized: "agents.empty.notRunning.detail", defaultValue: "Open UmayWorks to see its agent tabs here."))
                .font(.system(size: 11))
                .foregroundStyle(PageTokens.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Closed ear

/// The outermost trailing ear of the closed island: a question dot or a
/// spinner with its count, and for 5 s a "started"/"finished" line. It sits
/// beyond the Caffeinate and privacy ears, and the island already includes
/// the music ears, so it never covers them. Music has priority for width:
/// while its ears are out the 150 pt flash line is skipped (it would run
/// into the status items), the dot or spinner stays.
struct AgentsClosedBadge: View {
    @ObservedObject private var monitor = AgentsMonitor.shared
    @ObservedObject private var privacy = PrivacyIndicatorMonitor.shared
    @ObservedObject private var caffeinate = CaffeinateService.shared
    @Default(.agentsTabEnabled) private var enabled
    let isClosed: Bool
    let height: CGFloat
    let musicEarsOut: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let content = AgentEarContent(snapshot: monitor.snapshot, flash: musicEarsOut ? nil : monitor.flash)
        let shown = isClosed && height > 0 && enabled && content != nil
        let inner = (caffeinate.isActive ? CaffeinateClosedBadge.width(height: height) : 0)
            + (privacy.usage.isActive ? PrivacyClosedEar.width : 0)
        ZStack {
            if shown, let content {
                AgentsClosedEar(content: content, height: height, innerWidth: inner)
                    .transition(.ear(inward: -(inner + AgentsClosedEar.width(content, height: height)), reduce: reduceMotion))
            }
        }
        .animation(UmbarMotion.ear(reduce: reduceMotion), value: shown)
        .animation(UmbarMotion.ear(reduce: reduceMotion), value: inner)
        .animation(UmbarMotion.ear(reduce: reduceMotion), value: content)
    }
}

/// What the ear says. Nil when there is nothing worth a glance.
enum AgentEarContent: Equatable {
    case flash(project: String, text: String, state: AgentState)
    case question(Int)
    case working(Int)

    init?(snapshot: AgentsSnapshot?, flash: AgentsMonitor.ShownFlash?) {
        guard let snapshot else { return nil }
        if let flash {
            self = .flash(project: flash.item.project, text: flash.text, state: flash.item.state)
        } else if snapshot.count(.question) > 0 {
            self = .question(snapshot.count(.question))
        } else if snapshot.count(.working) > 0 {
            self = .working(snapshot.count(.working))
        } else {
            return nil
        }
    }
}

struct AgentsClosedEar: View {
    let content: AgentEarContent
    let height: CGFloat
    /// Width of the trailing ears already out; this one's black runs under them.
    let innerWidth: CGFloat

    static func width(_ content: AgentEarContent, height: CGFloat) -> CGFloat {
        switch content {
        case .flash: 150
        case .question, .working: max(34, height + 8)
        }
    }

    var body: some View {
        let width = Self.width(content, height: height)
        let total = innerWidth + width
        HStack(spacing: 4) {
            switch content {
            case .flash(let project, let text, let state):
                AgentStateIcon(state: state, size: 8)
                Text(verbatim: project)
                    .foregroundStyle(PageTokens.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(verbatim: text)
                    .foregroundStyle(AgentTokens.color(state))
                    .lineLimit(1)
                    .fixedSize()
            case .question(let n):
                AgentStateIcon(state: .question, size: 8)
                Text(verbatim: "\(n)").foregroundStyle(AgentTokens.question)
            case .working(let n):
                AgentStateIcon(state: .working, size: 8)
                Text(verbatim: "\(n)").foregroundStyle(AgentTokens.working)
            }
        }
        .font(.system(size: 10, weight: .semibold).monospacedDigit())
        .padding(.horizontal, 6)
        .frame(width: width, height: height, alignment: .leading)
        .frame(width: total, alignment: .trailing)
        .background(.black, in: UnevenRoundedRectangle(bottomTrailingRadius: 8, topTrailingRadius: 0))
        .offset(x: total)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    private var accessibility: Text {
        switch content {
        case .flash(let project, let text, _): Text(verbatim: "\(project) \(text)")
        case .question(let n): Text(verbatim: AgentsText.count(.question, n))
        case .working(let n): Text(verbatim: AgentsText.count(.working, n))
        }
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
                                defaultValue: "Shows the agent tabs open in UmayWorks, and beside the closed notch which ones are asking or working. It only reads what UmayWorks publishes; nothing is sent anywhere."))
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
