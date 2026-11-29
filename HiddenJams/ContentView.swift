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
    @State private var screenBottom: CGFloat = 0
    @State private var safeAreaBottomEdge: CGFloat = 0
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
    /// HJBottomChrome). Stays 92 until both edges have been measured.
    private var miniPlayerBottomPadding: CGFloat {
        guard screenBottom > 0, safeAreaBottomEdge > 0 else {
            return HJBottomChrome.miniPlayerBaseOffset
        }
        return HJBottomChrome.miniPlayerBottomPadding(safeAreaBottom: max(screenBottom - safeAreaBottomEdge, 0))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Background gradient
            Theme.Colors.backgroundGradient
                .ignoresSafeArea()

            if sourceManager.hasConnectedSource && onboardingCompleted {
                MainTabView(selectedTab: $selectedTab)
                    .environmentObject(audioManager)
                    .environment(\.hjBottomChromeInset,
                                 HJBottomChrome.inset(
                                    screenBottom: screenBottom,
                                    miniPlayerTop: Self.showsMiniPlayer(on: selectedTab) && audioManager.currentTrack != nil
                                        ? miniPlayerTop : nil,
                                    tabBarInset: 100))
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
        // Bottom safe-area edge (home indicator), to place the mini player.
        .background(
            Color.clear
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { newValue in
                    safeAreaBottomEdge = newValue
                }
        )
        // Measure the real screen bottom (safe area included).
        .background(
            Color.clear
                .ignoresSafeArea()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { newValue in
                    screenBottom = newValue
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
