//
//  AppleMusicRarityTests.swift
//  HiddenJamsTests
//
//  Apple Music artists carry no Spotify popularity or followers, and the
//  rarity score used to come from Spotify popularity alone, so every Apple
//  Music track scored 100 - 50 = 50 ("EMERGING") however obscure it was.
//  They now score from Last.fm listeners; Spotify artists are unchanged.
//

import Testing
import Foundation
@testable import HiddenJams

@MainActor
struct AppleMusicRarityTests {

    // MARK: - Stubs

    /// Call counter shared between a stub (a value type) and the test.
    final class Calls: @unchecked Sendable { var count = 0; var ids: [[String]] = [] }

    struct StubLastFm: ArtistListenerStatsProviding {
        var listeners: Int?
        var calls = Calls()
        func getArtistInfo(name: String) async throws -> LastFmArtistInfo {
            calls.count += 1
            guard let listeners else { throw LastFmError.invalidResponse }
            let json = """
            {"name": "\(name)", "stats": {"listeners": "\(listeners)", "playcount": "\(listeners * 7)"}}
            """
            return try JSONDecoder().decode(LastFmArtistInfo.self, from: Data(json.utf8))
        }
    }

    struct StubSpotify: SpotifyArtistDetailsProviding {
        var popularity: Int?
        var calls = Calls()
        func getArtists(ids: [String], token: String) async throws -> [SpotifyArtist] {
            calls.count += 1
            calls.ids.append(ids)
            return ids.map {
                SpotifyArtist(spotifyId: $0, name: "Full", genres: ["techno"], popularity: popularity,
                              images: nil, followers: SpotifyFollowers(total: 871))
            }
        }
    }

    private func service(listeners: Int?, spotifyPopularity: Int? = nil) -> RarityService {
        RarityService(spotifyAPI: StubSpotify(popularity: spotifyPopularity),
                      lastFm: StubLastFm(listeners: listeners))
    }

    // MARK: - Fixtures: the two ways an Apple Music artist reaches the player

    /// Apple Music library / discovery candidate (LibraryTrack path): nil id.
    private func libraryArtist() -> SpotifyArtist {
        LibraryTrack(
            id: "applemusic:123", title: "Song", artistName: "Tiny Band", albumName: "Album",
            releaseDate: nil, genreNames: ["Indie"], durationMs: 180_000, artworkURL: nil,
            source: .appleMusic
        ).toSpotifyTrack(popularity: 12).artists[0]
    }

    /// iTunes Search fallback candidate (ItunesTrack path): "itunesartist:…" id.
    private func itunesArtist() -> SpotifyArtist {
        ItunesPreviewService.ItunesTrack(
            trackId: 9, trackName: "Song", artistName: "Tiny Band", previewUrl: nil,
            trackViewUrl: nil, artworkUrl100: nil, collectionName: "Album",
            primaryGenreName: "Indie", releaseDate: nil, trackTimeMillis: 1000
        ).toSpotifyTrack(previewURL: nil, popularity: 12).artists[0]
    }

    private func spotifyArtist(popularity: Int?) -> SpotifyArtist {
        SpotifyArtist(spotifyId: "4abc", name: "Earthrumental", genres: nil, popularity: popularity,
                      images: nil, followers: nil)
    }

    // MARK: - Root cause: the inputs

    @Test func appleMusicArtistsCarryNoSpotifyPopularityOrFollowers() {
        for artist in [libraryArtist(), itunesArtist()] {
            #expect(artist.popularity == nil)
            #expect(artist.followers == nil)
        }
        #expect(libraryArtist().spotifyId == nil)
        #expect(itunesArtist().spotifyId?.hasPrefix("itunesartist:") == true)
    }

    // MARK: - Apple Music now scores from Last.fm listeners

    @Test func appleMusicScoreFollowsLastFmListeners() async {
        // 12,000 listeners is obscure. It used to score a neutral 50 / EMERGING.
        for artist in [itunesArtist(), libraryArtist()] {
            let r = await service(listeners: 12_000).rarity(for: artist, spotifyToken: nil)
            #expect(r.basis == .lastFm)
            #expect(r.lastFmListeners == 12_000)
            #expect(r.score == TasteRarity.score(forListeners: 12_000))
            #expect(r.score == 80)
            #expect(r.tier == .rare)
        }
    }

    @Test func appleMusicScoreSpreadsAcrossTiers() async {
        let tiny = await service(listeners: 400).rarity(for: itunesArtist(), spotifyToken: nil)
        let mid = await service(listeners: 50_000).rarity(for: itunesArtist(), spotifyToken: nil)
        let big = await service(listeners: 5_000_000).rarity(for: itunesArtist(), spotifyToken: nil)
        #expect(tiny.tier == .mythic && tiny.score == 100)
        #expect(mid.tier == .emerging)
        #expect(big.tier == .known)
        #expect(tiny.score > mid.score && mid.score > big.score)
    }

    @Test func appleMusicWithoutAnySignalIsUnknownNotFakedAndNotCached() async {
        let lastFm = StubLastFm(listeners: nil)
        let svc = RarityService(spotifyAPI: StubSpotify(), lastFm: lastFm)
        let r = await svc.rarity(for: itunesArtist(), spotifyToken: nil)
        #expect(r.basis == .unknown)
        #expect(r.score == 50)
        #expect(r.rarerThanCaption == "Not enough listener data to rank this artist yet")
        // A failed lookup is retried, not cached for the session.
        _ = await svc.rarity(for: itunesArtist(), spotifyToken: nil)
        #expect(lastFm.calls.count == 2)
    }

    @Test func appleMusicNeverCallsSpotifyEvenWithAToken() async {
        let spotify = StubSpotify(popularity: 3)
        let svc = RarityService(spotifyAPI: spotify, lastFm: StubLastFm(listeners: 12_000))
        let a = await svc.rarity(for: libraryArtist(), spotifyToken: "token")
        let b = await svc.rarity(for: itunesArtist(), spotifyToken: "token")
        #expect(spotify.calls.count == 0)
        #expect(a.basis == .lastFm && b.basis == .lastFm)
    }

    @Test func libraryArtistWithNilIdIsCachedByName() async {
        let lastFm = StubLastFm(listeners: 12_000)
        let svc = RarityService(spotifyAPI: StubSpotify(), lastFm: lastFm)
        _ = await svc.rarity(for: libraryArtist(), spotifyToken: nil)
        _ = await svc.rarity(for: libraryArtist(), spotifyToken: nil)   // fresh artist value, nil id
        #expect(lastFm.calls.count == 1)
        #expect(RarityService.cacheKey(for: libraryArtist()) == "name:tinyband")
    }

    // MARK: - Spotify unchanged

    @Test func spotifyPopularityStillDrivesTheScore() async {
        // Last.fm says 5M listeners; Spotify popularity 6 still wins.
        let r = await service(listeners: 5_000_000).rarity(for: spotifyArtist(popularity: 6), spotifyToken: nil)
        #expect(r.basis == .spotify)
        #expect(r.score == 94)
        #expect(r.tier == .ultraRare)
        #expect(r.rarerThanCaption == "Rarer than 94.0% of artists on Spotify")
    }

    @Test func spotifyArtistIsStillEnrichedFromSpotify() async {
        let spotify = StubSpotify(popularity: 20)
        let svc = RarityService(spotifyAPI: spotify, lastFm: StubLastFm(listeners: 5_000_000))
        let r = await svc.rarity(for: spotifyArtist(popularity: nil), spotifyToken: "token")
        #expect(spotify.calls.ids == [["4abc"]])
        #expect(r.score == 80)
        #expect(r.followers == 871)
        #expect(r.basis == .spotify)
    }

    @Test func tierCutoffsUnchanged() {
        func tier(_ pop: Int) -> ArtistRarity.Tier {
            RarityService.makeRarity(artistName: "x", followers: nil, popularity: pop,
                                     lastFmListeners: nil, lastFmPlaycount: nil, genres: []).tier
        }
        #expect(tier(5) == .mythic)      // score 95
        #expect(tier(6) == .ultraRare)   // 94
        #expect(tier(15) == .ultraRare)  // 85
        #expect(tier(16) == .rare)       // 84
        #expect(tier(30) == .rare)       // 70
        #expect(tier(31) == .emerging)   // 69
        #expect(tier(50) == .emerging)   // 50
        #expect(tier(51) == .known)      // 49
    }

    // MARK: - Footer wording

    @Test func footerNamesTheSignalBehindTheScore() {
        func caption(_ b: ArtistRarity.Basis) -> String {
            ArtistRarity(tier: .rare, score: 80, followers: nil, popularity: nil, lastFmListeners: nil,
                         lastFmPlaycount: nil, genres: [], artistName: "x", basis: b).rarerThanCaption
        }
        #expect(caption(.spotify) == "Rarer than 80.0% of artists on Spotify")
        #expect(caption(.lastFm) == "Rarer than 80.0% of artists, by Last.fm listeners")
        #expect(!caption(.lastFm).contains("Spotify"))
        // Existing call sites that don't pass `basis` keep the Spotify wording.
        let legacy = ArtistRarity(tier: .ultraRare, score: 94, followers: 871, popularity: 6,
                                  lastFmListeners: nil, lastFmPlaycount: nil, genres: [], artistName: "x")
        #expect(legacy.rarerThanCaption == "Rarer than 94.0% of artists on Spotify")
    }
}
