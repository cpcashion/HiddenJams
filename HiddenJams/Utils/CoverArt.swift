//
//  CoverArt.swift
//  HiddenJams
//
//  One download per cover. The Player, Now Playing and the mini player all
//  show the same artwork, and the cover wash is sampled from the same
//  bytes, so this store loads each URL once (concurrent requests share one
//  in-flight task) and keeps a bounded cache of the data and decoded images.
//

import SwiftUI
import Foundation
import UIKit

final class CoverArtStore {
    static let shared = CoverArtStore()
    /// Covers kept in memory (the deck shows one at a time; this covers
    /// swiping back and forth plus Now Playing and the mini player).
    static let countLimit = 24

    private let dataCache: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.countLimit = CoverArtStore.countLimit
        return cache
    }()
    private let imageCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = CoverArtStore.countLimit
        return cache
    }()
    private var inFlight: [URL: Task<Data?, Never>] = [:]

    /// Already-decoded image, if loaded (lets a view paint without a flash).
    func cachedImage(for url: URL?) -> UIImage? {
        guard let url else { return nil }
        return imageCache.object(forKey: url as NSURL)
    }

    /// Raw bytes for the cover. Concurrent callers for one URL share a
    /// single request; cancelling one caller does not cancel the others.
    func data(for url: URL) async -> Data? {
        if let hit = dataCache.object(forKey: url as NSURL) { return hit as Data }
        if let running = inFlight[url] { return await running.value }
        let task = Task { () -> Data? in
            guard let result = try? await URLSession.shared.data(from: url) else { return nil }
            return result.0
        }
        inFlight[url] = task
        let data = await task.value
        inFlight[url] = nil
        if let data { dataCache.setObject(data as NSData, forKey: url as NSURL) }
        return data
    }

    func image(for url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if let hit = imageCache.object(forKey: url as NSURL) { return hit }
        guard let data = await data(for: url), let image = UIImage(data: data) else { return nil }
        imageCache.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// Drop-in for the `AsyncImage(url:) { image in … } placeholder: { … }`
/// pairs on the player screens: fills its frame, shows the placeholder
/// until the shared store has the cover.
struct CoverArtImage<Placeholder: View>: View {
    let url: URL?
    let placeholder: Placeholder
    @State private var image: UIImage?

    init(url: URL?, @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.placeholder = placeholder()
        _image = State(initialValue: CoverArtStore.shared.cachedImage(for: url))
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                placeholder
            }
        }
        .task(id: url) {
            if let cached = CoverArtStore.shared.cachedImage(for: url) {
                image = cached
                return
            }
            image = nil
            let loaded = await CoverArtStore.shared.image(for: url)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
