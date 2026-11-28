//
//  PolishTokens.swift
//  HiddenJams
//
//  Polish restyle tokens (Chris approved the /polish/ prototype, Player C,
//  Nov 28 2026). Additive only: the palette in Theme.Colors is unchanged,
//  and onboarding v5 keeps its own OB tokens (it is matched exactly).
//
//  • Type: SF Pro through iOS text styles, so everything scales with
//    Dynamic Type. Six sizes in practice: largeTitle, title, title2,
//    title3, headline/body, subheadline, footnote, plus a monospaced
//    caption2 "eyebrow" for meta lines and figures.
//  • Spacing: 4/8 grid, one 20 pt screen margin.
//  • Radii: 8 (thumbs), 16 (artwork), 20 (stat tiles), 24 (cards). Art
//    radii sit behind HJRadius.art / .thumb so Spotify's 8/4 is one switch.
//  • Motion: four native springs. Reduce Motion drops the animation.
//  • Depth: no drop shadows or glows on content; a 1 pt hairline instead.
//

import SwiftUI
import Foundation

enum HJSpace {
    static let s4: CGFloat = 4
    static let s8: CGFloat = 8
    static let s12: CGFloat = 12
    static let s16: CGFloat = 16
    static let s20: CGFloat = 20
    static let s24: CGFloat = 24
    static let s32: CGFloat = 32
    /// The one screen margin.
    static let margin: CGFloat = 20
}

enum HJRadius {
    /// Approved prototype corners: 16 pt large art, 8 pt small art.
    static let approvedArt: CGFloat = 16
    static let approvedThumb: CGFloat = 8
    /// Spotify-guideline corners: 8 pt large art, 4 pt small art.
    static let spotifyArt: CGFloat = 8
    static let spotifyThumb: CGFloat = 4

    /// Large artwork (Player, Now Playing, deck overlays). Approved 16 by
    /// default; Spotify-guideline 8 with the `-HJArtCornerSpotify YES`
    /// launch argument (or `defaults write … HJArtCornerSpotify -bool YES`).
    /// Read once at launch, off by default, so tests and release builds are
    /// unaffected. To make Spotify's corners the default, change
    /// `HJArtCorners.useSpotifyGuideline` to `true`.
    static var art: CGFloat { HJArtCorners.useSpotifyGuideline ? spotifyArt : approvedArt }
    /// Small artwork (mini player, list rows).
    static var thumb: CGFloat { HJArtCorners.useSpotifyGuideline ? spotifyThumb : approvedThumb }
    static let tile: CGFloat = 20
    static let card: CGFloat = 24
}

enum HJArtCorners {
    /// The single switch. Defaults to false (approved prototype radii);
    /// a launch argument can turn it on for side-by-side captures.
    static let useSpotifyGuideline: Bool = UserDefaults.standard.bool(forKey: "HJArtCornerSpotify")
}

enum HJType {
    /// Monospaced uppercase meta line ("TRACK 3 OF 50 · SPOTIFY").
    static let eyebrow = Font.system(.caption2, design: .monospaced, weight: .medium)
    static let eyebrowStrong = Font.system(.caption2, design: .monospaced, weight: .semibold)
    /// Tracking that goes with the eyebrow style.
    static let eyebrowTracking: CGFloat = 0.6
}

enum HJMotion {
    /// Button and tile presses.
    static let press = Animation.spring(response: 0.25, dampingFraction: 0.7)
    /// Small UI state changes.
    static let ui = Animation.snappy
    /// Deck cards settling.
    static let card = Animation.spring(response: 0.35, dampingFraction: 0.8)
    /// Larger expansions and color changes.
    static let expand = Animation.spring(response: 0.45, dampingFraction: 0.85)

    /// The animation, or nil when Reduce Motion is on (state jumps).
    static func gated(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

extension View {
    /// Monospaced uppercase eyebrow text style.
    func hjEyebrow(_ color: Color = Theme.Colors.textSecondary, strong: Bool = false) -> some View {
        self
            .font(strong ? HJType.eyebrowStrong : HJType.eyebrow)
            .tracking(HJType.eyebrowTracking)
            .textCase(.uppercase)
            .foregroundColor(color)
    }

    /// 1 pt hairline on artwork instead of a drop shadow.
    func hjArtHairline(cornerRadius: CGFloat = HJRadius.art) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    /// Marks this view as the source of a zoom transition when a namespace
    /// is provided (mini player artwork → Now Playing).
    @ViewBuilder
    func hjZoomSource(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// Art placeholder: plum square with a quiet music note (no grey boxes or
/// gold gradients while artwork loads).
struct HJArtPlaceholder: View {
    var cornerRadius: CGFloat = HJRadius.art
    var iconSize: CGFloat = 36

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Theme.Colors.plum)
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: iconSize, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.30))
            )
    }
}
