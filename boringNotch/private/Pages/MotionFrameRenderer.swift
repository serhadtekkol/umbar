//
//  MotionFrameRenderer.swift
//  boringNotch
//
//  Debug-only: `-UmbarRenderMotion <dir>` plays island animations in an
//  off-screen window and writes PNG key frames of them, then quits. There is
//  no screen recording on the build machine, so this is how a motion change
//  is looked at frame by frame. Never compiled into Release.
//
//  Frames, at each of `times` after the change:
//    tab-<to>-<notch>-<ms>.png   the tab bar switching to <to> from its left
//                                neighbour (from the right one for the first tab)
//    open-<notch>-<ms>.png       the whole island opening, music playing
//    close-<notch>-<ms>.png      and closing again
//    page-<notch>-<ms>.png       the open panel going Şimdi → Takvim
//    pages-<from>-<to>-<how>-<notch>-<ms>.png  the whole island changing
//                                page (Şimdi → Raf, Raf → Şimdi, Ağ → Araçlar;
//                                how: click = tab bar, key = ⌘1…⌘7 with no
//                                animation of its own, reduce = Reduce
//                                Motion); pages-open-<notch>-<ms>.png the
//                                open it starts from. `-UmbarRenderMotionOnly
//                                tabs` renders these alone.
//    wifi-arm-<ms>.png           the quick toggles row, first tap on Wi-Fi
//    wifi-off-<ms>.png           and the confirming second tap
//    wifi-on-<ms>.png            and the one-tap turn back on
//    undo-chip-in-<ms>.png       the Raf "Taşındı · Geri al" chip arriving
//    undo-chip-out-<ms>.png      and leaving on its close button
//    bt-glance-<notch>-<kind>-<ms>.png  the closed island when a Bluetooth
//                                device connects (F24), and bt-glance-out-…
//                                as it leaves after 3 s
//    headphones-<case>-<notch>-<ms>.png  the headphone connect glance
//                                widening out of the closed notch (case:
//                                pro, max-low, beats-nolevel, disconnect,
//                                late-battery, music, bare, reduce) and
//                                headphones-<case>-out-… as it folds back;
//                                headphones-static-<notch>.png  the shape at
//                                progress 0, ¼, ½, ¾ and 1
//    privacy-<state>-<notch>-<ms>.png  the camera/mic ear arriving on the
//                                closed island (state: both, camera, mic)
//    privacy-caffeinate-<notch>.png    that ear beside Caffeinate's ear
//    timer-<state>-<notch>-<ms>.png    the F25 timer ear on the closed island
//                                (countdown, stopwatch, paused, alert)
//    timer-priority-<case>-<notch>.png  focus and timer both active: only
//                                the owner's ear shows (LeadingTimeEarPolicy)
//    timer-net-<state>-<notch>.png     the network ear beside the time ear
//                                (run with -netMonitorShowInClosedNotch YES)
//    hover-near-<notch>-<ms>.png the pointer coming within reach of it
//    hover-in-<notch>-<ms>.png   the pointer arriving on the closed island
//    hover-open-<notch>-<ms>.png the hovered island opening (hint into morph)
//    hover-close-<notch>-<ms>.png  and closing, the pointer gone
//    hover-out-<notch>-<ms>.png  the pointer leaving the closed island
//    glow-…                      the edge glow; see EdgeGlowRenderer
//    screenedge-…                the screen edge glow; see ScreenEdgeGlowRenderer
//    critter-…                   the idle critter crossing; see CritterRenderer
//    drip-…                      the liquid drip under the island; see DripRenderer
//    agents-<case>-<backdrop>-<notch>-<ms>.png  an agent status arriving;
//                                -out-… settles after 5 s, -expired-… folds
//                                away after 60 s. Plain cases have no camera.
//                                music-… cases run to 3.6 s: the agent's name
//                                over the right ear, then the spectrum and
//                                its glyph again; never a row below.
//                                backdrop: the notchBackdropStyle it ran with
//                                (run again with -notchBackdropStyle frosted
//                                -notchGlassWhenClosed YES; cacheDisplay draws
//                                no blur, so glass shows its tint only)
//    music-still-<case>-<notch>-<bg>.png  the closed island playing, with the
//                                song name (case: long, short; bg: light,
//                                dark). Run with -closedSongTitleEnabled NO
//                                for the island without it.
//    music-<step>-<notch>-<ms>.png  the music ears folding on a pause and
//                                coming back on play (step: pause, play,
//                                flicker = pause then play 0.3 s later,
//                                reduce-pause, reduce-play)
//

#if DEBUG
import AppKit
import Defaults
import SwiftUI

@MainActor
enum MotionFrameRenderer {
    static let times: [Double] = [0, 0.05, 0.1, 0.2, 0.4]

    static func runIfRequested() -> Bool {
        guard let dir = UserDefaults.standard.string(forKey: "UmbarRenderMotion") else { return false }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let notches = [CGSize(width: 190, height: 37), CGSize(width: 200, height: 32), CGSize(width: 254, height: 45)]
        // `-UmbarRenderMotionOnly hover` (or `glow`, `screenedge`, `critter`, `headphones`, `drip`, `music`)
        // renders those frames alone.
        switch UserDefaults.standard.string(forKey: "UmbarRenderMotionOnly") {
        case "hover":
            notches.forEach { renderHover(notch: $0, out: out) }
            exit(0)
        case "headphones":
            notches.forEach { renderHeadphoneGlance(notch: $0, out: out) }
            exit(0)
        case "glow":
            EdgeGlowRenderer.renderMotion(to: out)
            exit(0)
        case "screenedge":
            ScreenEdgeGlowRenderer.renderMotion(to: out)
            exit(0)
        case "critter":
            CritterRenderer.renderMotion(to: out)
            exit(0)
        case "drip":
            DripRenderer.renderMotion(to: out)
            exit(0)
        case "music":
            notches.forEach { renderClosedMusic(notch: $0, out: out) }
            exit(0)
        case "agents":
            notches.forEach { renderAgentFlash(notch: $0, out: out) }
            exit(0)
        case "tabs":
            notches.forEach { renderPageChanges(notch: $0, out: out) }
            exit(0)
        default:
            break
        }
        for notch in notches {
            renderTabSwitches(notch: notch, out: out)
            renderIsland(notch: notch, out: out)
            renderBluetoothGlance(notch: notch, out: out)
            renderHeadphoneGlance(notch: notch, out: out)
            renderPrivacyEar(notch: notch, out: out)
            renderTimerEar(notch: notch, out: out)
            renderHover(notch: notch, out: out)
            renderClosedMusic(notch: notch, out: out)
            renderAgentFlash(notch: notch, out: out)
        }
        renderWiFiConfirm(out: out)
        renderUndoChip(out: out)
        EyeBreakBannerRenderer.renderMotion(to: out)
        EdgeGlowRenderer.renderMotion(to: out)
        ScreenEdgeGlowRenderer.renderMotion(to: out)
        CritterRenderer.renderMotion(to: out)
        DripRenderer.renderMotion(to: out)
        exit(0)
    }

    // MARK: Tab bar

    private static func renderTabSwitches(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let tabs = PanelTab.available
        guard tabs.count > 1 else { return }
        for (index, tab) in tabs.enumerated() {
            let from = tabs[index == 0 ? 1 : index - 1].view
            let vm = fixtureViewModel(notch: notch)
            vm.open()
            BoringViewCoordinator.shared.currentView = from

            let header = PanelLayout.switcherHeight + 16
            let root = TabSelectionView()
                .frame(width: openNotchSize.width, height: header)
                .background(Color(white: 0.85))
                .environmentObject(vm)
                .environment(\.colorScheme, .dark)

            play(root, size: NSSize(width: openNotchSize.width, height: header), change: {
                withAnimation(UmbarMotion.tab()) { BoringViewCoordinator.shared.currentView = tab.view }
            }, name: { ms in out.appendingPathComponent("tab-\(tab.view)-\(tag)-\(ms).png") })
        }
    }

    // MARK: Whole island

    private static func renderIsland(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        seedMusic()
        let vm = fixtureViewModel(notch: notch)
        vm.notchSize = notch
        BoringViewCoordinator.shared.currentView = .home

        let root = ContentView()
            .environmentObject(vm)
            .frame(width: windowSize.width, height: windowSize.height, alignment: .top)
            .background(Color(white: 0.85))
        let size = NSSize(width: windowSize.width, height: windowSize.height)

        let session = Session(root, size: size)
        session.play(change: { withAnimation(UmbarMotion.open()) { vm.open() } },
                     name: { out.appendingPathComponent("open-\(tag)-\($0).png") })
        for tab in PanelTab.available where tab.view != .home {
            session.play(change: { withAnimation(UmbarMotion.tab()) { BoringViewCoordinator.shared.currentView = tab.view } },
                         name: { out.appendingPathComponent("page-\(tab.view)-\(tag)-\($0).png") })
        }
        session.play(change: {
            BoringViewCoordinator.shared.currentView = .home
            vm.close()
            // close() measures the real screen; keep the fixture notch.
            vm.closedNotchSize = notch
            vm.notchSize = notch
        }, name: { out.appendingPathComponent("close-\(tag)-\($0).png") })
        session.close()
    }

    // MARK: Page changes

    static let pageTimes: [Double] = [0, 0.02, 0.04, 0.06, 0.08, 0.1, 0.13, 0.16, 0.2, 0.25, 0.3, 0.4]

    /// The open island changing page the three ways a page changes. Each
    /// pair starts from a settled panel on `from`, so the frames show only
    /// the page transition, never the open.
    private static func renderPageChanges(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        seedMusic()
        let pairs: [(NotchViews, NotchViews)] = [(.home, .shelf), (.shelf, .home), (.network, .tools)]
        let ways: [(String, Bool, Bool)] = [("click", true, false), ("key", false, false), ("reduce", true, true)]
        var renderedOpen = false
        for (how, animated, reduce) in ways {
            forceReduceMotion = reduce
            for (from, to) in pairs {
                let vm = fixtureViewModel(notch: notch)
                vm.notchSize = notch
                BoringViewCoordinator.shared.currentView = .home
                let root = ContentView()
                    .environmentObject(vm)
                    .frame(width: windowSize.width, height: windowSize.height, alignment: .top)
                    .background(Color(white: 0.85))
                let session = Session(root, size: NSSize(width: windowSize.width, height: windowSize.height))
                session.play(times: renderedOpen ? [0.4] : pageTimes, change: {
                    withAnimation(UmbarMotion.open()) { vm.open() }
                }, name: { out.appendingPathComponent("pages-open-\(tag)-\($0).png") })
                renderedOpen = true
                BoringViewCoordinator.shared.currentView = from
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                session.play(times: pageTimes, change: {
                    if animated {
                        withAnimation(UmbarMotion.tab()) { BoringViewCoordinator.shared.currentView = to }
                    } else {
                        BoringViewCoordinator.shared.currentView = to
                    }
                }, name: { out.appendingPathComponent("pages-\(from)-\(to)-\(how)-\(tag)-\($0).png") })
                session.close()
            }
        }
        forceReduceMotion = false
        BoringViewCoordinator.shared.currentView = .home
    }

    // MARK: Hover

    /// Stands in for the pointer: ContentView takes its hover from here in a
    /// render run, through the same hint animation the real pointer uses.
    @MainActor final class HoverFixture: ObservableObject {
        static let shared = HoverFixture()
        @Published var hovering = false
        @Published var approach: CGFloat = 0
    }

    static let hoverTimes: [Double] = [0, 0.03, 0.06, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.45, 0.6]

    /// The closed island, no music, as the pointer arrives, the panel opens
    /// from the hint, closes, and the pointer passes over and leaves.
    private static func renderHover(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let music = MusicManager.shared
        music.isPlaying = false
        music.isPlayerIdle = true
        let fixture = HoverFixture.shared
        let vm = fixtureViewModel(notch: notch)
        vm.notchSize = notch
        BoringViewCoordinator.shared.currentView = .home
        let root = ContentView()
            .environmentObject(vm)
            .frame(width: windowSize.width, height: windowSize.height, alignment: .top)
            .background(Color(white: 0.85))
        let session = Session(root, size: NSSize(width: windowSize.width, height: windowSize.height))
        session.play(times: hoverTimes, change: { fixture.approach = 1 },
                     name: { out.appendingPathComponent("hover-near-\(tag)-\($0).png") })
        session.play(times: hoverTimes, change: { fixture.hovering = true },
                     name: { out.appendingPathComponent("hover-in-\(tag)-\($0).png") })
        session.play(times: hoverTimes, change: { withAnimation(UmbarMotion.open()) { vm.open() } },
                     name: { out.appendingPathComponent("hover-open-\(tag)-\($0).png") })
        session.play(times: hoverTimes, change: {
            fixture.hovering = false
            vm.close()
            vm.closedNotchSize = notch
            vm.notchSize = notch
        }, name: { out.appendingPathComponent("hover-close-\(tag)-\($0).png") })
        fixture.hovering = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        session.play(times: hoverTimes, change: {
            fixture.hovering = false
            fixture.approach = 0
        }, name: { out.appendingPathComponent("hover-out-\(tag)-\($0).png") })
        session.close()
    }

    // MARK: Closed music ears

    /// ContentView's Reduce Motion for a render run (the environment's is read-only).
    static var forceReduceMotion = false

    static let musicTimes: [Double] = [0, 0.3, 0.6, 0.65, 0.7, 0.8, 0.9, 1.0, 1.2]
    static let musicInTimes: [Double] = [0, 0.03, 0.06, 0.1, 0.15, 0.2, 0.3, 0.5]

    private static func renderClosedMusic(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let music = MusicManager.shared
        let size = NSSize(width: windowSize.width, height: 80)
        // The real player reports this Mac's (paused) state once, shortly
        // after launch; let that pass before the fixture track is seeded.
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        func session(_ bg: Color) -> Session {
            let vm = fixtureViewModel(notch: notch)
            vm.notchSize = notch
            BoringViewCoordinator.shared.currentView = .home
            let root = ContentView()
                .environmentObject(vm)
                .frame(width: windowSize.width, height: 80, alignment: .top)
                .background(bg)
            return Session(root, size: size)
        }
        for (name, title) in [("long", "Yine Yazı Bekleriz (Akustik)"), ("short", "Sia")] {
            for (bgName, bg) in [("light", Color(white: 0.85)), ("dark", Color(white: 0.12))] {
                seedMusic()
                music.songTitle = title
                let s = session(bg)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                capture(s.host, to: out.appendingPathComponent("music-still-\(name)-\(tag)-\(bgName).png"))
                s.close()
            }
        }
        for reduce in [false, true] {
            forceReduceMotion = reduce
            let prefix = reduce ? "music-reduce" : "music"
            seedMusic()
            music.songTitle = "Yine Yazı Bekleriz (Akustik)"
            let s = session(Color(white: 0.85))
            s.play(times: musicTimes, change: { music.isPlaying = false },
                   name: { out.appendingPathComponent("\(prefix)-pause-\(tag)-\($0).png") })
            s.play(times: musicInTimes, change: { music.isPlaying = true },
                   name: { out.appendingPathComponent("\(prefix)-play-\(tag)-\($0).png") })
            if !reduce {
                s.play(times: musicTimes, change: {
                    music.isPlaying = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { music.isPlaying = true }
                }, name: { out.appendingPathComponent("music-flicker-\(tag)-\($0).png") })
            }
            s.close()
        }
        forceReduceMotion = false
        music.isPlaying = false
        music.isPlayerIdle = true
    }

    // MARK: Camera / microphone ear

    /// The real closed island with a fixture usage; nothing is listening to
    /// the hardware in a render run, so the fixture is all it shows.
    private static func renderPrivacyEar(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let monitor = PrivacyIndicatorMonitor.shared
        let states: [(String, PrivacyUsage)] = [
            ("both", PrivacyUsage(camera: true, microphone: true, microphoneApps: ["FaceTime"])),
            ("camera", PrivacyUsage(camera: true, microphone: false, microphoneApps: [])),
            ("mic", PrivacyUsage(camera: false, microphone: true, microphoneApps: [])),
        ]
        let vm = fixtureViewModel(notch: notch)
        vm.notchSize = notch
        let root = ContentView()
            .environmentObject(vm)
            .frame(width: windowSize.width, height: 128, alignment: .top)
            .background(Color(white: 0.85))
        let session = Session(root, size: NSSize(width: windowSize.width, height: 128))
        for (state, usage) in states {
            session.play(change: { monitor.showFixture(usage) },
                         name: { out.appendingPathComponent("privacy-\(state)-\(tag)-\($0).png") })
            // Back to no ear between states, so each one is seen arriving.
            monitor.showFixture(.idle)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }
        session.close()

        let pair = ClosedStripFixture(notch: notch, items: [.privacy(states[0].1), .awake])
            .frame(width: notch.width + 200, height: notch.height + 56, alignment: .top)
            .background(Color(white: 0.85))
            .environment(\.colorScheme, .dark)
        let still = Session(pair, size: NSSize(width: notch.width + 200, height: notch.height + 56))
        capture(still.host, to: out.appendingPathComponent("privacy-caffeinate-\(tag).png"))
        still.close()
    }

    // MARK: Timer ear (F25)

    /// The real closed island, no music, with fixture timer and focus states.
    /// The fixtures bypass the clock, the notification and the sound.
    private static func renderTimerEar(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let music = MusicManager.shared
        music.isPlaying = false
        music.isPlayerIdle = true
        let timer = TimerService.shared
        let focus = FocusTimerService.shared
        let now = Date()
        var countdown = TimerEngine()
        countdown.startCountdown(minutes: 5, now: now.addingTimeInterval(-42))
        var paused = countdown
        paused.pause(now: now)
        var watch = TimerEngine()
        watch.startStopwatch(now: now.addingTimeInterval(-3_725))
        var focusing = FocusTimerEngine()
        focusing.start(preset: .classic, now: now.addingTimeInterval(-120))

        let vm = fixtureViewModel(notch: notch)
        vm.notchSize = notch
        let root = ContentView()
            .environmentObject(vm)
            .frame(width: windowSize.width, height: 128, alignment: .top)
            .background(Color(white: 0.85))
        let session = Session(root, size: NSSize(width: windowSize.width, height: 128))
        let states: [(String, TimerState, Bool)] = [
            ("countdown", countdown.state, false),
            ("paused", paused.state, false),
            ("stopwatch", watch.state, false),
            ("alert", .idle, true),
        ]
        for (state, fixture, alerting) in states {
            session.play(change: { timer.showFixture(fixture, alerting: alerting) },
                         name: { out.appendingPathComponent("timer-\(state)-\(tag)-\($0).png") })
            timer.showFixture(.idle, alerting: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }
        let priority: [(String, TimerState)] = [
            ("focus-countdown", countdown.state),   // timer wins
            ("focus-stopwatch", watch.state),       // focus wins
        ]
        for (name, fixture) in priority {
            focus.showFixture(focusing.state)
            timer.showFixture(fixture, alerting: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            capture(session.host, to: out.appendingPathComponent("timer-priority-\(name)-\(tag).png"))
        }
        // Only shows the network ear when the run turns it on; otherwise
        // these are the plain time ears again.
        for (name, fixture, alerting) in [("countdown", countdown.state, false), ("alert", TimerState.idle, true)] {
            focus.showFixture(.idle)
            timer.showFixture(fixture, alerting: alerting)
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            capture(session.host, to: out.appendingPathComponent("timer-net-\(name)-\(tag).png"))
        }
        focus.showFixture(.idle)
        timer.showFixture(.idle, alerting: false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        session.close()
    }

    // MARK: Bluetooth connect glance

    /// The closed island, no music, as three devices connect in turn
    /// (AirPods with ear and case levels, a mouse with one, one with none).
    private static func renderBluetoothGlance(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let music = MusicManager.shared
        music.isPlaying = false
        music.isPlayerIdle = true
        let vm = fixtureViewModel(notch: notch)
        vm.notchSize = notch
        let root = ContentView()
            .environmentObject(vm)
            .frame(width: windowSize.width, height: 120, alignment: .top)
            .background(Color(white: 0.85))
        let session = Session(root, size: NSSize(width: windowSize.width, height: 120))
        let glances: [(String, String, QuickBattery?)] = [
            ("airpods", "Serhad Bahadır (AirPods Pro)", QuickBattery(left: 80, right: 75, caseLevel: 60)),
            ("mouse", "Magic Mouse", QuickBattery(single: 12)),
            ("nolevel", "JBL Flip 6", nil),
        ]
        for (kind, name, battery) in glances {
            session.play(change: {
                LiveActivityCenter.shared.flash(.bluetoothConnected(id: kind, name: name, battery: battery, now: Date()))
            }, name: { out.appendingPathComponent("bt-glance-\(tag)-\(kind)-\($0).png") })
        }
        // Past the 3 s glance of the last one: the island is back to the notch.
        RunLoop.main.run(until: Date().addingTimeInterval(BTConnectGlancePolicy.duration))
        session.play(change: {}, name: { out.appendingPathComponent("bt-glance-out-\(tag)-\($0).png") })
        session.close()
    }

    // MARK: Agent flash

    /// The real closed island as a UmayWorks tab finishes or starts, without
    /// and with music. The backdrop comes from launch arguments, never written
    /// here: the Debug build shares the installed app's defaults.
    private static func renderAgentFlash(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let music = MusicManager.shared
        let backdrop = Defaults[.notchBackdropStyle].rawValue
        func item(_ project: String, _ state: AgentState) -> AgentItem {
            AgentItem(id: UUID(), index: 1, project: project, tool: "Claude", model: nil, state: state,
                      detail: "", since: Date())
        }
        let cases: [(String, AgentItem)] = [
            ("done", item("serterm-with-a-really-long-project-name", .done)),
            ("started", item("toolbarcakmasi", .working)),
            ("plain-started", item("toolbarcakmasi", .working)),
            ("plain-question", item("serterm-with-a-really-long-project-name", .question)),
            ("music", item("kanban", .done)),
            ("music-started", item("serterm-with-a-really-long-project-name", .working)),
            ("music-question", item("toolbarcakmasi", .question)),
            ("plain-music", item("kanban", .done)),
            ("music-reduce", item("serterm-with-a-really-long-project-name", .working)),
        ]
        let monitor = AgentsMonitor.shared
        for (name, agent) in cases {
            let withMusic = name.hasSuffix("music") || name.hasPrefix("music")
            forceReduceMotion = name.hasSuffix("reduce")
            if withMusic {
                // Let the real player's first report pass before the fixture track.
                RunLoop.main.run(until: Date().addingTimeInterval(1))
                seedMusic()
            } else {
                music.isPlaying = false
                music.isPlayerIdle = true
            }
            let vm = fixtureViewModel(notch: notch)
            if name.hasPrefix("plain-") { vm.fixtureCameraHeight = 0 }
            vm.notchSize = notch
            let root = ContentView()
                .environmentObject(vm)
                .frame(width: windowSize.width, height: 128, alignment: .top)
                .background(Color(white: 0.85))
            let session = Session(root, size: NSSize(width: windowSize.width, height: 128))
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let prefix = "agents-\(name)-\(backdrop)-\(tag)"
            // With music the name takes the right ear for 3 s: run past it.
            session.play(times: withMusic ? agentMusicTimes : islandTimes, change: {
                monitor.showIndicatorFixture(agent)
            }, name: { out.appendingPathComponent("\(prefix)-\($0).png") })
            session.play(change: {
                monitor.showIndicatorFixture(agent, age: AgentsBridge.flashDuration)
            }, name: { out.appendingPathComponent("agents-\(name)-out-\(backdrop)-\(tag)-\($0).png") })
            if agent.state == .done {
                session.play(change: {
                    monitor.showIndicatorFixture(agent, age: AgentsBridge.doneDuration)
                }, name: { out.appendingPathComponent("agents-\(name)-expired-\(backdrop)-\(tag)-\($0).png") })
            }
            session.close()
            monitor.showIndicatorFixture(nil)
        }
        forceReduceMotion = false
        music.isPlaying = false
        music.isPlayerIdle = true
    }

    nonisolated static let agentMusicTimes: [Double] = [0, 0.1, 0.2, 0.4, 1.5, 2.9, 3.1, 3.3, 3.6]

    // MARK: Headphone connect glance

    nonisolated static let headphoneTimes: [Double] = [0, 0.05, 0.1, 0.15, 0.2, 0.3, 0.4, 0.6]

    /// The real closed island with fixture glances; the monitor is not
    /// started in a render run, so nothing reads Core Audio. Each case is
    /// played in and then out, so both directions of the morph are seen.
    private static func renderHeadphoneGlance(notch: CGSize, out: URL) {
        let tag = "\(Int(notch.width))x\(Int(notch.height))"
        let monitor = HeadphoneConnectMonitor.shared
        let music = MusicManager.shared
        music.isPlaying = false
        music.isPlayerIdle = true
        let pro = HeadphoneOutput(id: "pro", name: "Serhad Bahadır (AirPods Pro)", model: .airPodsPro)
        let maxOut = HeadphoneOutput(id: "max", name: "AirPods Max", model: .airPodsMax)
        let beats = HeadphoneOutput(id: "beats", name: "Beats Studio Buds", model: .beatsStudioBuds)
        var id = 1_000
        func glance(_ phase: HeadphoneGlance.Phase, _ output: HeadphoneOutput, _ battery: QuickBattery?) -> HeadphoneGlance {
            id += 1
            return HeadphoneGlance(id: id, phase: phase, output: output, battery: battery)
        }

        func run(_ name: String, reduce: Bool = false, bare: Bool = false, seed: () -> Void = {}, _ steps: [(String, () -> Void)]) {
            seed()
            let vm = fixtureViewModel(notch: notch)
            vm.notchSize = notch
            // Reduce Motion is read-only in the environment, so that case
            // draws the glance's own transition on a bare notch instead.
            let island: AnyView = reduce || bare
                ? AnyView(HeadphoneBareHarness(notch: notch, reduce: reduce))
                : AnyView(ContentView().environmentObject(vm))
            let root = island
                .frame(width: windowSize.width, height: 80, alignment: .top)
                .background(Color(white: 0.85))
            let session = Session(root, size: NSSize(width: windowSize.width, height: 80))
            for (suffix, change) in steps {
                session.play(times: headphoneTimes, change: change,
                             name: { out.appendingPathComponent("headphones-\(name)\(suffix)-\(tag)-\($0).png") })
            }
            session.play(times: headphoneTimes, change: { monitor.showFixture(nil) },
                         name: { out.appendingPathComponent("headphones-\(name)-out-\(tag)-\($0).png") })
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            session.close()
        }

        run("pro", [("", { monitor.showFixture(glance(.connected, pro, QuickBattery(left: 80, right: 75, caseLevel: 60))) })])
        run("max-low", [("", { monitor.showFixture(glance(.connected, maxOut, QuickBattery(single: 15))) })])
        run("beats-nolevel", [("", { monitor.showFixture(glance(.connected, beats, nil)) })])
        run("disconnect", [("", { monitor.showFixture(glance(.disconnected, pro, nil)) })])
        // The level arrives a moment after the glance is up.
        let late = glance(.connected, pro, nil)
        var filled = late
        filled.battery = QuickBattery(left: 92, right: 92, caseLevel: 40)
        run("late-battery", [("", { monitor.showFixture(late) }), ("-filled", { monitor.showFixture(filled) })])
        run("music", seed: seedMusic, [("", { monitor.showFixture(glance(.connected, pro, QuickBattery(left: 80, right: 75, caseLevel: 60))) })])
        music.isPlaying = false
        music.isPlayerIdle = true
        // Static geometry of the morph at fixed progress values.
        let still = VStack(spacing: 8) {
            ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { p in
                HeadphoneGlanceIsland(
                    glance: glance(.connected, pro, QuickBattery(left: 80, right: 75, caseLevel: 60)),
                    notchWidth: notch.width, height: notch.height, collapsedWidth: notch.width, progress: p)
                    .frame(width: notch.width, height: notch.height)
            }
        }
        .frame(width: windowSize.width, height: 5 * (notch.height + 8), alignment: .top)
        .background(Color(white: 0.85))
        let stillSession = Session(still, size: NSSize(width: windowSize.width, height: 5 * (notch.height + 8)))
        capture(stillSession.host, to: out.appendingPathComponent("headphones-static-\(tag).png"))
        stillSession.close()
        run("bare", bare: true, [("", { monitor.showFixture(glance(.connected, pro, QuickBattery(left: 80, right: 75, caseLevel: 60))) })])
        run("reduce", reduce: true, [("", { monitor.showFixture(glance(.connected, pro, QuickBattery(left: 80, right: 75, caseLevel: 60))) })])
    }

    /// The closed notch and the glance overlay alone, outside ContentView.
    private struct HeadphoneBareHarness: View {
        let notch: CGSize
        let reduce: Bool

        var body: some View {
            NotchShape().fill(.black)
                .frame(width: notch.width, height: notch.height)
                .overlay(alignment: .top) {
                    HeadphoneGlanceOverlay(isClosed: true, notchWidth: notch.width, height: notch.height, forceReduceMotion: reduce)
                }
                .environment(\.colorScheme, .dark)
        }
    }

    // MARK: Wi-Fi off confirmation

    /// The row on a fake backend, so the render never switches this Mac's
    /// Wi-Fi and every tile has a fixed state.
    private static func renderWiFiConfirm(out: URL) {
        let store = QuickTogglesStore(backend: FixtureToggles(), focusShortcut: { "Rahatsız Etme" })
        let root = QuickTogglesRow(store: store)
            .padding(12)
            .frame(width: openNotchSize.width - 40, alignment: .leading)
            .background(.black)
            .environment(\.colorScheme, .dark)
        let session = Session(root, size: NSSize(width: openNotchSize.width - 40, height: QuickTogglesRow.height + 24))
        for name in ["arm", "off", "on"] {
            session.play(change: { Task { await store.activate(.wifi) } }, name: {
                out.appendingPathComponent("wifi-\(name)-\($0).png")
            })
        }
        session.close()
    }

    // MARK: Shelf undo chip

    /// A model of its own, not the shelf's: the move is made up and its
    /// paths are never touched (nothing calls undo).
    private static func renderUndoChip(out: URL) {
        let model = ShelfMoveUndoModel()
        let width = openNotchSize.width - 40
        let root = ZStack(alignment: .bottom) {
            Color.black
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 3).padding(.bottom, ShelfMoveUndoChip.height / 2)
            ShelfMoveUndoChip(model: model).padding(.horizontal, 40)
        }
        .frame(width: width, height: 60)
        .environment(\.colorScheme, .dark)
        let session = Session(root, size: NSSize(width: width, height: 60))
        let item = ShelfItem(kind: .file(bookmark: Data()))
        let source = ShelfDragSource(path: "/Users/me/Desktop/teklif.pdf", identity: ShelfFileIdentity(device: 1, inode: 1))
        let destination = URL(fileURLWithPath: "/Users/me/Documents/teklif.pdf")
        session.play(change: {
            model.recordMove(of: item, at: 0, source: source) { .found(destination, identity: ShelfFileIdentity(device: 1, inode: 1)) }
        }, name: { out.appendingPathComponent("undo-chip-in-\($0).png") })
        session.play(change: { model.dismiss(item.id) }, name: { out.appendingPathComponent("undo-chip-out-\($0).png") })
        session.close()
    }

    private final class FixtureToggles: QuickTogglesBackend {
        var onChange: (() -> Void)?
        private var wifi = WiFiPower.on
        func wifiPower() -> WiFiPower { wifi }
        func setWiFiPower(_ on: Bool) throws { wifi = on ? .on : .off }
        var bluetoothConfigured: Bool { true }
        func bluetoothPermission() -> QuickPermission { .granted }
        func requestBluetoothPermission() async -> QuickPermission { .granted }
        func bluetoothPowered() -> Bool? { true }
        func bluetoothDevices() async -> [QuickBluetoothDevice] { [] }
        func connect(deviceID: String) async -> Bool { true }
        func disconnect(deviceID: String) async -> Bool { true }
        var focusConfigured: Bool { true }
        func focusPermission() -> QuickPermission { .granted }
        func requestFocusPermission() async -> QuickPermission { .granted }
        func focusIsActive() -> Bool? { false }
        func runShortcut(named name: String) async throws {}
        func shortcutNames() async -> [String] { [] }
        func isDarkMode() -> Bool { true }
        func setDarkMode(_ dark: Bool) async throws {}
        func open(_ pane: QuickSettingsPane) {}
        func openAppSettings() {}
    }

    /// A view model for an off-screen window. It has no screen, so
    /// `hideOnClosed` (true until the fullscreen detector reports) would make
    /// `effectiveClosedNotchHeight` 0: a 24 pt header and a 10 pt shorter
    /// island than any Mac with a notch shows. Pin it to the fixture notch.
    static func fixtureViewModel(notch: CGSize) -> BoringViewModel {
        let vm = BoringViewModel()
        vm.hideOnClosed = false
        vm.closedNotchSize = notch
        vm.fixtureCameraHeight = notch.height
        return vm
    }

    private static func seedMusic() {
        let music = MusicManager.shared
        music.albumArt = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPink])?.draw(in: rect, angle: 45)
            return true
        }
        music.songTitle = "Gesaffelstein — Pursuit"
        music.artistName = "Gesaffelstein"
        music.songDuration = 245
        music.elapsedTime = 92
        music.timestampDate = Date()
        music.isPlaying = true
        music.isPlayerIdle = false
    }

    // MARK: Player

    /// One hosted view that several changes are played on in turn.
    @MainActor final class Session {
        let host: NSView
        let window: NSWindow

        init(_ root: some View, size: NSSize) {
            host = NSHostingView(rootView: root)
            host.frame = NSRect(origin: .zero, size: size)
            window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }

        func play(times: [Double] = MotionFrameRenderer.islandTimes, change: () -> Void, name: (Int) -> URL) {
            change()
            let start = Date()
            for t in times {
                RunLoop.main.run(until: start.addingTimeInterval(t))
                MotionFrameRenderer.capture(host, to: name(Int(t * 1000)))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }

        func close() { window.orderOut(nil) }
    }

    nonisolated static let islandTimes: [Double] = [0, 0.05, 0.1, 0.15, 0.2, 0.3, 0.4]


    /// Hosts `root`, lets it settle, applies `change` and captures a frame
    /// at each of `times` after it. The window is ordered in far off screen:
    /// SwiftUI only advances animations for a window that is on the
    /// window list.
    static func play(_ root: some View, size: NSSize, change: () -> Void, name: (Int) -> URL) {
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))

        change()
        let start = Date()
        for t in times {
            RunLoop.main.run(until: start.addingTimeInterval(t))
            capture(host, to: name(Int(t * 1000)))
        }
        window.orderOut(nil)
    }

    static func capture(_ host: NSView, to url: URL) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
