//
//  DisplayBrightnessTile.swift
//  boringNotch
//
//  Araçlar: display brightness lives on the quick-toggles line, not in a
//  row of its own. Araçlar already fills the panel's height at the tallest
//  notch (148 pt), so a chip at the end of the toggles shows the main
//  display's level, and a tap swaps the toggles for one slider per display
//  on the same 28 pt line, the way Bluetooth reveals its devices. With the
//  toggles off the sliders take the line directly.
//

import SwiftUI

/// The collapsed state: sun and the first adjustable display's percent.
struct DisplayBrightnessChip: View {
    @ObservedObject private var model = DisplayBrightnessModel.shared
    let open: () -> Void

    private var level: String? {
        model.rows.first { if case .unsupported = $0.control { false } else { true } }
            .map { $0.fraction.formatted(.percent.precision(.fractionLength(0))) }
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Image(systemName: "sun.max.fill")
                Text("Brightness")
                if let level { Text(verbatim: level).monospacedDigit().foregroundStyle(PageTokens.textSecondary) }
            }
            .font(PageTokens.button)
            .foregroundStyle(PageTokens.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: QuickTogglesRow.height)
            .background(Capsule().fill(PageTokens.buttonFill))
            .contentShape(Capsule())
        }
        .buttonStyle(IslandPressStyle())
        .onAppear { model.refresh() }
        .help(String(localized: "brightness.title", defaultValue: "Display brightness"))
        .accessibilityLabel(String(localized: "brightness.title", defaultValue: "Display brightness"))
        .accessibilityValue(level ?? "")
    }
}

/// One slider per display, side by side on one line. `close` (when the
/// toggles share the line) puts the toggles back.
struct DisplayBrightnessStrip: View {
    @ObservedObject private var model = DisplayBrightnessModel.shared
    var close: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: PageTokens.tileGap) {
            if let close {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(PageTokens.button)
                        .foregroundStyle(PageTokens.textPrimary)
                        .frame(width: QuickTogglesRow.height, height: QuickTogglesRow.height)
                        .background(Circle().fill(PageTokens.buttonFill))
                        .contentShape(Circle())
                }
                .buttonStyle(IslandPressStyle())
                .help(String(localized: "brightness.close", defaultValue: "Back to quick toggles"))
                .accessibilityLabel(String(localized: "brightness.close", defaultValue: "Back to quick toggles"))
            }
            HStack(spacing: 0) {
                ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { PanelColumnDivider().padding(.horizontal, PageTokens.s) }
                    DisplayBrightnessRow(row: row) { model.set($0, for: row.id) }
                }
            }
            .padding(.horizontal, PageTokens.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: QuickTogglesRow.height)
            .pageTile(radius: QuickTogglesRow.height / 2)
        }
        .onAppear { model.refresh() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "brightness.title", defaultValue: "Display brightness"))
    }
}

private struct DisplayBrightnessRow: View {
    let row: DisplayBrightnessModel.Row
    let onChange: (Double) -> Void

    @State private var value: Double = 0
    @State private var dragging = false
    @State private var lastDragged = Date.distantPast

    var body: some View {
        HStack(spacing: 6) {
            // Which display, not what: the strip's sun already says brightness.
            Image(systemName: CGDisplayIsBuiltin(row.id) != 0 ? "laptopcomputer" : "display")
                .font(PageTokens.body.weight(.semibold))
                .foregroundStyle(PageTokens.textSecondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(row.name)
                .font(PageTokens.body.weight(.semibold))
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 110, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .help(row.name)
            control
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { value = row.fraction }
        .onChange(of: row.fraction) { _, new in if !dragging { value = new } }
    }

    @ViewBuilder
    private var control: some View {
        switch row.control {
        case .builtIn, .ddc:
            Image(systemName: "sun.min.fill")
                .font(PageTokens.caption)
                .foregroundStyle(PageTokens.textSecondary)
                .accessibilityHidden(true)
            CustomSlider(value: $value, range: 0...1, color: PageTokens.textPrimary,
                         dragging: $dragging, lastDragged: $lastDragged,
                         onValueChange: onChange, onDragChange: onChange)
                .frame(minWidth: 48)
                .frame(height: 10)
                .accessibilityElement()
                .accessibilityLabel(row.name)
                .accessibilityValue(percent)
                .accessibilityAdjustableAction { direction in
                    let step = direction == .increment ? 0.05 : -0.05
                    value = min(1, max(0, value + step))
                    onChange(value)
                }
            Text(percent)
                .font(PageTokens.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(PageTokens.textSecondary)
                .frame(width: 34, alignment: .trailing)
        case .loading:
            ProgressView().controlSize(.mini)
            Spacer(minLength: 0)
        case .unsupported:
            // External: no DDC/CI, DDC switched off in the monitor menu, or an
            // adapter or dock that drops it. Built-in: not the main display
            // (see DisplayBrightnessModel.refresh).
            Text(CGDisplayIsBuiltin(row.id) != 0
                 ? String(localized: "brightness.builtInNotMain", defaultValue: "Only when this is the main display")
                 : String(localized: "brightness.unsupported", defaultValue: "No brightness control (DDC)"))
                .font(PageTokens.caption)
                .foregroundStyle(PageTokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
    }

    private var percent: String { value.formatted(.percent.precision(.fractionLength(0))) }
}
