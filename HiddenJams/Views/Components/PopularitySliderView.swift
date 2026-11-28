//
//  PopularitySliderView.swift
//  HiddenJams
//
//  Custom slider for controlling music discovery popularity threshold
//

import SwiftUI

/// Custom slider with haptic feedback and styled endpoints
struct PopularitySliderView: View {
    @Binding var popularityLevel: Double
    @ObservedObject var settings: PopularitySliderSettings
    
    // Haptic feedback generator
    private let hapticFeedback = UIImpactFeedbackGenerator(style: .light)
    
    // Track last haptic position to avoid too many feedbacks
    @State private var lastHapticValue: Double = 0
    
    /// Thumb diameter.
    private let thumbSize: CGFloat = 28

    var body: some View {
        // Polish restyle: one accent. Headline label in white with a
        // monospaced figure, 4 pt track with a lime fill, surface card r24.
        VStack(spacing: 14) {
            // Level indicator
            HStack(alignment: .firstTextBaseline) {
                Text(settings.levelDescription)
                    .font(.headline)
                    .foregroundColor(Theme.Colors.textPrimary)
                
                Spacer()
                
                Text("Popularity ≤ \(settings.popularityThreshold)")
                    .hjEyebrow()
                    .monospacedDigit()
            }
            
            // Slider with endpoints
            HStack(spacing: HJSpace.s12) {
                // Left endpoint - Deep cuts
                VStack(spacing: 3) {
                    Image(systemName: "diamond.fill")
                        .font(.system(size: 13))
                        .foregroundColor(popularityLevel < 0.3 ? Theme.Colors.gemGold : Theme.Colors.textTertiary)
                    Text("Deep")
                        .font(.caption2)
                        .foregroundColor(Theme.Colors.textSecondary)
                }
                .frame(width: 30)
                
                // Custom styled slider
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        // Track background
                        Capsule()
                            .fill(Theme.Colors.textPrimary.opacity(0.14))
                            .frame(height: 4)
                        
                        // Filled track
                        Capsule()
                            .fill(Theme.Colors.lime)
                            .frame(width: geometry.size.width * popularityLevel, height: 4)
                        
                        // Thumb
                        Circle()
                            .fill(Color.clear)
                            .frame(width: thumbSize, height: thumbSize)
                            .brandGlass(Theme.Colors.ctaFill, in: Circle())
                            .contentShape(Circle())
                            .shadow(color: Color.black.opacity(0.3), radius: 3, x: 0, y: 2)
                            .offset(x: (geometry.size.width - thumbSize) * popularityLevel)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        let newValue = min(max(value.location.x / geometry.size.width, 0), 1)
                                        popularityLevel = newValue
                                        settings.popularityLevel = newValue
                                        
                                        // Haptic at intervals
                                        if abs(newValue - lastHapticValue) > 0.1 {
                                            hapticFeedback.impactOccurred()
                                            lastHapticValue = newValue
                                        }
                                    }
                            )
                    }
                    .frame(height: thumbSize)
                }
                .frame(height: thumbSize)
                
                // Right endpoint - Popular
                VStack(spacing: 3) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 13))
                        .foregroundColor(popularityLevel > 0.7 ? .orange : Theme.Colors.textTertiary)
                    Text("Hot")
                        .font(.caption2)
                        .foregroundColor(Theme.Colors.textSecondary)
                }
                .frame(width: 30)
            }
        }
        .padding(HJSpace.s16)
        .surfaceCard(radius: HJRadius.card)
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        
        PopularitySliderView(
            popularityLevel: .constant(0.3),
            settings: PopularitySliderSettings()
        )
        .padding()
    }
}
