//
//  TabButton.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-24.
//

import SwiftUI

/// All pages share a selection highlight. Keep the button's label and
/// VoiceOver name independent so icon-only tabs retain their full name.
struct TabButton: View {
    let tab: PanelTab
    let selected: Bool
    let selection: Namespace.ID
    let onClick: () -> Void
    static let height: CGFloat = 32

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 8) {
                icon
                    .frame(width: 16, height: 16)
                if selected {
                    Text(tab.label)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(labelTransition)
                }
            }
            .padding(.horizontal, selected ? 12 : 8)
            .frame(minWidth: 36, minHeight: Self.height)
            .clipShape(Capsule())
            .background {
                if selected {
                    Capsule()
                        .fill(.white.opacity(0.16))
                        .matchedGeometryEffect(id: "activePage", in: selection)
                }
            }
            .foregroundStyle(selected ? PageTokens.textPrimary : PageTokens.textSecondary)
            .contentShape(Capsule())
        }
        .buttonStyle(IslandPressStyle())
        .help(tab.label)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The label grows in from the glyph while its tab widens; on the tab
    /// being left it fades fast so it never overlaps the neighbour sliding in.
    private var labelTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.06)),
            removal: .opacity.animation(.easeIn(duration: 0.06))
        )
    }

    @ViewBuilder private var icon: some View {
        switch tab.icon {
        case .system(let name):
            // The page you are on takes the filled glyph.
            Image(systemName: name)
                .symbolVariant(selected ? .fill : .none)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
        case .asset(let name):
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
        }
    }
}
