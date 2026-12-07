//
//  HiddenJamsApp.swift
//  HiddenJams
//
//  Created by Christopher Cashion on 11/25/25.
//

import SwiftUI

@main
struct HiddenJamsApp: App {
    @StateObject private var authManager = SpotifyAuthManager()
    @StateObject private var apiService = SpotifyAPIService()
    @StateObject private var profileAnalyzer: AIProfileAnalyzer
    @StateObject private var factsService = MusicFactsService()
    @StateObject private var audioManager = AudioPreviewManager()
    @StateObject private var appleMusicService = AppleMusicService()
    @StateObject private var sourceManager: MusicSourceManager
    @StateObject private var themeManager = ThemeManager.shared
    @StateObject private var subscriptionManager = SubscriptionManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let auth = SpotifyAuthManager()
        let apple = AppleMusicService()
        _authManager = StateObject(wrappedValue: auth)
        _appleMusicService = StateObject(wrappedValue: apple)
        _sourceManager = StateObject(wrappedValue: MusicSourceManager(spotifyAuth: auth, appleMusic: apple))
        _apiService = StateObject(wrappedValue: SpotifyAPIService())
        _profileAnalyzer = StateObject(wrappedValue: AIProfileAnalyzer(appleMusicService: apple))
        _factsService = StateObject(wrappedValue: MusicFactsService())
        let audio = AudioPreviewManager()
        // Full-song mode needs the Spotify token for the Premium check.
        audio.spotifyTokenProvider = { [weak auth] in auth?.accessToken }
        _audioManager = StateObject(wrappedValue: audio)
        // Tapping the watch's "Open in Spotify / Apple Music" alert opens
        // the track (build 78).
        SourceAppOpener.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let shot = ListingCapture.shot {
                // Tooling branch only: App Store listing captures.
                ListingCaptureRoot(shot: shot)
            } else {
                mainContent
            }
            #else
            mainContent
            #endif
        }
        .onChange(of: scenePhase) { phase in
            // Re-check the subscription whenever the app comes forward
            // (renewal, expiry, refund, or purchase on another device).
            if phase == .active {
                Task { await subscriptionManager.refreshStatus() }
            }
        }
    }

    private var mainContent: some View {
        ContentView()
            .environmentObject(authManager)
            .environmentObject(apiService)
            .environmentObject(profileAnalyzer)
            .environmentObject(factsService)
            .environmentObject(audioManager)
            .environmentObject(appleMusicService)
            .environmentObject(sourceManager)
            .environmentObject(themeManager)
            .environmentObject(subscriptionManager)
            // Dynamic: follows the appearance switch on the profile page.
            // Reading themeManager.mode here re-renders on toggle; the
            // @StateObjects above survive (audio keeps playing).
            .preferredColorScheme(themeManager.mode == .light ? .light : .dark)
            // Theme.Colors are static computed properties — invisible to
            // SwiftUI's dependency tracking. Child views whose own inputs
            // didn't change (e.g. dashboard stat numbers) would otherwise
            // keep rendering STALE colors after a toggle. Keying the tree
            // on the mode forces a full rebuild on switch, so every
            // static color re-evaluates for the new theme.
            .id(themeManager.mode)
            .task {
                // Fetch fresh music facts on app launch
                await factsService.fetchMusicFacts()
                // Bring up the Apple Watch link (thumbs up/down remote).
                WatchBridge.shared.activate()
            }
    }
}
