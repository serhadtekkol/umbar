//
//  boringNotchApp.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan  Goswami  on 02/08/24.
//

import Combine
import Defaults
import KeyboardShortcuts
import os
import SwiftUI

@main
struct DynamicNotchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Default(.menubarIcon) var showMenuBarIcon
    @Environment(\.openWindow) var openWindow

    init() {
        // Before any other code reads or writes a default: tells a fresh
        // install from an existing one (K13, #93).
        DefaultsMigration.apply()
    }

    var body: some Scene {
        MenuBarExtra("umbar", image: "MenuBarIcon", isInserted: $showMenuBarIcon) {
            // AC-1.20: the keyboard and VoiceOver way in (Ctrl-F8 reaches the
            // menu bar extras). First item, with the panel shortcut shown.
            Button("Open panel") {
                DispatchQueue.main.async {
                    appDelegate.openPanelFromKeyboard(source: .menu)
                }
            }
            .keyboardShortcut(.toggleNotchOpen)
            Divider()
            Button("Settings") {
                DispatchQueue.main.async {
                    SettingsWindowController.shared.showWindow()
                }
            }
            .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
            Divider()
            Button("Restart umbar") {
                ApplicationRelauncher.restart()
            }
            Button("Quit", role: .destructive) {
                NSApplication.shared.terminate(self)
            }
            .keyboardShortcut(KeyEquivalent("Q"), modifiers: .command)
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var windows: [String: NSWindow] = [:] // UUID -> NSWindow
    var viewModels: [String: BoringViewModel] = [:] // UUID -> BoringViewModel
    var window: NSWindow?
    let vm: BoringViewModel = .init()
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    var whatsNewWindow: NSWindow?
    var timer: Timer?
    private var previousScreens: [NSScreen]?
    private var onboardingWindowController: NSWindowController?
    private var screenLockedObserver: Any?
    private var screenUnlockedObserver: Any?
    private var windowScreenDidChangeObserver: Any?
    private var dragDetectors: [String: DragDetector] = [:] // UUID -> DragDetector

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        ClipboardHistoryModel.shared.flush()
        NotificationCenter.default.removeObserver(self)
        if let observer = screenLockedObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            screenLockedObserver = nil
        }
        if let observer = screenUnlockedObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            screenUnlockedObserver = nil
        }
        MusicManager.shared.destroy()
        cleanupDragDetectors()
        cleanupWindows()
        XPCHelperClient.shared.stopMonitoringAccessibilityAuthorization()
    }

    /// The notch never appears on the lock screen (F13 was cut, K6): its
    /// windows are torn down on lock and rebuilt on unlock, so nothing it
    /// shows can sit over the lock screen or SecurityAgent prompts.
    @MainActor
    func onScreenLocked(_ notification: Notification) {
        cleanupWindows()
    }

    @MainActor
    func onScreenUnlocked(_ notification: Notification) {
        adjustWindowPosition(changeAlpha: true)
    }

    private func cleanupWindows(shouldInvert: Bool = false) {
        let shouldCleanupMulti = shouldInvert ? !Defaults[.showOnAllDisplays] : Defaults[.showOnAllDisplays]
        
        if shouldCleanupMulti {
            windows.values.forEach { window in
                window.close()
                NotchSpaceManager.shared.notchSpace.windows.remove(window)
            }
            windows.removeAll()
            viewModels.values.forEach { MirrorCamera.shared.panelWentAway($0) }
            viewModels.removeAll()
        } else if let window = window {
            window.close()
            NotchSpaceManager.shared.notchSpace.windows.remove(window)
            MirrorCamera.shared.panelWentAway(vm)
            if let obs = windowScreenDidChangeObserver {
                NotificationCenter.default.removeObserver(obs)
                windowScreenDidChangeObserver = nil
            }
            self.window = nil
        }
    }

    private func cleanupDragDetectors() {
        dragDetectors.values.forEach { detector in
            detector.stopMonitoring()
        }
        dragDetectors.removeAll()
    }

    private func setupDragDetectors() {
        cleanupDragDetectors()

        guard Defaults[.expandedDragDetection] else { return }

        if Defaults[.showOnAllDisplays] {
            for screen in NSScreen.screens {
                setupDragDetectorForScreen(screen)
            }
        } else {
            let preferredScreen: NSScreen? = window?.screen
                ?? NSScreen.screen(withUUID: coordinator.selectedScreenUUID)
                ?? NSScreen.main

            if let screen = preferredScreen {
                setupDragDetectorForScreen(screen)
            }
        }
    }

    private func setupDragDetectorForScreen(_ screen: NSScreen) {
        guard let uuid = screen.displayUUID else { return }
        
        let screenFrame = screen.frame
        let notchHeight = openNotchSize.height
        let notchWidth = openNotchSize.width
        
        // Create notch region at the top-center of the screen where an open notch would occupy
        let notchRegion = CGRect(
            x: screenFrame.midX - notchWidth / 2,
            y: screenFrame.maxY - notchHeight,
            width: notchWidth,
            height: notchHeight
        )
        
        let detector = DragDetector(notchRegion: notchRegion)
        
        detector.onDragEntersNotchRegion = { [weak self] in
            Task { @MainActor in
                self?.handleDragEntersNotchRegion(onScreen: screen)
            }
        }
        
        dragDetectors[uuid] = detector
        detector.startMonitoring()
    }

    private func handleDragEntersNotchRegion(onScreen screen: NSScreen) {
        guard let uuid = screen.displayUUID else { return }
        
        if Defaults[.showOnAllDisplays], let viewModel = viewModels[uuid] {
            viewModel.open()
            coordinator.currentView = .shelf
        } else if !Defaults[.showOnAllDisplays], let windowScreen = window?.screen, screen == windowScreen {
            vm.open()
            coordinator.currentView = .shelf
        }
    }

    private func createBoringNotchWindow(for screen: NSScreen, with viewModel: BoringViewModel) -> NSWindow {
        let rect = NSRect(x: 0, y: 0, width: windowSize.width, height: windowSize.height)
        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow]
        
        let window = BoringNotchSkyLightWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        window.viewModel = viewModel
        window.onSelectPage = { [weak self] page in
            self?.selectPage(page)
        }

        window.contentView = NSHostingView(
            rootView: ContentView()
                .environmentObject(viewModel)
        )

        window.orderFrontRegardless()
        NotchSpaceManager.shared.notchSpace.windows.insert(window)

        // Observe when the window's screen changes so we can update drag detectors
        windowScreenDidChangeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: window,
            queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.setupDragDetectors()
                }
        }
        return window
    }

    @MainActor
    private func positionWindow(_ window: NSWindow, on screen: NSScreen, changeAlpha: Bool = false) {
        if changeAlpha {
            window.alphaValue = 0
        }

        let screenFrame = screen.frame
        window.setFrameOrigin(
            NSPoint(
                x: screenFrame.origin.x + (screenFrame.width / 2) - window.frame.width / 2,
                y: screenFrame.origin.y + screenFrame.height - window.frame.height
            ))
        window.alphaValue = 1
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if PanelPageRenderer.runIfRequested() { return }
        if MotionFrameRenderer.runIfRequested() { return }
        if TypefaceRenderer.runIfRequested() { return }
        #endif
        EyeBreakManager.shared.start()
        HUDAccessCard.shared.start()
        LiveActivityCenter.shared.start()
        BTBatteryMonitor.shared.start()
        HeadphoneConnectMonitor.shared.start()
        NetMonitor.shared.start()
        SysMonitor.shared.start()
        // F21: follows Settings > Shelf > Clipboard (on by default).
        ClipboardHistoryModel.shared.activate()
        PrivacyIndicatorMonitor.shared.start()
        // Never prompts; with the setting off it does not touch AVFoundation.
        MirrorCamera.shared.start()
        EdgeGlowAudioCoordinator.shared.start()
        ScreenEdgeGlowController.shared.start()
        // F16: new screenshots land on the shelf; briefly show the shelf
        // without taking focus, and put the notch back unless the user is in it.
        ScreenshotShelfController.shared.start { [weak self] in
            guard let self, self.vm.notchState == .closed else { return }
            self.vm.open()
            self.coordinator.currentView = .shelf
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, !self.vm.isMouseHovering() else { return }
                self.vm.close()
            }
        }
        // A UmayWorks tab that starts asking shows Ajanlar for a few seconds,
        // the screenshot pattern above: only from a closed panel, no sound,
        // and it stays open while the pointer is on it.
        AgentsMonitor.shared.onNewQuestion = { [weak self] _ in
            guard let self, Defaults[.agentsOpenOnQuestion], self.vm.notchState == .closed,
                  // UmayWorks in front: the user can already see the question.
                  NSWorkspace.shared.frontmostApplication?.processIdentifier != AgentsMonitor.shared.snapshot?.pid
            else { return }
            self.vm.open()
            self.coordinator.currentView = .agents
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.vm.notchState == .open, self.coordinator.currentView == .agents,
                      !self.vm.isMouseHovering(), !PanelKeyController.shared.isKey(self.vm) else { return }
                self.vm.close()
            }
        }
        AgentsMonitor.shared.start()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenConfigurationDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            forName: Notification.Name.selectedScreenChanged, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                self?.adjustWindowPosition(changeAlpha: true)
                self?.setupDragDetectors()
            }
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.notchHeightChanged, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                self?.adjustWindowPosition()
                self?.setupDragDetectors()
            }
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.automaticallySwitchDisplayChanged, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self = self, let window = self.window else { return }
            Task { @MainActor in
                window.alphaValue = self.coordinator.selectedScreenUUID == self.coordinator.preferredScreenUUID ? 1 : 0
            }
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.showOnAllDisplaysChanged, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.cleanupWindows(shouldInvert: true)
                self.adjustWindowPosition(changeAlpha: true)
                self.setupDragDetectors()
            }
        }

        NotificationCenter.default.addObserver(
            forName: Notification.Name.expandedDragDetectionChanged, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                self?.setupDragDetectors()
            }
        }

        // Use closure-based observers for DistributedNotificationCenter and keep tokens for removal
        screenLockedObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(rawValue: "com.apple.screenIsLocked"),
            object: nil, queue: .main) { [weak self] notification in
                Task { @MainActor in
                    self?.onScreenLocked(notification)
                }
        }

        screenUnlockedObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(rawValue: "com.apple.screenIsUnlocked"),
            object: nil, queue: .main) { [weak self] notification in
                Task { @MainActor in
                    self?.onScreenUnlocked(notification)
                }
        }

        KeyboardShortcuts.onKeyDown(for: .toggleSneakPeek) { [weak self] in
            guard let self = self else { return }
            if Defaults[.sneakPeekStyles] == .inline {
                let newStatus = !self.coordinator.expandingView.show
                self.coordinator.toggleExpandingView(status: newStatus, type: .music)
            } else {
                self.coordinator.toggleSneakPeek(
                    status: !self.coordinator.sneakPeek.show,
                    type: .music,
                    duration: 3.0
                )
            }
        }

        KeyboardShortcuts.onKeyDown(for: .toggleNotchOpen) { [weak self] in
            // Opened from the keyboard, the panel takes the keyboard and stays
            // until Esc, an outside click or this shortcut again. Upstream
            // closed it after 3 s, before a keyboard or VoiceOver user could
            // reach anything in it (Can B1, AC-1.18).
            self?.handlePanelShortcut()
        }

        if !Defaults[.showOnAllDisplays] {
            let viewModel = self.vm
            let window = createBoringNotchWindow(
                for: NSScreen.main ?? NSScreen.screens.first!, with: viewModel)
            self.window = window
            adjustWindowPosition(changeAlpha: true)
        } else {
            adjustWindowPosition(changeAlpha: true)
        }

        setupDragDetectors()

        #if DEBUG
        runKeyPanelProbeIfRequested()
        AudioLevelMonitor.runProbeIfRequested()
        #endif

        // No launch ever plays a sound, onboarding included (card #76).
        if coordinator.firstLaunch {
            DispatchQueue.main.async {
                self.showOnboardingWindow()
            }
        }

        previousScreens = NSScreen.screens
    }

    func deviceHasNotch() -> Bool {
        if #available(macOS 12.0, *) {
            for screen in NSScreen.screens {
                if screen.safeAreaInsets.top > 0 {
                    return true
                }
            }
        }
        return false
    }

    @objc func screenConfigurationDidChange() {
        let currentScreens = NSScreen.screens

        let screensChanged =
            currentScreens.count != previousScreens?.count
            || Set(currentScreens.compactMap { $0.displayUUID })
                != Set(previousScreens?.compactMap { $0.displayUUID } ?? [])
            || Set(currentScreens.map { $0.frame }) != Set(previousScreens?.map { $0.frame } ?? [])

        previousScreens = currentScreens

        if screensChanged {
            DispatchQueue.main.async { [weak self] in
                self?.cleanupWindows()
                self?.adjustWindowPosition()
                self?.setupDragDetectors()
            }
        }
    }

    @objc func adjustWindowPosition(changeAlpha: Bool = false) {
        if Defaults[.showOnAllDisplays] {
            let currentScreenUUIDs = Set(NSScreen.screens.compactMap { $0.displayUUID })

            // Remove windows for screens that no longer exist
            for uuid in windows.keys where !currentScreenUUIDs.contains(uuid) {
                if let window = windows[uuid] {
                    window.close()
                    NotchSpaceManager.shared.notchSpace.windows.remove(window)
                    windows.removeValue(forKey: uuid)
                    // Closing the window may not run the tile's
                    // onDisappear; without this the camera could keep
                    // running for a display that is gone (Muhittin L3).
                    if let viewModel = viewModels.removeValue(forKey: uuid) {
                        MirrorCamera.shared.panelWentAway(viewModel)
                    }
                }
            }

            // Create or update windows for all screens
            for screen in NSScreen.screens {
                guard let uuid = screen.displayUUID else { continue }
                
                if windows[uuid] == nil {
                    let viewModel = BoringViewModel(screenUUID: uuid)
                    let window = createBoringNotchWindow(for: screen, with: viewModel)

                    windows[uuid] = window
                    viewModels[uuid] = viewModel
                }

                if let window = windows[uuid], let viewModel = viewModels[uuid] {
                    positionWindow(window, on: screen, changeAlpha: changeAlpha)

                    if viewModel.notchState == .closed {
                        viewModel.close()
                    }
                }
            }
        } else {
            let selectedScreen: NSScreen

            if let preferredScreen = NSScreen.screen(withUUID: coordinator.preferredScreenUUID ?? "") {
                coordinator.selectedScreenUUID = coordinator.preferredScreenUUID ?? ""
                selectedScreen = preferredScreen
            } else if Defaults[.automaticallySwitchDisplay], let mainScreen = NSScreen.main,
                      let mainUUID = mainScreen.displayUUID {
                coordinator.selectedScreenUUID = mainUUID
                selectedScreen = mainScreen
            } else {
                if let window = window {
                    window.alphaValue = 0
                }
                return
            }

            vm.screenUUID = selectedScreen.displayUUID
            vm.notchSize = getClosedNotchSize(screenUUID: selectedScreen.displayUUID)

            if window == nil {
                window = createBoringNotchWindow(for: selectedScreen, with: vm)
            }

            if let window = window {
                positionWindow(window, on: selectedScreen, changeAlpha: changeAlpha)

                if vm.notchState == .closed {
                    vm.close()
                }
            }
        }
    }

    // MARK: - Keyboard access to the panel (Can B1, #98)

    /// The notch window the keyboard should act on: with a notch on every
    /// display, the one under the pointer (upstream's rule for the shortcut);
    /// otherwise the single notch window.
    private func keyboardTargetWindow() -> BoringNotchSkyLightWindow? {
        if Defaults[.showOnAllDisplays] {
            let mouseLocation = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
            if let uuid = screen?.displayUUID, let window = windows[uuid] as? BoringNotchSkyLightWindow {
                return window
            }
            return windows.values.first as? BoringNotchSkyLightWindow
        }
        return window as? BoringNotchSkyLightWindow
    }

    @MainActor
    private func handlePanelShortcut() {
        guard let target = keyboardTargetWindow() else { return }
        PanelKeyController.shared.handleShortcut(for: target)
    }

    /// "Open panel" in the menu bar extra (AC-1.20). Opens and takes the
    /// keyboard; it never closes the panel, unlike the shortcut.
    @MainActor
    func openPanelFromKeyboard(source: PanelOpenSource) {
        guard let target = keyboardTargetWindow() else { return }
        PanelKeyController.shared.open(target, from: source)
    }

    /// ⌘1…⌘7 in a key panel (AC-1.19). A page whose feature is off does
    /// nothing; the window has already consumed the key, so it does not
    /// reach the app behind.
    @MainActor
    private func selectPage(_ page: PanelPage) {
        guard let tab = PanelTab.available.first(where: { $0.page == page }) else { return }
        coordinator.currentView = tab.view
    }

    #if DEBUG
    /// QA aid for #98: with `-UmbarKeyPanelProbe YES` on the command line, a
    /// Debug build opens the panel the way "Open panel" does, logs whether it
    /// is key, closes it the way Esc does, and logs again (category
    /// "PanelKeyProbe"). Lets the key-window part of AC-1.18 be checked over
    /// SSH without sending keystrokes or clicks. Never compiled into Release.
    private func runKeyPanelProbeIfRequested() {
        guard UserDefaults.standard.bool(forKey: "UmbarKeyPanelProbe") else { return }
        let probeLog = Logger(subsystem: "umbar", category: "PanelKeyProbe")
        func report(_ step: String) {
            let target = keyboardTargetWindow()
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil"
            probeLog.notice("""
                \(step, privacy: .public): notchState=\(String(describing: target?.viewModel?.notchState), privacy: .public) \
                isKeyWindow=\(target?.isKeyWindow ?? false, privacy: .public) \
                canBecomeKey=\(target?.canBecomeKey ?? false, privacy: .public) \
                NSApp.keyWindowIsPanel=\(NSApp.keyWindow === target, privacy: .public) \
                appActive=\(NSApp.isActive, privacy: .public) frontmost=\(front, privacy: .public)
                """)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            report("before")
            openPanelFromKeyboard(source: .menu)
            try? await Task.sleep(for: .seconds(2))
            report("afterOpen")
            if let target = keyboardTargetWindow() {
                PanelKeyController.shared.close(target)
            }
            try? await Task.sleep(for: .seconds(2))
            report("afterClose")
        }
    }
    #endif

    @objc func togglePopover(_ sender: Any?) {
        if window?.isVisible == true {
            window?.orderOut(nil)
        } else {
            window?.orderFrontRegardless()
        }
    }

    @objc func showMenu() {
        statusItem?.menu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc func quitAction() {
        NSApplication.shared.terminate(self)
    }

    private func showOnboardingWindow(step: OnboardingStep = .welcome) {
        if onboardingWindowController == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 600),
                styleMask: [.titled, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.center()
            window.title = "Onboarding"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.contentView = NSHostingView(
                rootView: OnboardingView(
                    step: step,
                    onFinish: {
                        window.orderOut(nil)
//                        NSApp.setActivationPolicy(.accessory)
                        window.close()
                        NSApp.deactivate()
                    },
                    onOpenSettings: {
                        window.close()
                        SettingsWindowController.shared.showWindow()
                    }
                ))
            window.isRestorable = false
            window.identifier = NSUserInterfaceItemIdentifier("OnboardingWindow")

            onboardingWindowController = NSWindowController(window: window)
        }

//        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindowController?.window?.makeKeyAndOrderFront(nil)
        onboardingWindowController?.window?.orderFrontRegardless()
    }
}

extension Notification.Name {
    static let selectedScreenChanged = Notification.Name("SelectedScreenChanged")
    static let notchHeightChanged = Notification.Name("NotchHeightChanged")
    static let showOnAllDisplaysChanged = Notification.Name("showOnAllDisplaysChanged")
    static let automaticallySwitchDisplayChanged = Notification.Name("automaticallySwitchDisplayChanged")
    static let expandedDragDetectionChanged = Notification.Name("expandedDragDetectionChanged")
}

extension CGRect: @retroactive Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(origin.x)
        hasher.combine(origin.y)
        hasher.combine(size.width)
        hasher.combine(size.height)
    }

    public static func == (lhs: CGRect, rhs: CGRect) -> Bool {
        return lhs.origin == rhs.origin && lhs.size == rhs.size
    }
}
