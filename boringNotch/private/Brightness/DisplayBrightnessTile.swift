//
//  DisplayBrightnessTile.swift
//  boringNotch
//
//  Araçlar: one compact cell per display (sun, name, slider, percent), all
//  displays side by side on a single 22 pt line. The page is already at the
//  panel's height limit, so stacking a row per monitor would clip the bottom.
//

import SwiftUI

struct DisplayBrightnessTile: View {
    @ObservedObject private var model = DisplayBrightnessModel.shared

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { PanelColumnDivider().padding(.horizontal, PageTokens.s).frame(height: 22) }
                DisplayBrightnessRow(row: row) { model.set($0, for: row.id) }
            }
        }
        .padding(.horizontal, PageTokens.m)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: PageTokens.tileRadius, style: .continuous)
                .fill(.white.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: PageTokens.tileRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.06), lineWidth: 0.5)
                )
        )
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
            Image(systemName: "sun.max.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PageTokens.textSecondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(row.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PageTokens.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 110, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .help(row.name)
            control
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 22)
        .onAppear { value = row.fraction }
        .onChange(of: row.fraction) { _, new in if !dragging { value = new } }
    }

    @ViewBuilder
    private var control: some View {
        switch row.control {
        case .builtIn, .ddc:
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
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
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
                .font(.system(size: 11))
                .foregroundStyle(PageTokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
    }

    private var percent: String { "\(Int((value * 100).rounded()))%" }
}
