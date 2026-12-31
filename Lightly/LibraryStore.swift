import Foundation
import Photos
import SwiftUI

@MainActor
final class LibraryStore: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var snapshot = ScanSnapshot()
    @Published private(set) var ledger = ReviewLedger()
    @Published private(set) var isScanning = false
    @Published private(set) var isDeleting = false
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = "Preparing your library"
    @Published var message: String?
    @Published var needsRefresh = false
    @Published var hasScanned = false
    @Published var favoriteToConfirm: MediaItem?
    @Published var previewIsPresented = false
    @Published var allowCloud = UserDefaults.standard.bool(forKey: "allowAppleCloudDownloads") {
        didSet { UserDefaults.standard.set(allowCloud, forKey: "allowAppleCloudDownloads") }
    }
    private var scanTask: Task<Void, Never>?
    private let ledgerURL: URL
    private let fileWriter: ReviewFileWriter
    private var saveTask: Task<Void, Never>?
    private var saveRevision = 0
    private var isLoadingSavedScan = true
    private var deck = SwipeDeck()
    private var itemsByID: [String: MediaItem] = [:]
    private var categoryLists: [CleanupCategory: [MediaItem]] = [:]
    private var categoryGroups: [CleanupCategory: [CleanupGroup]] = [:]
    private var reviewQueue: [MediaItem] = []
    private var queuedBytes: Int64 = 0
    var hasAccess: Bool { authorization == .authorized || authorization == .limited }
    var items: [MediaItem] { snapshot.items }
    var queued: [MediaItem] { reviewQueue }
    var pendingCount: Int { deck.remaining(.everything) }
    var reviewedCount: Int { items.count - pendingCount }
    func remaining(_ filter: SwipeFilter) -> Int { deck.remaining(filter) }
    func swipeWindow(_ filter: SwipeFilter) -> [MediaItem] { deck.window(filter).compactMap { itemsByID[$0] } }
    var queueEstimate: String {
        ByteCountFormatter.string(fromByteCount: queuedBytes, countStyle: .file)
    }

    override init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Lightly", isDirectory: true)
        ledgerURL = directory.appendingPathComponent("review.json")
        fileWriter = ReviewFileWriter(url: ledgerURL)
        super.init()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: ledgerURL.path) {
                ledger = try JSONDecoder().decode(ReviewLedger.self, from: Data(contentsOf: ledgerURL))
            }
        } catch { message = "Your saved review could not be loaded. \(error.localizedDescription)" }
        PHPhotoLibrary.shared().register(self)
        let scanURL = directory.appendingPathComponent("scan-v1.json")
        Task { [weak self] in
            let cached = await Task.detached(priority: .userInitiated) {
                guard let data = try? Data(contentsOf: scanURL) else { return ScanSnapshot?.none }
                return try? JSONDecoder().decode(ScanSnapshot.self, from: data)
            }.value
            guard let self else { return }
            isLoadingSavedScan = false
            authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if hasAccess { scan(previous: cached, restoring: cached != nil) }
        }
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in self?.needsRefresh = true }
    }

    func activate() {
        guard !isLoadingSavedScan else { return }
        let previous = authorization
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if !hasAccess {
            scanTask?.cancel()
            snapshot = ScanSnapshot()
            rebuildIndexes()
            hasScanned = false
        } else if !hasScanned || previous != authorization {
            scan()
        }
    }

    func requestAccess() async {
        authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if hasAccess && !isLoadingSavedScan { scan() }
    }

    func scan(exact: Bool = false, previous saved: ScanSnapshot? = nil, restoring: Bool = false) {
        guard hasAccess, !isLoadingSavedScan, !isScanning, !isDeleting else { return }
        isScanning = true
        progress = 0
        progressText = restoring ? "Checking for new or edited items" : (exact ? "Reading original files" : "Finding a little breathing room")
        needsRefresh = false
        let cloud = allowCloud
        let previousScan = saved ?? (hasScanned ? snapshot : nil)
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let owner = self else { return }
            do {
                let result = try await PhotoService.scan(exact: exact, allowCloud: cloud, previous: previousScan, retryUnavailable: !restoring) { fraction, description in
                    await owner.setProgress(fraction, description)
                }
                try Task.checkCancellation()
                await owner.accept(result)
            } catch is CancellationError {
                await owner.finishCancelled()
            } catch {
                await owner.finishFailed(error.localizedDescription)
            }
        }
    }

    private func setProgress(_ value: Double, _ text: String) { progress = value; progressText = text }
    private func accept(_ result: ScanSnapshot) {
        guard hasAccess else { finishCancelled(); return }
        snapshot = result
        ledger.protectFavorites(result.items)
        rebuildIndexes()
        // Limited access can temporarily hide assets; keep their decisions for later.
        save()
        hasScanned = true
        isScanning = false
        scanTask = nil
        Task {
            do { try await fileWriter.writeScan(result) }
            catch { if message == nil { message = "Scan results could not be saved for next time. \(error.localizedDescription)" } }
        }
    }
    private func finishCancelled() { isScanning = false; scanTask = nil }
    private func finishFailed(_ reason: String) { finishCancelled(); message = "The scan stopped: \(reason)" }
    func cancelScan() { scanTask?.cancel() }

    func list(_ category: CleanupCategory) -> [MediaItem] { categoryLists[category] ?? [] }
    func groups(_ category: CleanupCategory) -> [CleanupGroup] { categoryGroups[category] ?? [] }
    func item(_ id: String) -> MediaItem? { itemsByID[id] }
    @discardableResult func decide(_ item: MediaItem, _ decision: ReviewDecision) -> Bool {
        guard !isDeleting else { return false }
        let favorite = PhotoService.asset(item.id)?.isFavorite ?? item.favorite
        if favorite && decision == .trash && !ledger.favoriteDeletionApprovals.contains(item.id) {
            favoriteToConfirm = item
            return false
        }
        let previous = ledger.decisions[item.id]
        ledger.decide(item.id, decision, favorite: favorite)
        updateReviewIndex(item.id, previous: previous)
        save()
        return true
    }
    func confirmFavoriteDeletion(_ item: MediaItem) {
        favoriteToConfirm = nil
        guard !isDeleting else { return }
        let previous = ledger.decisions[item.id]
        ledger.decide(item.id, .trash, favorite: true, confirmedFavoriteDeletion: true)
        updateReviewIndex(item.id, previous: previous)
        save()
    }
    func restore(_ id: String) {
        guard !isDeleting else { return }
        let previous = ledger.decisions[id]
        ledger.restore(id)
        updateReviewIndex(id, previous: previous)
        save()
    }
    func undo() {
        guard !isDeleting, let id = ledger.history.last?.id else { return }
        let previous = ledger.decisions[id]
        ledger.undo()
        updateReviewIndex(id, previous: previous)
        save()
    }
    func queueExtras(_ group: CleanupGroup) {
        guard !isDeleting else { return }
        for id in Grouping.extras(in: group, items: items, ledger: ledger) {
            if let item = item(id) {
                let previous = ledger.decisions[id]
                ledger.decide(id, .trash, favorite: item.favorite)
                updateReviewIndex(id, previous: previous)
            }
        }
        save()
    }
    func resetKept() { ledger.resetKept(); rebuildReviewIndex(); save() }
    func emptyQueue() {
        guard !isDeleting else { return }
        ledger.forget(Set(ledger.decisions.filter { $0.value == .trash }.map(\.key)))
        rebuildReviewIndex()
        save()
    }

    func deleteReviewed() async {
        guard !isDeleting, !isScanning, !queued.isEmpty else { return }
        let ids = queued.map(\.id)
        // A photo may have been favorited in Photos since it was queued.
        if let id = PhotoService.firstUnconfirmedFavorite(in: ids, confirmedFavoriteIDs: ledger.favoriteDeletionApprovals),
           let item = itemsByID[id] {
            favoriteToConfirm = item
            return
        }
        isDeleting = true
        do {
            let deleted = try await PhotoService.delete(ids, confirmedFavoriteIDs: ledger.favoriteDeletionApprovals)
            ledger.forget(deleted)
            snapshot.items.removeAll { deleted.contains($0.id) }
            rebuildIndexes()
            save()
            message = deleted.isEmpty ? "No eligible items were removed. Favorites need confirmation. Refresh your library to check for changes." : "Removed \(deleted.count) items from your library. Photos keeps deleted items in Recently Deleted for up to 30 days. With iCloud Photos, deletion also syncs to your other devices."
        } catch {
            message = "Nothing was removed by this request. Your review queue is saved. \(error.localizedDescription)"
        }
        isDeleting = false
        scan()
    }

    private func rebuildIndexes() {
        itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        categoryGroups = Dictionary(grouping: snapshot.groups, by: \.category)
        categoryLists[.all] = items
        categoryLists[.screenshots] = items.filter(\.screenshot)
        categoryLists[.videos] = items.filter { $0.kind == .video }.sorted { $0.estimatedBytes > $1.estimatedBytes }
        categoryLists[.blurry] = items.filter { $0.kind == .photo && !$0.screenshot && (snapshot.metrics[$0.id]?.detail ?? .infinity) < 85 }
        for category in [CleanupCategory.similar, .duplicates] {
            let ids = Set(groups(category).flatMap(\.ids))
            categoryLists[category] = items.filter { ids.contains($0.id) }
        }
        rebuildReviewIndex()
    }

    private func rebuildReviewIndex() {
        deck = SwipeDeck(items: items, decisions: ledger.decisions)
        reviewQueue = items.filter { ledger.canDelete($0.id, favorite: $0.favorite) }
        queuedBytes = reviewQueue.reduce(0) { $0 + $1.estimatedBytes }
    }

    private func updateReviewIndex(_ id: String, previous: ReviewDecision?) {
        let current = ledger.decisions[id]
        guard previous != current, let item = itemsByID[id] else { return }
        deck.update(id, decision: current)
        if previous == .trash {
            reviewQueue.removeAll { $0.id == id }
            queuedBytes -= item.estimatedBytes
        }
        if current == .trash && ledger.canDelete(id, favorite: item.favorite) {
            reviewQueue.append(item)
            queuedBytes += item.estimatedBytes
        }
    }

    func flushPendingSave() {
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Save photo review", expirationHandler: nil)
        save(immediately: true, backgroundTask: backgroundTask)
    }

    private func save(immediately: Bool = false, backgroundTask: UIBackgroundTaskIdentifier = .invalid) {
        saveTask?.cancel()
        saveRevision += 1
        let revision = saveRevision
        saveTask = Task { [weak self] in
            defer { if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask) } }
            do {
                if !immediately { try await Task.sleep(nanoseconds: 180_000_000) }
                try Task.checkCancellation()
                guard let self else { return }
                try await fileWriter.write(ledger, revision: revision)
            } catch is CancellationError {
                // A newer save replaces this one; scene changes flush immediately.
            } catch {
                self?.message = "Your latest review could not be saved. Keep the app open and try again. \(error.localizedDescription)"
            }
        }
    }
}
