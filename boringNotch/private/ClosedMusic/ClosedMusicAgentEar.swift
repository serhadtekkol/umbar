//
//  ClosedMusicAgentEar.swift
//  boringNotch
//
//  A UmayWorks agent in the closed island's music ears, so its status does
//  not drop to a row below while music or video plays. The glyph follows
//  the closed chip's rule: in colour for a fresh event and for a question,
//  grey and dimmed once it settles. Widths come from ClosedMusicLayout.
//

import SwiftUI

/// The agent's state glyph beside the spectrum.
struct ClosedMusicAgentGlyph: View {
    let agent: AgentIndicator
    let reduceMotion: Bool

    var body: some View {
        // Settled: grey at 0.6, not the chip's 0.52, which leaves a done
        // check near 2.9:1 on black; 0.6 holds 3.5:1 (done) and 4.4:1 (working).
        AgentStateIcon(state: agent.state, size: 10, still: reduceMotion)
            .saturation(agent.highlighted ? 1 : 0)
            .opacity(agent.highlighted ? 1 : 0.6)
            .animation(reduceMotion ? nil : UmbarMotion.ear(), value: agent.highlighted)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(agent.project), \(AgentsText.count(agent.state, agent.stateCount))"))
            .help(agent.project)
    }
}

/// The agent's glyph and project name, for a few seconds after an event.
/// A short name keeps its width at the ear's outer edge; a long one
/// scrolls (or, under Reduce Motion, is cut off).
struct ClosedMusicAgentNote: View {
    let agent: AgentIndicator
    let reduceMotion: Bool
    let width: CGFloat

    var body: some View {
        let textWidth = max(0, width - 18)
        HStack(spacing: 6) {
            AgentStateIcon(state: agent.state, size: 10, still: reduceMotion)
            ViewThatFits(in: .horizontal) {
                Text(verbatim: agent.project)
                    .umbarFont(.display, size: 12)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
                ClosedSongTitle(title: agent.project, reduceMotion: reduceMotion, width: textWidth)
                    .frame(width: textWidth)
                    .id(agent.project)
            }
        }
        .frame(width: width, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(agent.project), \(AgentsText.count(agent.state, agent.stateCount))"))
    }
}
