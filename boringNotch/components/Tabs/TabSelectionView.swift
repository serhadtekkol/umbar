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

    private static let inset: CGFloat = 2
    /// The bar's own height: a tab plus the inset around the row.
    static let height: CGFloat = TabButton.height + 2 * inset

    /// The page actually shown: Şimdi stands in for a page that was turned off.
    private var shownView: NotchViews {
        PanelTab.isOn(coordinator.currentView) ? coordinator.currentView : .home
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A wide notch (a scaled "More Space" display: 254 pt on the 13"
        // Air) leaves too little room left of it for a named selected tab;
        // then the tabs tighten, and only as a last resort the selected tab
        // drops its label and keeps the capsule.
        ViewThatFits(in: .horizontal) {
            bar(showsLabel: true, compact: false)
            bar(showsLabel: true, compact: true)
            bar(showsLabel: false, compact: true)
        }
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

    private func bar(showsLabel: Bool, compact: Bool) -> some View {
        // No gap between tabs: the icon-only tabs already carry their own
        // 7 pt inset, and the room goes to the selected tab's padding.
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                TabButton(tab: tab, selected: tab.view == shownView, showsLabel: showsLabel, compact: compact) {
                    select(tab.view)
                }
            }
        }
        // Any change of the selected tab moves the capsule, widens the new
        // tab and slides the neighbours on one spring, including the ⌘1…⌘7
        // shortcuts, which set the page without an animation of their own.
        .animation(UmbarMotion.tab(reduce: reduceMotion), value: shownView)
        .padding(.vertical, Self.inset)
        // Never squeezed: a compressed bar ate the selected tab's padding.
        .fixedSize()
    }

    private func select(_ view: NotchViews) {
        withAnimation(UmbarMotion.tab(reduce: reduceMotion)) {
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
    BoringHeader().environmentObject(BoringViewModel())
}
