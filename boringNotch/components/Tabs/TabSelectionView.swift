//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import Defaults
import SwiftUI

struct TabSelectionView: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @EnvironmentObject var vm: BoringViewModel
    /// Keyboard focus on the tab group. A keyboard opening (shortcut, menu)
    /// puts it here so the selected tab is the first thing the keyboard and
    /// VoiceOver reach (AC-1.18, AC-1.21). ←/→ move between tabs (AC-1.19).
    @FocusState private var tabGroupFocused: Bool

    // Read so the bar redraws when a page's feature is switched in Settings
    // while the panel is open; `PanelTab.available` reads the same keys.
    @Default(.boringShelf) private var shelfOn
    @Default(.showCalendar) private var calendarOn
    @Default(.netMonitorEnabled) private var networkOn
    @Default(.sysMonitorEnabled) private var systemOn
    @Default(.quickTogglesEnabled) private var togglesOn
    @Default(.caffeinateEnabled) private var caffeinateOn
    @Default(.focusTimerEnabled) private var focusOn
    @Default(.eyeBreakEnabled) private var eyeBreakOn
    @Default(.mirrorEnabled) private var mirrorOn
    @Default(.agentsTabEnabled) private var agentsOn

    private var tabs: [PanelTab] { PanelTab.available }

    @Default(.settingsIconInNotch) private var showSettings
    @Default(.clipboardHistoryEnabled) private var clipboardOn
    @Default(.timerEnabled) private var timerOn
    @Default(.btBatteryEnabled) private var batteriesOn
    @Default(.displayBrightnessEnabled) private var brightnessOn
    @Namespace private var selection

    /// The page actually shown: Şimdi stands in for a page that was turned off.
    private var shownView: NotchViews {
        PanelTab.isOn(coordinator.currentView) ? coordinator.currentView : .home
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                TabButton(tab: tab, selected: tab.view == shownView, selection: selection) {
                    select(tab.view)
                }
            }
            if showSettings {
                Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 16)
                    .padding(.horizontal, 4)
                    .accessibilityHidden(true)
                Button {
                    SettingsWindowController.shared.showWindow()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(PageTokens.textSecondary)
                        .frame(width: 36, height: TabButton.height)
                        .contentShape(Capsule())
                }
                .buttonStyle(IslandPressStyle())
                .help("Settings")
                .accessibilityLabel("Settings")
            }
        }
        .padding(4)
        .frame(height: PanelLayout.switcherHeight)
        .fixedSize()
        .background(Color.black.opacity(0.91), in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
        .animation(reduceMotion ? nil : UmbarMotion.tab(reduce: false), value: shownView)
        // System focus ring (design-language §3.1 `island.focus`), not a drawn one.
        .focusable()
        .focused($tabGroupFocused)
        .onKeyPress(.leftArrow) { moveSelection(by: -1) }
        .onKeyPress(.rightArrow) { moveSelection(by: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "panel.tabs.a11y", defaultValue: "Pages"))
        .onAppear {
            // The tabs are built when the panel opens, which can be after the
            // notification below was posted.
            if PanelKeyController.shared.isKey(vm) { tabGroupFocused = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .panelDidTakeKeyboard)) { note in
            guard (note.object as? BoringViewModel) === vm else { return }
            tabGroupFocused = true
        }
    }

    private func select(_ view: NotchViews) {
        withAnimation(reduceMotion ? nil : UmbarMotion.tab(reduce: false)) {
            coordinator.currentView = view
        }
    }

    private func moveSelection(by step: Int) -> KeyPress.Result {
        guard let index = tabs.firstIndex(where: { $0.view == shownView }) else { return .ignored }
        let next = index + step
        guard tabs.indices.contains(next) else { return .handled }
        select(tabs[next].view)
        return .handled
    }
}

#Preview {
    TabSelectionView().environmentObject(BoringViewModel())
}
