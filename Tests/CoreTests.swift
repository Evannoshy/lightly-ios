import XCTest
@testable import LightlyCore

final class CoreTests: XCTestCase {
    func testConfirmedFavoriteCanBeQueuedAndSurvivesReconciliation() throws {
        var ledger = ReviewLedger()
        ledger.decide("a", .trash, favorite: true, confirmedFavoriteDeletion: true)
        XCTAssertTrue(ledger.canDelete("a", favorite: true))
        ledger.protectFavorites([item("a", favorite: true)])
        let restored = try JSONDecoder().decode(ReviewLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertTrue(restored.canDelete("a", favorite: true))
        XCTAssertEqual(restored.decisions["a"], .trash)
    }
    func testFavoriteApprovalAppliesOnlyToTheConfirmedItem() {
        var ledger = ReviewLedger()
        ledger.decide("approved", .trash, favorite: true, confirmedFavoriteDeletion: true)
        ledger.decide("other", .trash, favorite: true)
        XCTAssertTrue(ledger.canDelete("approved", favorite: true))
        XCTAssertFalse(ledger.canDelete("other", favorite: true))
        XCTAssertNil(ledger.decisions["other"])
    }
    func testRestoringAndKeepingRevokeFavoriteDeletionApproval() {
        var ledger = ReviewLedger()
        ledger.decide("a", .trash, favorite: true, confirmedFavoriteDeletion: true)
        ledger.restore("a")
        XCTAssertFalse(ledger.favoriteDeletionApprovals.contains("a"))
        XCTAssertFalse(ledger.canDelete("a", favorite: true))
        ledger.undo()
        XCTAssertTrue(ledger.canDelete("a", favorite: true))
        ledger.decide("a", .keep, favorite: true)
        XCTAssertFalse(ledger.favoriteDeletionApprovals.contains("a"))
        ledger.decide("a", .trash, favorite: true)
        XCTAssertEqual(ledger.decisions["a"], .keep)
    }
    func testUndoFavoriteConfirmationRestoresThePreviousKeptDecision() {
        var ledger = ReviewLedger()
        ledger.decide("a", .keep, favorite: true)
        ledger.decide("a", .trash, favorite: true, confirmedFavoriteDeletion: true)
        ledger.undo()
        XCTAssertEqual(ledger.decisions["a"], .keep)
        XCTAssertFalse(ledger.favoriteDeletionApprovals.contains("a"))
    }
    func testOldReviewFilesDoNotGainFavoriteDeletionApproval() throws {
        let data = Data(#"{"decisions":{"a":"trash"},"history":[{"id":"a"}]}"#.utf8)
        var ledger = try JSONDecoder().decode(ReviewLedger.self, from: data)
        XCTAssertFalse(ledger.canDelete("a", favorite: true))
        XCTAssertTrue(ledger.canDelete("a", favorite: false))
        ledger.protectFavorites([item("a", favorite: true)])
        XCTAssertNil(ledger.decisions["a"])
    }
    func testDeletedFavoriteApprovalCannotBeReused() {
        var ledger = ReviewLedger()
        ledger.decide("a", .trash, favorite: true, confirmedFavoriteDeletion: true)
        ledger.forget(["a"])
        XCTAssertFalse(ledger.favoriteDeletionApprovals.contains("a"))
        XCTAssertNil(ledger.undo())
        ledger.decide("a", .trash, favorite: true)
        XCTAssertNil(ledger.decisions["a"])
    }
    func testSwipeWindowIncludesCurrentAndNextThreeWithoutReviewedItems() {
        let items = (0..<7).map { item("p\($0)") }
        var deck = SwipeDeck(items: items, decisions: ["p1": .keep, "p3": .trash])
        XCTAssertEqual(deck.window(.everything), ["p0", "p2", "p4", "p5"])
        deck.update("p0", decision: .keep)
        XCTAssertEqual(deck.window(.everything), ["p2", "p4", "p5", "p6"])
        XCTAssertEqual(deck.remaining(.everything), 4)
    }
    func testSwipeFiltersAndUndoRestoreTheCorrectPosition() {
        let items = [item("photo"), item("video", kind: .video), item("later")]
        var deck = SwipeDeck(items: items)
        deck.update("photo", decision: .trash)
        deck.update("video", decision: .keep)
        XCTAssertEqual(deck.window(.photos), ["later"])
        XCTAssertEqual(deck.remaining(.videos), 0)
        deck.update("photo", decision: nil)
        XCTAssertEqual(deck.window(.everything), ["photo", "later"])
        XCTAssertEqual(deck.window(.photos), ["photo", "later"])
        deck.update("photo", decision: .keep)
        deck.update("photo", decision: .trash)
        deck.update("unknown", decision: .keep)
        XCTAssertEqual(deck.remaining(.everything), 1)
    }
    func testReviewingAnUpcomingPreviewDoesNotSkipCurrentPhoto() {
        var deck = SwipeDeck(items: (0..<6).map { item("p\($0)") })
        deck.update("p2", decision: .keep)
        XCTAssertEqual(deck.window(.photos), ["p0", "p1", "p3", "p4"])
        deck.update("p2", decision: nil)
        XCTAssertEqual(deck.window(.photos), ["p0", "p1", "p2", "p3"])
    }
    func testLargeLibraryDeckAdvancesWithoutRebuildingTheLibrary() {
        var deck = SwipeDeck(items: (0..<22_000).map { item("p\($0)") })
        for index in 0..<1_000 {
            XCTAssertEqual(deck.window(.everything).first, "p\(index)")
            deck.update("p\(index)", decision: .keep)
        }
        XCTAssertEqual(deck.remaining(.everything), 21_000)
        XCTAssertEqual(deck.window(.everything), ["p1000", "p1001", "p1002", "p1003"])
    }
    func testSwipeIntentRequiresHorizontalMovementAndRequestsTrashForLeftSwipe() {
        XCTAssertNil(SwipeIntent.decision(horizontal: 15, vertical: 0, predicted: 200))
        XCTAssertNil(SwipeIntent.decision(horizontal: 100, vertical: 150, predicted: 200))
        XCTAssertEqual(SwipeIntent.decision(horizontal: -100, vertical: 0, predicted: -200), .trash)
        XCTAssertEqual(SwipeIntent.decision(horizontal: 45, vertical: 0, predicted: 190), .keep)
        XCTAssertEqual(SwipeIntent.decision(horizontal: -100, vertical: 0, predicted: -130), .trash)
    }
    func testScanCacheRoundTripAndEditedContentInvalidation() throws {
        var original = item("a")
        original.modifiedAt = Date(timeIntervalSince1970: 50)
        var scan = ScanSnapshot()
        scan.items = [original]
        scan.metrics["a"] = ImageMetric(hash: 123, detail: 456)
        scan.fingerprints["a"] = "original-bytes"
        scan.groups = [CleanupGroup(id: "g", category: .similar, ids: ["a", "b"])]
        let restored = try JSONDecoder().decode(ScanSnapshot.self, from: JSONEncoder().encode(scan))
        XCTAssertTrue(restored.items[0].hasSameContent(as: original))
        XCTAssertEqual(restored.metrics["a"]?.hash, 123)
        XCTAssertEqual(restored.fingerprints["a"], "original-bytes")
        XCTAssertEqual(restored.groups[0].ids, ["a", "b"])
        var edited = original
        edited.modifiedAt = Date(timeIntervalSince1970: 60)
        XCTAssertFalse(restored.items[0].hasSameContent(as: edited))
        XCTAssertFalse(original.hasSameContent(as: item("different-id")))
    }
    func testBackgroundWriterRejectsOutOfOrderSavesAndPersistsScan() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("review.json")
        let writer = ReviewFileWriter(url: url)
        var latest = ReviewLedger()
        latest.decide("a", .keep, favorite: false)
        try await writer.write(latest, revision: 2)
        try await writer.write(ReviewLedger(), revision: 1)
        let loaded = try JSONDecoder().decode(ReviewLedger.self, from: Data(contentsOf: url))
        XCTAssertEqual(loaded.decisions["a"], .keep)
        var scan = ScanSnapshot()
        scan.items = [item("a")]
        try await writer.writeScan(scan)
        let restored = try JSONDecoder().decode(ScanSnapshot.self, from: Data(contentsOf: folder.appendingPathComponent("scan-v1.json")))
        XCTAssertEqual(restored.items.map(\.id), ["a"])
    }
    private func item(_ id: String, favorite: Bool = false, seconds: Double = 0, kind: MediaKind = .photo, width: Int = 2000) -> MediaItem {
        MediaItem(id: id, kind: kind, date: Date(timeIntervalSince1970: seconds), width: width, height: 1500,
                  duration: kind == .video ? 60 : 0, favorite: favorite, screenshot: false)
    }
    func testFavoriteCannotBeQueuedAndOldQueueIsReconciled() {
        var ledger = ReviewLedger()
        ledger.decide("favorite", .trash, favorite: true)
        XCTAssertNil(ledger.decisions["favorite"])
        ledger.decide("became-favorite", .trash, favorite: false)
        ledger.protectFavorites([item("became-favorite", favorite: true)])
        XCTAssertNil(ledger.decisions["became-favorite"])
        XCTAssertTrue(ledger.history.isEmpty)
    }
    func testUndoRestoresPreviousDecisionAndSurvivesSerialization() throws {
        var ledger = ReviewLedger()
        ledger.decide("a", .keep, favorite: false)
        ledger.decide("a", .trash, favorite: false)
        let data = try JSONEncoder().encode(ledger)
        ledger = try JSONDecoder().decode(ReviewLedger.self, from: data)
        XCTAssertEqual(ledger.undo(), "a")
        XCTAssertEqual(ledger.decisions["a"], .keep)
        ledger.undo()
        XCTAssertNil(ledger.decisions["a"])
        XCTAssertNil(ledger.undo())
    }
    func testRestoreAndUndoRestoreQueue() {
        var ledger = ReviewLedger()
        ledger.decide("a", .trash, favorite: false)
        ledger.restore("a")
        XCTAssertNil(ledger.decisions["a"])
        ledger.undo()
        XCTAssertEqual(ledger.decisions["a"], .trash)
    }
    func testDeletionForgetsOnlyDeletedIDsAndCannotBeUndone() {
        var ledger = ReviewLedger()
        ledger.decide("deleted", .trash, favorite: false)
        ledger.decide("kept", .keep, favorite: false)
        ledger.forget(["deleted"])
        XCTAssertNil(ledger.decisions["deleted"])
        XCTAssertEqual(ledger.decisions["kept"], .keep)
        XCTAssertTrue(ledger.history.allSatisfy { $0.id != "deleted" })
    }
    func testExactGroupsNeedCompleteMatchingFingerprintsAndDimensions() {
        let items = [item("a"), item("b"), item("unavailable"), item("different-size", width: 3000), item("different-bytes")]
        let groups = Grouping.groups(items: items, metrics: [:], fingerprints: ["a": "complete-A", "b": "complete-A", "different-size": "complete-A", "different-bytes": "complete-B"])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].ids), ["a", "b"])
        XCTAssertEqual(groups[0].category, .duplicates)
    }
    func testFavoriteRanksAsSurvivingCopy() {
        let items = [item("a"), item("z", favorite: true)]
        let group = Grouping.groups(items: items, metrics: [:], fingerprints: ["a": "same", "z": "same"])[0]
        XCTAssertEqual(group.ids.first, "z")
        XCTAssertEqual(Grouping.extras(in: group, items: items, ledger: ReviewLedger()), ["a"])
    }
    func testBatchExtrasReserveAnUnqueuedSurvivorAndRespectKeeps() {
        let items = [item("a"), item("b"), item("c"), item("kept")]
        let group = CleanupGroup(id: "g", category: .duplicates, ids: ["a", "b", "c", "kept"])
        var ledger = ReviewLedger()
        ledger.decide("a", .trash, favorite: false)
        ledger.decide("kept", .keep, favorite: false)
        let extras = Grouping.extras(in: group, items: items, ledger: ledger)
        XCTAssertFalse(extras.contains("b"))
        XCTAssertFalse(extras.contains("kept"))
        for id in extras { ledger.decide(id, .trash, favorite: false) }
        XCTAssertNotEqual(ledger.decisions["b"], .trash)
        for candidate in items { ledger.decide(candidate.id, .trash, favorite: false) }
        XCTAssertTrue(Grouping.extras(in: group, items: items, ledger: ledger).isEmpty)
    }
    func testSimilarRequiresCaptureWindowAndVisualSimilarity() {
        let items = [item("a"), item("b", seconds: 30), item("old", seconds: 1000), item("different", seconds: 40)]
        let metrics = ["a": ImageMetric(hash: 0, detail: 100), "b": ImageMetric(hash: 1, detail: 200), "old": ImageMetric(hash: 0, detail: 500), "different": ImageMetric(hash: UInt64.max, detail: 900)]
        let groups = Grouping.groups(items: items, metrics: metrics, fingerprints: [:])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].ids), ["a", "b"])
        XCTAssertEqual(groups[0].ids.first, "b")
    }
    func testExactCopiesAreNotRepeatedAsSimilarPair() {
        let items = [item("a"), item("b")]
        let metric = ImageMetric(hash: 10, detail: 100)
        let groups = Grouping.groups(items: items, metrics: ["a": metric, "b": metric], fingerprints: ["a": "same", "b": "same"])
        XCTAssertEqual(groups.map(\.category), [.duplicates])
    }
    func testSimilarNeverOffersBatchExtras() {
        let group = CleanupGroup(id: "s", category: .similar, ids: ["a", "b"])
        XCTAssertTrue(Grouping.extras(in: group, items: [item("a"), item("b")], ledger: ReviewLedger()).isEmpty)
    }
    func testResetKeptPreservesQueueAndClearsUndo() {
        var ledger = ReviewLedger()
        ledger.decide("a", .keep, favorite: false)
        ledger.decide("b", .trash, favorite: false)
        ledger.resetKept()
        XCTAssertNil(ledger.decisions["a"])
        XCTAssertEqual(ledger.decisions["b"], .trash)
        XCTAssertTrue(ledger.history.isEmpty)
    }
    func testEstimatesAreLabelledAndMeasuredBytesOverrideThem() {
        var photo = item("a")
        XCTAssertTrue(photo.sizeLabel.hasPrefix("≈"))
        photo.measuredBytes = 12345
        XCTAssertEqual(photo.estimatedBytes, 12345)
        XCTAssertFalse(photo.sizeLabel.hasPrefix("≈"))
        XCTAssertGreaterThan(item("video", kind: .video).estimatedBytes, 0)
    }
}
