import Foundation
import ImageIO
import Observation
import UIKit

/// Loads cover art off the main thread, decoded at display size, cached in memory and on disk.
@MainActor @Observable
final class CoverImages {
    @ObservationIgnored private let memory = NSCache<NSString, UIImage>()
    @ObservationIgnored private var inFlight: [String: Task<UIImage?, Never>] = [:]

    init() { memory.totalCostLimit = 60 * 1024 * 1024 }

    func image(for info: CoverInfo) async -> UIImage? {
        if let hit = memory.object(forKey: info.id as NSString) { return hit }
        if let task = inFlight[info.id] { return await task.value }
        let data = info.imageData, url = info.artworkURL
        let file = FileStore.coverCache.appending(path: String(StampedFigure.seed(info.id), radix: 16))
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            if let data { return Self.decode(data) }
            if let cached = try? Data(contentsOf: file) { return Self.decode(cached) }
            guard let url, let (fetched, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, let image = Self.decode(fetched) else { return nil }
            try? fetched.write(to: file, options: .atomic)
            return image
        }
        inFlight[info.id] = task
        let image = await task.value
        inFlight[info.id] = nil
        if let image { memory.setObject(image, forKey: info.id as NSString, cost: Int(image.size.width * image.size.height * 4)) }
        return image
    }

    func clear() {
        memory.removeAllObjects()
        FileStore.empty(FileStore.coverCache)
    }

    private nonisolated static func decode(_ data: Data) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
