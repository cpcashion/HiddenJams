//
//  MiniPlayerView.swift
//  HiddenJams
//
//  Persistent bottom-shelf player card. Visible across the whole app
//  whenever audio is loaded — tap a saved song on the profile page and
//  this appears with controls, no more mystery audio.
//
//  Polish restyle (Nov 28 2026): a 56 pt capsule in the same dark Liquid
//  Glass as the tab bar, 20 pt margins, 40 pt artwork (r8), progress
//  inside the capsule, no drop shadow. The artwork is the zoom source for
//  Now Playing.
//

import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject var audioManager: AudioPreviewManager
    var onTapTrack: () -> Void = {}
    /// Namespace for the mini player → Now Playing zoom transition.
    var zoomNamespace: Namespace.ID? = nil
    /// Observed so the glass tint follows a theme change while visible.
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Shared id for the zoom transition source (artwork).
    static let zoomSourceID = "miniPlayerArtwork"

    var body: some View {
        if let track = audioManager.currentTrack {
            HStack(spacing: HJSpace.s12) {
                // Artwork + track info form ONE button (build 50: tapping the
                // mini player expands it). The play/pause and next controls
                // stay separate buttons, so VoiceOver reads three clear
                // elements instead of one "button" wrapping buttons.
                Button(action: onTapTrack) {
                    HStack(spacing: HJSpace.s12) {
                        CoverArtImage(url: track.track.album.images.first?.url) {
                            HJArtPlaceholder(cornerRadius: HJRadius.thumb, iconSize: 15)
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: HJRadius.thumb, style: .continuous))
                        .hjZoomSource(id: Self.zoomSourceID, in: zoomNamespace)

                        VStack(alignment: .leading, spacing: 0) {
                            Text(track.track.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(Theme.Colors.textPrimary)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            // Like Apple's mini players, the artist line drops
                            // out at accessibility sizes (it stays in the
                            // VoiceOver label and on Now Playing).
                            if !dynamicTypeSize.isAccessibilitySize {
                                Text(track.track.artistNames)
                                    .font(.footnote)
                                    .foregroundColor(Theme.Colors.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Now playing: \(track.track.name), \(track.track.artistNames)")
                .accessibilityHint("Opens Now Playing")
                .accessibilityAddTraits(.isButton)

                // Playback controls
                Button(action: { audioManager.togglePlayPause() }) {
                    Image(systemName: audioManager.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.Colors.textOnPastel)
                        .frame(width: 38, height: 38)
                        .brandGlass(Theme.Colors.lime, in: Circle())
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(audioManager.isPlaying ? "Pause" : "Play")

                Button(action: { audioManager.playNext() }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 15))
                        .foregroundColor(Theme.Colors.textPrimary.opacity(0.75))
                        .frame(width: 38, height: 38)
                        .subtleGlass(in: Circle())
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next track")
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            // 56 pt at normal sizes; grows with the text at accessibility sizes.
            .frame(minHeight: HJBottomChrome.miniPlayerMinHeight)
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize
                     ? HJBottomChrome.miniPlayerAccessibilityVerticalPadding : 0)
            // Progress timeline — 2 pt line inside the capsule
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.Colors.textPrimary.opacity(0.18))
                        Capsule()
                            .fill(Theme.Colors.lime)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 2)
                .padding(.horizontal, 22)
                .padding(.bottom, 4)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // Same dark Liquid Glass capsule as the tab bar.
            .glassEffect(
                .regular.tint(themeManager.isLight ? Color.white.opacity(0.25) : Color.black.opacity(0.45)),
                in: Capsule()
            )
            .padding(.horizontal, HJSpace.margin)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// 0–1 playback progress for the timeline.
    private var progress: Double {
        let duration = audioManager.duration
        guard duration > 0 else { return 0 }
        return min(max(audioManager.currentTime / duration, 0), 1)
    }
}
