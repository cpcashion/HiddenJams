//
//  ExpandedPlayerView.swift
//  HiddenJams
//
//  Full-screen Now Playing. Zooms out of the mini player's artwork
//  (polish restyle, Player C: cover wash, centered title, no glows) with
//  big artwork, scrubber, and transport controls. Swipe down or tap the
//  chevron to collapse.
//

import SwiftUI

struct ExpandedPlayerView: View {
    @EnvironmentObject var audioManager: AudioPreviewManager
    @EnvironmentObject var authManager: SpotifyAuthManager
    @Environment(\.dismiss) private var dismiss

    // Scrubbing state: while the user drags, hold the thumb locally so the
    // 0.1s time observer doesn't fight the drag; seek once on release.
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    // Rarity reveal state
    @State private var artistRarity: ArtistRarity?
    @State private var showRaritySheet = false

    // Player C cover wash (polish restyle)
    @State private var coverTint: CoverTintRGB?
    @ObservedObject private var themeManager = ThemeManager.shared

    var body: some View {
        if let track = audioManager.currentTrack {
            VStack(spacing: 0) {
                // Collapse + title (glass chevron, headline title)
                HStack {
                    Button(action: { dismiss() }) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Theme.Colors.textPrimary)
                            .frame(width: 44, height: 44)
                            .subtleGlass(in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close Now Playing")
                    Spacer()
                    Text("Now Playing")
                        .font(.headline)
                        .foregroundColor(Theme.Colors.textPrimary)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.top, HJSpace.s8)
                .padding(.horizontal, HJSpace.margin)

                Spacer(minLength: HJSpace.s8)

                // Big artwork: fills the 20 pt column, r16, hairline, no glow.
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: track.track.album.images.first?.url) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            HJArtPlaceholder(cornerRadius: HJRadius.art, iconSize: 56)
                        }
                    }
                .clipShape(RoundedRectangle(cornerRadius: HJRadius.art, style: .continuous))
                .hjArtHairline()
                .padding(.horizontal, HJSpace.margin)

                Spacer(minLength: HJSpace.s20)

                // Title + artist, centered — tapping opens the music source.
                VStack(spacing: 2) {
                    Text(track.track.name)
                        .font(.title2.bold())
                        .foregroundColor(Theme.Colors.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, HJSpace.margin)
                        .onTapGesture { _ = FullSongOpener.openFullSong(for: track) }
                    Text(track.track.artistNames)
                        .font(.title3)
                        .foregroundColor(secondaryTextColor)
                        .lineLimit(1)
                        .padding(.horizontal, HJSpace.margin)
                        .onTapGesture { _ = FullSongOpener.openFullSong(for: track) }

                    // Rarity pill — tap for the full rarity sheet
                    RarityPill(rarity: artistRarity, secondary: secondaryTextColor)
                        .onTapGesture { showRaritySheet = true }
                        .padding(.top, 14)
                        .padding(.bottom, HJSpace.s12)
                }
                .onAppear { loadRarity(for: track) }
                .onChange(of: track.id) { _ in loadRarity(for: track) }

                Spacer(minLength: HJSpace.s16)

                // Scrubber
                VStack(spacing: HJSpace.s4) {
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubValue : audioManager.currentTime },
                            set: { scrubValue = $0 }
                        ),
                        in: 0...max(audioManager.duration, 0.1),
                        onEditingChanged: { editing in
                            if editing {
                                isScrubbing = true
                                scrubValue = audioManager.currentTime
                            } else {
                                isScrubbing = false
                                audioManager.seek(to: scrubValue)
                            }
                        }
                    )
                    .tint(Theme.Colors.lime)
                    HStack {
                        Text(formatTime(isScrubbing ? scrubValue : audioManager.currentTime))
                        Spacer()
                        Text(formatTime(audioManager.duration))
                    }
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundColor(secondaryTextColor)
                }
                .padding(.horizontal, HJSpace.margin)

                Spacer(minLength: HJSpace.s12)

                // Transport: glass skips + lime play disc, no material
                // capsule and no glow (polish restyle).
                GlassEffectContainer {
                HStack(spacing: 28) {
                    Button(action: { audioManager.playPrevious() }) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 22))
                            .foregroundColor(Theme.Colors.textPrimary)
                            .frame(width: 52, height: 52)
                            .subtleGlass(in: Circle())
                    }
                    .accessibilityLabel("Previous track")
                    Button(action: { audioManager.togglePlayPause() }) {
                        Image(systemName: audioManager.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(Theme.Colors.textOnPastel)
                            .frame(width: 76, height: 76)
                            .brandGlass(Theme.Colors.lime, in: Circle())
                    }
                    .accessibilityLabel(audioManager.isPlaying ? "Pause" : "Play")
                    Button(action: { audioManager.playNext() }) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 22))
                            .foregroundColor(Theme.Colors.textPrimary)
                            .frame(width: 52, height: 52)
                            .subtleGlass(in: Circle())
                    }
                    .accessibilityLabel("Next track")
                }
                }
                .padding(.bottom, 32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ZStack {
                    Theme.Colors.backgroundGradient
                    CoverWash(tint: washTint)
                        .animation(HJMotion.gated(.easeInOut(duration: 0.35), reduceMotion: reduceMotion), value: washTint)
                }
                .ignoresSafeArea()
            )
            .task(id: track.track.album.images.first?.url) {
                await loadCoverTint(for: track.track.album.images.first?.url)
            }
            .sheet(isPresented: $showRaritySheet) {
                if let rarity = artistRarity, let track = audioManager.currentTrack {
                    RaritySheet(rarity: rarity, trackName: track.track.name)
                }
            }
        } else {
            // Nothing loaded (e.g. the queue was cleared): close the cover
            // rather than leave an empty full-screen page.
            Theme.Colors.backgroundGradient
                .ignoresSafeArea()
                .onAppear { dismiss() }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Wash only in dark mode; light mode keeps the paper canvas.
    private var washTint: CoverTintRGB? {
        themeManager.isLight ? nil : coverTint
    }

    private var secondaryTextColor: Color {
        washTint == nil ? Theme.Colors.textSecondary : Color.white.opacity(CoverTint.secondaryTextOpacity)
    }

    private func loadCoverTint(for url: URL?) async {
        if let cached = CoverTintStore.shared.cachedTint(for: url) {
            coverTint = cached
            return
        }
        let tint = await CoverTintStore.shared.tint(for: url)
        guard !Task.isCancelled else { return }
        coverTint = tint
    }

    private func loadRarity(for track: RecommendedTrack) {
        guard let artist = track.track.artists.first else {
            artistRarity = nil
            return
        }
        if artistRarity?.artistName == artist.name { return }
        artistRarity = nil
        Task {
            let rarity = await RarityService.shared.rarity(
                for: artist,
                spotifyToken: authManager.accessToken
            )
            await MainActor.run {
                if audioManager.currentTrack?.track.artists.first?.name == artist.name {
                    artistRarity = rarity
                }
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
