//
//  BottomChromeInset.swift
//  HiddenJams
//
//  The floating chrome (tab bar, plus the mini player when audio is
//  loaded) sits over the bottom of every tab. Instead of a magic bottom
//  padding per screen, ContentView measures where the top of that chrome
//  actually is and passes the inset down, so scroll content and the player
//  clear it on every device (SE: ~148 pt of chrome; iPhone 17: ~182 pt).
//

import SwiftUI

private struct HJBottomChromeInsetKey: EnvironmentKey {
    /// Tab bar only (no mini player): the previous fixed padding.
    static let defaultValue: CGFloat = 100
}

extension EnvironmentValues {
    /// Distance from the bottom screen edge to just above the floating
    /// chrome, in points.
    var hjBottomChromeInset: CGFloat {
        get { self[HJBottomChromeInsetKey.self] }
        set { self[HJBottomChromeInsetKey.self] = newValue }
    }
}

enum HJBottomChrome {
    /// Gap kept between content and the top of the chrome.
    static let gap: CGFloat = 16

    /// Tab bar: 76 pt tall (56 pt buttons + 10 pt padding), 20 pt above the
    /// screen's bottom edge, so its top sits 96 pt up.
    static let tabBarTop: CGFloat = 96
    /// Clear space between the mini player and the tab bar.
    static let miniPlayerGap: CGFloat = 8
    /// The mini player's original offset above the bottom safe area.
    static let miniPlayerBaseOffset: CGFloat = 92

    /// Bottom padding for the mini player (measured from the safe area).
    /// Notched phones already clear the tab bar through their safe area
    /// (92 + 34 pt), so they keep 92. Phones with no bottom safe area (SE)
    /// get 104 so the capsule no longer overlaps the tab bar.
    static func miniPlayerBottomPadding(safeAreaBottom: CGFloat) -> CGFloat {
        max(miniPlayerBaseOffset, tabBarTop + miniPlayerGap - safeAreaBottom)
    }

    /// Inset for content that scrolls or lays out under the chrome.
    static func inset(screenBottom: CGFloat, miniPlayerTop: CGFloat?, tabBarInset: CGFloat) -> CGFloat {
        guard let miniPlayerTop, screenBottom > miniPlayerTop else { return tabBarInset }
        return max(tabBarInset, screenBottom - miniPlayerTop + gap)
    }
}
