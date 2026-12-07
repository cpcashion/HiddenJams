//
//  ListingSwipeCaptureUITests.swift
//  HiddenJamsUITests
//
//  TOOLING ONLY (branch tooling/screens-listing-v1, never merged).
//  Drives a real right-swipe on the discovery card in listing capture mode
//  and HOLDS the finger mid-swipe so the CI script can take simulator
//  screenshots of the card in flight (the LIKE overlay, before release).
//  Never releases far enough to save. Always passes: it only moves a finger.
//

import XCTest

final class ListingSwipeCaptureUITests: XCTestCase {

    @MainActor
    func testHoldMidSwipe() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchEnvironment["HJ_LISTING_SHOT"] = "swipe"
        if let dir = ProcessInfo.processInfo.environment["HJ_COVER_DIR"] {
            app.launchEnvironment["HJ_COVER_DIR"] = dir
        }
        app.launch()
        // Let covers load and the player settle.
        Thread.sleep(forTimeInterval: 8)
        print("HJLISTING-SWIPE start")
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.36))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.35))
        // Slow drag, then hold for the screenshot loop.
        start.press(forDuration: 0.25, thenDragTo: end,
                    withVelocity: .slow,
                    thenHoldForDuration: 14)
        print("HJLISTING-SWIPE released")
        Thread.sleep(forTimeInterval: 1)
    }
}
