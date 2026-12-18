//
//  NetMonitorViews.swift
//  boringNotch
//
//  F17 UI: the Ağ page of the open panel and the optional closed-
//  notch indicator. Colours and type follow docs/design/design-language.md §3:
//  the island is always black, amber (`island.live`) marks the live
//  download line and arrow only, and always comes with a shape (the
//  arrow, the line), never as colour alone.
//

import Defaults
import SwiftUI

/// The sparkline's baseline; everything else comes from `PageTokens`.
private enum NetTokens {
    static let track = Color(red: 0x7C / 255, green: 0x7C / 255, blue: 0x80 / 255)
}

private enum NetStrings {
    static func networkName(_ network: NetMonitor.CurrentNetwork?) -> String {
        guard let network else {
            return String(localized: "netmonitor.network.none", defaultValue: "Not connected")
        }
        if let name = network.wifiName { return name }
        switch network.kind {
        case .wifi: return String(localized: "netmonitor.network.wifi", defaultValue: "This network (Wi-Fi)")
        case .ethernet: return String(localized: "netmonitor.network.ethernet", defaultValue: "This network (Ethernet)")
        case .cellular: return String(localized: "netmonitor.network.cellular", defaultValue: "This network (cellular)")
        case .other: return String(localized: "netmonitor.network.other", defaultValue: "This network")
        }
    }

    static func glyph(_ kind: NetLinkKind?) -> String {
        switch kind {
        case .wifi: return "wifi"
        case .ethernet: return "cable.connector"
        case .cellular: return "antenna.radiowaves.left.and.right"
        case .other: return "network"
        case nil: return "wifi.slash"
        }
    }
}

// MARK: - Ağ page

/// The open panel's Ağ page: network traffic on top, the F22 system row
/// under it. Each part draws only when its feature is on; with both off
/// the tab is gone too (see `PanelTab`).
struct NetworkPage: View {
    @Default(.netMonitorEnabled) private var enabled
    @Default(.sysMonitorEnabled) private var systemEnabled
    @ObservedObject private var monitor = NetMonitor.shared

    var body: some View {
        NetworkPageStack {
            if enabled {
                NetworkPageContent(
                    snapshot: NetPageSnapshot(
                        network: monitor.network, rxRate: monitor.rxRate, txRate: monitor.txRate,
                        history: monitor.history, session: monitor.session, today: monitor.today, month: monitor.month),
                    onReset: { monitor.resetCurrentNetwork() })
                    .onAppear { monitor.beginObserving() }
                    .onDisappear { monitor.endObserving() }
            }
        } system: {
            if systemEnabled { SysStatsSection() }
        }
    }
}

/// The page's arrangement, shared with the offscreen render so the PNG is
/// the real layout. The network part takes what the system row leaves.
struct NetworkPageStack<Network: View, System: View>: View {
    @ViewBuilder let network: Network
    @ViewBuilder let system: System

    var body: some View {
        VStack(alignment: .leading, spacing: PageTokens.s) {
            network
                .frame(maxHeight: .infinity, alignment: .top)
            system
        }
    }
}

/// What the page shows, as plain values, so the offscreen render can feed it.
struct NetPageSnapshot {
    var network: NetMonitor.CurrentNetwork?
    var rxRate: Double
    var txRate: Double
    var history: NetRateHistory
    var session: NetByteTotals
    var today: NetByteTotals
    var month: NetByteTotals
}

struct NetworkPageContent: View {
    let snapshot: NetPageSnapshot
    let onReset: () -> Void
    @State private var confirmReset = false

    var body: some View {
        PageColumns {
            VStack(alignment: .leading, spacing: 4) {
                header
                speeds
                NetSparkline(history: snapshot.history)
                    .frame(maxWidth: .infinity, minHeight: 22, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
        } side: {
            totals
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: NetStrings.glyph(snapshot.network?.kind))
                .font(PageTokens.sectionTitle)
                .foregroundStyle(PageTokens.textSecondary)
                .accessibilityHidden(true)
            Text(NetStrings.networkName(snapshot.network))
                .font(PageTokens.sectionTitle)
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(NetStrings.networkName(snapshot.network))
        }
    }

    private var speeds: some View {
        // Download is the page's one large number; upload sits beside it,
        // smaller. The arrows name them (and the tooltip, and VoiceOver).
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            speed(symbol: "arrow.down", value: snapshot.rxRate, tint: PageTokens.live, font: PageTokens.value,
                  label: String(localized: "netmonitor.download.a11y", defaultValue: "Download"))
            speed(symbol: "arrow.up", value: snapshot.txRate, tint: PageTokens.textSecondary,
                  font: .system(size: 17, weight: .semibold).monospacedDigit(),
                  label: String(localized: "netmonitor.upload.a11y", defaultValue: "Upload"))
        }
    }

    private func speed(symbol: String, value: Double, tint: Color, font: Font, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .font(PageTokens.sectionTitle.weight(.bold))
                .foregroundStyle(tint)
            Text(NetByteFormat.rate(value))
                .font(font)
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(NetByteFormat.rate(value))
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(String(localized: "netmonitor.totals.title", defaultValue: "Totals on this network"))
                .font(PageTokens.caption.weight(.semibold))
                .foregroundStyle(PageTokens.textSecondary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            totalRow(String(localized: "netmonitor.total.session", defaultValue: "This session"), snapshot.session)
            totalRow(String(localized: "netmonitor.total.today", defaultValue: "Today"), snapshot.today)
            totalRow(String(localized: "netmonitor.total.month", defaultValue: "This month"), snapshot.month)
            resetButton
        }
    }

    /// One figure per row (download + upload together). The split is in
    /// the tooltip and the VoiceOver value.
    private func totalRow(_ title: String, _ totals: NetByteTotals) -> some View {
        let detail = String(
            format: String(localized: "netmonitor.total.detail", defaultValue: "%1$@ down, %2$@ up"),
            NetByteFormat.total(totals.rx), NetByteFormat.total(totals.tx))
        return HStack {
            Text(title)
                .foregroundStyle(PageTokens.textSecondary)
            Spacer(minLength: 4)
            Text(NetByteFormat.total(totals.sum))
                .monospacedDigit()
                .foregroundStyle(PageTokens.textPrimary)
        }
        .font(PageTokens.body)
        .lineLimit(1)
        .help(detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
    }

    /// Two-step inline confirmation instead of an alert: an alert would
    /// take focus from the panel and close it (hover-to-close).
    private var resetButton: some View {
        HStack(spacing: 6) {
            if confirmReset {
                Button(String(localized: "netmonitor.reset.confirm", defaultValue: "Reset")) {
                    confirmReset = false
                    onReset()
                }
                .buttonStyle(PageButtonStyle(primary: true))
                Button(String(localized: "netmonitor.reset.cancel", defaultValue: "Cancel")) {
                    confirmReset = false
                }
                .buttonStyle(PageButtonStyle())
            } else {
                Button(String(localized: "netmonitor.reset", defaultValue: "Reset totals")) {
                    confirmReset = true
                }
                .buttonStyle(PageButtonStyle())
                .help(String(localized: "netmonitor.reset.help", defaultValue: "Forget this network's totals. Stored only on this Mac."))
                .disabled(snapshot.network == nil)
            }
        }
        .animation(.easeOut(duration: 0.15), value: confirmReset)
    }
}

/// Last 60 s of download (amber, filled) and upload (white line), on one
/// shared scale so the two are comparable. Drawn with a Canvas: one draw
/// call per second instead of a view per point.
struct NetSparkline: View {
    let history: NetRateHistory

    var body: some View {
        Canvas { context, size in
            let points = history.points
            guard let newest = points.last?.time, points.count >= 2 else { return }

            let peak = history.peak
            func position(_ time: TimeInterval, _ value: Double) -> CGPoint {
                let x = size.width * CGFloat(1 - (newest - time) / history.window)
                // Square-root scale: one 50 MB/s burst would otherwise flatten
                // a minute of 200 KB/s browsing into the baseline.
                let y = size.height - 1 - (size.height - 2) * CGFloat((value / peak).squareRoot())
                return CGPoint(x: x, y: y)
            }
            // Curve through the midpoints so per-second steps read as one soft line.
            func smooth(_ pts: [CGPoint], into path: inout Path) {
                path.addLine(to: pts[0])
                for i in 1..<pts.count {
                    let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
                    path.addQuadCurve(to: mid, control: pts[i - 1])
                }
                path.addLine(to: pts[pts.count - 1])
            }
            let rx = points.map { position($0.time, $0.rx) }
            let tx = points.map { position($0.time, $0.tx) }

            var download = Path()
            download.move(to: CGPoint(x: rx[0].x, y: size.height))
            smooth(rx, into: &download)
            download.addLine(to: CGPoint(x: size.width, y: size.height))
            download.closeSubpath()
            context.fill(download, with: .linearGradient(
                Gradient(colors: [PageTokens.live.opacity(0.28), PageTokens.live.opacity(0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

            var downloadEdge = Path(); downloadEdge.move(to: rx[0]); smooth(rx, into: &downloadEdge)
            var upload = Path(); upload.move(to: tx[0]); smooth(tx, into: &upload)
            let round = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            context.stroke(downloadEdge, with: .color(PageTokens.live.opacity(0.9)), style: round)
            context.stroke(upload, with: .color(PageTokens.textPrimary.opacity(0.45)), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Closed indicator

struct NetMonitorClosedChip: View {
    @ObservedObject private var monitor = NetMonitor.shared

    var body: some View {
        HStack(spacing: 8) {
            line(symbol: "arrow.down", value: monitor.rxRate, tint: PageTokens.live)
            line(symbol: "arrow.up", value: monitor.txRate, tint: PageTokens.textSecondary)
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "netmonitor.ear.a11y", defaultValue: "Network speed"))
        .accessibilityValue(String(
            format: String(localized: "netmonitor.ear.a11y.value", defaultValue: "Download %1$@, upload %2$@"),
            NetByteFormat.rate(monitor.rxRate), NetByteFormat.rate(monitor.txRate)))
        .onAppear { monitor.beginObserving() }
        .onDisappear { monitor.endObserving() }
    }

    private func line(symbol: String, value: Double, tint: Color) -> some View {
        HStack(spacing: 1) {
            Image(systemName: symbol)
                .font(PageTokens.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(NetByteFormat.compactRate(value))
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}
