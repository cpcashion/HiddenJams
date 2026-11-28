//
//  AppleMusicRarityTests.swift
//  HiddenJamsTests
//
//  Apple Music artists carry no Spotify popularity or followers, and the
//  rarity score used to come from Spotify popularity alone, so every Apple
//  Music track scored 100 - 50 = 50 ("EMERGING") however obscure it was.
//

import Testing
import Foundation
@testable import HiddenJams

@MainActor
struct AppleMusicRarityTests {

    // MARK: - Stubs

    struct StubLastFm: ArtistListenerStatsProviding {
        var listeners: Int?
        func getArtistInfo(name: String) async throws -> LastFmArtistInfo {
            guard let listeners else { throw LastFmError.invalidResponse }
            let json = """
            {"name": "\(name)", "stats": {"listeners": "\(listeners)", "playcount": "\(listeners * 7)"}}
            """
            return try JSONDecoder().decode(LastFmArtistInfo.self, from: Data(json.utf8))
        }
    }

    struct StubSpotify: SpotifyArtistDetailsProviding {
        func getArtists(ids: [String], token: String) async throws -> [SpotifyArtist] { [] }
    }

    private func service(listeners: Int?) -> RarityService {
        RarityService(spotifyAPI: StubSpotify(), lastFm: StubLastFm(listeners: listeners))
    }

    // MARK: - Fixtures: the two ways an Apple Music artist reaches the player

    /// Apple Music library / discovery candidate (LibraryTrack path).
    private func libraryArtist() -> SpotifyArtist {
        let track = LibraryTrack(
            id: "applemusic:123", title: "Song", artistName: "Tiny Band", albumName: "Album",
            releaseDate: nil, genreNames: ["Indie"], durationMs: 180_000, artworkURL: nil,
            source: .appleMusic
        ).toSpotifyTrack(popularity: 12)
        return track.artists[0]
    }

    /// iTunes Search fallback candidate (ItunesTrack path).
    private func itunesArtist() -> SpotifyArtist {
        ItunesPreviewService.ItunesTrack(
            trackId: 9, trackName: "Song", artistName: "Tiny Band", previewUrl: nil,
            trackViewUrl: nil, artworkUrl100: nil, collectionName: "Album",
            primaryGenreName: "Indie", releaseDate: nil, trackTimeMillis: 1000
        ).toSpotifyTrack(previewURL: nil, popularity: 12).artists[0]
    }

    // MARK: - Current behavior (characterization)

    @Test func appleMusicArtistsCarryNoSpotifyPopularityOrFollowers() {
        for artist in [libraryArtist(), itunesArtist()] {
            #expect(artist.popularity == nil)
            #expect(artist.followers == nil)
        }
    }

    @Test func appleMusicArtistScoresNeutral50EvenWhenLastFmSaysObscure() async {
        // Last.fm says 12,000 listeners (obscure) — the score ignores it.
        let rarity = await service(listeners: 12_000).rarity(for: itunesArtist(), spotifyToken: nil)
        #expect(rarity.lastFmListeners == 12_000)
        #expect(rarity.score == 50)
        #expect(rarity.tier == .emerging)
    }
}
