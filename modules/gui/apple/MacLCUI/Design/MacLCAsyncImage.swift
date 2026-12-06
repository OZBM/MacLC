/*****************************************************************************
 * MacLCAsyncImage.swift: remote pictures decoded off the main thread
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

/* AsyncImage keeps no picture in memory and leaves decoding to the first draw,
 * on the main thread, at full size (a 2000 px backdrop for a 300 pt card): a
 * scrolling shelf stalled on each new poster, and a poster scrolled back into
 * view loaded again. MacLCAsyncImage downloads (URL cache on disk), decodes
 * and scales the picture down to the size it is shown at on a background
 * task, keeps it in memory, and shows a cached picture in the first frame. */

import ImageIO
import SwiftUI

nonisolated final class MacLCImagePipeline: @unchecked Sendable {
    static let shared = MacLCImagePipeline()

    final class Entry {
        let image: CGImage
        init(image: CGImage) { self.image = image }
        var largestSide: Int { max(image.width, image.height) }
    }

    private let cache = NSCache<NSURL, Entry>()
    private let lock = NSLock()
    private var running: [String: Task<CGImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        cache.totalCostLimit = 300 << 20
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 512 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: configuration)
    }

    /// The largest picture decoded so far for `url`, whatever its size.
    func cached(_ url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)?.image
    }

    /// The picture at `url` decoded to fill `box` (in pixels).
    func image(_ url: URL, filling box: CGSize) async -> CGImage? {
        if let entry = cache.object(forKey: url as NSURL), Self.isSharp(entry.image, filling: box) {
            return entry.image
        }
        let key = "\(Int(box.width))x\(Int(box.height))|\(url.absoluteString)"
        let task: Task<CGImage?, Never> = lock.withLock {
            if let task = running[key] { return task }
            let task = Task.detached(priority: .userInitiated) { [session] () -> CGImage? in
                guard let (data, _) = try? await session.data(from: url) else { return nil }
                return Self.decode(data, filling: box)
            }
            running[key] = task
            return task
        }
        let image = await task.value
        lock.withLock { running[key] = nil }
        if let image, (cache.object(forKey: url as NSURL)?.largestSide ?? 0) < max(image.width, image.height) {
            cache.setObject(Entry(image: image), forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        }
        return image
    }

    /// Whether `image` covers `box` at full sharpness (or is the full picture).
    static func isSharp(_ image: CGImage, filling box: CGSize) -> Bool {
        let scale = max(box.width / CGFloat(image.width), box.height / CGFloat(image.height))
        return scale <= 1.01
    }

    /// Decodes now (not at the first draw), scaled so the picture just fills
    /// `box` the way scaledToFill does; never larger than the original. An
    /// empty box (nothing to measure) decodes the full picture.
    static func decode(_ data: Data, filling box: CGSize) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              var height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0 else { return nil }
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, orientation >= 5 {
            swap(&width, &height)  // 90° rotations: the box is filled by the rotated picture
        }
        let fill = box.width >= 1 && box.height >= 1 ? min(1, max(box.width / width, box.height / height)) : 1
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int((max(width, height) * fill).rounded(.up)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// AsyncImage's interface, with pictures decoded off the main thread to the
/// size they are shown at and kept in memory.
public struct MacLCAsyncImage<Content: View>: View {
    private struct LoadFailed: Error {}

    private let url: URL?
    private let content: (AsyncImagePhase) -> Content
    @Environment(\.displayScale) private var displayScale
    @State private var box: CGSize = .zero
    @State private var loaded: (url: URL, image: CGImage)?
    @State private var failedURL: URL?

    public init(url: URL?, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.content = content
    }

    private var phase: AsyncImagePhase {
        guard let url else { return .empty }
        if let loaded, loaded.url == url { return .success(Image(decorative: loaded.image, scale: displayScale)) }
        if let image = MacLCImagePipeline.shared.cached(url) { return .success(Image(decorative: image, scale: displayScale)) }
        return failedURL == url ? .failure(LoadFailed()) : .empty
    }

    /// The shown size in pixels, rounded up to 64 so near sizes share a decode.
    private var pixelBox: CGSize {
        func bucket(_ points: CGFloat) -> CGFloat { ((points * displayScale) / 64).rounded(.up) * 64 }
        return CGSize(width: bucket(box.width), height: bucket(box.height))
    }

    private struct LoadKey: Equatable {
        var url: URL?
        var box: CGSize
    }

    public var body: some View {
        content(phase)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { box = $0 }
            .task(id: LoadKey(url: url, box: pixelBox)) {
                guard let url else { return }
                var target = pixelBox
                if box.width < 1 || box.height < 1 {
                    // Content with nothing in its empty phase measures zero: give the
                    // first layout a frame, then decode at full size if still unmeasured.
                    try? await Task.sleep(for: .milliseconds(50))
                    guard !Task.isCancelled else { return }
                    target = box.width >= 1 && box.height >= 1 ? pixelBox : .zero
                }
                if let image = MacLCImagePipeline.shared.cached(url), MacLCImagePipeline.isSharp(image, filling: target) {
                    return
                }
                let wasShown = phase.image != nil
                guard let image = await MacLCImagePipeline.shared.image(url, filling: target), !Task.isCancelled else {
                    if !Task.isCancelled, phase.image == nil { failedURL = url }
                    return
                }
                // A first picture fades in; a sharper one replaces it as is.
                withAnimation(wasShown ? nil : .easeOut(duration: 0.2)) { loaded = (url, image) }
            }
    }
}
