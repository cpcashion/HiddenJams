//
//  PolishRestyleTests.swift
//  HiddenJamsTests
//
//  Polish restyle (Player C): genre display casing and the cover-wash clamp
//  that keeps white text readable on every sampled cover color.
//

import Testing
import Foundation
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
}
