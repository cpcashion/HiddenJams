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
import UIKit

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

    /// Mini player capsule: 56 pt minimum height (the same constant the
    /// view uses), plus 8 pt above and below at accessibility text sizes,
    /// where the artist line drops out and the title may wrap.
    static let miniPlayerMinHeight: CGFloat = 56
    static let miniPlayerAccessibilityVerticalPadding: CGFloat = 8
    /// Expected mini player height for a text size (56 normally, 72 at
    /// accessibility sizes). Larger accessibility sizes can grow past this;
    /// the measured top refines it.
    static func miniPlayerHeight(for dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        dynamicTypeSize.isAccessibilitySize
            ? miniPlayerMinHeight + 2 * miniPlayerAccessibilityVerticalPadding
            : miniPlayerMinHeight
    }

    /// Deterministic top edge of the mini player from the window alone:
    /// window height - bottom safe area - mini player offset - its height.
    /// iPhone 17: 874 - 34 - 92 - 56 = 692. SE: 667 - 0 - 104 - 56 = 507.
    /// At accessibility sizes (72 pt): iPhone 17 676, SE 491.
    static func expectedMiniPlayerTop(windowHeight: CGFloat,
                                      safeAreaBottom: CGFloat,
                                      dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        windowHeight - safeAreaBottom
            - miniPlayerBottomPadding(safeAreaBottom: safeAreaBottom)
            - miniPlayerHeight(for: dynamicTypeSize)
    }

    /// The reserve the Player and Home use under the floating chrome. Correct
    /// on the very first paint: with no measurement yet it comes from the
    /// window metrics (iPhone 17: 198, SE: 176); a measured mini player top
    /// (e.g. taller at accessibility sizes) only refines it.
    static func reserve(window: HJWindowMetrics.Values?,
                        miniPlayerVisible: Bool,
                        measuredMiniPlayerTop: CGFloat?,
                        dynamicTypeSize: DynamicTypeSize = .large,
                        tabBarInset: CGFloat = 100) -> CGFloat {
        guard miniPlayerVisible, let window else { return tabBarInset }
        let top = measuredMiniPlayerTop
            ?? expectedMiniPlayerTop(windowHeight: window.height,
                                     safeAreaBottom: window.safeAreaBottom,
                                     dynamicTypeSize: dynamicTypeSize)
        return inset(screenBottom: window.height, miniPlayerTop: top, tabBarInset: tabBarInset)
    }

    /// Inset for content that scrolls or lays out under the chrome.
    static func inset(screenBottom: CGFloat, miniPlayerTop: CGFloat?, tabBarInset: CGFloat) -> CGFloat {
        guard let miniPlayerTop, screenBottom > miniPlayerTop else { return tabBarInset }
        return max(tabBarInset, screenBottom - miniPlayerTop + gap)
    }
}

/// The window's real height and bottom safe-area inset. SwiftUI's own
/// geometry can't be used for this: a view inside the safe area reports a
/// frame that stops at the safe-area edge (840 pt on a 874 pt iPhone 17),
/// which made the screen bottom and the safe-area edge read the same and
/// hid the home-indicator inset.
enum HJWindowMetrics {
    struct Values: Equatable {
        /// Window height in points (same coordinate space as `.global`).
        var height: CGFloat
        /// Bottom safe-area inset: 34 pt with a home indicator, 0 on SE.
        var safeAreaBottom: CGFloat
    }

    static func current() -> Values? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else { return nil }
        return Values(height: window.bounds.height, safeAreaBottom: window.safeAreaInsets.bottom)
    }
}
