//
//  ContentView.swift
//  SpotifyHiddenGems
//
//  Root view coordinator
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var authManager: SpotifyAuthManager
    @EnvironmentObject var sourceManager: MusicSourceManager

    @StateObject private var audioManager = AudioPreviewManager()
    @State private var selectedTab: MainTabView.Tab = .home
    @State private var showExpandedPlayer = false
    /// Mini player artwork → Now Playing zoom (polish restyle).
    @Namespace private var playerZoom
    /// Measured floating chrome (see BottomChromeInset.swift).
    @State private var miniPlayerTop: CGFloat?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Only a re-render trigger (rotation / window resize); the numbers come
    /// from the window itself (see HJWindowMetrics).
    @State private var containerSize: CGSize = .zero
    /// Set ONLY by the taste profile's final "Start digging" (onboarding
    /// v5). Existing installs already have it: earlier builds set it on
    /// every launch with a connected source.
    @AppStorage(DiscoveryQuotaManager.onboardingCompletedKey) private var onboardingCompleted = false

    /// The mini player shows on every tab except Profile.
    static func showsMiniPlayer(on tab: MainTabView.Tab) -> Bool {
        tab != .profile
    }

    /// Mini player offset above the bottom safe area: 92 pt, or more on
    /// phones with no home indicator so it clears the tab bar (see
    /// HJBottomChrome). Uses the window's real bottom safe-area inset (34 pt
    /// on notched phones, 0 on SE); stays 92 until a window exists.
    private var miniPlayerBottomPadding: CGFloat {
        guard let window = HJWindowMetrics.current() else {
            return HJBottomChrome.miniPlayerBaseOffset
        }
        return HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: window.safeAreaBottom)
    }

    /// Reserve under the floating chrome, right on first paint (computed from
    /// the window metrics); the measured mini player top only refines it.
    private var bottomChromeReserve: CGFloat {
        HJBottomChrome.reserve(
            window: HJWindowMetrics.current(),
            miniPlayerVisible: Self.showsMiniPlayer(on: selectedTab) && audioManager.currentTrack != nil,
            measuredMiniPlayerTop: miniPlayerTop,
            dynamicTypeSize: dynamicTypeSize)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Background gradient
            Theme.Colors.backgroundGradient
                .ignoresSafeArea()

            if sourceManager.hasConnectedSource && onboardingCompleted {
                MainTabView(selectedTab: $selectedTab)
                    .environmentObject(audioManager)
                    .environment(\.hjBottomChromeInset, bottomChromeReserve)
                    .transition(.opacity.combined(with: .scale))
                    .zIndex(1)

                // Persistent mini-player shelf — visible on Home and Play
                // whenever audio is loaded (hidden on Profile, where it
                // covered the list and crowded the tab bar; build 88
                // feedback). Tap to expand into the full Now Playing screen.
                // This is the ONLY playback chrome; the swipe deck is pure
                // discovery.
                if Self.showsMiniPlayer(on: selectedTab) {
                    MiniPlayerView(onTapTrack: { showExpandedPlayer = true }, zoomNamespace: playerZoom)
                        .environmentObject(audioManager)
                        // Report the capsule's top edge so Home / Player clear it.
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .global).minY
                        } action: { newValue in
                            miniPlayerTop = newValue
                        }
                        .zIndex(2)
                        .padding(.bottom, miniPlayerBottomPadding)
                        .animation(.easeInOut, value: audioManager.currentTrack?.id)
                }
            } else if sourceManager.hasConnectedSource {
                // Connected, onboarding not finished: analysis + taste
                // profile reveal, then MainTabView.
                TasteProfileFlowView(onFinish: {
                    withAnimation(.easeInOut) { onboardingCompleted = true }
                })
                .transition(.opacity)
                .zIndex(2)
            } else {
                // Show Onboarding (which now includes Login/Connect) whenever no music source is connected
                OnboardingView(isPresented: .constant(true))
                    .transition(.opacity.combined(with: .scale))
                    .zIndex(2)
            }
        }
        .animation(.easeInOut, value: sourceManager.hasConnectedSource)
        .animation(.easeInOut, value: onboardingCompleted)
        // Re-render when the container resizes (rotation), so the window
        // metrics above are read again.
        .background(
            Color.clear
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newValue in
                    containerSize = newValue
                }
        )
        // Now Playing zooms out of the mini player's artwork (iOS zoom
        // transition, which also gives swipe-down to dismiss and a plain
        // cross-fade with Reduce Motion) instead of a hard sheet cut.
        .fullScreenCover(isPresented: $showExpandedPlayer) {
            ExpandedPlayerView()
                .environmentObject(audioManager)
                .navigationTransition(.zoom(sourceID: MiniPlayerView.zoomSourceID, in: playerZoom))
        }
        .onAppear {
            // The watch's "open in source app" tap reads the live player.
            let manager = audioManager
            SourceAppOpener.shared.currentTrackProvider = { [weak manager] in
                manager?.currentTrack
            }
            // Onboarding completion is no longer implied by a connection:
            // it's set by TasteProfileFlowView's "Start digging".
        }
        .onOpenURL { url in
            // Handle OAuth callback
            authManager.handleCallback(url: url)
        }
    }
}
