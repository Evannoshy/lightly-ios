import SwiftUI
import Photos
import AVKit

@MainActor
enum PreviewCache {
    static let manager = PHCachingImageManager()
    private static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 72 * 1024 * 1024
        cache.countLimit = 36
        return cache
    }()
    private static let assets: NSCache<NSString, PHAsset> = {
        let cache = NSCache<NSString, PHAsset>()
        cache.countLimit = 80
        return cache
    }()
    private static var warmed: [PHAsset] = []
    static func size(large: Bool) -> CGSize { CGSize(width: large ? 1200 : 360, height: large ? 1200 : 360) }
    static func options(cloud: Bool = false) -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = cloud
        return options
    }
    static func asset(_ id: String) -> PHAsset? {
        if let asset = assets.object(forKey: id as NSString) { return asset }
        guard let asset = PhotoService.asset(id) else { return nil }
        assets.setObject(asset, forKey: id as NSString)
        return asset
    }
    static func image(_ id: String, large: Bool) -> UIImage? {
        images.object(forKey: "\(id)-\(large)" as NSString)
    }
    static func store(_ image: UIImage, id: String, large: Bool) {
        let cost = (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
        images.setObject(image, forKey: "\(id)-\(large)" as NSString, cost: cost)
    }
    static func preheat(_ items: [MediaItem]) {
        let upcoming = items.compactMap { asset($0.id) }
        let nextIDs = Set(upcoming.map(\.localIdentifier))
        let oldIDs = Set(warmed.map(\.localIdentifier))
        let removed = warmed.filter { !nextIDs.contains($0.localIdentifier) }
        let added = upcoming.filter { !oldIDs.contains($0.localIdentifier) }
        let options = options()
        manager.stopCachingImages(for: removed, targetSize: size(large: true), contentMode: .aspectFit, options: options)
        manager.startCachingImages(for: added, targetSize: size(large: true), contentMode: .aspectFit, options: options)
        warmed = upcoming
    }
    static func stopPreheating() {
        manager.stopCachingImages(for: warmed, targetSize: size(large: true), contentMode: .aspectFit, options: options())
        warmed = []
    }
}

@MainActor
final class ThumbnailLoader: ObservableObject {
    @Published var image: UIImage?
    @Published var unavailable = false
    private var request: PHImageRequestID?
    private var token = UUID()
    private let manager = PreviewCache.manager

    func load(id: String, large: Bool = false, cloud: Bool = false) {
        cancel()
        image = PreviewCache.image(id, large: large)
        unavailable = false
        guard let asset = PreviewCache.asset(id) else { unavailable = true; return }
        let generation = UUID()
        token = generation
        let options = PreviewCache.options(cloud: cloud)
        request = manager.requestImage(for: asset, targetSize: PreviewCache.size(large: large), contentMode: .aspectFit, options: options) { [weak self] image, info in
            let failed = info?[PHImageErrorKey] != nil || (info?[PHImageResultIsInCloudKey] as? Bool == true && image == nil)
            let degraded = info?[PHImageResultIsDegradedKey] as? Bool == true
            Task { @MainActor [weak self] in
                guard let self, self.token == generation else { return }
                if let image {
                    self.image = image
                    if !degraded { PreviewCache.store(image, id: id, large: large) }
                }
                if failed || (image == nil && info?[PHImageResultIsDegradedKey] as? Bool != true) { self.unavailable = true }
            }
        }
    }
    func cancel() {
        token = UUID()
        if let request { manager.cancelImageRequest(request) }
        request = nil
    }
}

struct AssetImage: View {
    let item: MediaItem
    var large = false
    var cloud = false
    var fit = false
    @StateObject private var loader = ThumbnailLoader()
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.lightlySurface
                if let image = loader.image ?? PreviewCache.image(item.id, large: large) {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                } else if loader.unavailable {
                    VStack(spacing: 8) {
                        Image(systemName: "icloud.slash").font(.title2)
                        if large { Text("Preview unavailable locally").font(.caption) }
                    }.foregroundStyle(.secondary)
                } else { ProgressView().tint(.lightlyInk) }
            }
        }
        .onAppear { loader.load(id: item.id, large: large, cloud: cloud) }
        .onChange(of: cloud) { _, _ in loader.load(id: item.id, large: large, cloud: cloud) }
        .onChange(of: item.id) { _, _ in loader.load(id: item.id, large: large, cloud: cloud) }
        .onDisappear { loader.cancel() }
        .accessibilityLabel(item.kind == .video ? "Video preview" : "Photo preview")
    }
}

struct MediaTile: View {
    @EnvironmentObject var store: LibraryStore
    let item: MediaItem
    let open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topTrailing) {
                Button(action: open) {
                    AssetImage(item: item).frame(height: 168).clipShape(RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).accessibilityLabel("Open \(item.kind.rawValue) from \(item.date.formatted(date: .abbreviated, time: .shortened))")
                    .overlay(alignment: .topLeading) {
                        if item.favorite {
                            Image(systemName: "heart.fill").padding(8).background(.ultraThinMaterial, in: Circle()).padding(8)
                                .accessibilityLabel("Favorite, confirmation required for deletion").allowsHitTesting(false)
                        }
                    }
                    Button {
                        if store.ledger.decisions[item.id] == .trash { store.restore(item.id) }
                        else { store.decide(item, .trash) }
                    } label: {
                        Image(systemName: store.ledger.decisions[item.id] == .trash ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(store.ledger.decisions[item.id] == .trash ? Color.lightlyInk : .white)
                            .background(.black.opacity(0.18), in: Circle()).padding(10)
                    }.accessibilityLabel(store.ledger.decisions[item.id] == .trash ? "Remove from review queue" : "Queue for deletion")
                if item.kind == .video {
                    VStack { Spacer(); HStack { Label(item.durationLabel, systemImage: "play.fill").font(.caption.bold()).padding(7).background(.ultraThinMaterial, in: Capsule()); Spacer() }.padding(8) }
                        .allowsHitTesting(false)
                }
            }
            HStack(spacing: 4) {
                Text(item.sizeLabel)
                Spacer(minLength: 0)
                if store.ledger.decisions[item.id] == .keep { Image(systemName: "checkmark.shield").accessibilityLabel("Kept") }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct MediaPreview: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) var dismiss
    let item: MediaItem
    @State private var player: AVPlayer?
    @State private var loadingVideo = false
    @State private var videoError: String?
    @State private var request: PHImageRequestID?
    @State private var videoGeneration = UUID()
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let player {
                    VideoPlayer(player: player).frame(maxHeight: .infinity)
                } else {
                    AssetImage(item: item, large: true, cloud: store.allowCloud, fit: true)
                        .frame(maxHeight: .infinity)
                        .overlay {
                            if item.kind == .video {
                                Button(action: loadVideo) {
                                    if loadingVideo { ProgressView().padding(22).background(.regularMaterial, in: Circle()) }
                                    else { Image(systemName: "play.fill").font(.largeTitle).padding(22).background(.regularMaterial, in: Circle()) }
                                }.disabled(loadingVideo).accessibilityLabel("Play video")
                            }
                        }
                }
                if let videoError { Text(videoError).font(.caption).foregroundStyle(.secondary).padding(.horizontal) }
                VStack(spacing: 5) {
                    Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                    Text("\(item.width) × \(item.height) · \(item.sizeLabel)\(item.kind == .video ? " · " + item.durationLabel : "")").font(.caption).foregroundStyle(.secondary)
                    if item.measuredBytes == nil { Text("Size is an estimate of original media.").font(.caption2).foregroundStyle(.secondary) }
                }
                HStack {
                    Button("Keep", systemImage: "heart") { store.decide(item, .keep); dismiss() }.buttonStyle(SoftButton())
                    Button(store.ledger.decisions[item.id] == .trash ? "Restore" : "Queue", systemImage: store.ledger.decisions[item.id] == .trash ? "arrow.uturn.backward" : "trash") {
                        if store.ledger.decisions[item.id] == .trash { store.restore(item.id) }
                        else if !store.decide(item, .trash) { return }
                        dismiss()
                    }.buttonStyle(FilledButton())
                }.padding(.horizontal)
                if item.favorite {
                    Text(store.ledger.favoriteDeletionApprovals.contains(item.id) ? "You confirmed deletion of this favorite." : "Deleting a favorite requires your confirmation.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom).background(Color.lightlyBackground)
            .navigationTitle(item.kind == .video ? "Take another look" : "A closer look").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .modifier(FavoriteDeletionConfirmation(onConfirmed: { dismiss() }))
            .onAppear { store.previewIsPresented = true }
            .onDisappear {
                store.previewIsPresented = false
                if store.favoriteToConfirm?.id == item.id { store.favoriteToConfirm = nil }
                videoGeneration = UUID()
                player?.pause()
                if let request { PHImageManager.default().cancelImageRequest(request) }
            }
        }
    }
    private func loadVideo() {
        guard let asset = PhotoService.asset(item.id) else { videoError = "This video is no longer available."; return }
        loadingVideo = true
        videoError = nil
        let generation = UUID()
        videoGeneration = generation
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = store.allowCloud
        request = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { playerItem, _ in
            Task { @MainActor in
                guard videoGeneration == generation else { return }
                loadingVideo = false
                if let playerItem { player = AVPlayer(playerItem: playerItem); player?.play() }
                else { videoError = "Video unavailable locally. If it is in iCloud Photos, enable Apple downloads in Settings and try again." }
            }
        }
    }
}
