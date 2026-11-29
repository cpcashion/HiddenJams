//
//  PolishRestyleTests.swift
//  HiddenJamsTests
//
//  Polish restyle (Player C): genre display casing and the cover-wash clamp
//  that keeps white text readable on every sampled cover color.
//

import Testing
import Foundation
import SwiftUI
@testable import HiddenJams

@MainActor
struct PolishRestyleTests {

    // MARK: - Genre casing

    @Test func genreNamesUseTitleCaseWithLowercaseJoiners() {
        #expect(GenreName.display("drum and bass") == "Drum and Bass")
        #expect(GenreName.display("Drum And Bass") == "Drum and Bass")
        #expect(GenreName.display("hip hop") == "Hip Hop")
        #expect(GenreName.display("r&b") == "R&B")
        #expect(GenreName.display("  house  ") == "House")
        #expect(GenreName.display("the weeknd mix") == "The Weeknd Mix")
    }

    // MARK: - Cover wash clamp

    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> CoverTintRGB {
        CoverTintRGB(r: r / 255, g: g / 255, b: b / 255)
    }

    @Test func clampedWashKeepsWhiteAndSecondaryTextReadable() {
        let samples = [
            rgb(180, 110, 70),   // warm orange cover
            rgb(130, 140, 140),  // grey-teal cover
            rgb(49, 45, 58),     // already dark cover
            rgb(255, 255, 255),  // white cover
            rgb(200, 232, 107),  // lime cover
            rgb(0, 0, 0)         // black cover
        ]
        for sample in samples {
            let wash = CoverTint.clamp(sample)
            #expect(CoverTint.whiteContrast(on: wash) >= CoverTint.minimumContrast)
            #expect(CoverTint.secondaryContrast(on: wash) >= CoverTint.minimumContrast)
            let (_, s, v) = CoverTint.hsv(wash)
            #expect(s <= CoverTint.maxSaturation + 0.0001)
            #expect(v <= CoverTint.maxValue + 0.0001)
        }
    }

    @Test func darkCoverIsLeftAlone() {
        let dark = rgb(49, 45, 58)
        let wash = CoverTint.clamp(dark)
        #expect(abs(wash.r - dark.r) < 0.0001)
        #expect(abs(wash.g - dark.g) < 0.0001)
        #expect(abs(wash.b - dark.b) < 0.0001)
    }

    // MARK: - Bottom chrome inset

    @Test func chromeInsetClearsTheMiniPlayerOnEveryScreen() {
        // SE: 667 pt screen, mini player top at 519 pt (148 pt of chrome).
        #expect(HJBottomChrome.inset(screenBottom: 667, miniPlayerTop: 519, tabBarInset: 100) == 164)
        // iPhone 17: 874 pt screen, mini player top at 692 pt.
        #expect(HJBottomChrome.inset(screenBottom: 874, miniPlayerTop: 692, tabBarInset: 100) == 198)
    }

    @Test func chromeInsetFallsBackToTabBarWithoutMiniPlayer() {
        #expect(HJBottomChrome.inset(screenBottom: 667, miniPlayerTop: nil, tabBarInset: 100) == 100)
        // Before the first measurement (screen height still 0).
        #expect(HJBottomChrome.inset(screenBottom: 0, miniPlayerTop: 519, tabBarInset: 100) == 100)
    }

    // MARK: - Art corners

    @Test func artCornerTokensHoldBothVariants() {
        #expect(HJRadius.approvedArt == 16 && HJRadius.approvedThumb == 8)
        #expect(HJRadius.spotifyArt == 8 && HJRadius.spotifyThumb == 4)
        // Whatever the launch flag says, the live token is one of the two.
        #expect(HJRadius.art == HJRadius.approvedArt || HJRadius.art == HJRadius.spotifyArt)
        #expect(HJRadius.thumb == HJRadius.approvedThumb || HJRadius.thumb == HJRadius.spotifyThumb)
    }

    // MARK: - Mini player vs tab bar

    @Test func miniPlayerClearsTheTabBarOnPhonesWithAndWithoutHomeIndicator() {
        // SE (no bottom safe area): raised from 92 to 104 so it clears the tab bar.
        #expect(HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: 0) == 104)
        // Notched phones (34 pt) keep the existing 92 pt placement.
        #expect(HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: 34) == 92)
        // In both cases the capsule's bottom edge is at least 8 pt above the tab bar's top.
        for safe in [0.0, 20.0, 34.0] {
            let miniBottom = HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: CGFloat(safe)) + CGFloat(safe)
            #expect(miniBottom >= HJBottomChrome.tabBarTop + HJBottomChrome.miniPlayerGap)
        }
    }

    // MARK: - Round 4: window metrics feed the same math

    @Test func notchedAndSEPlacementFromWindowMetrics() {
        // iPhone 17: 874 pt window, 34 pt home-indicator inset.
        let notched = HJWindowMetrics.Values(height: 874, safeAreaBottom: 34)
        let notchedPadding = HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: notched.safeAreaBottom)
        #expect(notchedPadding == 92)
        // Mini top = window - inset - padding - 56 = 692; Player/Home reserve to the WINDOW bottom.
        let notchedTop = notched.height - notched.safeAreaBottom - notchedPadding - 56
        #expect(notchedTop == 692)
        #expect(HJBottomChrome.inset(screenBottom: notched.height, miniPlayerTop: notchedTop, tabBarInset: 100) == 198)

        // iPhone SE: 667 pt window, no inset.
        let se = HJWindowMetrics.Values(height: 667, safeAreaBottom: 0)
        let sePadding = HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: se.safeAreaBottom)
        #expect(sePadding == 104)
        let seTop = se.height - se.safeAreaBottom - sePadding - 56
        #expect(seTop == 507)
        // Home/Player reserve the full chrome (160 + 16 gap) so tiles and Open in Spotify clear it.
        #expect(HJBottomChrome.inset(screenBottom: se.height, miniPlayerTop: seTop, tabBarInset: 100) == 176)
    }

    // MARK: - Round 5: first-paint reserve (no measurement yet)

    @Test func initialReserveIsComputedBeforeAnyMeasurement() {
        let notched = HJWindowMetrics.Values(height: 874, safeAreaBottom: 34)
        let se = HJWindowMetrics.Values(height: 667, safeAreaBottom: 0)
        #expect(HJBottomChrome.expectedMiniPlayerTop(windowHeight: 874, safeAreaBottom: 34) == 692)
        #expect(HJBottomChrome.expectedMiniPlayerTop(windowHeight: 667, safeAreaBottom: 0) == 507)
        // measuredMiniPlayerTop is nil: the very first render already reserves the full chrome.
        #expect(HJBottomChrome.reserve(window: notched, miniPlayerVisible: true, measuredMiniPlayerTop: nil) == 198)
        #expect(HJBottomChrome.reserve(window: se, miniPlayerVisible: true, measuredMiniPlayerTop: nil) == 176)
        // Measured values match the computed ones at normal size, so nothing jumps.
        #expect(HJBottomChrome.reserve(window: notched, miniPlayerVisible: true, measuredMiniPlayerTop: 692) == 198)
        #expect(HJBottomChrome.reserve(window: se, miniPlayerVisible: true, measuredMiniPlayerTop: 507) == 176)
        // A taller mini player (accessibility sizes) refines the reserve upward.
        #expect(HJBottomChrome.reserve(window: se, miniPlayerVisible: true, measuredMiniPlayerTop: 480) == 203)
    }

    @Test func reserveFallsBackToTabBarWhenNothingToClear() {
        let notched = HJWindowMetrics.Values(height: 874, safeAreaBottom: 34)
        #expect(HJBottomChrome.reserve(window: notched, miniPlayerVisible: false, measuredMiniPlayerTop: 692) == 100)
        #expect(HJBottomChrome.reserve(window: nil, miniPlayerVisible: true, measuredMiniPlayerTop: nil) == 100)
    }

    // MARK: - Round 6: accessibility-size first paint

    @Test func miniPlayerHeightFollowsDynamicType() {
        #expect(HJBottomChrome.miniPlayerHeight(for: .large) == 56)
        #expect(HJBottomChrome.miniPlayerHeight(for: .xxxLarge) == 56)
        #expect(HJBottomChrome.miniPlayerHeight(for: .accessibility1) == 72)
        #expect(HJBottomChrome.miniPlayerHeight(for: .accessibility3) == 72)
    }

    @Test func accessibilityFirstPaintReserveKeepsSixteenPointClearance() {
        let notched = HJWindowMetrics.Values(height: 874, safeAreaBottom: 34)
        let se = HJWindowMetrics.Values(height: 667, safeAreaBottom: 0)
        // Accessibility L: mini player tops at 676 (iPhone 17) and 491 (SE).
        #expect(HJBottomChrome.expectedMiniPlayerTop(windowHeight: 874, safeAreaBottom: 34, dynamicTypeSize: .accessibility3) == 676)
        #expect(HJBottomChrome.expectedMiniPlayerTop(windowHeight: 667, safeAreaBottom: 0, dynamicTypeSize: .accessibility3) == 491)
        #expect(HJBottomChrome.reserve(window: notched, miniPlayerVisible: true, measuredMiniPlayerTop: nil, dynamicTypeSize: .accessibility3) == 214)
        #expect(HJBottomChrome.reserve(window: se, miniPlayerVisible: true, measuredMiniPlayerTop: nil, dynamicTypeSize: .accessibility3) == 192)
        // Default sizes are unchanged.
        #expect(HJBottomChrome.reserve(window: notched, miniPlayerVisible: true, measuredMiniPlayerTop: nil, dynamicTypeSize: .large) == 198)
        #expect(HJBottomChrome.reserve(window: se, miniPlayerVisible: true, measuredMiniPlayerTop: nil, dynamicTypeSize: .large) == 176)
    }
}
