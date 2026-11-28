//
//  DiscoveryLoadingView.swift
//  HiddenJams
//
//  Minimalist loading experience for discovery.
//  Polish restyle: app canvas, no glow, pulse gated on Reduce Motion.
//

import SwiftUI

struct DiscoveryLoadingView: View {
    let progressMessage: String
    
    // Animation states
    @State private var messageIndex = 0
    @State private var pulseScale: CGFloat = 1.0
    @State private var iconOpacity: Double = 0.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    private let searchMessages = [
        "Scanning underground catalogs...",
        "Finding hidden tracks...",
        "Matching your taste profile...",
        "Discovering rare gems...",
        "Searching the depths...",
        "Uncovering musical treasures...",
        "Curating your playlist..."
    ]
    
    var body: some View {
        ZStack {
            // App canvas (polish restyle: the gold radial glow is gone).
            Theme.Colors.backgroundGradient.ignoresSafeArea()
            
            // Main content
            VStack(spacing: 32) {
                Spacer()
                
                // Simple pulsing icon
                Image(systemName: "sparkle")
                    .font(.system(size: 40, weight: .light))
                    .foregroundColor(Theme.Colors.gemGold.opacity(iconOpacity))
                    .scaleEffect(pulseScale)
                
                // Status text
                VStack(spacing: 12) {
                    Text("Discovering")
                        .font(.title2.weight(.semibold))
                        .foregroundColor(Theme.Colors.textPrimary)
                    
                    Text(searchMessages[messageIndex])
                        .font(.subheadline)
                        .foregroundColor(Theme.Colors.textSecondary)
                        .animation(.easeInOut(duration: 0.4), value: messageIndex)
                }
                
                Spacer()
                Spacer()
            }
        }
        .onAppear {
            startAnimations()
        }
    }
    
    // MARK: - Animations
    
    private func startAnimations() {
        // Message rotation
        Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in
            withAnimation(.easeInOut(duration: 0.4)) {
                messageIndex = (messageIndex + 1) % searchMessages.count
            }
        }
        
        // Subtle breathing pulse — a looping animation, so it is off
        // under Reduce Motion (RULES.md rule 7).
        guard !reduceMotion else {
            iconOpacity = 0.9
            return
        }
        withAnimation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true)) {
            pulseScale = 1.08
            iconOpacity = 0.9
        }
    }
}

#Preview {
    DiscoveryLoadingView(progressMessage: "Searching Micro-Genres...")
}
