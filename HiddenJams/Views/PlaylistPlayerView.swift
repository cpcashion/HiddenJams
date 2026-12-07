//
//  PlaylistPlayerView.swift
//  HiddenJams
//
//  Premium stacked card player - swipe right to like, left to skip.
//  No swipe at all = auto-save: a track that plays to its natural end
//  un-swiped is saved exactly like a swipe right.
//

import SwiftUI
import UIKit

struct PlaylistPlayerView: View {
    @EnvironmentObject var audioPlayer: AudioPreviewManager
    @EnvironmentObject var authManager: SpotifyAuthManager
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var watchBridge = WatchBridge.shared
    @ObservedObject private var discoveryQuota = DiscoveryQuotaManager.shared

    // Rarity reveal state
    @State private var artistRarity: ArtistRarity?
    @State private var showRaritySheet = false
    
    let recommendations: [RecommendedTrack]
    let onSave: (RecommendedTrack) -> Void
    var onMinimize: (() -> Void)? = nil
    var onDiscoverMore: (() -> Void)? = nil
    var isRefreshing: Bool = false
    var refreshProgress: String = ""
    /// Called when the deck is nearly exhausted so the parent can append
    /// another batch (continuous discovery). Returns an outcome so the
    /// latch can clear on empty/error (not only when gem ids change).
    var onPrefetchMore: (() async -> PrefetchOutcome)? = nil
    /// Free limit reached (and not snoozed on TestFlight): show the paywall.
    var onQuotaLimitReached: (() -> Void)? = nil
    
    @State private var savedTracks: Set<String> = []
    @State private var prefetchLatch = PrefetchLatch()
    /// Tracks swiped left (or thumbs-down) this session — never auto-saved,
    /// even if the user goes back to one and lets it play out.
    @State private var skippedTracks: Set<String> = []
    
    // Card swipe state
    @State private var cardOffset: CGSize = .zero
    @State private var cardRotation: Double = 0
    @State private var cardOpacity: Double = 1.0
    @State private var cardScale: Double = 1.0
    @State private var isAnimatingOut = false
    
    // Swipe thresholds
    private let swipeThreshold: CGFloat = 100
    private let maxRotation: Double = 5
    
    private var currentTrack: RecommendedTrack? {
        audioPlayer.currentTrack
    }
    
    // Get visible tracks for the stack (current + next)
    private var visibleTracks: [RecommendedTrack] {
        var tracks: [RecommendedTrack] = []
        let currentIdx = audioPlayer.currentIndex
        
        // Add next track first (it renders behind)
        if currentIdx + 1 < audioPlayer.queue.count {
            tracks.append(audioPlayer.queue[currentIdx + 1])
        }
        // Add current track last (it renders on top)
        if currentIdx < audioPlayer.queue.count {
            tracks.append(audioPlayer.queue[currentIdx])
        }
        return tracks
    }
    
    var body: some View {
        ZStack {
            Theme.Colors.backgroundGradient
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Header
                header
                
                Spacer()
                
                // Card Stack
                if let track = currentTrack {
                    cardStack(track)
                } else {
                    emptyState
                }
                
                Spacer()
                
                // Progress & Controls
                controlsSection
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.bottom, 120)
            }
            
            // Full-screen discovery loading overlay
            if isRefreshing {
                DiscoveryLoadingView(progressMessage: refreshProgress)
                    .transition(.opacity)
            }
        }
        .onAppear {
            syncQueue(with: recommendations)
            maybePrefetchMore()
        }
        .onChange(of: recommendations.map(\.id)) { _ in
            syncQueue(with: recommendations)
            // A successful append still resets empty-retry streak via finish(.appended).
            maybePrefetchMore()
        }
        .onAppear { pushCurrentGemToWatch() }
        .onReceive(audioPlayer.previewBecameReady) { track in
            // Findings 6+7: ready preview + resolved entitlement (consume also gates).
            guard audioPlayer.isDiscoveryDeck else { return }
            guard DiscoveryTrackCountPolicy.allowsConsume(
                previewReady: true,
                entitlementResolved: SubscriptionManager.shared.hasResolvedEntitlement
            ) else { return }
            // Count the card, not the track id: a repeat served in a later
            // deck/position is a new card (build 93 "stuck at 49" loop).
            let key = DiscoveryQuotaState.appearanceKey(trackId: track.id, deckID: audioPlayer.deckID,
                                                        index: audioPlayer.currentIndex)
            _ = discoveryQuota.consume(trackId: key)
        }
        .onChange(of: audioPlayer.currentTrack?.id) { _ in
            enforceQuotaLimit()
            pushCurrentGemToWatch()
            maybePrefetchMore()
            // Profile stats (build 78): log each deck track that comes up.
            if audioPlayer.isDiscoveryDeck, let track = audioPlayer.currentTrack {
                ListeningStatsStore.shared.recordPlay(track)
            }
        }
        .onChange(of: audioPlayer.currentIndex) { _ in
            maybePrefetchMore()
        }
        .onChange(of: audioPlayer.isPlaying) { playing in
            if playing { enforceQuotaLimit() }
            pushCurrentGemToWatch()
        }
        .onChange(of: discoveryQuota.limitSnoozed) { snoozed in
            // TestFlight "Remind me later": the card the paywall stopped on
            // counts now (50 → 51 …), then playback carries on.
            guard snoozed, audioPlayer.isDiscoveryDeck, let track = audioPlayer.currentTrack else { return }
            let key = DiscoveryQuotaState.appearanceKey(trackId: track.id, deckID: audioPlayer.deckID,
                                                        index: audioPlayer.currentIndex)
            _ = discoveryQuota.consume(trackId: key)
            if !audioPlayer.isPlaying { audioPlayer.togglePlayPause() }
        }
        .onAppear { loadRarity() }
        .onChange(of: audioPlayer.currentTrack?.id) { _ in loadRarity() }
        .sheet(isPresented: $showRaritySheet) {
            if let rarity = artistRarity, let track = currentTrack {
                RaritySheet(rarity: rarity, trackName: track.track.name)
            }
        }
        .onReceive(audioPlayer.trackPlayedThrough) { track in
            autoSaveIfUnswiped(track)
        }
        .onChange(of: watchBridge.pendingCommand) { command in
            guard let command else { return }
            watchBridge.pendingCommand = nil
            switch command {
            case .togglePlay:
                audioPlayer.togglePlayPause()
            case .thumbsUp:
                // Thumbs up = the exact same save as a swipe right (genre
                // playlist routing included); thumbs down = skip.
                swipeCardOff(direction: .right, saveMethod: .watch)
            case .thumbsDown:
                swipeCardOff(direction: .left)
            case .openInSource:
                // Handled by WatchBridge → SourceAppOpener (open only).
                break
            }
        }
    }

    /// Auto-save: a deck track that plays to its natural end with no swipe
    /// (no swipe right/left on the phone, no thumbs on the watch) is saved
    /// exactly like a swipe right — the user didn't skip it, so they're
    /// probably enjoying it. Never re-saves a track already saved, and
    /// never saves one the user skipped.
    private func autoSaveIfUnswiped(_ track: RecommendedTrack) {
        // A swipe that is mid-animation decides this card's fate.
        guard !isAnimatingOut else { return }
        guard !skippedTracks.contains(track.id),
              !savedTracks.contains(track.id),
              !SavedGemsStore.shared.hasSaved(trackId: track.id) else { return }
        print("💚 Auto-saving un-swiped track '\(track.track.name)'")
        savedTracks.insert(track.id)
        SavedGemsStore.shared.markSaved(trackId: track.id)
        ListeningStatsStore.shared.recordSave(track, method: .auto)
        onSave(track)
        // Same light haptic as a swipe — only when the user is looking.
        if UIApplication.shared.applicationState == .active {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Keeps the watch showing the gem the user is actually hearing.
    private func pushCurrentGemToWatch() {
        if let track = audioPlayer.currentTrack {
            WatchBridge.shared.pushNowPlaying(
                title: track.track.name,
                artist: track.track.artistNames,
                id: track.id,
                isPlaying: audioPlayer.isPlaying)
        } else {
            WatchBridge.shared.pushNowPlaying(title: nil, artist: nil, id: nil)
        }
    }
    
    // MARK: - Header
    
    private var header: some View {
        HStack {
            Button(action: { 
                if let onMinimize = onMinimize {
                    onMinimize()
                } else {
                    dismiss() 
                }
            }) {
                Image(systemName: "chevron.down")
                    .font(.title2)
                    .foregroundColor(Theme.Colors.textSecondary)
            }
            
            Spacer()
            
            VStack(spacing: 4) {
                Text("Hidden Jams")
                    .font(Theme.Typography.headline)
                    .foregroundColor(Theme.Colors.textPrimary)
                
                // Free tier: ONE cumulative monthly counter from the quota
                // manager ("Track N of 50"), never the batch size. Hidden
                // for subscribers (and shown again if Simulate free tier).
                if !discoveryQuota.isUnlimited {
                    Text("Track \(max(discoveryQuota.usedThisMonth, 1)) of \(DiscoveryQuotaManager.freeMonthlyLimit)")
                        .font(Theme.Typography.caption)
                        .foregroundColor(Theme.Colors.textSecondary)
                }
                
                // Deck source: swipe-right saves go to this service's
                // "HJ - {Genre}" playlist (build 57: source-service-only saves).
                Text(deckSourceName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.Colors.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .brandGlass(Theme.Colors.chipFill, in: Capsule(), interactive: false)
            }
            
            Spacer()
            
            // Placeholder for balance
            Image(systemName: "chevron.down")
                .font(.title2)
                .foregroundColor(.clear)
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.top, 60)
        .padding(.bottom, Theme.Spacing.md)
    }
    
    /// Which service this deck was discovered from. The deck is always
    /// single-source: a Spotify token means Spotify tracks, otherwise the
    /// Apple Music branch (tracks carry "itunes:" IDs).
    private var deckSourceName: String {
        let isAppleMusic = recommendations.first?.track.spotifyId?.hasPrefix("itunes:") ?? false
        return isAppleMusic ? "Apple Music" : "Spotify"
    }
    
    // MARK: - Card Stack
    
    private func cardStack(_ track: RecommendedTrack) -> some View {
        ZStack(alignment: .top) {
            // Render cards from back to front using visibleTracks
            ForEach(visibleTracks, id: \.id) { cardTrack in
                let isCurrentCard = cardTrack.id == track.id
                let isNextCard = !isCurrentCard
                
                cardView(for: cardTrack, isCurrentCard: isCurrentCard)
                    // Only apply swipe transforms to the current (front) card
                    .scaleEffect(isCurrentCard ? cardScale : 0.95)
                    .offset(x: isCurrentCard ? cardOffset.width : 0, y: 0)
                    .rotationEffect(.degrees(isCurrentCard ? cardRotation : 0))
                    .opacity(isCurrentCard ? cardOpacity : (isNextCard ? 1.0 : 0))
                    .zIndex(isCurrentCard ? 1 : 0)
                    .allowsHitTesting(isCurrentCard)
                    // Smooth spring animation for when next card becomes current
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isCurrentCard)
                    .gesture(
                        isCurrentCard ?
                        DragGesture()
                            .onChanged(onDragChanged)
                            .onEnded(onDragEnded)
                        : nil
                    )
            }
            
            // Refresh button behind the last card when there's no next track
            if visibleTracks.count == 1 {
                refreshRevealView
                    .opacity(1.0 - cardOpacity) // Reveals as current card fades
                    .zIndex(-1)
            }
        }
    }
    
    // Single card view with album art and text
    private func cardView(for track: RecommendedTrack, isCurrentCard: Bool) -> some View {
        VStack(spacing: 12) {
            // Album Art with overlays
            ZStack {
                AsyncImage(url: track.track.album.albumArtURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(Theme.Colors.spotifyDarkGray)
                }
                .frame(width: 320, height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                
                // Only show overlays on current card being swiped
                if isCurrentCard {
                    likeOverlay
                    skipOverlay
                }
            }
            .applyShadow(Theme.Shadows.large)
            
            // Track Info - ONLY show for current card to prevent overlap
            if isCurrentCard {
                VStack(spacing: 6) {
                    // Tappable song title - opens track in Spotify (or Apple Music page for Apple tracks)
                    Text(track.track.name)
                        .font(Theme.Typography.title)
                        .foregroundColor(Theme.Colors.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .onTapGesture {
                            FullSongOpener.openFullSong(for: track)
                        }

                    // Tappable artist name - opens first artist in Spotify
                    Text(track.track.artistNames)
                        .font(Theme.Typography.body)
                        .foregroundColor(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .onTapGesture {
                            if track.track.isSpotifyOrigin,
                               let firstArtist = track.track.artists.first {
                                openSpotifyArtist(id: firstArtist.id)
                            }
                        }

                    // Rarity pill — tap (or swipe up on artwork) for stats
                    RarityPill(rarity: artistRarity)
                        .onTapGesture { showRaritySheet = true }
                        .listingCaptureHidesRarity()
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                }
                .padding(.top, 32)
                .padding(.horizontal, Theme.Spacing.md)
            }
        }
    }

    /// Fetch rarity for the current track's artist.
    private func loadRarity() {
        guard let track = currentTrack,
              let artist = track.track.artists.first else {
            artistRarity = nil
            return
        }
        // Don't refetch if already loaded for this artist
        if artistRarity?.artistName == artist.name { return }
        artistRarity = nil
        Task {
            let rarity = await RarityService.shared.rarity(
                for: artist,
                spotifyToken: authManager.accessToken
            )
            await MainActor.run {
                // Only apply if still on the same track
                if currentTrack?.track.artists.first?.name == artist.name {
                    artistRarity = rarity
                }
            }
        }
    }
    
    // MARK: - Queue sync / quota / prefetch

    /// Append when the parent grew the deck; replace only on a true reset
    /// (genre change / fresh Discover). Never restart playback on append.
    private func syncQueue(with tracks: [RecommendedTrack]) {
        let currentIDs = audioPlayer.queue.map(\.id)
        let newIDs = tracks.map(\.id)
        guard currentIDs != newIDs else { return }
        if currentIDs.isEmpty {
            audioPlayer.loadQueue(tracks, isDiscoveryDeck: true)
            return
        }
        // Append: new list starts with the current queue.
        if newIDs.count > currentIDs.count, Array(newIDs.prefix(currentIDs.count)) == currentIDs {
            let appended = Array(tracks.suffix(newIDs.count - currentIDs.count))
            print("🔄 Recommendations grew — appending \(appended.count) without restart")
            audioPlayer.appendToQueue(appended)
            return
        }
        print("🔄 Recommendations replaced — reloading queue")
        audioPlayer.loadQueue(tracks, isDiscoveryDeck: true)
    }

    /// At the free limit (production, or TestFlight before "Remind me later")
    /// the player never moves on to an uncounted card: it pauses and the
    /// paywall comes up, every time.
    private func enforceQuotaLimit() {
        guard audioPlayer.isDiscoveryDeck, let track = audioPlayer.currentTrack else { return }
        guard discoveryQuota.isPaywallRequired else { return }
        let key = DiscoveryQuotaState.appearanceKey(trackId: track.id, deckID: audioPlayer.deckID,
                                                    index: audioPlayer.currentIndex)
        guard !discoveryQuota.countedTrackIds.contains(key) else { return }
        audioPlayer.pause()
        onQuotaLimitReached?()
    }

    private func maybePrefetchMore() {
        guard audioPlayer.isDiscoveryDeck else { return }
        guard !isRefreshing else { return }
        guard !recommendations.isEmpty else { return }
        let remainingInQueue = audioPlayer.queue.count - audioPlayer.currentIndex - 1
        guard remainingInQueue <= 2 else { return }
        // Free users with no remaining monthly slots: don't prefetch; paywall
        // is shown when they try Discover / when parent checks quota.
        if !discoveryQuota.isUnlimited, !discoveryQuota.canDiscover { return }
        guard let onPrefetchMore else { return }
        guard prefetchLatch.begin() else { return }
        print("📡 Near end of batch (\(remainingInQueue) left) — prefetching next")
        Task {
            let outcome = await onPrefetchMore()
            await MainActor.run {
                let shouldRetry = prefetchLatch.finish(outcome)
                print("📡 Prefetch finished: \(outcome), retry=\(shouldRetry)")
                if shouldRetry {
                    // Finding 4: empty/error must not dead-end while quota remains.
                    Task {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        await MainActor.run { maybePrefetchMore() }
                    }
                } else if case .appended(let n) = outcome, n > 0 {
                    maybePrefetchMore()
                }
            }
        }
    }

    // Refresh button that appears behind the last card
    private var refreshRevealView: some View {
        VStack(spacing: Theme.Spacing.lg) {
            Image(systemName: "sparkles")
                .font(.system(size: 50))
                .foregroundColor(Theme.Colors.spotifyGreen)
            
            Text("Discover More")
                .font(Theme.Typography.title)
                .foregroundColor(Theme.Colors.textPrimary)
            
            Button(action: {
                if let onDiscoverMore = onDiscoverMore {
                    onDiscoverMore()
                }
            }) {
                Text("Refresh")
                    .font(Theme.Typography.headline)
                    .foregroundColor(Theme.Colors.textOnPastel)
                    .frame(width: 200)
                    .padding(.vertical, Theme.Spacing.md)
                    .brandGlass(Theme.Colors.lime, in: Capsule())
            }
        }
        .frame(width: 320, height: 320)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Theme.Colors.lavender.opacity(0.18))
        )
    }
    
    // MARK: - Overlays
    
    private var likeOverlay: some View {
        Group {
            if cardOffset.width > 30 {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Theme.Colors.lime.opacity(0.55))
                    
                    VStack(spacing: 6) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 44, weight: .medium))
                            .foregroundColor(.white)
                        Text("LIKE")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 320, height: 320)
                .opacity(min(Double(cardOffset.width) / 100, 1.0))
            }
        }
    }
    
    private var skipOverlay: some View {
        Group {
            if cardOffset.width < -30 {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color(hex: "FF7A85").opacity(0.55))
                    
                    VStack(spacing: 6) {
                        Image(systemName: "xmark")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundColor(.white)
                        Text("SKIP")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 320, height: 320)
                .opacity(min(Double(-cardOffset.width) / 100, 1.0))
            }
        }
    }
    
    // MARK: - Gesture Handlers
    
    private func onDragChanged(_ gesture: DragGesture.Value) {
        guard !isAnimatingOut else { return }
        
        // Horizontal-only card movement
        cardOffset = CGSize(width: gesture.translation.width, height: 0)
        
        // Subtle rotation
        let rotationAmount = gesture.translation.width / 40
        cardRotation = min(max(rotationAmount, -maxRotation), maxRotation)
        
        // Progressive fade as card moves off screen
        let dragDistance = abs(gesture.translation.width)
        let fadeStart: CGFloat = 120
        if dragDistance > fadeStart {
            cardOpacity = max(0.2, 1.0 - Double((dragDistance - fadeStart) / 150))
        } else {
            cardOpacity = 1.0
        }
        
        // Minimal scale reduction
        let scaleReduction = min(dragDistance / 1000, 0.03)
        cardScale = 1.0 - scaleReduction
    }
    
    private func onDragEnded(_ gesture: DragGesture.Value) {
        guard !isAnimatingOut else { return }

        // Swipe UP for rarity stats: strong vertical, minimal horizontal.
        // Checked first so it doesn't fight the left/right card swipe.
        let height = gesture.translation.height
        if height < -80 && abs(gesture.translation.width) < 50 {
            showRaritySheet = true
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                cardOffset = .zero
                cardRotation = 0
            }
            return
        }

        let velocity = gesture.predictedEndLocation.x - gesture.location.x
        let width = gesture.translation.width

        // Use velocity to make throwing feel more natural
        let shouldSwipeRight = width > swipeThreshold || (width > 40 && velocity > 200)
        let shouldSwipeLeft = width < -swipeThreshold || (width < -40 && velocity < -200)
        
        if shouldSwipeRight {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
            swipeCardOff(direction: .right)
        } else if shouldSwipeLeft {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
            swipeCardOff(direction: .left)
        } else {
            // Snap back to center
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                cardOffset = .zero
                cardRotation = 0
                cardOpacity = 1.0
                cardScale = 1.0
            }
        }
    }
    
    private enum SwipeDirection {
        case left, right
    }
    
    private func swipeCardOff(direction: SwipeDirection,
                              saveMethod: ListeningStatsStore.SaveMethod = .swipe) {
        isAnimatingOut = true
        
        let screenWidth = UIScreen.main.bounds.width
        let exitOffset: CGFloat = direction == .right ? screenWidth + 100 : -screenWidth - 100
        let exitRotation: Double = direction == .right ? 8 : -8
        
        // Animate current card off screen
        withAnimation(.easeOut(duration: 0.3)) {
            cardOffset = CGSize(width: exitOffset, height: 0)
            cardRotation = exitRotation
            cardOpacity = 0
            cardScale = 0.95
        }
        
        // After animation completes, update state
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // Handle like/skip action
            if direction == .right, let track = currentTrack {
                // Already auto-saved or saved before: don't add it twice.
                let alreadySaved = savedTracks.contains(track.id)
                    || SavedGemsStore.shared.hasSaved(trackId: track.id)
                savedTracks.insert(track.id)
                SavedGemsStore.shared.markSaved(trackId: track.id)
                if !alreadySaved {
                    ListeningStatsStore.shared.recordSave(track, method: saveMethod)
                    onSave(track)
                }
            } else if direction == .left, let track = currentTrack {
                skippedTracks.insert(track.id)
            }
            
            // Check if there's a next track
            let hasNextTrack = audioPlayer.currentIndex + 1 < audioPlayer.queue.count
            
            isAnimatingOut = false
            
            if hasNextTrack {
                // Reset card state for the new current card
                cardOffset = .zero
                cardRotation = 0
                cardOpacity = 1.0
                cardScale = 1.0
                
                // Move to next track
                audioPlayer.playNext()
            } else {
                // Last track - DON'T reset card state, keep it off-screen
                // so the refresh button stays visible
                audioPlayer.playNext()
            }
        }
    }
    
    // MARK: - Controls
    
    private var controlsSection: some View {
        VStack(spacing: Theme.Spacing.lg) {
            // Playback controls live in the persistent mini-player shelf
            // (tap it to expand the full player) — not duplicated here.
            // Swipe hints were removed: they collided with the shelf and
            // swipe gestures are universal.
            
            // Open in Spotify (if no preview)
            if !audioPlayer.hasPreview, let track = currentTrack {
                Button(action: {
                    if let url = URL(string: "https://open.spotify.com/track/\(track.id)") {
                        UIApplication.shared.open(url)
                    }
                }) {
                    HStack {
                        Image(systemName: "arrow.up.right.circle.fill")
                        Text("Open in Spotify")
                    }
                    .font(Theme.Typography.headline)
                    .foregroundColor(Theme.Colors.buttonText)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.sm)
                    .brandGlass(Theme.Colors.lime, in: Capsule())
                }
            }
            // Refresh button removed - shown in empty state only
        }
    }
    
    private var emptyState: some View {
        VStack(spacing: Theme.Spacing.lg) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(Theme.Colors.spotifyGreen)
            
            Text("You've Listened to Everything!")
                .font(Theme.Typography.title)
                .foregroundColor(Theme.Colors.textPrimary)
            
            Text("Listened to \(recommendations.count) tracks")
                .font(Theme.Typography.body2)
                .foregroundColor(Theme.Colors.textSecondary)
            
            // Refresh button - revealed after all songs
            Button(action: {
                if let onDiscoverMore = onDiscoverMore {
                    onDiscoverMore()
                }
            }) {
                HStack {
                    Image(systemName: "sparkles")
                    Text("Refresh")
                }
                .font(Theme.Typography.headline)
                .foregroundColor(Theme.Colors.textOnPastel)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.md)
                .brandGlass(Theme.Colors.lime, in: Capsule())
            }
            .padding(.top, Theme.Spacing.md)
        }
        .padding(Theme.Spacing.xl)
    }
    
    // MARK: - Helpers
    
    // MARK: - Spotify Deep Links

    // (Track deep links now centralized in FullSongOpener.)

    private func openSpotifyArtist(id: String) {
        // Try Spotify app deep link first, falls back to web
        let spotifyAppURL = URL(string: "spotify:artist:\(id)")
        let webURL = URL(string: "https://open.spotify.com/artist/\(id)")
        
        if let appURL = spotifyAppURL, UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = webURL {
            UIApplication.shared.open(webURL)
        }
    }
}
