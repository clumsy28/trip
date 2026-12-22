import AVFoundation
import ImageIO
import Photos
import PhotosUI
import Synchronization
import SwiftUI
import TripCore
import UIKit

/// Thin, actor-agnostic wrapper around PhotoKit. Completion handlers fire on arbitrary threads, so nothing
/// here is main-actor isolated.
nonisolated enum PhotoLibrary {
    static var status: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    static var canRead: Bool { status == .authorized || status == .limited }

    static func requestAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    static func asset(_ id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// Width ÷ height of a library photo, without loading the image. Off the main actor (PhotoKit fetch).
    @concurrent
    static func aspectRatio(of id: String) async -> CGFloat? {
        guard canRead, let asset = asset(id), asset.pixelWidth > 0, asset.pixelHeight > 0 else { return nil }
        return CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
    }

    static func sample(from asset: PHAsset) -> PhotoSample {
        PhotoSample(id: asset.localIdentifier,
                    date: asset.creationDate ?? .distantPast,
                    location: asset.location.map { GeoPoint(lon: $0.coordinate.longitude, lat: $0.coordinate.latitude) },
                    isVideo: asset.mediaType == .video)
    }

    /// Every photo/video that has both a date and a location, oldest first. Runs off the main actor.
    @concurrent
    static func locatedLibrarySamples(progress: @escaping @Sendable (_ done: Int, _ total: Int) -> Void) async -> (samples: [PhotoSample], scanned: Int) {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        let total = result.count
        var samples: [PhotoSample] = []
        samples.reserveCapacity(total)
        for i in 0..<total {
            // Closing the scan sheet cancels the task; a reopened sheet must not race a second full scan.
            if i % 200 == 0, Task.isCancelled { break }
            let asset = result.object(at: i)
            if asset.location != nil, asset.creationDate != nil {
                samples.append(sample(from: asset))
            }
            if i % 200 == 0 { progress(i, total) }
        }
        progress(total, total)
        return (samples, total)
    }

    /// Loads an asset's image off the main actor, decoded and ready to draw. Cancelling the calling task
    /// (e.g. a grid cell scrolled away) cancels the PhotoKit request too.
    @concurrent
    static func image(for id: String, targetSize: CGSize, contentMode: PHImageContentMode = .aspectFill) async -> UIImage? {
        guard !Task.isCancelled, let asset = asset(id) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat // exactly one callback
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let request = PendingImageRequest()
        let image = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let requestID = PHImageManager.default().requestImage(
                    for: asset, targetSize: targetSize, contentMode: contentMode, options: options
                ) { image, _ in
                    request.finish(image)
                }
                request.attach(requestID)
            }
        } onCancel: {
            request.cancel()
        }
        guard let image, !Task.isCancelled else { return nil }
        // Force JPEG/HEIC decoding here instead of lazily on the main thread at first draw.
        return await image.byPreparingForDisplay() ?? image
    }

    /// One-shot bridge between a PhotoKit request and a continuation that is resumed exactly once,
    /// whether the request finishes or the task is cancelled first.
    private final class PendingImageRequest: Sendable {
        private struct State {
            var continuation: CheckedContinuation<UIImage?, Never>?
            var requestID: PHImageRequestID?
            var done = false
        }

        private let state = Mutex(State())

        /// Returns false (and resumes with nil) if the task was already cancelled.
        func begin(_ continuation: CheckedContinuation<UIImage?, Never>) -> Bool {
            let alreadyDone = state.withLock { s -> Bool in
                if s.done { return true }
                s.continuation = continuation
                return false
            }
            if alreadyDone { continuation.resume(returning: nil) }
            return !alreadyDone
        }

        func attach(_ id: PHImageRequestID) {
            let cancelNow = state.withLock { s -> Bool in
                s.requestID = id
                return s.done
            }
            if cancelNow { PHImageManager.default().cancelImageRequest(id) }
        }

        func finish(_ image: UIImage?) {
            let continuation = state.withLock { s -> CheckedContinuation<UIImage?, Never>? in
                s.done = true
                defer { s.continuation = nil }
                return s.continuation
            }
            continuation?.resume(returning: image)
        }

        func cancel() {
            let (continuation, requestID) = state.withLock { s -> (CheckedContinuation<UIImage?, Never>?, PHImageRequestID?) in
                s.done = true
                defer { s.continuation = nil }
                return (s.continuation, s.requestID)
            }
            if let requestID { PHImageManager.default().cancelImageRequest(requestID) }
            continuation?.resume(returning: nil)
        }
    }

    static func thumbnailData(for id: String) async -> Data? {
        await image(for: id, targetSize: CGSize(width: 360, height: 360))?.jpegData(compressionQuality: 0.75)
    }

    static func videoAsset(for id: String) async -> AVAsset? {
        guard let asset = asset(id) else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let box: AVAssetBox = await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                continuation.resume(returning: AVAssetBox(asset: avAsset))
            }
        }
        return box.asset
    }

    private struct AVAssetBox: @unchecked Sendable { let asset: AVAsset? }
}

/// A picked/attached media item before it becomes a `TripMedia`.
struct ImportedMedia: Identifiable, Hashable {
    let id = UUID()
    var assetID: String?
    var kind: MediaKind
    var date: Date?
    var location: GeoPoint?
    var imageData: Data?
    /// 360 px preview of `imageData`, made with it off the main actor.
    var thumbnailData: Data?

    var sample: PhotoSample? {
        guard let date else { return nil }
        return PhotoSample(id: assetID ?? id.uuidString, date: date, location: location, isVideo: kind == .video)
    }
}

/// Picker selections turned into media, and how many of them couldn't be added.
struct ImportResult {
    var media: [ImportedMedia] = []
    /// Videos picked without library access: they can't be copied, only referenced.
    var skippedVideos = 0
    /// Images whose data couldn't be loaded or decoded.
    var unreadable = 0

    /// Shown under the photos when something the user picked didn't make it, instead of silently dropping it.
    var skippedMessage: String? {
        var parts: [String] = []
        if skippedVideos > 0 {
            parts.append("\(skippedVideos) video eklenemedi. Videolar için Ayarlar > Trip > Fotoğraflar'dan galeri erişimi gerekiyor.")
        }
        if unreadable > 0 { parts.append("\(unreadable) fotoğraf okunamadı.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

enum MediaImporter {
    /// Converts picker selections into importable media: a library reference when possible, otherwise
    /// a downscaled copy of the image (e.g. when the user only granted limited access).
    static func importItems(_ items: [PhotosPickerItem]) async -> ImportResult {
        var result = ImportResult()
        for item in items {
            if let id = item.itemIdentifier, let asset = PhotoLibrary.asset(id) {
                let sample = PhotoLibrary.sample(from: asset)
                result.media.append(ImportedMedia(assetID: id, kind: sample.isVideo ? .video : .photo,
                                                  date: asset.creationDate, location: sample.location))
                continue
            }
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                result.skippedVideos += 1
                continue
            }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let copy = await ImageDecoding.storableCopy(of: data) else {
                result.unreadable += 1
                continue
            }
            result.media.append(ImportedMedia(assetID: nil, kind: .photo, date: nil, location: nil,
                                              imageData: copy.image, thumbnailData: copy.thumbnail))
        }
        return result
    }

    static func media(from samples: [PhotoSample]) -> [ImportedMedia] {
        samples.map { ImportedMedia(assetID: $0.id, kind: $0.isVideo ? .video : .photo, date: $0.date, location: $0.location) }
    }

    /// Adds media to a trip, skipping library assets that are already attached. Returns the new records.
    @discardableResult
    static func attach(_ items: [ImportedMedia], to trip: Trip) -> [TripMedia] {
        let before = trip.media ?? []
        var existing = Set(before.compactMap(\.assetIdentifier))
        var added: [TripMedia] = []
        for item in items {
            if let id = item.assetID {
                guard !existing.contains(id) else { continue }
                existing.insert(id)
            }
            let media = TripMedia(assetIdentifier: item.assetID, kind: item.kind, captureDate: item.date,
                                  location: item.location, imageData: item.imageData)
            media.thumbnailData = item.thumbnailData
            media.trip = trip
            added.append(media)
        }
        // One assignment: appending one by one copied the whole relationship for every photo.
        if !added.isEmpty { trip.media = before + added }
        return added
    }

    /// Fills in cached thumbnails so trips keep a preview even if the original leaves the library.
    static func backfillThumbnails(_ media: [TripMedia]) async {
        for item in media where item.thumbnailData == nil {
            guard let id = item.assetIdentifier else { continue }
            if let data = await PhotoLibrary.thumbnailData(for: id) {
                item.thumbnailData = data
            }
        }
    }
}

extension UIImage {
    func downscaled(maxPixel: CGFloat) -> UIImage {
        let longest = max(size.width, size.height) * scale
        guard longest > maxPixel else { return self }
        let factor = maxPixel / longest
        let newSize = CGSize(width: size.width * scale * factor, height: size.height * scale * factor)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Decodes stored image bytes off the main actor.
nonisolated enum ImageDecoding {
    @concurrent
    static func decode(_ data: Data, maxPixel: CGFloat) async -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height) * image.scale
        if longest > maxPixel * 1.25, longest > 0 {
            let factor = maxPixel / longest
            let size = CGSize(width: image.size.width * image.scale * factor, height: image.size.height * image.scale * factor)
            if let thumbnail = await image.byPreparingThumbnail(ofSize: size) { return thumbnail }
        }
        return await image.byPreparingForDisplay() ?? image
    }

    /// A picked image as stored when it can't stay a library reference: at most 2048 px, plus a 360 px preview.
    /// ImageIO decodes straight to the smaller size (EXIF rotation applied), so a 48 MP photo never decodes in full.
    @concurrent
    static func storableCopy(of data: Data) async -> (image: Data, thumbnail: Data?)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        func scaled(_ maxPixel: Int) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ] as CFDictionary)
        }
        guard let large = scaled(2048), let image = UIImage(cgImage: large).jpegData(compressionQuality: 0.85) else { return nil }
        let thumbnail = scaled(360).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.75) }
        return (image, thumbnail)
    }

    /// Width ÷ height as displayed (EXIF rotation applied), read from the image header without decoding.
    @concurrent
    static func aspectRatio(of data: Data) async -> CGFloat? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        // Orientations 5–8 are rotated by 90°.
        let rotated = ((props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) >= 5
        return CGFloat(rotated ? height / width : width / height)
    }
}

/// Small in-memory cache so grids don't re-request the same thumbnails while scrolling.
nonisolated final class ImageCache: @unchecked Sendable { // NSCache is thread-safe
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.countLimit = 600 }

    func image(for key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func set(_ image: UIImage, for key: String) { cache.setObject(image, forKey: key as NSString) }
}
