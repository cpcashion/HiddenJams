import Foundation

/// How rare an artist is, computed from Spotify + Last.fm signals.
/// Spotify's public API does not expose "monthly listeners" — so rarity is
/// derived from popularity (inverted) when the artist has it, and from
/// Last.fm listeners otherwise (every Apple Music artist).
struct ArtistRarity {
    enum Tier: String {
        case mythic
        case ultraRare
        case rare
        case emerging
        case known

        var emoji: String {
            switch self {
            case .mythic: return "💎"
            case .ultraRare: return "🔥"
            case .rare: return "✨"
            case .emerging: return "🌱"
            case .known: return "🎵"
            }
        }

        var label: String {
            switch self {
            case .mythic: return "MYTHIC"
            case .ultraRare: return "ULTRA RARE"
            case .rare: return "RARE"
            case .emerging: return "EMERGING"
            case .known: return "KNOWN"
            }
        }

        var tagline: String {
            switch self {
            case .mythic: return "virtually undiscovered"
            case .ultraRare: return "deeper than deep cuts"
            case .rare: return "a true hidden gem"
            case .emerging: return "on the rise"
            case .known: return "gaining traction"
            }
        }
    }

    /// Where `score` came from.
    enum Basis: String {
        /// 100 - Spotify popularity.
        case spotify
        /// Mapped from Last.fm listener count (`TasteRarity.score(forListeners:)`).
        case lastFm
        /// No usable signal: `score` is a neutral 50, not a measurement.
        case unknown
    }

    let tier: Tier
    /// 0-100, higher = rarer. See `basis` for how it was derived.
    let score: Int
    let followers: Int?
    let popularity: Int?
    let lastFmListeners: Int?
    let lastFmPlaycount: Int?
    let genres: [String]
    let artistName: String
    /// Defaults to `.spotify` so existing call sites keep their meaning.
    var basis: Basis = .spotify

    /// e.g. 99.7 for "rarer than 99.7% of artists on Spotify"
    var rarerThanPercent: Double {
        Double(score)
    }

    /// Rarity sheet footer, worded for the signal behind the score.
    var rarerThanCaption: String {
        switch basis {
        case .spotify:
            return String(format: "Rarer than %.1f%% of artists on Spotify", rarerThanPercent)
        case .lastFm:
            return String(format: "Rarer than %.1f%% of artists, by Last.fm listeners", rarerThanPercent)
        case .unknown:
            return "Not enough listener data to rank this artist yet"
        }
    }

    var formattedFollowers: String? {
        guard let followers else { return nil }
        if followers >= 1_000_000 {
            return String(format: "%.1fM", Double(followers) / 1_000_000)
        } else if followers >= 1_000 {
            return String(format: "%.1fK", Double(followers) / 1_000)
        }
        return "\(followers)"
    }
}

/// The slice of `LastFmService` rarity needs (lets tests stub the network).
protocol ArtistListenerStatsProviding {
    func getArtistInfo(name: String) async throws -> LastFmArtistInfo
}
extension LastFmService: ArtistListenerStatsProviding {}

/// The slice of `SpotifyAPIService` rarity needs (lets tests stub the network).
protocol SpotifyArtistDetailsProviding {
    func getArtists(ids: [String], token: String) async throws -> [SpotifyArtist]
}
extension SpotifyAPIService: SpotifyArtistDetailsProviding {}

/// Computes artist rarity from Spotify + Last.fm. Cached per session.
class RarityService {
    static let shared = RarityService()

    private var cache: [String: ArtistRarity] = [:]
    private let spotifyAPI: SpotifyArtistDetailsProviding
    private let lastFmService: ArtistListenerStatsProviding

    init(spotifyAPI: SpotifyArtistDetailsProviding = SpotifyAPIService(),
         lastFm: ArtistListenerStatsProviding = LastFmService()) {
        self.spotifyAPI = spotifyAPI
        self.lastFmService = lastFm
    }

    /// Rarity for an artist. Fetches full Spotify details + Last.fm stats if
    /// not cached. Spotify token is optional (Apple Music-only users get
    /// Last.fm data only, and their score comes from Last.fm listeners).
    func rarity(for artist: SpotifyArtist, spotifyToken: String?) async -> ArtistRarity {
        let cacheKey = Self.cacheKey(for: artist)
        if let cached = cache[cacheKey] { return cached }

        var followers = artist.followers?.total
        var popularity = artist.popularity
        var genres = artist.genres ?? []

        // Enrich from Spotify if details are missing and we have a token.
        // Only real Spotify ids can be looked up: Apple Music artists have a
        // nil id or a namespaced one ("itunesartist:…") that Spotify rejects.
        if let token = spotifyToken, (followers == nil || popularity == nil),
           let spotifyID = Self.spotifyID(of: artist) {
            if let full = try? await spotifyAPI.getArtists(ids: [spotifyID], token: token).first {
                followers = full.followers?.total ?? followers
                popularity = full.popularity ?? popularity
                if genres.isEmpty { genres = full.genres ?? [] }
            }
        }

        // Last.fm crowd stats (independent of Spotify)
        var lfmListeners: Int?
        var lfmPlaycount: Int?
        if let info = try? await lastFmService.getArtistInfo(name: artist.name) {
            let l = info.listeners
            if l > 0 { lfmListeners = l }
            if let pc = Int(info.stats?.playcount ?? ""), pc > 0 { lfmPlaycount = pc }
        }

        let rarity = Self.makeRarity(
            artistName: artist.name,
            followers: followers,
            popularity: popularity,
            lastFmListeners: lfmListeners,
            lastFmPlaycount: lfmPlaycount,
            genres: genres
        )
        // Never cache a "no signal" result: a Last.fm hiccup shouldn't pin an
        // artist to a neutral 50 for the rest of the session.
        if rarity.basis != .unknown { cache[cacheKey] = rarity }
        return rarity
    }

    /// Pure scoring (no network). Spotify popularity wins when present, so
    /// Spotify artists score exactly as before; otherwise Last.fm listeners.
    static func makeRarity(artistName: String,
                           followers: Int?,
                           popularity: Int?,
                           lastFmListeners: Int?,
                           lastFmPlaycount: Int?,
                           genres: [String]) -> ArtistRarity {
        let score: Int
        let basis: ArtistRarity.Basis
        if let popularity {
            score = 100 - popularity
            basis = .spotify
        } else if let listeners = lastFmListeners, listeners > 0 {
            score = TasteRarity.score(forListeners: listeners)
            basis = .lastFm
        } else {
            score = 100 - SpotifyTrack.neutralPopularity
            basis = .unknown
        }
        let tier: ArtistRarity.Tier
        switch score {
        case 95...100: tier = .mythic
        case 85..<95: tier = .ultraRare
        case 70..<85: tier = .rare
        case 50..<70: tier = .emerging
        default: tier = .known
        }
        return ArtistRarity(
            tier: tier,
            score: max(0, min(100, score)),
            followers: followers,
            popularity: popularity,
            lastFmListeners: lastFmListeners,
            lastFmPlaycount: lastFmPlaycount,
            genres: genres,
            artistName: artistName,
            basis: basis
        )
    }

    /// A real Spotify artist id, or nil for Apple Music / iTunes artists
    /// (nil id, or a namespaced one containing ":").
    static func spotifyID(of artist: SpotifyArtist) -> String? {
        guard let id = artist.spotifyId, !id.isEmpty, !id.contains(":") else { return nil }
        return id
    }

    /// Stable cache key. `SpotifyArtist.id` is a fresh random UUID whenever
    /// spotifyId is nil (Apple Music library artists), so it never hit the
    /// cache; key those by normalized name instead.
    static func cacheKey(for artist: SpotifyArtist) -> String {
        if let id = artist.spotifyId, !id.isEmpty { return id }
        return "name:" + artist.name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    func clearCache() {
        cache.removeAll()
    }
}
