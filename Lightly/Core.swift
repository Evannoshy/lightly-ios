import Foundation

enum MediaKind: String, Codable, Sendable { case photo, video }

enum SwipeFilter: String, CaseIterable, Sendable {
    case everything = "Everything", photos = "Photos", videos = "Videos"
}

enum SwipeIntent {
    static func decision(horizontal: Double, vertical: Double, predicted: Double) -> ReviewDecision? {
        guard abs(horizontal) > abs(vertical) * 1.15 else { return nil }
        guard abs(horizontal) >= 86 || (abs(horizontal) >= 32 && abs(predicted) >= 160 && horizontal * predicted > 0) else { return nil }
        if horizontal > 0 { return .keep }
        return .trash
    }
}

/// Library-sized work happens once when a scan is accepted, never during a drag.
struct SwipeDeck: Sendable {
    private var order: [SwipeFilter: [String]] = [:]
    private var positions: [SwipeFilter: [String: Int]] = [:]
    private var heads: [SwipeFilter: Int] = [:]
    private var counts: [SwipeFilter: Int] = [:]
    private var reviewed = Set<String>()
    private var kinds: [String: MediaKind] = [:]

    init(items: [MediaItem] = [], decisions: [String: ReviewDecision] = [:]) {
        for filter in SwipeFilter.allCases { order[filter] = []; positions[filter] = [:]; heads[filter] = 0; counts[filter] = 0 }
        for item in items {
            kinds[item.id] = item.kind
            for filter in [SwipeFilter.everything, item.kind == .photo ? .photos : .videos] {
                positions[filter]![item.id] = order[filter]!.count
                order[filter]!.append(item.id)
                if decisions[item.id] == nil { counts[filter]! += 1 }
            }
            if decisions[item.id] != nil { reviewed.insert(item.id) }
        }
        for filter in SwipeFilter.allCases { advance(filter) }
    }

    func remaining(_ filter: SwipeFilter) -> Int { counts[filter] ?? 0 }

    func window(_ filter: SwipeFilter, limit: Int = 4) -> [String] {
        guard limit > 0, let ids = order[filter] else { return [] }
        var result: [String] = []
        var cursor = heads[filter] ?? 0
        while cursor < ids.count && result.count < limit {
            if !reviewed.contains(ids[cursor]) { result.append(ids[cursor]) }
            cursor += 1
        }
        return result
    }

    mutating func update(_ id: String, decision: ReviewDecision?) {
        guard let kind = kinds[id] else { return }
        let wasReviewed = reviewed.contains(id)
        let isReviewed = decision != nil
        guard wasReviewed != isReviewed else { return }
        if isReviewed { reviewed.insert(id) } else { reviewed.remove(id) }
        for filter in [SwipeFilter.everything, kind == .photo ? .photos : .videos] {
            counts[filter, default: 0] += isReviewed ? -1 : 1
            if !isReviewed, let position = positions[filter]?[id] { heads[filter] = min(heads[filter] ?? 0, position) }
            advance(filter)
        }
    }

    private mutating func advance(_ filter: SwipeFilter) {
        guard let ids = order[filter] else { return }
        var cursor = heads[filter] ?? 0
        while cursor < ids.count && reviewed.contains(ids[cursor]) { cursor += 1 }
        heads[filter] = cursor
    }
}

/// Serializes disk work away from the UI and rejects late, stale saves.
actor ReviewFileWriter {
    private let url: URL
    private var latestRevision = 0
    init(url: URL) { self.url = url }

    func write(_ ledger: ReviewLedger, revision: Int) throws {
        guard revision > latestRevision else { return }
        let data = try JSONEncoder().encode(ledger)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        var fileURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try fileURL.setResourceValues(values)
        latestRevision = revision
    }

    func writeScan(_ scan: ScanSnapshot) throws {
        let destination = url.deletingLastPathComponent().appendingPathComponent("scan-v1.json")
        let data = try JSONEncoder().encode(scan)
        #if os(iOS)
        try data.write(to: destination, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: destination, options: .atomic)
        #endif
        var fileURL = destination
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try fileURL.setResourceValues(values)
    }
}

struct MediaItem: Identifiable, Codable, Sendable, Equatable {
    let id: String
    let kind: MediaKind
    let date: Date
    let width: Int
    let height: Int
    let duration: Double
    let favorite: Bool
    let screenshot: Bool
    var measuredBytes: Int64?
    var modifiedAt: Date? = nil

    func hasSameContent(as other: MediaItem) -> Bool {
        id == other.id && kind == other.kind && width == other.width && height == other.height &&
        duration == other.duration && modifiedAt == other.modifiedAt
    }

    var estimatedBytes: Int64 {
        if let measuredBytes { return measuredBytes }
        let pixels = Double(width) * Double(height)
        if kind == .video { return Int64(max(1, duration) * max(350_000, pixels * 0.45)) }
        return Int64(max(150_000, pixels * (screenshot ? 0.45 : 0.28)))
    }
    var sizeLabel: String {
        (measuredBytes == nil ? "≈ " : "") + ByteCountFormatter.string(fromByteCount: estimatedBytes, countStyle: .file)
    }
    var durationLabel: String {
        let seconds = Int(duration)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

enum CleanupCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case duplicates, similar, blurry, screenshots, videos, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .duplicates: return "Exact copies"
        case .similar: return "Similar moments"
        case .blurry: return "Soft & blurry"
        case .screenshots: return "Screenshots"
        case .videos: return "Big videos"
        case .all: return "Your library"
        }
    }
    var symbol: String {
        switch self {
        case .duplicates: return "square.on.square"
        case .similar: return "square.stack.3d.up"
        case .blurry: return "camera.metering.center.weighted"
        case .screenshots: return "viewfinder"
        case .videos: return "video"
        case .all: return "photo.on.rectangle.angled"
        }
    }
    var explanation: String {
        switch self {
        case .duplicates: return "Matching original resource bytes, including Live Photo video resources. Edits can still look different: open each copy before choosing."
        case .similar: return "Photos taken within two minutes with similar small previews. These are suggestions, so compare each moment yourself."
        case .blurry: return "Low-detail previews that may be blurry, dark, or intentionally soft. Always check the original."
        case .screenshots: return "Screenshots identified by your iPhone. Keep tickets, receipts, and anything you still need."
        case .videos: return "Videos ranked by estimated original size. An estimate is not the storage currently used on this iPhone."
        case .all: return "Photos and videos you allowed Lightly to see. Favorites require your confirmation before deletion."
        }
    }
}

struct ImageMetric: Codable, Sendable {
    let hash: UInt64
    let detail: Double
}

struct CleanupGroup: Identifiable, Codable, Sendable {
    let id: String
    let category: CleanupCategory
    let ids: [String]
}

struct ScanSnapshot: Codable, Sendable {
    var items: [MediaItem] = []
    var metrics: [String: ImageMetric] = [:]
    var fingerprints: [String: String] = [:]
    var groups: [CleanupGroup] = []
    var skippedPreviews = 0
    var skippedOriginals = 0
    var completedExactScan = false
}

enum ReviewDecision: String, Codable, Sendable { case keep, trash }
struct ReviewChange: Codable, Sendable {
    let id: String
    let previous: ReviewDecision?
    var previousFavoriteApproval: Bool? = nil
}

struct ReviewLedger: Codable, Sendable {
    var decisions: [String: ReviewDecision] = [:]
    var history: [ReviewChange] = []
    private(set) var favoriteDeletionApprovals = Set<String>()

    init() {}

    private enum CodingKeys: String, CodingKey { case decisions, history, favoriteDeletionApprovals }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        decisions = try values.decodeIfPresent([String: ReviewDecision].self, forKey: .decisions) ?? [:]
        history = try values.decodeIfPresent([ReviewChange].self, forKey: .history) ?? []
        let approvals = try values.decodeIfPresent(Set<String>.self, forKey: .favoriteDeletionApprovals) ?? []
        favoriteDeletionApprovals = approvals.filter { decisions[$0] == .trash }
    }

    func canDelete(_ id: String, favorite: Bool) -> Bool {
        decisions[id] == .trash && (!favorite || favoriteDeletionApprovals.contains(id))
    }

    mutating func decide(_ id: String, _ decision: ReviewDecision, favorite: Bool, confirmedFavoriteDeletion: Bool = false) {
        let approved = favoriteDeletionApprovals.contains(id)
        guard !(favorite && decision == .trash && !confirmedFavoriteDeletion && !approved) else { return }
        guard decisions[id] != decision || (favorite && decision == .trash && confirmedFavoriteDeletion && !approved) else { return }
        history.append(ReviewChange(id: id, previous: decisions[id], previousFavoriteApproval: approved))
        if history.count > 200 { history.removeFirst(history.count - 200) }
        decisions[id] = decision
        if favorite && decision == .trash && confirmedFavoriteDeletion { favoriteDeletionApprovals.insert(id) }
        if decision != .trash { favoriteDeletionApprovals.remove(id) }
    }
    mutating func restore(_ id: String) {
        guard decisions[id] != nil else { return }
        history.append(ReviewChange(id: id, previous: decisions[id], previousFavoriteApproval: favoriteDeletionApprovals.contains(id)))
        decisions.removeValue(forKey: id)
        favoriteDeletionApprovals.remove(id)
    }
    @discardableResult mutating func undo() -> String? {
        guard let change = history.popLast() else { return nil }
        if let previous = change.previous { decisions[change.id] = previous }
        else { decisions.removeValue(forKey: change.id) }
        if change.previous == .trash && change.previousFavoriteApproval == true { favoriteDeletionApprovals.insert(change.id) }
        else { favoriteDeletionApprovals.remove(change.id) }
        return change.id
    }
    mutating func forget(_ ids: Set<String>) {
        decisions = decisions.filter { !ids.contains($0.key) }
        history.removeAll { ids.contains($0.id) }
        favoriteDeletionApprovals.subtract(ids)
    }
    mutating func resetKept() {
        decisions = decisions.filter { $0.value == .trash }
        history.removeAll()
    }
    mutating func protectFavorites(_ items: [MediaItem]) {
        let protected = Set(items.filter(\.favorite).map(\.id))
        let unsafe = protected.filter { decisions[$0] == .trash && !favoriteDeletionApprovals.contains($0) }
        forget(Set(unsafe))
    }
}

enum Grouping {
    static func hamming(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }

    static func groups(items: [MediaItem], metrics: [String: ImageMetric], fingerprints: [String: String]) -> [CleanupGroup] {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        func ranked(_ ids: [String]) -> [String] {
            ids.sorted {
                guard let a = byID[$0], let b = byID[$1] else { return $0 < $1 }
                if a.favorite != b.favorite { return a.favorite }
                let aDetail = metrics[a.id]?.detail ?? 0, bDetail = metrics[b.id]?.detail ?? 0
                if aDetail != bDetail { return aDetail > bDetail }
                let aPixels = a.width * a.height, bPixels = b.width * b.height
                if aPixels != bPixels { return aPixels > bPixels }
                return a.id < b.id
            }
        }
        var result: [CleanupGroup] = []
        let copies = Dictionary(grouping: items.filter { fingerprints[$0.id] != nil }) { item in
            "\(item.kind.rawValue):\(item.width)x\(item.height):\(fingerprints[item.id]!)"
        }
        for members in copies.values where members.count > 1 {
            let ids = ranked(members.map(\.id))
            result.append(CleanupGroup(id: "copies-" + ids.sorted()[0], category: .duplicates, ids: ids))
        }
        // A bounded capture-time window avoids comparing every pair in a large library.
        let photos = items.filter { $0.kind == .photo && metrics[$0.id] != nil }.sorted { $0.date < $1.date }
        var assigned = Set<String>()
        for (index, seed) in photos.enumerated() where !assigned.contains(seed.id) {
            var members = [seed.id]
            for other in photos.dropFirst(index + 1).prefix(30) {
                if other.date.timeIntervalSince(seed.date) > 120 { break }
                guard !assigned.contains(other.id),
                      let a = metrics[seed.id], let b = metrics[other.id],
                      seed.height > 0, other.height > 0,
                      abs(Double(seed.width) / Double(seed.height) - Double(other.width) / Double(other.height)) < 0.08,
                      hamming(a.hash, b.hash) <= 7 else { continue }
                // Exact copies already have their own group.
                if let first = fingerprints[seed.id], first == fingerprints[other.id] { continue }
                members.append(other.id)
            }
            if members.count > 1 {
                assigned.formUnion(members)
                let ids = ranked(members)
                result.append(CleanupGroup(id: "similar-" + seed.id, category: .similar, ids: ids))
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    static func extras(in group: CleanupGroup, items: [MediaItem], ledger: ReviewLedger) -> [String] {
        guard group.category == .duplicates else { return [] }
        let available = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        // Reserve an available, unqueued copy, including when the user queued
        // the highest-ranked item before using the batch action.
        guard let survivor = group.ids.first(where: { available[$0] != nil && ledger.decisions[$0] != .trash }) else { return [] }
        return group.ids.filter { id in
            guard id != survivor else { return false }
            guard let item = available[id] else { return false }
            return !item.favorite && ledger.decisions[id] != .keep
        }
    }
}
