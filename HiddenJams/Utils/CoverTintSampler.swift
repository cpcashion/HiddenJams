//
//  CoverTintSampler.swift
//  HiddenJams
//
//  Samples a cover's mean color (60×60 thumbnail via ImageIO, off the main
//  thread), clamps it with CoverTint, and caches it per artwork URL. The
//  player and Now Playing draw the result as CoverWash. Light mode and
//  failed samples fall back to the untinted plum/ink canvas.
//

import SwiftUI
import Foundation
import CoreGraphics
import ImageIO

nonisolated enum CoverTintSampling {
    static let side = 60

    /// Mean sRGB color of the image data, or nil if it can't be decoded.
    static func meanColor(from data: Data) -> CoverTintRGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bytesPerRow = side * 4
        var pixels = [UInt8](repeating: 0, count: side * bytesPerRow)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: side,
                                          height: side,
                                          bitsPerComponent: 8,
                                          bytesPerRow: bytesPerRow,
                                          space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(thumb, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var r = 0.0, g = 0.0, b = 0.0
        let count = side * side
        for i in 0..<count {
            r += Double(pixels[i * 4])
            g += Double(pixels[i * 4 + 1])
            b += Double(pixels[i * 4 + 2])
        }
        let n = Double(count) * 255
        return CoverTintRGB(r: r / n, g: g / n, b: b / n)
    }

    /// Mean color clamped for readable text.
    static func wash(from data: Data) -> CoverTintRGB? {
        guard let mean = meanColor(from: data) else { return nil }
        return CoverTint.clamp(mean)
    }
}

/// Reference wrapper so a (possibly nil-free) tint can live in an NSCache.
final class CoverTintBox {
    let tint: CoverTintRGB
    init(_ tint: CoverTintRGB) { self.tint = tint }
}

/// Per-URL cache of clamped cover washes. The art itself comes from
/// `CoverArtStore`, so the cover is downloaded once and shared by the image
/// views and the tint. Bounded (NSCache, countLimit) and coalesced.
final class CoverTintStore {
    static let shared = CoverTintStore()
    static let countLimit = 64

    private let cache: NSCache<NSURL, CoverTintBox> = {
        let cache = NSCache<NSURL, CoverTintBox>()
        cache.countLimit = CoverTintStore.countLimit
        return cache
    }()
    private var inFlight: [URL: Task<CoverTintRGB?, Never>] = [:]

    func cachedTint(for url: URL?) -> CoverTintRGB? {
        guard let url else { return nil }
        return cache.object(forKey: url as NSURL)?.tint
    }

    func tint(for url: URL?) async -> CoverTintRGB? {
        guard let url else { return nil }
        if let hit = cachedTint(for: url) { return hit }
        if let running = inFlight[url] { return await running.value }
        let task = Task { () -> CoverTintRGB? in
            guard let data = await CoverArtStore.shared.data(for: url) else { return nil }
            return await Task.detached(priority: .utility) {
                CoverTintSampling.wash(from: data)
            }.value
        }
        inFlight[url] = task
        let wash = await task.value
        inFlight[url] = nil
        if let wash { cache.setObject(CoverTintBox(wash), forKey: url as NSURL) }
        return wash
    }
}

/// Player C wash: the clamped cover color at the top, fading to the ink
/// canvas by 85% of the height. Draws nothing without a tint.
struct CoverWash: View {
    let tint: CoverTintRGB?

    var body: some View {
        if let tint {
            let top = Color(.sRGB, red: tint.r, green: tint.g, blue: tint.b, opacity: 1)
            let deep = Color(.sRGB, red: tint.r * 0.45, green: tint.g * 0.45, blue: tint.b * 0.45, opacity: 0.55)
            LinearGradient(
                stops: [
                    Gradient.Stop(color: top, location: 0),
                    Gradient.Stop(color: top.opacity(0.88), location: 0.38),
                    Gradient.Stop(color: deep, location: 0.62),
                    Gradient.Stop(color: Theme.Colors.ink.opacity(0), location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }
}
