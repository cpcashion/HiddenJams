//
//  Polish43Fixtures.swift
//  HiddenJams
//
//  TOOLING ONLY (branch tooling/screens-43-polish, never merged).
//  Native captures of PR #43 (polish restyle, Player C) for the side-by-sides
//  with the /polish/ prototype: same covers, same demo state.
//

#if DEBUG
import SwiftUI
import UIKit
import Combine

enum Polish43Fixtures {
    struct Song { let id, name, artist, art: String; let pop: Int; let followers: Int; let genre: String }
    static let songs: [Song] = [
        Song(id: "p43freq", name: "Frequency", artist: "Del Campo", art: "p43-frequency", pop: 22, followers: 6_200, genre: "house"),
        Song(id: "p43mit", name: "Show Me How", artist: "Men I Trust", art: "p43-mentrust", pop: 60, followers: 900_000, genre: "indie"),
        Song(id: "p43arooj", name: "Mohabbat", artist: "Arooj Aftab", art: "p43-arooj", pop: 45, followers: 120_000, genre: "electronic"),
        Song(id: "p43khru", name: "Maria También", artist: "Khruangbin", art: "p43-khruangbin", pop: 65, followers: 1_500_000, genre: "techno"),
    ]

    static func coverURL(_ name: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: "jpg") { return u }
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(name + ".jpg")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    static func spotifyTrack(_ s: Song) -> SpotifyTrack {
        let artist = SpotifyArtist(spotifyId: s.id + "-artist", name: s.artist, genres: [s.genre],
                                   popularity: s.pop, images: nil, followers: SpotifyFollowers(total: s.followers))
        let images: [SpotifyImage] = coverURL(s.art).map { [SpotifyImage(url: $0, height: 600, width: 600)] } ?? []
        let album = SpotifyAlbum(spotifyId: s.id + "-album", name: s.name, images: images,
                                 releaseDate: nil, tracks: nil, artists: nil)
        return SpotifyTrack(spotifyId: s.id, name: s.name, artists: [artist], album: album, popularity: s.pop,
                            previewUrl: nil, uri: "spotify:track:\(s.id)", durationMs: 30_000)
    }

    static func rec(_ s: Song, suffix: String = "") -> RecommendedTrack {
        let t = spotifyTrack(s)
        return RecommendedTrack(id: s.id + suffix, spotifyURI: t.uri, track: t,
                                matchScore: 0.9, obscurityScore: 0.9, recencyScore: 0.5, totalScore: 0.8,
                                obscurityReason: "capture", matchExplanation: "capture",
                                similarToTrack: nil, similarityReasons: [])
    }

    static let deck: [RecommendedTrack] = songs.map { rec($0) }
    /// Home "Gems found" = 8 (same as the prototype).
    static let gems: [RecommendedTrack] = (0..<8).map { i in rec(songs[i % songs.count], suffix: "-\(i)") }

    static let env: Polish43Env = {
        let e = Polish43Env()
        // Demo state: same as the prototype stills.
        let genres: Set<String> = ["drum and bass", "house", "techno"]
        if let d = try? JSONEncoder().encode(genres) { UserDefaults.standard.set(d, forKey: "selectedGenres") }
        ThemeManager.shared.mode = .dark
        UserDefaults.standard.set(0.14, forKey: "popularitySliderLevel")  // Deep Cuts, popularity <= 25
        e.audio.queue = deck
        e.audio.currentIndex = 0
        e.audio.currentTrack = deck[0]
        e.audio.isPlaying = true
        e.audio.hasPreview = true   // preview loaded, as in the prototype (no "Open in Spotify" pill)
        e.audio.duration = 30
        e.audio.currentTime = 12
        e.auth.user = SpotifyUser(id: "p43", displayName: "Chris", email: nil, images: nil, product: nil)
        var p = e.analyzer.profile
        p.totalTracksAnalyzed = 1248
        p.lastAnalyzed = Date()
        p.genreWeights = ["house": 0.24, "drum and bass": 0.19, "techno": 0.13, "jungle": 0.09, "electronic": 0.08,
                          "indie": 0.07, "ambient": 0.06, "garage": 0.05, "dub": 0.04, "trip hop": 0.03, "soul": 0.02]
        e.analyzer.profile = p
        let libraryCounts: [(String, Int)] = [("house", 298), ("drum and bass", 237), ("techno", 162), ("jungle", 112),
                                              ("electronic", 98), ("indie", 87)]
        var library: [LibraryTrack] = []
        for (g, n) in libraryCounts {
            for i in 0..<n {
                library.append(LibraryTrack(id: "lib-\(g)-\(i)", title: "T\(i)", artistName: "A\(i)", albumName: "Al",
                                            releaseDate: nil, genreNames: [g], durationMs: 200_000, artworkURL: nil,
                                            source: .spotify))
            }
        }
        e.analyzer.libraryTracks = library
        e.engine.discoveredGems = gems
        // "Discovered by genre" pills on Stats > Genres.
        for g in gems where !ListeningStatsStore.shared.plays.contains(where: { $0.trackId == g.id }) {
            ListeningStatsStore.shared.recordPlay(g)
        }
        let quota = DiscoveryQuotaManager.shared
        if quota.isUnlimited { quota.simulateFreeTier = true }
        quota.setUsedThisMonthForCapture(3)
        for s in songs.reversed() where !SavedGemsStore.shared.contains(spotifyTrack(s)) {
            SavedGemsStore.shared.save(spotifyTrack(s))
        }
        return e
    }()

    @ViewBuilder
    static func screen(_ name: String) -> some View {
        let e = env
        // "-nopreview": track without a preview, so "Open in Spotify" shows.
        let _ = { e.audio.hasPreview = !name.contains("nopreview") }()
        Group {
            switch name {
            case "p43:player", "p43:player-nopreview", "p43:player-ax", "p43:player-ax-nopreview": P43Shell(tab: .player, mini: true) {
                PlaylistPlayerView(recommendations: deck, onSave: { _ in })
            }
            case "p43:gems-slow", "p43:gems-warm1", "p43:gems-warm2": P43Shell(tab: .profile, mini: false) {
                P43Pushed { SavedGemsListView() }
            }
            case "p43:home", "p43:home-ax", "p43:home-bottom", "p43:home-bottom-old": P43Shell(tab: .home, mini: true, oldInset: name.hasSuffix("-old")) {
                DashboardView(discoveryEngine: e.engine)
            }
            case "p43:nowplaying": ExpandedPlayerView()
            case "p43:genres": P43Shell(tab: .profile, mini: false) {
                P43Pushed { ProfileStatDetailView(focus: .genres, deckGemCount: 8) }
            }
            case "p43:profile": P43Shell(tab: .profile, mini: false) {
                ProfileView(deckGemCount: 8)
            }
            case "p43:gems": P43Shell(tab: .profile, mini: false) {
                P43Pushed { SavedGemsListView() }
            }
            default: Color.red
            }
        }
        .environmentObject(e.audio)
        .environmentObject(e.auth)
        .environmentObject(e.apple)
        .environmentObject(e.sources)
        .environmentObject(e.analyzer)
        .environmentObject(e.api)
        .environmentObject(ThemeManager.shared)
        .environmentObject(SubscriptionManager.shared)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, name.contains("-ax") ? .accessibility1 : .large)
    }
}

/// Laid out as ContentView + MainTabView: content and the Liquid tab bar
/// (ignoring safe areas), then the mini player 92 pt above the bottom.
private struct P43Shell<Content: View>: View {
    let tab: MainTabView.Tab
    let mini: Bool
    /// Round-1 behaviour: the fixed 100 pt bottom padding (no measured inset).
    var oldInset = false
    @ViewBuilder var content: Content
    // Same measuring as ContentView (BottomChromeInset.swift).
    @State private var miniPlayerTop: CGFloat?
    @State private var screenBottom: CGFloat = 0
    @State private var safeAreaBottomEdge: CGFloat = 0
    static func logChrome(_ what: String, _ v: CGFloat) {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
        print("HJSNAP-INFO chrome \(what)=\(v) uikitSafeBottom=\(w?.safeAreaInsets.bottom ?? -1) windowH=\(w?.bounds.height ?? -1)")
    }
    /// Same as ContentView.miniPlayerBottomPadding (round 3: 104 pt on the SE).
    private var miniPlayerBottomPadding: CGFloat {
        guard screenBottom > 0, safeAreaBottomEdge > 0 else { return HJBottomChrome.miniPlayerBaseOffset }
        // Capture shell: use the window's real bottom safe area (the ContentView-style
        // geometry measurement is logged for comparison, see logChrome).
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
        let safe = w?.safeAreaInsets.bottom ?? max(screenBottom - safeAreaBottomEdge, 0)
        return HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: safe)
    }
    /// HJ_UIKIT_BOTTOM=1: use the window's real height instead of the geometry measurement (diagnostic).
    private var effectiveScreenBottom: CGFloat {
        guard ProcessInfo.processInfo.environment["HJ_UIKIT_BOTTOM"] == "1",
              let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
        else { return screenBottom }
        return w.bounds.height
    }
    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.Colors.backgroundGradient.ignoresSafeArea()
            ZStack(alignment: .bottom) {
                content
                LiquidTabBar(selectedTab: .constant(tab))
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.bottom, 20)
            }
            .ignoresSafeArea()
            .environment(\.hjBottomChromeInset,
                         oldInset ? 100 : HJBottomChrome.inset(screenBottom: effectiveScreenBottom,
                                              miniPlayerTop: mini ? miniPlayerTop : nil,
                                              tabBarInset: 100))
            if mini {
                MiniPlayerView(onTapTrack: {})
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).minY
                    } action: { miniPlayerTop = $0 }
                    .padding(.bottom, miniPlayerBottomPadding)
            }
        }
        .background(
            Color.clear
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { safeAreaBottomEdge = $0; P43Shell<Content>.logChrome("safeEdge", $0) }
        )
        .background(
            Color.clear.ignoresSafeArea()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { screenBottom = $0; P43Shell<Content>.logChrome("screenBottom", $0) }
        )
    }
}

/// A detail screen pushed on a NavigationStack (system back button), as
/// Profile pushes it.
private struct P43Pushed<Detail: View>: View {
    @ViewBuilder var detail: Detail
    @State private var pushed = true
    var body: some View {
        NavigationStack {
            Theme.Colors.backgroundGradient.ignoresSafeArea()
                .navigationDestination(isPresented: $pushed) { detail }
        }
    }
}

final class Polish43Env: ObservableObject {
    let audio = AudioPreviewManager()
    let auth = SpotifyAuthManager()
    let apple = AppleMusicService()
    lazy var sources = MusicSourceManager(spotifyAuth: auth, appleMusic: apple)
    lazy var analyzer = AIProfileAnalyzer(appleMusicService: apple)
    let api = SpotifyAPIService()
    let engine = EnhancedHiddenGemsDiscovery()
}
#endif
