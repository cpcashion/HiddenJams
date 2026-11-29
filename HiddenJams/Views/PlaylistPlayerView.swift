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
    /// Player C cover wash for the current track (nil = plain canvas).
    @State private var coverTint: CoverTintRGB?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var themeManager = ThemeManager.shared
    /// Measured floating chrome (tab bar + mini player), from ContentView.
    @Environment(\.hjBottomChromeInset) private var bottomChromeInset
    /// Measured heights, so the artwork shrinks to whatever room is left
    /// (larger Dynamic Type, the "Open in Spotify" button) instead of the
    /// title block sliding behind the mini player. Seeded with typical values.
    @State private var titleBlockHeight: CGFloat = 122
    @State private var controlsHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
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

            // Player C: wash sampled from the current cover (dark mode only).
            CoverWash(tint: washTint)
                .ignoresSafeArea()
                .animation(HJMotion.gated(.easeInOut(duration: 0.35), reduceMotion: reduceMotion), value: washTint)
            
            GeometryReader { geo in
                let compact = geo.size.height < 700
                let side = artSide(for: geo.size, chromeInset: playerBottomInset)
                VStack(spacing: 0) {
                    // Header
                    header(compact: compact)
                        // Measured (the meta line stacks at accessibility
                        // sizes, so the header can grow past 44 pt).
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { newValue in
                            headerHeight = newValue
                        }
                    
                    // Card Stack: artwork sits right under the header,
                    // title block centered under it (Chris, Nov 28: "info
                    // centered").
                    if let track = currentTrack {
                        cardStack(track, side: side, compact: compact)
                            .padding(.top, HJSpace.s16)
                        Spacer(minLength: controlsGap)
                    } else {
                        Spacer()
                        emptyState
                        Spacer()
                    }
                    
                    // Progress & Controls
                    controlsSection
                        .padding(.horizontal, Theme.Spacing.lg)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { newValue in
                            controlsHeight = newValue
                        }
                        .padding(.bottom, playerBottomInset)
                }
                .frame(width: geo.size.width, height: geo.size.height)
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
        .task(id: currentTrack?.track.album.albumArtURL) {
            await loadCoverTint()
        }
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
    
    private func header(compact: Bool) -> some View {
        HStack {
            Button(action: { 
                if let onMinimize = onMinimize {
                    onMinimize()
                } else {
                    dismiss() 
                }
            }) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.Colors.textPrimary)
                    .frame(width: 44, height: 44)
                    .subtleGlass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Minimize player")
            
            Spacer()
            
            VStack(spacing: 3) {
                Text("Hidden Jams")
                    .font(.headline)
                    .foregroundColor(Theme.Colors.textPrimary)
                
                // One meta line (Chris, Nov 28: "Track counter and source
                // one line"). Free tier: ONE cumulative monthly counter
                // from the quota manager, never the batch size; hidden for
                // subscribers (and shown again if Simulate free tier).
                // Deck source: swipe-right saves go to this service's
                // "HJ - {Genre}" playlist (build 57: source-service-only saves).
                // At accessibility text sizes the line can't fit beside the
                // buttons, so counter and source stack (never truncate the
                // source away); normal sizes keep the single mono line.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 0) {
                        ForEach(headerMetaParts, id: \.self) { part in
                            Text(part)
                                .hjEyebrow(secondaryTextColor)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                    }
                } else {
                    Text(headerMetaLine)
                        .hjEyebrow(secondaryTextColor)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            // Balances the minimize button
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, HJSpace.margin)
        .padding(.top, compact ? 24 : 60)
    }

    /// The meta line split at its separator, for the stacked layout.
    private var headerMetaParts: [String] {
        headerMetaLine.components(separatedBy: " · ")
    }

    /// "TRACK 3 OF 50 · SPOTIFY" (free) or "SPOTIFY" (unlimited).
    private var headerMetaLine: String {
        let source = deckSourceName.uppercased()
        guard !discoveryQuota.isUnlimited else { return source }
        return "Track \(max(discoveryQuota.usedThisMonth, 1)) of \(DiscoveryQuotaManager.freeMonthlyLimit) · \(source)"
    }

    /// Wash only in dark mode; light mode keeps the paper canvas.
    private var washTint: CoverTintRGB? {
        themeManager.isLight ? nil : coverTint
    }

    /// Artist, meta and rarity figures: 72% white on a wash (#A19DA8 drops
    /// below 4.5:1 on mid-tone washes).
    private var secondaryTextColor: Color {
        washTint == nil ? Theme.Colors.textSecondary : Color.white.opacity(CoverTint.secondaryTextOpacity)
    }

    /// Artwork fills the 20 pt column (353 pt on iPhone 17), clamped on short
    /// screens so the title and rarity pill stay above the mini player.
    private func artSide(for size: CGSize, chromeInset: CGFloat) -> CGFloat {
        let column = max(size.width - 2 * HJSpace.margin, 0)
        let compact = size.height < 700
        // Header height is measured; the constant is only the first-frame seed.
        let measuredHeader = headerHeight > 0 ? headerHeight : (compact ? 24 : 60) + 44
        let headerBottom: CGFloat = measuredHeader + HJSpace.s16
        // Title block and controls are measured, not assumed.
        let fit = size.height - headerBottom - titleBlockHeight - controlsHeight - controlsGap - chromeInset
        // Floor keeps a usable hero at extreme text sizes.
        return max(120, min(column, fit))
    }

    /// Minimum space between the rarity pill and the "Open in Spotify"
    /// button. Applied at accessibility sizes, where the extra text height
    /// squeezes the art until the pill touches the button.
    private var controlsGap: CGFloat {
        controlsHeight > 0 && dynamicTypeSize.isAccessibilitySize ? HJSpace.s16 : 0
    }

    /// Clearance under the player: the measured tab bar + mini player,
    /// never less than the previous fixed 120 pt.
    private var playerBottomInset: CGFloat {
        max(120, bottomChromeInset)
    }

    private func loadCoverTint() async {
        let url = currentTrack?.track.album.albumArtURL
        if let cached = CoverTintStore.shared.cachedTint(for: url) {
            coverTint = cached
            return
        }
        let tint = await CoverTintStore.shared.tint(for: url)
        guard !Task.isCancelled else { return }
        coverTint = tint
    }
    
    /// Which service this deck was discovered from. The deck is always
    /// single-source: a Spotify token means Spotify tracks, otherwise the
    /// Apple Music branch (tracks carry "itunes:" IDs).
    private var deckSourceName: String {
        let isAppleMusic = recommendations.first?.track.spotifyId?.hasPrefix("itunes:") ?? false
        return isAppleMusic ? "Apple Music" : "Spotify"
    }
    
    // MARK: - Card Stack
    
    private func cardStack(_ track: RecommendedTrack, side: CGFloat, compact: Bool) -> some View {
        ZStack(alignment: .top) {
            // Render cards from back to front using visibleTracks
            ForEach(visibleTracks, id: \.id) { cardTrack in
                let isCurrentCard = cardTrack.id == track.id
                let isNextCard = !isCurrentCard
                
                cardView(for: cardTrack, isCurrentCard: isCurrentCard, side: side, compact: compact)
                    // Only apply swipe transforms to the current (front) card
                    .scaleEffect(isCurrentCard ? cardScale : 0.95)
                    .offset(x: isCurrentCard ? cardOffset.width : 0, y: 0)
                    .rotationEffect(.degrees(isCurrentCard ? cardRotation : 0))
                    .opacity(isCurrentCard ? cardOpacity : (isNextCard ? 1.0 : 0))
                    .zIndex(isCurrentCard ? 1 : 0)
                    .allowsHitTesting(isCurrentCard)
                    // Smooth spring animation for when next card becomes current
                    .animation(HJMotion.card, value: isCurrentCard)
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
                refreshRevealView(side: side)
                    .opacity(1.0 - cardOpacity) // Reveals as current card fades
                    .zIndex(-1)
            }
        }
    }
    
    // Single card view with album art and text
    private func cardView(for track: RecommendedTrack, isCurrentCard: Bool, side: CGFloat, compact: Bool) -> some View {
        VStack(spacing: 0) {
            // Album art: the hero. Fills the column, r16, hairline, no
            // shadow (polish restyle).
            ZStack {
                CoverArtImage(url: track.track.album.albumArtURL) {
                    HJArtPlaceholder(cornerRadius: HJRadius.art, iconSize: 40)
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: HJRadius.art, style: .continuous))
                .hjArtHairline()
                
                // Only show overlays on current card being swiped
                if isCurrentCard {
                    likeOverlay(side: side)
                    skipOverlay(side: side)
                }
            }
            
            // Track Info - ONLY show for current card to prevent overlap
            if isCurrentCard {
                VStack(spacing: 2) {
                    // Tappable song title - opens track in Spotify (or Apple Music page for Apple tracks)
                    Text(track.track.name)
                        .font(.title.bold())
                        .foregroundColor(Theme.Colors.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .onTapGesture {
                            FullSongOpener.openFullSong(for: track)
                        }

                    // Tappable artist name - opens first artist in Spotify
                    Text(track.track.artistNames)
                        .font(.title3)
                        .foregroundColor(secondaryTextColor)
                        .lineLimit(1)
                        .onTapGesture {
                            if track.track.isSpotifyOrigin,
                               let firstArtist = track.track.artists.first {
                                openSpotifyArtist(id: firstArtist.id)
                            }
                        }

                    // Rarity pill — tap (or swipe up on artwork) for stats
                    RarityPill(rarity: artistRarity, secondary: secondaryTextColor)
                        .onTapGesture { showRaritySheet = true }
                        .padding(.top, compact ? HJSpace.s8 : 14)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, compact ? 14 : HJSpace.s20)
                .padding(.horizontal, HJSpace.margin)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newValue in
                    if newValue > 0 { titleBlockHeight = newValue }
                }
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
    private func refreshRevealView(side: CGFloat) -> some View {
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
        .frame(width: side, height: side)
        .background(
            RoundedRectangle(cornerRadius: HJRadius.art, style: .continuous)
                .fill(Theme.Colors.lavender.opacity(0.18))
        )
    }
    
    // MARK: - Overlays
    
    private func likeOverlay(side: CGFloat) -> some View {
        Group {
            if cardOffset.width > 30 {
                ZStack {
                    RoundedRectangle(cornerRadius: HJRadius.art, style: .continuous)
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
                .frame(width: side, height: side)
                .opacity(min(Double(cardOffset.width) / 100, 1.0))
            }
        }
    }
    
    private func skipOverlay(side: CGFloat) -> some View {
        Group {
            if cardOffset.width < -30 {
                ZStack {
                    RoundedRectangle(cornerRadius: HJRadius.art, style: .continuous)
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
                .frame(width: side, height: side)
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
        // Exhausted deck (polish restyle): lime check, title2, footnote
        // count, lime capsule.
        VStack(spacing: HJSpace.s12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundColor(Theme.Colors.lime)
            
            Text("You've listened to everything")
                .font(.title2.bold())
                .foregroundColor(Theme.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, HJSpace.s8)
            
            Text("Listened to \(recommendations.count) tracks")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundColor(Theme.Colors.textSecondary)
            
            // Refresh button - revealed after all songs
            Button(action: {
                if let onDiscoverMore = onDiscoverMore {
                    onDiscoverMore()
                }
            }) {
                HStack(spacing: HJSpace.s8) {
                    Image(systemName: "sparkles")
                    Text("Refresh")
                }
                .font(.headline)
                .foregroundColor(Theme.Colors.textOnPastel)
                .padding(.horizontal, 28)
                .frame(height: 56)
                .brandGlass(Theme.Colors.lime, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, HJSpace.s12)
        }
        .padding(.horizontal, HJSpace.margin)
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
