//
//  ToolsPage.swift
//  boringNotch
//
//  Araçlar: the quick toggles on one line, then one tile per tool
//  (Caffeinate, time card, eye break). These used to sit in the header
//  and on Şimdi; each now has room to show its state in words. The time
//  card switches between the focus timer, a countdown and a stopwatch
//  (F25): a fourth tile would leave each ~128 pt inside, too narrow for
//  Caffeinate's duration chips or the focus timer's running controls.
//

import Defaults
import SwiftUI

struct ToolsPage: View {
    @Default(.quickTogglesEnabled) private var togglesOn
    @Default(.caffeinateEnabled) private var caffeinateOn
    @Default(.focusTimerEnabled) private var focusOn
    @Default(.timerEnabled) private var timerOn
    @Default(.eyeBreakEnabled) private var eyeBreakOn
    @Default(.btBatteryEnabled) private var btBatteryOn
    @Default(.displayBrightnessEnabled) private var brightnessOn
    /// The brightness sliders have the toggles' line; reset on leaving.
    @State private var brightnessOpen = false
    #if DEBUG
    /// The frame renderer's Bluetooth devices; nil reads the monitor.
    private var btFixture: [BTBatteryDevice]?
    /// The frame renderer's time-card mode; nil reads the user's choice.
    private var timeModeFixture: TimeToolMode?

    /// `brightnessOpen`: the frame renderer's sliders-open state.
    init(btFixture: [BTBatteryDevice]? = nil, timeModeFixture: TimeToolMode? = nil, brightnessOpen: Bool = false) {
        self.btFixture = btFixture
        self.timeModeFixture = timeModeFixture
        _brightnessOpen = State(initialValue: brightnessOpen)
    }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: PageTokens.tileGap) {
            if togglesOn || btBatteryOn {
                // F24 batteries sit with the Bluetooth tile they belong to,
                // tighter than the gap to the tool tiles below.
                VStack(alignment: .leading, spacing: 4) {
                    if togglesOn { togglesLine }
                    if btBatteryOn { btBatteryStrip }
                }
            }
            if brightnessOn && !togglesOn { DisplayBrightnessStrip() }
            if caffeinateOn || focusOn || timerOn || eyeBreakOn {
                // One tile per tool, filling what the toggle rows leave, so
                // the controls sit on the page's bottom edge like every page.
                HStack(alignment: .top, spacing: PageTokens.tileGap) {
                    if caffeinateOn { CaffeinateTile().pageTile() }
                    if focusOn || timerOn { timeTile.pageTile() }
                    if eyeBreakOn { EyeBreakTile().pageTile() }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onDisappear { brightnessOpen = false }
    }

    /// Quick toggles with the brightness chip at the end, or the sliders in
    /// their place. No extra line: the page is at the panel's height limit.
    @ViewBuilder
    private var togglesLine: some View {
        if brightnessOn && brightnessOpen {
            DisplayBrightnessStrip { brightnessOpen = false }
                .transition(.opacity)
        } else {
            HStack(spacing: 8) {
                QuickTogglesRow()
                if brightnessOn { DisplayBrightnessChip { brightnessOpen = true } }
            }
            .transition(.opacity)
        }
    }
}

extension ToolsPage {
    @ViewBuilder
    private var timeTile: some View {
        #if DEBUG
        TimeToolTile(modeFixture: timeModeFixture)
        #else
        TimeToolTile()
        #endif
    }

    @ViewBuilder
    private var btBatteryStrip: some View {
        #if DEBUG
        if let btFixture { BTBatteryStrip(fixture: btFixture) } else { BTBatteryStrip() }
        #else
        BTBatteryStrip()
        #endif
    }
}

/// A tool's tile: glyph and name, one status line, controls at the bottom.
/// `active` tints the glyph amber; the status line always says the same
/// thing in words, so colour is never the only signal.
///
/// `accessory` sits at the trailing end of the title row (the time card's
/// mode switch); `statusView` replaces the status line with a view when a tool
/// needs a control there instead of words.
struct ToolTile<Controls: View, Accessory: View, Status: View>: View {
    let symbol: String
    let title: String
    let status: String
    var statusTint: Color = PageTokens.textSecondary
    var active = false
    let accessory: () -> Accessory
    let statusView: () -> Status
    let controls: () -> Controls

    init(symbol: String, title: String, status: String,
         statusTint: Color = PageTokens.textSecondary, active: Bool = false,
         @ViewBuilder accessory: @escaping () -> Accessory,
         @ViewBuilder statusView: @escaping () -> Status,
         @ViewBuilder controls: @escaping () -> Controls) {
        self.symbol = symbol
        self.title = title
        self.status = status
        self.statusTint = statusTint
        self.active = active
        self.accessory = accessory
        self.statusView = statusView
        self.controls = controls
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(PageTokens.sectionTitle)
                    .foregroundStyle(active ? PageTokens.live : PageTokens.textSecondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(title)
                    .font(PageTokens.sectionTitle)
                    .foregroundStyle(PageTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                if Accessory.self != EmptyView.self {
                    Spacer(minLength: 4)
                    accessory()
                }
            }
            .frame(height: 24)
            if Status.self == EmptyView.self {
                Text(status)
                    .font(PageTokens.body.monospacedDigit())
                    .foregroundStyle(statusTint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                statusView()
            }
            Spacer(minLength: 0)
            controls()
        }
        .padding(.horizontal, PageTokens.m)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension ToolTile where Accessory == EmptyView, Status == EmptyView {
    init(symbol: String, title: String, status: String,
         statusTint: Color = PageTokens.textSecondary, active: Bool = false,
         @ViewBuilder controls: @escaping () -> Controls) {
        self.init(symbol: symbol, title: title, status: status, statusTint: statusTint, active: active,
                  accessory: { EmptyView() }, statusView: { EmptyView() }, controls: controls)
    }
}

struct EyeBreakTile: View {
    @ObservedObject private var manager = EyeBreakManager.shared
    @Default(.eyeBreakIntervalMinutes) private var interval

    var body: some View {
        ToolTile(symbol: "eye", title: String(localized: "Eye break"), status: status, active: isPrompting) {
            HStack(spacing: 4) {
                intervalButton(increase: false)
                Text("\(interval) min")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(PageTokens.textPrimary)
                    .frame(minWidth: 44)
                    .accessibilityLabel(Text("Remind every"))
                    .accessibilityValue(Text("\(interval) min"))
                intervalButton(increase: true)
                if case .snoozed = manager.phase {
                    Button(String(localized: "eyebreak.skip", defaultValue: "Skip")) { manager.skip() }
                        .buttonStyle(PageButtonStyle())
                }
            }
        }
    }

    private func intervalButton(increase: Bool) -> some View {
        let label = increase ? String(localized: "timer.help.longer", defaultValue: "Longer")
                             : String(localized: "timer.help.shorter", defaultValue: "Shorter")
        return Button {
            interval = min(60, max(5, interval + (increase ? 5 : -5)))
        } label: {
            Image(systemName: increase ? "plus" : "minus")
        }
        .buttonStyle(PageButtonStyle())
        .disabled(increase ? interval >= 60 : interval <= 5)
        .accessibilityLabel(label)
        .help(label)
    }

    private var isPrompting: Bool {
        if case .prompting = manager.phase { return true }
        return false
    }

    private var status: String {
        switch manager.phase {
        case .counting:
            return String(format: String(localized: "tools.eyeBreak.every", defaultValue: "Every %lld min of screen time"), interval)
        case .prompting:
            return String(localized: "tools.eyeBreak.now", defaultValue: "Break time")
        case .snoozed(let until):
            return String(format: String(localized: "tools.eyeBreak.snoozed", defaultValue: "Snoozed until %@"),
                          until.formatted(date: .omitted, time: .shortened))
        }
    }
}
