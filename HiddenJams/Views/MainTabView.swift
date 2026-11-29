import SwiftUI

struct MainTabView: View {
    @StateObject private var discoveryEngine = EnhancedHiddenGemsDiscovery()
    @EnvironmentObject var profileAnalyzer: AIProfileAnalyzer
    
    // Auth is likely environment
    @EnvironmentObject var authManager: SpotifyAuthManager
    @EnvironmentObject var apiService: SpotifyAPIService
    @EnvironmentObject var appleMusicService: AppleMusicService
    
    @Binding var selectedTab: Tab
    
    // Cache Spotify playlist IDs by name ("HJ - Rock", ...)
    @State private var playlistIdsByName: [String: String] = [:]
    
    /// Build 78: which Profile stats section a Home pill asked to show.
    @State private var profileFocus: ProfileStatFocus?
    
    
    enum Tab {
        case home, player, profile
    }
    
    init(selectedTab: Binding<Tab>) {
        self._selectedTab = selectedTab
        // Hide default tab bar
        UITabBar.appearance().isHidden = true
    }
    
    var body: some View {
        ZStack(alignment: .bottom) {
            // Main Content - Use ZStack with opacity to KEEP views alive
            // This prevents layout recalculation when switching tabs
            ZStack {
                // Home tab - always exists, visibility controlled by opacity
                DashboardView(
                    discoveryEngine: discoveryEngine,
                    onShowPlayer: { selectedTab = .player },
                    onShowProfile: { selectedTab = .profile },
                    onShowStat: { stat in
                        profileFocus = stat
                        selectedTab = .profile
                    }
                )
                .opacity(selectedTab == .home ? 1 : 0)
                .zIndex(selectedTab == .home ? 1 : 0)
                
                // Player tab
                Group {
                    if discoveryEngine.isDiscovering {
                        ZStack {
                            Theme.Colors.backgroundGradient.ignoresSafeArea()
                            DiscoveryLoadingView(progressMessage: discoveryEngine.discoveryProgress)
                        }
                    } else if discoveryEngine.discoveredGems.isEmpty {
                        EmptyPlayerStateView { selectedTab = .home }
                    } else {
                        PlaylistPlayerView(
                            recommendations: discoveryEngine.discoveredGems,
                            onSave: { track in
                                Task {
                                    await saveTrackToHiddenJams(track)
                                }
                            },
                            onMinimize: {
                                selectedTab = .home
                            },
                            onDiscoverMore: {
                                Task { _ = await fetchMoreDiscoveries(append: true) }
                            },
                            isRefreshing: discoveryEngine.isDiscovering,
                            refreshProgress: discoveryEngine.discoveryProgress,
                            onPrefetchMore: {
                                await fetchMoreDiscoveries(append: true)
                            },
                            onQuotaLimitReached: {
                                discoveryEngine.showPaywall = true
                            }
                        )
                    }
                }
                .opacity(selectedTab == .player ? 1 : 0)
                .zIndex(selectedTab == .player ? 1 : 0)
                
                // Profile tab - always exists, visibility controlled by opacity
                ProfileView(statFocus: $profileFocus, deckGemCount: discoveryEngine.discoveredGems.count, discoveryEngine: discoveryEngine)
                    .environmentObject(profileAnalyzer)
                    .opacity(selectedTab == .profile ? 1 : 0)
                    .zIndex(selectedTab == .profile ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // Custom Liquid Tab Bar
            LiquidTabBar(selectedTab: $selectedTab)
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, 20)
            
        }
        .ignoresSafeArea()
        .sheet(isPresented: $discoveryEngine.showPaywall) {
            PaywallView()
                .environmentObject(SubscriptionManager.shared)
        }
    }
    
    // MARK: - Continuous discovery

    /// Prefetch / Discover More: append the next batch without resetting the
    /// monthly counter or restarting playback. Caps to remaining free slots.
    @MainActor
    @discardableResult
    private func fetchMoreDiscoveries(append: Bool) async -> PrefetchOutcome {
        let quota = DiscoveryQuotaManager.shared
        if !quota.isUnlimited, !quota.canDiscover {
            discoveryEngine.showPaywall = true
            return .exhausted
        }
        let beforeCount = discoveryEngine.discoveredGems.count
        let token = authManager.accessToken
        // Spotify users fall back to the non-Spotify engine while Spotify
        // access is limited (invited testers only), so seed it like Apple users.
        let usesSpotifyDeck = token != nil && !SpotifyAccessMonitor.shared.isLimitedNow
        let appleSeeds = usesSpotifyDeck ? [] : profileAnalyzer.libraryTracks
        var selectedGenres: Set<String>? = nil
        if let selectedGenresData = UserDefaults.standard.data(forKey: "selectedGenres"),
           let decoded = try? JSONDecoder().decode(Set<String>.self, from: selectedGenresData) {
            selectedGenres = decoded
        }
        await discoveryEngine.discoverHiddenGems(
            profile: profileAnalyzer.profile,
            userTracks: profileAnalyzer.userLibraryTracks.map { $0.id },
            userLibrary: profileAnalyzer.userLibraryTracks,
            selectedGenres: selectedGenres,
            token: token,
            appleMusicSeeds: appleSeeds,
            count: 50,
            appendResults: append,
            popularityOverride: PopularitySliderSettings().popularityThreshold,
            followerOverride: PopularitySliderSettings().followerThreshold
        )
        if discoveryEngine.showPaywall {
            return .exhausted
        }
        let added = discoveryEngine.discoveredGems.count - beforeCount
        if added > 0 {
            return .appended(added)
        }
        if let message = discoveryEngine.errorMessage {
            let lower = message.lowercased()
            if lower.contains("everything we found") || lower.contains("try another genre") {
                return .exhausted
            }
            return .failed
        }
        return .empty
    }

    // MARK: - Save to Hidden Jams Playlist
    
    private func saveTrackToHiddenJams(_ track: RecommendedTrack) async {
        // Swipe-right saves to the service the track was discovered from —
        // and only that service. The deck is always single-source (a Spotify
        // token means a Spotify deck, otherwise Apple Music), and the track
        // is guaranteed to exist on its source service, so there is no
        // cross-service track lookup to fail. (Build 57: stopped saving to
        // both services when both are connected — the dual-save produced
        // spurious red "not available" error toasts, now removed entirely.)
        // Build 79: one "Hidden Jams" playlist unless the user turned on
        // "Separate playlists by genre" in Profile.
        let playlistName = GenrePlaylistRouter.destinationPlaylistName(
            for: track,
            sessionGenres: currentSessionGenres(),
            separateByGenre: GenrePlaylistRouter.separatesByGenre)
        let isAppleMusicTrack = track.track.spotifyId?.hasPrefix("itunes:") ?? false

        if isAppleMusicTrack {
            if let (success, message) = await saveTrackToAppleMusicPlaylist(track, playlistName: playlistName) {
                if !success {
                    print("⚠️ Apple Music save failed for '\(track.track.name)': \(message)")
                }
            } else {
                // Apple Music not connected (e.g. a Spotify user while
                // Spotify is invited-testers-only gets the non-Spotify deck):
                // keep the save in the in-app collection.
                await MainActor.run { SavedGemsStore.shared.save(track) }
            }
            return
        }

        // Spotify-branch track -> Spotify playlist only. Without Spotify
        // there's no Spotify playlist — save to the in-app collection.
        guard authManager.isAuthenticated else {
            await MainActor.run {
                SavedGemsStore.shared.save(track)
            }
            return
        }

        // Check for token expiration first
        if authManager.isTokenExpired {
            print("🔄 Token expired, refreshing before saving...")
            let refreshed = await withCheckedContinuation { continuation in
                authManager.refreshAccessToken { success in
                    continuation.resume(returning: success)
                }
            }
            guard refreshed else { return }
        }

        guard let token = authManager.accessToken else {
            print("❌ No access token available")
            return
        }
        
        do {
            // Get or create the genre playlist
            let playlistId = try await getOrCreatePlaylist(named: playlistName, token: token)
            
            // Add the track to the playlist
            let trackUri = "spotify:track:\(track.id)"
            try await apiService.addTracksToPlaylist(
                playlistId: playlistId,
                uris: [trackUri],
                token: token
            )
            
            print("✅ Successfully saved '\(track.track.name)' to '\(playlistName)' playlist")
        } catch APIError.httpError(let statusCode) where statusCode == 401 {
            print("⚠️ 401 Unauthorized, attempting to refresh token and retry...")
            let refreshed = await withCheckedContinuation { continuation in
                authManager.refreshAccessToken { success in
                    continuation.resume(returning: success)
                }
            }
            
            if refreshed, let newToken = authManager.accessToken {
                do {
                    // Retry with new token
                    let playlistId = try await getOrCreatePlaylist(named: playlistName, token: newToken)
                    let trackUri = "spotify:track:\(track.id)"
                    try await apiService.addTracksToPlaylist(
                        playlistId: playlistId,
                        uris: [trackUri],
                        token: newToken
                    )
                    print("✅ Successfully saved '\(track.track.name)' to '\(playlistName)' playlist (after refresh)")
                } catch {
                    print("❌ Failed to save track after retry: \(error)")
                }
            }
        } catch {
            print("❌ Failed to save track to '\(playlistName)': \(error)")
        }
    }

    /// The genres selected for the current discovery session (persisted by
    /// the genre picker). Drives per-genre playlist routing.
    private func currentSessionGenres() -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: "selectedGenres"),
              let decoded = try? JSONDecoder().decode(Set<String>.self, from: data) else {
            return []
        }
        return decoded
    }
    
    // MARK: - Save to Apple Music Playlist

    /// Swipe-right for Apple Music users: resolves the track to an Apple Music
    /// catalog ID and adds it to the routed genre playlist ("HJ - Rock", ...,
    /// falling back to "Hidden Gems") in their library.
    /// Returns a user-facing message describing the outcome — success or the
    /// real reason it failed. NEVER silent: a swipe that "saves" must tell
    /// the user where their track went.
    /// - Returns: `(true, message)` on success, `(false, reason)` on failure,
    ///   or `nil` when Apple Music isn't the active source (nothing to say).
    private func saveTrackToAppleMusicPlaylist(_ track: RecommendedTrack, playlistName: String) async -> (Bool, String)? {
        guard appleMusicService.isConnected else { return nil }
        guard appleMusicService.isAuthorized else {
            return (false, "Apple Music isn't authorized — reconnect it on the Profile tab to save to your library.")
        }
        guard let storeID = await appleMusicStoreID(for: track) else {
            return (false, "Couldn't find '\(track.track.name)' in the Apple Music catalog — kept in your in-app gems only.")
        }
        do {
            try await appleMusicService.saveTrackToPlaylist(named: playlistName, storeID: storeID)
            print("✅ Saved '\(track.track.name)' to the Apple Music '\(playlistName)' playlist")
            return (true, "Saved to \(playlistName) ✓")
        } catch {
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            print("❌ Apple Music playlist save failed for '\(track.track.name)': \(error)")
            return (false, reason)
        }
    }

    /// Maps a discovered track to its iTunes Store ID. Apple-branch tracks
    /// already carry it ("itunes:<id>"); Spotify-branch tracks are resolved
    /// through the iTunes Search API by name + artist.
    private func appleMusicStoreID(for track: RecommendedTrack) async -> Int? {
        let spotifyId = track.track.spotifyId ?? ""
        if spotifyId.hasPrefix("itunes:"), let id = Int(spotifyId.dropFirst("itunes:".count)) {
            return id
        }
        let artist = track.track.artists.first?.name ?? ""
        let found = await ItunesPreviewService().searchTrack(name: track.track.name, artist: artist)
        return found?.trackId
    }

    /// Finds or creates a Spotify playlist by name, caching IDs per name so
    /// genre playlists ("HJ - Rock", ...) are resolved once per session.
    private func getOrCreatePlaylist(named name: String, token: String) async throws -> String {
        // Return cached ID if available
        if let cachedId = await MainActor.run(body: { playlistIdsByName[name] }) {
            return cachedId
        }
        
        // Search for existing Hidden Jams playlist
        let playlists = try await apiService.getUserPlaylists(token: token)
        
        if let existingPlaylist = playlists.first(where: { $0.name == name }) {
            await MainActor.run {
                playlistIdsByName[name] = existingPlaylist.id
            }
            print("📝 Found existing '\(name)' playlist: \(existingPlaylist.id)")
            return existingPlaylist.id
        }
        
        // Create new playlist if it doesn't exist. The user profile may not
        // be loaded yet even when authenticated — fetch it on demand instead
        // of failing with "User ID not available".
        if authManager.user?.id == nil, let token = authManager.accessToken {
            if let user = try? await apiService.getCurrentUser(token: token) {
                await MainActor.run {
                    authManager.user = user
                    UserDataManager.shared.saveUserProfile(user)
                }
            }
        }
        guard let userId = authManager.user?.id else {
            throw NSError(domain: "MainTabView", code: 1, userInfo: [NSLocalizedDescriptionKey: "User ID not available"])
        }
        
        let newPlaylist = try await apiService.createPlaylist(
            userId: userId,
            name: name,
            description: "Underground gems discovered by Hidden Jams",
            token: token
        )
        
        await MainActor.run {
            playlistIdsByName[name] = newPlaylist.id
        }
        
        print("🎵 Created new '\(name)' playlist: \(newPlaylist.id)")
        return newPlaylist.id
    }
}

struct LiquidTabBar: View {
    @Binding var selectedTab: MainTabView.Tab
    /// Observed so the glass tint follows a theme change while visible.
    @ObservedObject private var themeManager = ThemeManager.shared
    
    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 16) {
                LiquidTabButton(
                    activeIcon: "house.fill",
                    inactiveIcon: "house",
                    label: "Home",
                    isSelected: selectedTab == .home
                ) {
                    selectedTab = .home
                }
                
                LiquidTabButton(
                    activeIcon: "play.circle.fill",
                    inactiveIcon: "play.circle",
                    label: "Player",
                    isSelected: selectedTab == .player
                ) {
                    selectedTab = .player
                }
                
                LiquidTabButton(
                    activeIcon: "person.fill",
                    inactiveIcon: "person",
                    label: "Profile",
                    isSelected: selectedTab == .profile
                ) {
                    selectedTab = .profile
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 10)
        }
        // Dark translucent liquid-glass capsule (build 76 references).
        .glassEffect(
            .regular
                .tint(themeManager.isLight ? Color.white.opacity(0.25) : Color.black.opacity(0.45))
                .interactive(),
            in: .capsule
        )
        // No drop shadow (polish restyle): the glass carries its own depth,
        // matching the mini player capsule above it.
    }
}

struct LiquidTabButton: View {
    let activeIcon: String
    let inactiveIcon: String
    /// VoiceOver name (build 94: "Profile" is in the App Review steps).
    var label: String = ""
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
            action()
        }) {
            // Selected tab = lime disc with a black glyph; others are
            // plain glyphs on the glass capsule.
            Image(systemName: isSelected ? activeIcon : inactiveIcon)
                .font(.system(size: 22, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Theme.Colors.textOnPastel : Theme.Colors.textSecondary)
                .frame(width: 56, height: 56)
                // Build 78: the selected lime disc is tinted Liquid Glass
                // (same lime), merging with the bar's glass capsule.
                .glassEffect(
                    isSelected ? .regular.tint(Theme.Colors.lime.opacity(0.55)).interactive() : .identity,
                    in: Circle()
                )
                .background(
                    Circle()
                        .fill(Theme.Colors.lime)
                        .opacity(isSelected ? 1 : 0)
                )
                .frame(width: 64, height: 56)
                .contentShape(Rectangle())
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct EmptyPlayerStateView: View {
    let action: () -> Void
    
    var body: some View {
        ZStack {
            Theme.Colors.backgroundGradient.ignoresSafeArea()
            
            // Polish restyle: plum tile, Dynamic Type, lime 56 pt CTA.
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: HJRadius.card, style: .continuous)
                    .fill(Theme.Colors.plum)
                    .frame(width: 88, height: 88)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 34, weight: .regular))
                            .foregroundColor(Color.white.opacity(0.55))
                    )
                    .hjArtHairline(cornerRadius: HJRadius.card)
                
                Text("No music yet")
                    .font(.title2.bold())
                    .foregroundColor(Theme.Colors.textPrimary)
                    .padding(.top, HJSpace.s24)
                
                Text("Start a discovery session on Home to fill your player")
                    .font(.subheadline)
                    .foregroundColor(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.top, HJSpace.s8)
                
                Button(action: action) {
                    Text("Go to Home")
                        .font(.headline)
                        .foregroundColor(Theme.Colors.buttonText)
                        .padding(.horizontal, 28)
                        .frame(height: 56)
                        .brandGlass(Theme.Colors.lime, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, HJSpace.s24)
            }
        }
    }
}

