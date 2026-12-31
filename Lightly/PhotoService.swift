import Foundation
import Photos
import UIKit
import CryptoKit
import AVFoundation

enum PhotoService {
    static func assets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    static func scan(exact: Bool, allowCloud: Bool, previous: ScanSnapshot? = nil, retryUnavailable: Bool = true,
                     progress: @escaping @Sendable (Double, String) async -> Void) async throws -> ScanSnapshot {
        let originals = assets()
        let oldItems = Dictionary(uniqueKeysWithValues: (previous?.items ?? []).map { ($0.id, $0) })
        let records = originals.map { asset in
            MediaItem(id: asset.localIdentifier, kind: asset.mediaType == .video ? .video : .photo,
                      date: asset.creationDate ?? .distantPast, width: asset.pixelWidth, height: asset.pixelHeight,
                      duration: asset.duration, favorite: asset.isFavorite,
                      screenshot: asset.mediaSubtypes.contains(.photoScreenshot), modifiedAt: asset.modificationDate)
        }
        func unchanged(_ item: MediaItem) -> Bool { oldItems[item.id]?.hasSameContent(as: item) == true }
        func needsPreview(_ item: MediaItem) -> Bool {
            item.kind == .photo && (!unchanged(item) || (retryUnavailable && previous?.metrics[item.id] == nil))
        }
        func needsOriginal(_ item: MediaItem) -> Bool {
            exact && (!unchanged(item) || previous?.fingerprints[item.id] == nil)
        }
        let workCount = records.reduce(0) { $0 + ((needsPreview($1) || needsOriginal($1)) ? 1 : 0) }
        var workDone = 0
        var snapshot = ScanSnapshot()
        let manager = PHImageManager()
        for (index, asset) in originals.enumerated() {
            try Task.checkCancellation()
            var item = records[index]
            if unchanged(item) {
                snapshot.metrics[item.id] = previous?.metrics[item.id]
                snapshot.fingerprints[item.id] = previous?.fingerprints[item.id]
                item.measuredBytes = oldItems[item.id]?.measuredBytes
            }
            let analyzePreview = needsPreview(item)
            let analyzeOriginal = needsOriginal(item)
            if analyzePreview {
                let metric: ImageMetric? = autoreleasepool {
                    let options = PHImageRequestOptions()
                    options.isSynchronous = true
                    options.deliveryMode = .highQualityFormat
                    options.resizeMode = .exact
                    options.isNetworkAccessAllowed = false
                    var metric: ImageMetric?
                    manager.requestImage(for: asset, targetSize: CGSize(width: 192, height: 192), contentMode: .aspectFit, options: options) { image, info in
                        guard (info?[PHImageCancelledKey] as? Bool) != true, let cgImage = image?.cgImage else { return }
                        metric = imageMetric(cgImage)
                    }
                    return metric
                }
                snapshot.metrics[item.id] = metric
            }
            if analyzeOriginal {
                if let original = try await fingerprint(asset, allowCloud: allowCloud) {
                    snapshot.fingerprints[item.id] = original.key
                    item.measuredBytes = original.bytes
                }
            }
            snapshot.items.append(item)
            if analyzePreview || analyzeOriginal {
                workDone += 1
                if workDone % 12 == 0 || workDone == workCount {
                    await progress(Double(workDone) / Double(max(1, workCount)), "\(workDone) of \(workCount) items to analyze")
                }
                await Task.yield()
            }
        }
        try Task.checkCancellation()
        snapshot.groups = Grouping.groups(items: snapshot.items, metrics: snapshot.metrics, fingerprints: snapshot.fingerprints)
        snapshot.skippedPreviews = snapshot.items.filter { $0.kind == .photo && snapshot.metrics[$0.id] == nil }.count
        snapshot.skippedOriginals = snapshot.items.count - snapshot.fingerprints.count
        snapshot.completedExactScan = exact || previous?.completedExactScan == true
        return snapshot
    }

    private static func imageMetric(_ image: CGImage) -> ImageMetric? {
        let width = 32, height = 32
        var gray = [UInt8](repeating: 0, count: width * height)
        let rendered = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }
        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let left = gray[(y * 4 + 2) * width + x * 3 + 2]
                let right = gray[(y * 4 + 2) * width + x * 3 + 5]
                if left > right { hash |= UInt64(1) << (y * 8 + x) }
            }
        }
        var sum = 0.0, squareSum = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let laplacian = Double(4 * Int(gray[i]) - Int(gray[i - 1]) - Int(gray[i + 1]) - Int(gray[i - width]) - Int(gray[i + width]))
                sum += laplacian
                squareSum += laplacian * laplacian
            }
        }
        let count = Double((width - 2) * (height - 2))
        return ImageMetric(hash: hash, detail: max(0, squareSum / count - pow(sum / count, 2)))
    }

    // Stream original bytes; no private file-size APIs and no whole-video allocation.
    // Every original component must succeed before an item can be called an exact copy.
    private static func fingerprint(_ asset: PHAsset, allowCloud: Bool) async throws -> (key: String, bytes: Int64)? {
        let resources = PHAssetResource.assetResources(for: asset).filter {
            [.photo, .video, .audio, .alternatePhoto, .pairedVideo].contains($0.type)
        }
        guard !resources.isEmpty else { return nil }
        var keys: [String] = []
        var total: Int64 = 0
        for resource in resources {
            try Task.checkCancellation()
            guard let part = try await resourceDigest(resource, allowCloud: allowCloud) else { return nil }
            keys.append("\(resource.type.rawValue):\(part.digest)")
            total += part.bytes
        }
        return (keys.sorted().joined(separator: "|"), total)
    }

    private typealias ResourceDigest = (digest: String, bytes: Int64)

    private final class DigestRequest: @unchecked Sendable {
        private let lock = NSLock()
        private let manager = PHAssetResourceManager.default()
        private var hasher = SHA256()
        private var bytes: Int64 = 0
        private var requestID: PHAssetResourceDataRequestID?
        private var timer: DispatchSourceTimer?
        private var continuation: CheckedContinuation<ResourceDigest?, Error>?
        private var outcome: Result<ResourceDigest?, Error>?

        func start(_ resource: PHAssetResource, allowCloud: Bool, continuation: CheckedContinuation<ResourceDigest?, Error>) {
            lock.lock()
            if let outcome {
                lock.unlock()
                continuation.resume(with: outcome)
                return
            }
            self.continuation = continuation
            lock.unlock()

            let timeout = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
            timeout.schedule(deadline: .now() + (allowCloud ? 300 : 90))
            timeout.setEventHandler { [weak self] in self?.finish(.success(nil), cancelRequest: true) }
            timeout.resume()
            lock.lock()
            if outcome == nil { timer = timeout } else { timeout.cancel() }
            lock.unlock()

            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = allowCloud
            let id = manager.requestData(for: resource, options: options, dataReceivedHandler: { [self] data in
                lock.lock(); defer { lock.unlock() }
                guard outcome == nil else { return }
                hasher.update(data: data)
                bytes += Int64(data.count)
            }) { [self] error in
                lock.lock()
                let value: ResourceDigest?
                if error == nil && bytes > 0 && outcome == nil {
                    value = (hasher.finalize().map { String(format: "%02x", $0) }.joined(), bytes)
                } else { value = nil }
                lock.unlock()
                finish(.success(value), cancelRequest: false)
            }
            // A completion or cancellation can race the request returning its ID.
            lock.lock()
            let alreadyFinished = outcome != nil
            if !alreadyFinished { requestID = id }
            lock.unlock()
            if alreadyFinished { manager.cancelDataRequest(id) }
        }

        func cancel() { finish(.failure(CancellationError()), cancelRequest: true) }

        private func finish(_ result: Result<ResourceDigest?, Error>, cancelRequest: Bool) {
            lock.lock()
            guard outcome == nil else { lock.unlock(); return }
            outcome = result
            let waiting = continuation
            continuation = nil
            let id = requestID
            requestID = nil
            let timeout = timer
            timer = nil
            lock.unlock()
            timeout?.cancel()
            if cancelRequest, let id { manager.cancelDataRequest(id) }
            waiting?.resume(with: result)
        }
    }

    private static func resourceDigest(_ resource: PHAssetResource, allowCloud: Bool) async throws -> ResourceDigest? {
        let request = DigestRequest()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                request.start(resource, allowCloud: allowCloud, continuation: continuation)
            }
        } onCancel: {
            request.cancel()
        }
    }

    static func asset(_ id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    static func firstUnconfirmedFavorite(in ids: [String], confirmedFavoriteIDs: Set<String>) -> String? {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var result: String?
        assets.enumerateObjects { asset, _, stop in
            if asset.isFavorite && !confirmedFavoriteIDs.contains(asset.localIdentifier) {
                result = asset.localIdentifier
                stop.pointee = true
            }
        }
        return result
    }

    static func delete(_ ids: [String], confirmedFavoriteIDs: Set<String>) async throws -> Set<String> {
        // Re-fetch so newly favorited items cannot bypass explicit confirmation.
        let candidates = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var eligible: [PHAsset] = []
        candidates.enumerateObjects { asset, _, _ in
            if !asset.isFavorite || confirmedFavoriteIDs.contains(asset.localIdentifier) { eligible.append(asset) }
        }
        guard !eligible.isEmpty else { return [] }
        let safeAssets = eligible
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(safeAssets as NSArray)
        }
        return Set(safeAssets.map(\.localIdentifier))
    }
}
