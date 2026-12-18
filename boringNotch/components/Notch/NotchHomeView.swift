//
//  NotchHomeView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-18.
//  Modified by Harsh Vardhan Goswami & Richard Kunkli & Mustafa Ramadan
//

import Combine
import Defaults
import SwiftUI

// MARK: - Music Player Components

/// Spacing scale from docs/design/design-language.md §3.6
/// (`xxs 2 · xs 4 · s 8 · m 12 · l 16`). Local until UmbarTokens lands.
private enum MusicSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
}

struct MusicPlayerView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var musicManager = MusicManager.shared
    @Environment(\.pageStyle) private var style
    let albumArtNamespace: Namespace.ID
    /// Kept compact so the artwork never dominates the open island.
    @State private var artSide: CGFloat = MusicPlayerImageSizes.size.opened.height

    var body: some View {
        HStack(alignment: .center, spacing: MusicSpace.l) {
            AlbumArtView(vm: vm, albumArtNamespace: albumArtNamespace, side: artSide)
                .frame(width: artSide, height: artSide)
                .background { if style == .quiet { artGlow } }
            MusicControlsView().drawingGroup().compositingGroup()
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    artSide = min(style.artRange.upperBound, max(style.artRange.lowerBound, $0))
                }
        }
        // 10, not `m`: at a 45 pt notch the page has 148 pt, the block 146.
        .padding(style == .vivid ? 10 : 0)
        .background { if style == .vivid { tintBlock } }
    }

    /// The artwork's colour, never so dark it reads as no colour.
    private var tint: Color {
        Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.8)
    }

    /// A: the artwork's light spilling onto the material. A gradient, not a
    /// blur: it costs nothing to draw and stays inside the island's clip.
    private var artGlow: some View {
        RadialGradient(colors: [tint.opacity(musicManager.isPlaying ? 0.38 : 0.12), .clear],
                       center: .center, startRadius: artSide * 0.3, endRadius: artSide * 1.05)
            .frame(width: artSide * 2.2, height: artSide * 2.2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// B: the block takes the artwork's colour. At most 24 %, so the
    /// secondary text on it stays over 4.5:1 whatever the artwork is.
    private var tintBlock: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.08)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .accessibilityHidden(true)
    }
}

struct AlbumArtView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var vm: BoringViewModel
    let albumArtNamespace: Namespace.ID
    var side: CGFloat = MusicPlayerImageSizes.size.opened.height

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if Defaults[.lightingEffect] {
                albumArtBackground
            }
            albumArtButton
        }
    }

    private var albumArtBackground: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: side, height: side)
            .clipped()
            .clipShape(
                RoundedRectangle(
                    cornerRadius: Defaults[.cornerRadiusScaling]
                        ? MusicPlayerImageSizes.cornerRadiusInset.opened
                        : MusicPlayerImageSizes.cornerRadiusInset.closed)
            )
            // A halo, not a wash: scaled up and blurred 40 pt it spilled over
            // the tab bar and the page edge.
            .rotationEffect(.degrees(92))
            .blur(radius: 18)
            .opacity(musicManager.isPlaying ? 0.5 : 0)
    }

    private var albumArtButton: some View {
        ZStack {
            Button {
                musicManager.openMusicApp()
            } label: {
                ZStack(alignment:.bottomTrailing) {
                    albumArtImage
                    appIconOverlay
                }
            }
            .buttonStyle(PlainButtonStyle())
            .scaleEffect(musicManager.isPlaying ? 1 : 0.85)
            
            albumArtDarkOverlay
        }
    }

    private var albumArtDarkOverlay: some View {
        Rectangle()
            .aspectRatio(1, contentMode: .fit)
            .foregroundColor(Color.black)
            .opacity(musicManager.isPlaying ? 0 : 0.8)
            .blur(radius: 50)
    }
                

    private var albumArtImage: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: side, height: side)
            .clipped()
            .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: Defaults[.cornerRadiusScaling]
                        ? MusicPlayerImageSizes.cornerRadiusInset.opened
                        : MusicPlayerImageSizes.cornerRadiusInset.closed)
            )
    }

    @ViewBuilder
    private var appIconOverlay: some View {
        if vm.notchState == .open && !musicManager.usingAppIconForArtwork && !musicManager.isBrowserPlayer {
            AppIcon(for: musicManager.bundleIdentifier ?? "com.apple.Music")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 20, height: 20)
                .offset(x: 6, y: 6)
                .transition(.scale.combined(with: .opacity))
                .zIndex(2)
        }
    }
}

struct MusicControlsView: View {
    @ObservedObject var musicManager = MusicManager.shared
        @EnvironmentObject var vm: BoringViewModel
    @State private var sliderValue: Double = 0
    @State private var dragging: Bool = false
    @State private var lastDragged: Date = .distantPast
    @Default(.musicControlSlots) private var slotConfig
    @Default(.musicControlSlotLimit) private var slotLimit
    @State private var infoWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: MusicSpace.m) {
            songInfoAndSlider
            slotToolbar
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var songInfoAndSlider: some View {
        VStack(alignment: .leading, spacing: MusicSpace.s) {
            songInfo(width: infoWidth)
            musicSlider
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { infoWidth = $0 }
    }

    private func songInfo(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .vertical) {
                Text(verbatim: musicManager.songTitle)
                    .fixedSize(horizontal: false, vertical: true)
                if reduceMotion {
                    Text(verbatim: musicManager.songTitle).lineLimit(style == .classic ? 2 : 1)
                } else {
                    MarqueeText($musicManager.songTitle, nsFont: .body, textColor: .white, frameWidth: width)
                }
            }
            .umbarFont(.display, size: style.titleSize, weight: style == .classic ? 600 : 700)
            .foregroundStyle(PageTokens.textPrimary)
            .frame(maxWidth: .infinity, minHeight: style.titleHeight, maxHeight: style.titleHeight, alignment: .bottomLeading)
            .help(musicManager.songTitle)
            MarqueeText(
                $musicManager.artistName,
                nsFont: .caption1,
                // B: the block already carries the tint; tinted text on it drops under 4.5:1.
                textColor: Defaults[.playerColorTinting] && style != .vivid
                    ? Color(nsColor: musicManager.avgColor)
                        .ensureMinimumBrightness(factor: 0.72) : PageTokens.textSecondary,
                frameWidth: width
            )
            .umbarFont(.display, size: style.subtitleSize, weight: style == .classic ? 400 : 500)
        }
    }

    private var musicSlider: some View {
        TimelineView(.animation(minimumInterval: musicManager.playbackRate > 0 ? 0.1 : nil)) { timeline in
            MusicSliderView(
                sliderValue: $sliderValue,
                duration: $musicManager.songDuration,
                lastDragged: $lastDragged,
                color: musicManager.avgColor,
                dragging: $dragging,
                currentDate: timeline.date,
                timestampDate: musicManager.timestampDate,
                elapsedTime: musicManager.elapsedTime,
                playbackRate: musicManager.playbackRate,
                isPlaying: musicManager.isPlaying
            ) { newValue in
                MusicManager.shared.seek(to: newValue)
            }
        }
    }

    private var slotToolbar: some View {
        let slots = activeSlots
        return HStack(spacing: MusicSpace.s) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                slotView(for: slot)
            }
        }
        // B: the controls are one pill, like a media widget's.
        .padding(style == .vivid ? MusicSpace.xs : 0)
        .background { if style == .vivid { Capsule().fill(Color.white.opacity(0.10)) } }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var activeSlots: [MusicControlButton] {
        let sanitizedLimit = min(
            max(slotLimit, MusicControlButton.minSlotCount),
            MusicControlButton.maxSlotCount
        )
        let padded = slotConfig.padded(to: sanitizedLimit, filler: .none)
        let result = Array(padded.prefix(sanitizedLimit))
        return result
    }

    @ViewBuilder
    private func slotView(for slot: MusicControlButton) -> some View {
        switch slot {
        case .shuffle:
            HoverButton(icon: "shuffle", iconColor: musicManager.isShuffled ? .red : .primary, scale: .medium) {
                MusicManager.shared.toggleShuffle()
            }
        case .previous:
            HoverButton(icon: "backward.fill", scale: .medium) {
                MusicManager.shared.previousTrack()
            }
        case .playPause:
            HoverButton(icon: musicManager.isPlaying ? "pause.fill" : "play.fill", scale: .large) {
                MusicManager.shared.togglePlay()
            }
        case .next:
            HoverButton(icon: "forward.fill", scale: .medium) {
                MusicManager.shared.nextTrack()
            }
        case .repeatMode:
            HoverButton(icon: repeatIcon, iconColor: repeatIconColor, scale: .medium) {
                MusicManager.shared.toggleRepeat()
            }
        case .volume:
            VolumeControlView()
        case .favorite:
            FavoriteControlButton()
        case .goBackward:
            HoverButton(icon: "gobackward.15", scale: .medium) {
                MusicManager.shared.skip(seconds: -15)
            }
        case .goForward:
            HoverButton(icon: "goforward.15", scale: .medium) {
                MusicManager.shared.skip(seconds: 15)
            }
        case .none:
            // Same footprint as an icon button, so the row stays an even grid.
            Color.clear.frame(width: HoverButton.iconSize, height: HoverButton.iconSize)
        }
    }

    private var repeatIcon: String {
        switch musicManager.repeatMode {
        case .off:
            return "repeat"
        case .all:
            return "repeat"
        case .one:
            return "repeat.1"
        }
    }

    private var repeatIconColor: Color {
        switch musicManager.repeatMode {
        case .off:
            return .primary
        case .all, .one:
            return .red
        }
    }
}

struct FavoriteControlButton: View {
    @ObservedObject var musicManager = MusicManager.shared

    var body: some View {
        HoverButton(icon: iconName, iconColor: iconColor, scale: .medium) {
            MusicManager.shared.toggleFavoriteTrack()
        }
        .disabled(!musicManager.canFavoriteTrack)
        .opacity(musicManager.canFavoriteTrack ? 1 : 0.35)
    }

    private var iconName: String {
        musicManager.isFavoriteTrack ? "heart.fill" : "heart"
    }

    private var iconColor: Color {
        musicManager.isFavoriteTrack ? .red : .primary
    }
}

private extension Array where Element == MusicControlButton {
    func padded(to length: Int, filler: MusicControlButton) -> [MusicControlButton] {
        if count >= length { return self }
        return self + Array(repeating: filler, count: length - count)
    }
}

// MARK: - Volume Control View

struct VolumeControlView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @State private var volumeSliderValue: Double = 0.5
    @State private var dragging: Bool = false
    @State private var showVolumeSlider: Bool = false
    @State private var lastVolumeUpdateTime: Date = Date.distantPast
    private let volumeUpdateThrottle: TimeInterval = 0.1
    
    var body: some View {
        HStack(spacing: 4) {
            Button(action: {
                if musicManager.volumeControlSupported {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        showVolumeSlider.toggle()
                    }
                }
            }) {
                Image(systemName: volumeIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(musicManager.volumeControlSupported ? .white : .gray)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!musicManager.volumeControlSupported)
            .frame(width: 24)

            if showVolumeSlider && musicManager.volumeControlSupported {
                CustomSlider(
                    value: $volumeSliderValue,
                    range: 0.0...1.0,
                    color: .white,
                    dragging: $dragging,
                    lastDragged: .constant(Date.distantPast),
                    onValueChange: { newValue in
                        MusicManager.shared.setVolume(to: newValue)
                    },
                    onDragChange: { newValue in
                        let now = Date()
                        if now.timeIntervalSince(lastVolumeUpdateTime) > volumeUpdateThrottle {
                            MusicManager.shared.setVolume(to: newValue)
                            lastVolumeUpdateTime = now
                        }
                    }
                )
                .frame(width: 48, height: 8)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .clipped()
        .onReceive(musicManager.$volume) { volume in
            if !dragging {
                volumeSliderValue = volume
            }
        }
        .onReceive(musicManager.$volumeControlSupported) { supported in
            if !supported {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showVolumeSlider = false
                }
            }
        }
        .onChange(of: showVolumeSlider) { _, isShowing in
            if isShowing {
                // Sync volume from app when slider appears
                Task {
                    await MusicManager.shared.syncVolumeFromActiveApp()
                }
            }
        }
        .onDisappear {
            // volumeUpdateTask?.cancel() // No longer needed
        }
    }
    
    
    private var volumeIcon: String {
        if !musicManager.volumeControlSupported {
            return "speaker.slash"
        } else if volumeSliderValue == 0 {
            return "speaker.slash.fill"
        } else if volumeSliderValue < 0.33 {
            return "speaker.1.fill"
        } else if volumeSliderValue < 0.66 {
            return "speaker.2.fill"
        } else {
            return "speaker.3.fill"
        }
    }
}

// MARK: - Main View

struct NotchHomeView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    let albumArtNamespace: Namespace.ID
    /// Fixture column for the offscreen page render (PanelPageRenderer);
    /// nil in the app, which reads the live calendar and activities.
    var todayFixture: TodayColumnContent? = nil

    var body: some View {
        Group {
            if !coordinator.firstLaunch {
                mainContent
            }
        }
        // No .transition here: on a Group it reaches the page's root and
        // replaces PanelPageView's slide, so Şimdi alone only faded. The
        // panel never opens during first launch (doOpen), so the flip
        // needs none of its own.
    }

    /// Şimdi (design-language §5.2): music on the left, today on the right.
    private var mainContent: some View {
        HStack(alignment: .center, spacing: 2 * PageTokens.l) {
            MusicPlayerView(albumArtNamespace: albumArtNamespace)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let todayFixture { todayFixture } else { TodayColumn() }
        }
        .environment(\.pageStyle, .launch)
        // No transition of its own: Şimdi arrives with the panel or slides
        // in as a page (PanelPageView). A move(edge: .top) here fired on
        // both, so Şimdi alone dropped in from above.
        .frame(maxHeight: .infinity, alignment: .center)
    }
}

struct MusicSliderView: View {
    @Binding var sliderValue: Double
    @Binding var duration: Double
    @Binding var lastDragged: Date
    var color: NSColor
    @Binding var dragging: Bool
    let currentDate: Date
    let timestampDate: Date
    let elapsedTime: Double
    let playbackRate: Double
    let isPlaying: Bool
    var onValueChange: (Double) -> Void
    @Environment(\.pageStyle) private var style

    var body: some View {
        VStack(spacing: MusicSpace.xs) {
            CustomSlider(
                value: $sliderValue,
                range: 0...duration,
                color: Defaults[.sliderColor] == SliderColorEnum.albumArt
                    ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.8)
                    : Defaults[.sliderColor] == SliderColorEnum.accent ? .effectiveAccent : .white,
                dragging: $dragging,
                lastDragged: $lastDragged,
                onValueChange: onValueChange,
                thickness: style.sliderThickness
            )
            .frame(height: max(10, style.sliderThickness + 4), alignment: .center)

            HStack {
                Text(timeString(from: sliderValue))
                Spacer()
                Text(timeString(from: duration))
            }
            .foregroundColor(
                Defaults[.playerColorTinting] && style != .vivid
                    ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.72) : PageTokens.textSecondary
            )
            .umbarFont(.numeric, size: 11, weight: 400)
        }
        .onChange(of: currentDate) {
           guard !dragging, timestampDate.timeIntervalSince(lastDragged) > -1 else { return }
            sliderValue = MusicManager.shared.estimatedPlaybackPosition(at: currentDate)
        }
    }

    func timeString(from seconds: Double) -> String {
        let totalMinutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        } else {
            return String(format: "%d:%02d", minutes, remainingSeconds)
        }
    }
}

struct CustomSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var color: Color = .white
    @Binding var dragging: Bool
    @Binding var lastDragged: Date
    var onValueChange: ((Double) -> Void)?
    var onDragChange: ((Double) -> Void)?
    var thickness: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = dragging ? thickness + 4 : thickness
            let rangeSpan = range.upperBound - range.lowerBound

            let progress = rangeSpan == .zero ? 0 : (value - range.lowerBound) / rangeSpan
            let filledTrackWidth = min(max(progress, 0), 1) * width

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(.gray.opacity(0.3))
                    .frame(height: height)

                Rectangle()
                    .fill(color)
                    .frame(width: filledTrackWidth, height: height)
                    // Linear over the 0.1 s timeline tick, so the fill glides
                    // between samples (and eases on a seek) instead of
                    // stepping. Off while dragging: the fill follows the pointer.
                    .animation(dragging ? nil : .linear(duration: 0.1), value: filledTrackWidth)
            }
            .cornerRadius(height / 2)
            .frame(height: max(10, height))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        withAnimation {
                            dragging = true
                        }
                        let newValue = range.lowerBound + Double(gesture.location.x / width) * rangeSpan
                        value = min(max(newValue, range.lowerBound), range.upperBound)
                        onDragChange?(value)
                    }
                    .onEnded { _ in
                        onValueChange?(value)
                        dragging = false
                        lastDragged = Date()
                    }
            )
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: dragging)
        }
    }
}
