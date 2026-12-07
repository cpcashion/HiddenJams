//
//  ListingCaptureFixtures.swift
//  HiddenJams
//
//  TOOLING ONLY (branch tooling/screens-listing-v1, never merged).
//  DEBUG-only launch mode for App Store listing captures on the iOS
//  simulator. When the app is launched with HJ_LISTING_SHOT=<shot> in its
//  environment it shows one real build 94 screen, laid out the way
//  ContentView / MainTabView compose it, fed with real Apple Music catalog
//  tracks (iTunes lookup data, "itunes:<trackId>" ids, the same mapping the
//  discovery pipeline uses). No staged counts, no signed-in user.
//
//  Covers are downloaded by CI into HJ_COVER_DIR (<trackId>.jpg); if a file
//  is missing the real 600x600 artwork URL is used.
//

import SwiftUI

extension View {
    /// The listing shots hide the rarity pill (opacity only, so the real
    /// layout and spacing are unchanged). No effect outside capture mode.
    @ViewBuilder
    func listingCaptureHidesRarity() -> some View {
        #if DEBUG
        if ListingCapture.hidesRarity { self.opacity(0) } else { self }
        #else
        self
        #endif
    }
}

#if DEBUG
import UIKit
import Combine

enum ListingCapture {
    static var shot: String? {
        let v = ProcessInfo.processInfo.environment["HJ_LISTING_SHOT"]
        return (v?.isEmpty ?? true) ? nil : v
    }
    static var hidesRarity: Bool { shot != nil }

    /// Real catalog rows (iTunes lookup, Dec 7 2026, country=us).
    static let catalogJSON = """
    [
     {"trackId":1628539536,"trackName":"Synthwave","artistName":"Nariman Mamedov","collectionName":"Synthwave - Single","primaryGenreName":"Alternative","releaseDate":"2021-06-30T12:00:00Z","trackTimeMillis":242791,
      "previewUrl":"https://audio-ssl.itunes.apple.com/itunes-assets/AudioPreview122/v4/34/17/01/34170160-079f-880d-971e-6639f050a60b/mzaf_2137068571452045599.plus.aac.p.m4a",
      "trackViewUrl":"https://music.apple.com/us/album/synthwave/1628539475?i=1628539536",
      "artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/Music122/v4/9d/51/fc/9d51fc1e-c386-c17f-77b7-a1936f1ce7ed/2_001_Nariman_Mamedov_-_Synthwave.jpg/100x100bb.jpg"},
     {"trackId":1894082576,"trackName":"Deeper","artistName":"Liquefaction","collectionName":"Deeper - EP","primaryGenreName":"Jungle/Drum'n'bass","releaseDate":"2026-05-29T12:00:00Z","trackTimeMillis":273071,
      "previewUrl":"https://audio-ssl.itunes.apple.com/itunes-assets/AudioPreview221/v4/7e/2c/35/7e2c3590-16fb-1c9e-c7ba-fdfa0e02c2d5/mzaf_11511454228205827125.plus.aac.p.m4a",
      "trackViewUrl":"https://music.apple.com/us/album/deeper/1894082575?i=1894082576",
      "artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/Music211/v4/05/26/c0/0526c0c7-331e-e5eb-2453-5e9251330bf7/824296319840_cover.jpg/100x100bb.jpg"},
     {"trackId":6764216626,"trackName":"Footwork Juke","artistName":"Shaun Hastings","collectionName":"INDUSTRIAL STRENGTH DRUM & BASS - EP","primaryGenreName":"Dance","releaseDate":"2026-04-06T12:00:00Z","trackTimeMillis":169988,
      "previewUrl":"https://audio-ssl.itunes.apple.com/itunes-assets/AudioPreview221/v4/0b/74/3b/0b743bcc-610c-8160-22c8-1657447a710a/mzaf_2401413641676011546.plus.aac.p.m4a",
      "trackViewUrl":"https://music.apple.com/us/album/footwork-juke/1895689115?i=6764216626",
      "artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/b4/72/6f/b4726f44-39fb-b685-d679-71d5235583c5/605468222072_cover.jpg/100x100bb.jpg"},
     {"trackId":1649061551,"trackName":"Glitch Hop","artistName":"dj12mind","collectionName":"Volume Twenty Two","primaryGenreName":"Instrumental","releaseDate":"2022-10-31T12:00:00Z","trackTimeMillis":198552,
      "previewUrl":"https://audio-ssl.itunes.apple.com/itunes-assets/AudioPreview112/v4/f9/e7/81/f9e78135-67d9-ac7d-0df3-56beb13f5b27/mzaf_11058327152637743959.plus.aac.p.m4a",
      "trackViewUrl":"https://music.apple.com/us/album/glitch-hop/1649061548?i=1649061551",
      "artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/Music112/v4/e4/dd/57/e4dd57ac-2936-a34e-ad3f-2a6f2f4ab14a/859766505478_cover.jpg/100x100bb.jpg"}
    ]
    """

    static let rows: [ItunesPreviewService.ItunesTrack] = {
        (try? JSONDecoder().decode([ItunesPreviewService.ItunesTrack].self,
                                   from: Data(catalogJSON.utf8))) ?? []
    }()

    /// SpotifyTrack via the app's own iTunes mapping; artwork swapped for
    /// the CI-downloaded local copy of the same 600x600 image when present.
    static func track(_ row: ItunesPreviewService.ItunesTrack) -> SpotifyTrack {
        let t = row.toSpotifyTrack(previewURL: row.previewUrl, popularity: 0)
        guard let dir = ProcessInfo.processInfo.environment["HJ_COVER_DIR"], !dir.isEmpty else { return t }
        let file = URL(fileURLWithPath: dir).appendingPathComponent("\(row.trackId).jpg")
        guard FileManager.default.fileExists(atPath: file.path) else { return t }
        let album = SpotifyAlbum(spotifyId: t.album.spotifyId, name: t.album.name,
                                 images: [SpotifyImage(url: file, height: 600, width: 600)],
                                 releaseDate: t.album.releaseDate, tracks: nil, artists: nil)
        return SpotifyTrack(spotifyId: t.spotifyId, name: t.name, artists: t.artists, album: album,
                            popularity: t.popularity, previewUrl: t.previewUrl, uri: t.uri,
                            durationMs: t.durationMs)
    }

    static func recommended(_ t: SpotifyTrack) -> RecommendedTrack {
        RecommendedTrack(id: t.id, spotifyURI: t.uri, track: t,
                         matchScore: 0.9, obscurityScore: 0.9, recencyScore: 0.5,
                         totalScore: 0.8, obscurityReason: "listing capture",
                         matchExplanation: "listing capture", similarToTrack: nil,
                         similarityReasons: [])
    }

    static let tracks: [SpotifyTrack] = rows.map { ListingCapture.track($0) }
    static let all: [RecommendedTrack] = tracks.map { ListingCapture.recommended($0) }

    /// The deck rotated so `first` (a trackId) is the current card.
    static func deck(startingWith first: Int) -> [RecommendedTrack] {
        let i = rows.firstIndex(where: { $0.trackId == first }) ?? 0
        return Array(all[i...] + all[..<i])
    }

    static func deckFor(_ shot: String) -> [RecommendedTrack] {
        switch shot {
        case "expanded": return deck(startingWith: 1894082576)   // Liquefaction
        case "swipe": return deck(startingWith: 6764216626)      // Shaun Hastings
        case "expanded2": return deck(startingWith: 1649061551)  // dj12mind
        default: return deck(startingWith: 1628539536)           // Nariman Mamedov
        }
    }
}

final class ListingEnv: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    let auth = SpotifyAuthManager()
    let apple = AppleMusicService()
    lazy var sources = MusicSourceManager(spotifyAuth: auth, appleMusic: apple)
    lazy var analyzer = AIProfileAnalyzer(appleMusicService: apple)
    let audio = AudioPreviewManager()
    let api = SpotifyAPIService()
    let facts = MusicFactsService()
    let engine = EnhancedHiddenGemsDiscovery()
    let deck: [RecommendedTrack]

    init(shot: String) {
        deck = ListingCapture.deckFor(shot)
        // Free account, first track of the month (what a new user sees).
        let quota = DiscoveryQuotaManager.shared
        if quota.isUnlimited { quota.simulateFreeTier = true }
        quota.setUsedThisMonthForCapture(1)
        // Preset queue: PlaylistPlayerView.syncQueue sees no change, so
        // nothing is loaded or played; the transport shows a playing state.
        audio.queue = deck
        audio.currentIndex = 0
        audio.currentTrack = deck.first
        audio.currentTrackId = deck.first?.id
        audio.hasPreview = true
        audio.duration = 30
        audio.currentTime = 11
        audio.isPlaying = true
        if shot == "home" || shot == "slider" {
            // Slider dragged toward Deep (0 = most obscure).
            UserDefaults.standard.set(0.06, forKey: "popularitySliderLevel")
        }
        if shot == "genres" { OnboardingParityFixtures.settleGlow = true }
        if shot == "saved" {
            let store = SavedGemsStore.shared
            for t in ListingCapture.tracks.reversed() where !store.contains(t) { store.save(t) }
        }
    }
}

/// Root view for capture mode.
struct ListingCaptureRoot: View {
    let shot: String
    @StateObject private var env: ListingEnv
    @State private var showSheet = false
    @State private var showSaved = false

    init(shot: String) {
        self.shot = shot
        _env = StateObject(wrappedValue: ListingEnv(shot: shot))
    }

    var body: some View {
        content
            .environmentObject(env.auth)
            .environmentObject(env.apple)
            .environmentObject(env.sources)
            .environmentObject(env.analyzer)
            .environmentObject(env.audio)
            .environmentObject(env.api)
            .environmentObject(env.facts)
            .environmentObject(ThemeManager.shared)
            .environmentObject(SubscriptionManager.shared)
            .preferredColorScheme(.dark)
            .sheet(isPresented: $showSheet) {
                ExpandedPlayerView()
                    .environmentObject(env.audio)
                    .environmentObject(env.auth)
            }
            .task {
                guard shot == "expanded" || shot == "expanded2" || shot == "saved" else { return }
                try? await Task.sleep(nanoseconds: 900_000_000)
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    if shot == "saved" { showSaved = true } else { showSheet = true }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch shot {
        case "home":
            ListingShell(tab: .home, mini: true) {
                DashboardView(discoveryEngine: env.engine)
            }
        case "slider":
            ListingShell(tab: .home, mini: true) { ListingSliderCanvas() }
        case "genres":
            OnboardingParityFixtures.screen("04-mood")
        case "saved":
            ListingShell(tab: .profile, mini: false) {
                NavigationStack {
                    Theme.Colors.backgroundGradient.ignoresSafeArea()
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationTitle("Profile")
                        .navigationDestination(isPresented: $showSaved) { SavedGemsListView() }
                }
            }
        default: // player, swipe, expanded, expanded2
            // build 94 shows the mini player shelf on the Play tab
            ListingShell(tab: .player, mini: true) {
                PlaylistPlayerView(recommendations: env.deck, onSave: { _ in })
            }
        }
    }
}

/// Home's real PopularitySliderView (and the crowd behind it) laid out as
/// DashboardView places it, without the analysis-dependent cards around it
/// (a fresh simulator has no analysed library). Used only as a slider crop.
private struct ListingSliderCanvas: View {
    @StateObject private var settings = PopularitySliderSettings()
    var body: some View {
        ZStack {
            Theme.Colors.backgroundGradient.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    Color.clear.frame(height: 220)
                    PopularitySliderView(popularityLevel: $settings.popularityLevel, settings: settings)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 100)
            }
        }
        .background(
            ConcertCrowdView(popularityLevel: $settings.popularityLevel)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }
}

/// ContentView + MainTabView composition: content, the Liquid tab bar,
/// then the mini player shelf 92pt up where ContentView shows it.
private struct ListingShell<Content: View>: View {
    let tab: MainTabView.Tab
    let mini: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.Colors.backgroundGradient.ignoresSafeArea()
            ZStack(alignment: .bottom) {
                ZStack { content() }
                LiquidTabBar(selectedTab: .constant(tab))
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.bottom, 20)
            }
            .ignoresSafeArea()
            if mini && ContentView.showsMiniPlayer(on: tab) {
                MiniPlayerView(onTapTrack: {})
                    .zIndex(2)
                    .padding(.bottom, 92)
            }
        }
    }
}
#endif
