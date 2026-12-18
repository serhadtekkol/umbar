//
//  PanelTabs.swift
//  boringNotch
//
//  The open panel's pages (design-language §5.2's five, plus the opt-in
//  Ayna and Ajanlar) and which of them are on. One list feeds the tab bar, ⌘1…⌘7 and
//  the page switch in ContentView, so a page that is off has no tab and no
//  shortcut.
//

import AppKit
import Defaults
import SwiftUI

/// §3 tokens the pages share. The island is always black (§1 rule 1), so
/// there is one palette, not a light and a dark one. Local until
/// UmbarTokens lands, like `MusicSpace`.
///
/// Every page is built from the same parts: `PageColumns` (main + side
/// behind a hairline), `.pageTile()` for anything that sits on a surface,
/// `PageButtonStyle` for every button, and the type ramp below.
enum PageTokens {
    static let textPrimary = Color(red: 0xF5 / 255, green: 0xF5 / 255, blue: 0xF7 / 255)
    /// 9.9:1 on black, 9.4:1 on `tileFill`, 8.7:1 on `tileFillSelected`.
    static let textSecondary = Color(white: 0.70)
    /// Opaque fills for things that float over other content (drag preview,
    /// undo chip, gauge tracks). Page surfaces use `tileFill` instead.
    static let raised = Color(white: 0.095)
    static let raisedStrong = Color(white: 0.17)
    /// Amber means "live" only, and always comes with a shape.
    static let live = Color(red: 0xFF / 255, green: 0xC3 / 255, blue: 0x5C / 255)
    /// Errors and "overdue" only, always with a glyph: 8.3:1 on black.
    static let danger = Color(red: 0xFF / 255, green: 0x7B / 255, blue: 0x72 / 255)

    // Surfaces: faint and translucent, so they read on solid black and on glass alike.
    static let tileFill = Color.white.opacity(0.035)
    static let tileFillSelected = Color.white.opacity(0.08)
    static let tileHairline = Color.white.opacity(0.06)
    static let buttonFill = Color.white.opacity(0.06)
    /// Column dividers and section rules. 1 pt: at 0.5 pt a divider with
    /// no fill beside it disappears on a non-Retina screen.
    static let hairline = Color.white.opacity(0.10)

    /// The user's accent, lifted toward white only as far as a primary
    /// button's label needs (`AccentContrast`, 6:1 on its fill).
    static var accent: Color {
        guard let base = NSColor.effectiveAccent.usingColorSpace(.sRGB) else { return textPrimary }
        let lifted = AccentContrast.lifted(.init(r: base.redComponent, g: base.greenComponent, b: base.blueComponent))
        return Color(.sRGB, red: lifted.r, green: lifted.g, blue: lifted.b)
    }

    // Type ramp (SF Pro): one size per role.
    static let sectionTitle = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 12)
    static let caption = Font.system(size: 11)
    static let value = Font.system(size: 20, weight: .semibold).monospacedDigit()
    static let button = Font.system(size: 11, weight: .semibold)

    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let tileRadius: CGFloat = 12
    /// Between neighbouring tiles, in a row or a column.
    static let tileGap: CGFloat = 6
    static let buttonHeight: CGFloat = 24
    /// The side column of Ajanlar, Ağ and Ayna. Şimdi's agenda is wider
    /// (`TodayColumnContent.width`): event titles need the room.
    static let sideWidth: CGFloat = 184
}

struct PanelColumnDivider: View {
    var body: some View {
        Rectangle()
            .fill(PageTokens.hairline)
            .frame(width: 1)
            .padding(.vertical, PageTokens.s)
            .accessibilityHidden(true)
    }
}

/// The page grammar: the main content takes the width, an optional side
/// column of fixed width sits behind a hairline. Top-aligned.
struct PageColumns<Main: View, Side: View>: View {
    var sideWidth: CGFloat = PageTokens.sideWidth
    @ViewBuilder let main: Main
    @ViewBuilder let side: Side
    @Environment(\.pageStyle) private var style

    var body: some View {
        // Without the rule, space alone keeps the columns apart.
        HStack(alignment: .top, spacing: style.columnRule ? PageTokens.l : 2 * PageTokens.l) {
            main.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if style.columnRule { PanelColumnDivider() }
            side.frame(width: sideWidth, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// A design direction on trial, read once from `umbarDesignDirection`
/// (`-umbarDesignDirection A` or `B` at launch). It reaches a page through
/// `\.pageStyle`, which only Şimdi and Ajanlar set for now; every other page,
/// and these two without the key, stay `.classic`. The winner moves to all
/// pages by setting it once on `PanelPageView`.
enum PageStyle: Equatable {
    /// The panel as it was: hairlined tiles, column rule, 11-13 pt type.
    case classic
    /// A, "Sessiz Cam": no surfaces; content sits on the material, rank
    /// comes from type size and space, colour comes from the content.
    case quiet
    /// B, "Canlı Ada": solid tinted blocks with large radii and no hairlines,
    /// like widgets; the content's colour fills its block.
    case vivid

    static let launch: PageStyle = switch UserDefaults.standard.string(forKey: "umbarDesignDirection") {
    case "A": .quiet
    case "B": .vivid
    default: .classic
    }

    var tileRadius: CGFloat { self == .vivid ? 18 : PageTokens.tileRadius }
    /// The hairline between the main and side columns.
    var columnRule: Bool { self == .classic }
    /// Şimdi's song title: the page's one large element outside `.classic`.
    var titleSize: CGFloat { switch self { case .classic: 14; case .quiet: 22; case .vivid: 18 } }
    var titleHeight: CGFloat { switch self { case .classic: 36; case .quiet: 30; case .vivid: 22 } }
    var subtitleSize: CGFloat { self == .quiet ? 13 : self == .vivid ? 12 : 11 }
    var sliderThickness: CGFloat { switch self { case .classic: 5; case .quiet: 6; case .vivid: 8 } }
    var artRange: ClosedRange<CGFloat> { self == .quiet ? 80...112 : 80...104 }
}

extension EnvironmentValues {
    @Entry var pageStyle: PageStyle = .classic
}

extension View {
    /// The one surface on a page. Classic: white 3.5 % with a 0.5 pt white
    /// 6 % edge (8 % while selected or hovered); `tint` warms it for a state
    /// that needs attention, such as an agent asking a question. The trial
    /// directions draw it their own way (`PageStyle`). `radius` nil: the
    /// direction's own.
    func pageTile(selected: Bool = false, tint: Color? = nil, radius: CGFloat? = nil) -> some View {
        modifier(PageTile(selected: selected, tint: tint, radius: radius))
    }
}

private struct PageTile: ViewModifier {
    let selected: Bool
    let tint: Color?
    let radius: CGFloat?
    @Environment(\.pageStyle) private var style

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? style.tileRadius, style: .continuous)
        return content.background {
            switch style {
            case .classic:
                shape.fill(tint.map { $0.opacity(0.08) } ?? (selected ? PageTokens.tileFillSelected : PageTokens.tileFill))
                    .overlay(shape.strokeBorder(tint.map { $0.opacity(0.22) } ?? PageTokens.tileHairline, lineWidth: 0.5))
            case .quiet:
                // No surface: a tint is a glow from the leading edge, a
                // selection the lightest fill there is.
                if let tint {
                    shape.fill(LinearGradient(colors: [tint.opacity(0.18), tint.opacity(0)],
                                              startPoint: .leading, endPoint: .trailing))
                } else if selected {
                    shape.fill(PageTokens.tileFillSelected)
                }
            case .vivid:
                if let tint {
                    shape.fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.12)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    shape.fill(Color.white.opacity(selected ? 0.13 : 0.075))
                }
            }
        }
    }
}

/// Every button on a page. Primary: the accent as a 16 % tinted capsule;
/// secondary: white 6 %. Same height and type, so a row of them lines up.
struct PageButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let accent = PageTokens.accent
        return configuration.label
            .font(PageTokens.button)
            .foregroundStyle(primary ? accent : PageTokens.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(minWidth: 28, minHeight: PageTokens.buttonHeight)
            .background {
                Capsule().fill(primary ? accent.opacity(0.16) : PageTokens.buttonFill)
                    .overlay(Capsule().strokeBorder(primary ? accent.opacity(0.22) : PageTokens.tileHairline, lineWidth: 0.5))
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : (isEnabled ? 1 : 0.4))
    }
}

struct PanelTab: Identifiable, Equatable {
    enum Icon: Equatable {
        case system(String)
        case asset(String)
    }

    let view: NotchViews
    let page: PanelPage
    let icon: Icon

    var id: NotchViews { view }

    var label: String {
        switch view {
        case .home: String(localized: "panel.tab.now", defaultValue: "Now")
        case .shelf: String(localized: "panel.tab.shelf", defaultValue: "Shelf")
        case .calendar: String(localized: "panel.tab.calendar", defaultValue: "Calendar")
        // With traffic off the page only shows the system row.
        case .network:
            Defaults[.netMonitorEnabled]
                ? String(localized: "panel.tab.network", defaultValue: "Network")
                : String(localized: "panel.tab.system", defaultValue: "System")
        case .tools: String(localized: "panel.tab.tools", defaultValue: "Tools")
        case .mirror: String(localized: "panel.tab.mirror", defaultValue: "Mirror")
        case .agents: String(localized: "panel.tab.agents", defaultValue: "Agents")
        }
    }

    static let all: [PanelTab] = [
        PanelTab(view: .home, page: .now, icon: .asset("MenuBarIcon")),
        PanelTab(view: .shelf, page: .shelf, icon: .system("tray")),
        PanelTab(view: .calendar, page: .calendar, icon: .system("calendar")),
        PanelTab(view: .network, page: .network, icon: .system("network")),
        PanelTab(view: .tools, page: .tools, icon: .system("slider.horizontal.3")),
        // Last: the only page that turns a device on, and opt-in.
        PanelTab(view: .mirror, page: .mirror, icon: .system("person.crop.square")),
        // UmayWorks' agent tabs; on by default, empty state while it is not running.
        PanelTab(view: .agents, page: .agents, icon: .system("terminal")),
    ]

    /// Pages whose feature is on (AC-1.13: a turned-off feature loses its tab).
    /// Şimdi is always there: it is where the panel opens (K18).
    @MainActor static var available: [PanelTab] {
        all.filter { isOn($0.view) }
    }

    @MainActor static func isOn(_ view: NotchViews) -> Bool {
        switch view {
        case .home: true
        // Raf also holds the clipboard history (F21), so it stays while either is on.
        case .shelf: Defaults[.boringShelf] || Defaults[.clipboardHistoryEnabled]
        case .calendar: Defaults[.showCalendar]
        case .network: Defaults[.netMonitorEnabled] || Defaults[.sysMonitorEnabled]
        case .tools:
            Defaults[.quickTogglesEnabled] || Defaults[.caffeinateEnabled]
                || Defaults[.focusTimerEnabled] || Defaults[.timerEnabled]
                || Defaults[.eyeBreakEnabled] || Defaults[.btBatteryEnabled]
                || Defaults[.displayBrightnessEnabled]
        case .mirror: Defaults[.mirrorEnabled]
        case .agents: Defaults[.agentsTabEnabled]
        }
    }
}

/// The selected page's body. Falls back to Şimdi when the selected page's
/// feature was turned off while the panel was on it.
///
/// Every page change, whichever page and however it was picked (tab click,
/// ←/→, ⌘1…⌘7, a page link), slides `UmbarMotion.pageOffset` from the side
/// its tab is on and crossfades (§3.7 `motion.page`). The animation is
/// started here, not by the caller: the shortcuts set the page without one,
/// and a page change must never depend on who changed it.
///
/// The shown page lags the selection by one run-loop turn: SwiftUI takes a
/// removed view's transition from its last render, so the leaving page has
/// to be drawn once with the new direction before it is removed.
///
/// The panel opening is not a page change: the page arrives with the rest
/// of the panel (ContentView's `islandContent`), so no page view nested in
/// here may carry an insertion transition of its own (Şimdi's used to drop
/// in from the top, on every open and every return to it).
struct PanelPageView: View {
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @EnvironmentObject private var vm: BoringViewModel
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let albumArtNamespace: Namespace.ID

    @State private var shown: NotchViews?
    @State private var direction: PageDirection = .forward

    #if DEBUG
    private var reduceMotion: Bool { systemReduceMotion || MotionFrameRenderer.forceReduceMotion }
    #else
    private var reduceMotion: Bool { systemReduceMotion }
    #endif

    private var selected: NotchViews {
        PanelTab.isOn(coordinator.currentView) ? coordinator.currentView : .home
    }

    var body: some View {
        let page = shown ?? selected
        // A ZStack, not a Group: the leaving and arriving pages overlap
        // during the change instead of stacking in the parent VStack.
        ZStack(alignment: .topLeading) {
            content(page)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(page)
                .transition(.page(direction: direction.sign, reduce: reduceMotion))
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        // Not clipped here: the island's shape already cuts a sliding page,
        // and a clip would cut the album art flying in from the closed notch
        // (matchedGeometryEffect "albumArt") on open.
        .onChange(of: selected) { old, new in
            // close() puts the selection back on Şimdi; the page that is
            // folding away keeps showing what it showed.
            guard vm.notchState == .open else { return }
            direction = PageDirection.between(old, new, in: PanelTab.all.map(\.view))
            DispatchQueue.main.async {
                withAnimation(UmbarMotion.page(reduce: reduceMotion)) { shown = new }
            }
        }
    }

    @ViewBuilder
    private func content(_ view: NotchViews) -> some View {
        switch view {
        case .home:
            // Şimdi is one compact row (player, today): centred in the page
            // so a tall budget (45 pt notch) leaves no empty band below it.
            NotchHomeView(albumArtNamespace: albumArtNamespace)
                .frame(maxHeight: .infinity, alignment: .center)
        case .shelf: ShelfPage()
        case .calendar: CalendarPage()
        case .network: NetworkPage()
        case .tools: ToolsPage()
        case .mirror: MirrorPageLive()
        case .agents: AgentsPageLive()
        }
    }
}
