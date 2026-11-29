//
//  CoverTint.swift
//  HiddenJams
//
//  Player C cover-color wash (Chris, Nov 28 2026: "Player C"). The color is
//  sampled from each cover and clamped so white text and 72% white text
//  both stay at or above 4.5:1. Pure math only (Foundation), so it can be
//  unit tested; sampling lives in CoverTintSampler.swift.
//
//  Method (documented in the /polish/ prototype):
//   1. Mean RGB of the cover downsampled to 60×60.
//   2. Convert to HSV, cap saturation at 0.55 and value at 0.42.
//   3. While white or 72% white on the color is below 4.5:1, darken
//      (V × 0.92, S × 0.97). Dark covers that already pass are unchanged.
//

import Foundation

/// sRGB color with 0–1 channels.
nonisolated struct CoverTintRGB: Equatable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double
}

nonisolated enum CoverTint {
    static let maxSaturation = 0.55
    static let maxValue = 0.42
    static let minimumContrast = 4.5
    /// Opacity of secondary text (artist, meta) on a tinted player.
    static let secondaryTextOpacity = 0.72

    /// Clamps a sampled mean color into a wash that keeps text readable.
    static func clamp(_ color: CoverTintRGB) -> CoverTintRGB {
        var (h, s, v) = hsv(color)
        s = min(s, maxSaturation)
        v = min(v, maxValue)
        var out = rgb(h: h, s: s, v: v)
        var steps = 0
        while !passes(out) && steps < 80 {
            v *= 0.92
            s *= 0.97
            out = rgb(h: h, s: s, v: v)
            steps += 1
        }
        return out
    }

    /// True when white and 72% white text both reach 4.5:1 on `color`.
    static func passes(_ color: CoverTintRGB) -> Bool {
        whiteContrast(on: color) >= minimumContrast
            && secondaryContrast(on: color) >= minimumContrast
    }

    static func whiteContrast(on color: CoverTintRGB) -> Double {
        contrast(1.0, luminance(color))
    }

    /// Contrast of white at `secondaryTextOpacity` composited over `color`.
    static func secondaryContrast(on color: CoverTintRGB) -> Double {
        let a = secondaryTextOpacity
        let blended = CoverTintRGB(r: a + (1 - a) * color.r,
                                   g: a + (1 - a) * color.g,
                                   b: a + (1 - a) * color.b)
        return contrast(luminance(blended), luminance(color))
    }

    /// WCAG relative luminance.
    static func luminance(_ c: CoverTintRGB) -> Double {
        func lin(_ x: Double) -> Double {
            x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    static func contrast(_ l1: Double, _ l2: Double) -> Double {
        let hi = max(l1, l2), lo = min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    static func hsv(_ c: CoverTintRGB) -> (Double, Double, Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r {
                h = ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6)
            } else if mx == c.g {
                h = (c.b - c.r) / d + 2
            } else {
                h = (c.r - c.g) / d + 4
            }
            h /= 6
            if h < 0 { h += 1 }
        }
        let s = mx == 0 ? 0 : d / mx
        return (h, s, mx)
    }

    static func rgb(h: Double, s: Double, v: Double) -> CoverTintRGB {
        let i = Int((h * 6).rounded(.down)) % 6
        let f = h * 6 - (h * 6).rounded(.down)
        let p = v * (1 - s)
        let q = v * (1 - f * s)
        let t = v * (1 - (1 - f) * s)
        switch i {
        case 0: return CoverTintRGB(r: v, g: t, b: p)
        case 1: return CoverTintRGB(r: q, g: v, b: p)
        case 2: return CoverTintRGB(r: p, g: v, b: t)
        case 3: return CoverTintRGB(r: p, g: q, b: v)
        case 4: return CoverTintRGB(r: t, g: p, b: v)
        default: return CoverTintRGB(r: v, g: p, b: q)
        }
    }
}
