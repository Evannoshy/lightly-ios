import SwiftUI

@main
struct LightlyApp: App {
    @StateObject private var store = LibraryStore()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).tint(.lightlyInk)
                .onAppear { store.activate() }
                .onChange(of: scenePhase) { _, phase in if phase == .active { store.activate() } else { store.flushPendingSave() } }
        }
    }
}

extension Color {
    static let lightlyBackground = Color(red: 0.95, green: 0.98, blue: 1.0)
    static let lightlySurface = Color(red: 0.83, green: 0.92, blue: 0.99)
    static let lightlyInk = Color(red: 0.12, green: 0.27, blue: 0.40)
    static let lightlyBlue = Color(red: 0.66, green: 0.83, blue: 0.97)
    static let lightlyAccent = Color(red: 0.75, green: 0.87, blue: 0.98)
}

struct FilledButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 17)
            .foregroundStyle(Color.lightlyInk).background(Color.lightlyBlue.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 18))
    }
}
struct SoftButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 17)
            .foregroundStyle(Color.lightlyInk).background(Color.lightlySurface.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct RootView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var tab = 0
    var body: some View {
        Group {
            if store.hasAccess {
                TabView(selection: $tab) {
                    NavigationStack { HomeView { tab = 1 } }.tabItem { Label("Discover", systemImage: "sparkles") }.tag(0)
                    NavigationStack { SwipeReviewView() }.tabItem { Label("Swipe", systemImage: "rectangle.on.rectangle.angled") }.tag(1)
                    NavigationStack { QueueView() }.tabItem { Label("Review", systemImage: "tray") }.badge(store.queued.count).tag(2)
                }
            } else { WelcomeView() }
        }
        .preferredColorScheme(.light)
        .alert("Lightly", isPresented: Binding(get: { store.message != nil }, set: { presented in
            guard !presented, let message = store.message else { return }
            Task { @MainActor in if store.message == message { store.message = nil } }
        })) {
            Button("OK") { store.message = nil }
        } message: { Text(store.message ?? "") }
        .modifier(FavoriteDeletionConfirmation(enabled: !store.previewIsPresented))
    }
}

struct FavoriteDeletionConfirmation: ViewModifier {
    @EnvironmentObject var store: LibraryStore
    var enabled = true
    var onConfirmed: () -> Void = {}

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete this favorite?", isPresented: Binding(
            get: { enabled && store.favoriteToConfirm != nil },
            set: { presented in
                guard !presented, enabled, let pending = store.favoriteToConfirm else { return }
                // SwiftUI also calls this setter while reconciling presentation.
                // Defer the change and ignore no-op dismissals to avoid a render loop.
                Task { @MainActor in
                    if store.favoriteToConfirm?.id == pending.id { store.favoriteToConfirm = nil }
                }
            }
        ), titleVisibility: .visible, presenting: store.favoriteToConfirm) { item in
            Button("Confirm Delete", role: .destructive) {
                store.confirmFavoriteDeletion(item)
                onConfirmed()
            }
            Button("Cancel", role: .cancel) { store.favoriteToConfirm = nil }
        } message: { _ in
            Text("This item is marked as a favorite. Confirm to add it to your deletion queue. It will only be removed from Photos after your final review.")
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject var store: LibraryStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Label("LIGHTLY", systemImage: "leaf.fill").font(.caption.bold()).tracking(3).padding(.top, 40)
                ZStack {
                    RoundedRectangle(cornerRadius: 32).fill(Color.lightlySurface).frame(height: 210)
                    Image(systemName: "photo.stack").font(.system(size: 84, weight: .ultraLight)).rotationEffect(.degrees(-10))
                    Image(systemName: "sparkle").font(.system(size: 42)).offset(x: 85, y: -50)
                }.accessibilityHidden(true)
                Text("More room.\nLess clutter.").font(.system(.largeTitle, design: .serif, weight: .medium))
                Text("Make space for what’s next. Find repeated moments, swipe through your camera roll, and keep the memories you love.")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 16) {
                    Label("Your photos stay on your iPhone", systemImage: "lock.shield")
                    Label("Favorites ask before deletion", systemImage: "heart")
                    Label("You confirm every deletion", systemImage: "checkmark.circle")
                }.font(.subheadline)
                if store.authorization == .denied || store.authorization == .restricted {
                    Text("Allow Photos access in iPhone Settings to begin. You can share selected items or your full library.").font(.subheadline).foregroundStyle(.secondary)
                    Button("Open iPhone Settings") { openSettings() }.buttonStyle(FilledButton())
                } else {
                    Button("Let’s make some space", systemImage: "arrow.right") { Task { await store.requestAccess() } }.buttonStyle(FilledButton())
                    Text("Choose Full Access to scan everything, or select specific photos. No account, ads, or subscription.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding(28)
        }.background(Color.lightlyBackground).foregroundStyle(Color.lightlyInk)
    }
}

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    let openSwipe: () -> Void
    @State private var settings = false
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                HStack {
                    Label("LIGHTLY", systemImage: "leaf.fill").font(.caption.bold()).tracking(3)
                    Spacer()
                    Button { settings = true } label: { Image(systemName: "slider.horizontal.3").padding(12).background(.white, in: Circle()) }.accessibilityLabel("Settings")
                }
                Text("A little space\nfeels good.").font(.system(.largeTitle, design: .serif, weight: .medium))
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("YOUR CAMERA ROLL").font(.caption2.bold()).tracking(2)
                            Text(store.hasScanned ? "\(store.items.count.formatted()) moments" : "Let’s take a look").font(.title2.bold())
                        }
                        Spacer()
                        Image(systemName: "sun.max").font(.largeTitle.weight(.ultraLight))
                    }
                    Text(store.reviewedCount == 0 ? "One swipe at a time. You’re in control." : "\(store.reviewedCount.formatted()) reviewed · \(store.pendingCount.formatted()) to go")
                        .font(.subheadline)
                    Button("Start swiping", systemImage: "arrow.right", action: openSwipe).buttonStyle(FilledButton()).disabled(!store.hasScanned)
                }.padding(23).background(Color.lightlySurface, in: RoundedRectangle(cornerRadius: 28))

                if store.authorization == .limited {
                    Label("Scanning selected photos only. Manage access in Settings to include more.", systemImage: "photo.badge.checkmark").font(.caption).foregroundStyle(.secondary)
                }
                if store.isScanning {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text(store.progressText).font(.subheadline); Spacer(); Button("Stop") { store.cancelScan() }.font(.caption.bold()) }
                        ProgressView(value: store.progress).tint(.lightlyInk)
                        Text("Keep Lightly open while scanning.").font(.caption).foregroundStyle(.secondary)
                    }
                } else if store.needsRefresh {
                    Button("Your library changed. Refresh", systemImage: "arrow.clockwise") { store.scan() }.font(.subheadline)
                }

                HStack {
                    Text("Find your breathing room").font(.headline)
                    Spacer()
                    if !store.isScanning { Button { store.scan() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Refresh library") }
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(CleanupCategory.allCases) { category in
                        NavigationLink { CategoryView(category: category) } label: {
                            VStack(alignment: .leading, spacing: 20) {
                                Image(systemName: category.symbol).font(.title2.weight(.light)).frame(width: 42, height: 42).background(category == .videos ? Color.lightlyAccent : Color.lightlySurface, in: RoundedRectangle(cornerRadius: 13))
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(category.title).font(.headline)
                                    Text(category == .duplicates && !store.snapshot.completedExactScan ? "Run a deep scan" : "\(store.list(category).count.formatted()) items").font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, minHeight: 133, alignment: .leading).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 24))
                        }.buttonStyle(.plain)
                    }
                }
                Label("Private by design. Made for your own phone.", systemImage: "lock").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 10)
            }.padding(22)
        }.background(Color.lightlyBackground).foregroundStyle(Color.lightlyInk)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $settings) { SettingsView() }
    }
}

struct CategoryView: View {
    @EnvironmentObject var store: LibraryStore
    let category: CleanupCategory
    @State private var preview: MediaItem?
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(category.explanation).font(.subheadline).foregroundStyle(.secondary)
                if category == .duplicates {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Check the originals").font(.headline)
                        Text("A deep scan reads each available original, including videos. This can take time and battery. Cloud-only originals are skipped unless Apple downloads are enabled in Settings.").font(.caption).foregroundStyle(.secondary)
                        Button(store.isScanning ? "Scanning…" : "Run exact-copy scan", systemImage: "square.on.square") { store.scan(exact: true) }
                            .buttonStyle(FilledButton()).disabled(store.isScanning || store.isDeleting)
                        if store.snapshot.completedExactScan {
                            Text("\(store.snapshot.fingerprints.count) originals checked · \(store.snapshot.skippedOriginals) unavailable or timed out").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(20).background(.white, in: RoundedRectangle(cornerRadius: 22))
                }
                if store.isScanning { ProgressView(store.progressText, value: store.progress).tint(.lightlyInk) }
                if category == .similar || category == .blurry {
                    Text("\(store.snapshot.metrics.count) previews analyzed · \(store.snapshot.skippedPreviews) unavailable locally. Suggestions can miss items or be wrong.").font(.caption).foregroundStyle(.secondary)
                }
                if category == .similar || category == .duplicates {
                    ForEach(store.groups(category)) { group in
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("\(group.ids.count) \(category == .duplicates ? "copies" : "similar moments")").font(.headline)
                                Spacer()
                                if category == .duplicates { Button("Queue extras") { store.queueExtras(group) }.font(.caption.bold()) }
                            }
                            if category == .duplicates { Text("Queue extras reserves the first copy and skips favorites and photos you kept.").font(.caption).foregroundStyle(.secondary) }
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(group.ids, id: \.self) { id in
                                    if let item = store.item(id) { MediaTile(item: item) { preview = item } }
                                }
                            }
                        }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 24))
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(store.list(category)) { item in MediaTile(item: item) { preview = item } }
                    }
                }
                if store.list(category).isEmpty && !store.isScanning {
                    ContentUnavailableView(category == .duplicates && !store.snapshot.completedExactScan ? "Ready when you are" : "Nothing to review here", systemImage: category.symbol, description: Text(category == .duplicates && !store.snapshot.completedExactScan ? "Run a deep scan to check available originals." : "Try another category, refresh, or allow access to more photos."))
                }
            }.padding(20)
        }.background(Color.lightlyBackground).navigationTitle(category.title).navigationBarTitleDisplayMode(.large)
            .sheet(item: $preview) { MediaPreview(item: $0) }
    }
}

struct SwipeReviewView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var preview: MediaItem?
    @State private var filter: SwipeFilter = .everything
    var body: some View {
        let window = store.swipeWindow(filter)
        let nextItems = Array(window.dropFirst().prefix(3))
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("One moment at a time").font(.system(.title2, design: .serif, weight: .medium))
                    Text("\(store.remaining(filter)) left to discover").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward").padding(12).background(.white, in: Circle()) }
                    .disabled(store.ledger.history.isEmpty).accessibilityLabel("Undo last review decision")
            }
            Picker("Review media", selection: $filter) {
                ForEach(SwipeFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if let item = window.first {
                ZStack {
                    if let next = nextItems.first {
                        AssetImage(item: next, large: true)
                            .clipShape(RoundedRectangle(cornerRadius: 28))
                            .padding(5).accessibilityHidden(true).allowsHitTesting(false)
                    }
                    SwipeCard(item: item, open: { preview = item }, decide: { store.decide(item, $0) })
                        .id(item.id)
                }.frame(minHeight: 160)
                if !nextItems.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("UP NEXT").font(.caption2.bold()).tracking(1.5)
                            Spacer()
                            Text("Tap to compare").font(.caption2).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 9) {
                            ForEach(nextItems) { upcoming in
                                Button { preview = upcoming } label: {
                                    AssetImage(item: upcoming).frame(height: 64)
                                        .overlay(alignment: .bottomLeading) {
                                            if upcoming.kind == .video {
                                                Label(upcoming.durationLabel, systemImage: "play.fill")
                                                    .font(.caption2.bold()).foregroundStyle(.white).padding(5)
                                                    .background(.black.opacity(0.4), in: Capsule()).padding(4)
                                            }
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 13))
                                }.buttonStyle(.plain).frame(maxWidth: .infinity)
                                    .accessibilityLabel("Compare upcoming \(upcoming.kind.rawValue), \(upcoming.date.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }
                    }.foregroundStyle(Color.lightlyInk)
                }
                HStack(spacing: 14) {
                    Button("Queue", systemImage: "trash") { store.decide(item, .trash) }.buttonStyle(SoftButton())
                    Button("Keep", systemImage: "heart") { store.decide(item, .keep) }.buttonStyle(FilledButton())
                }
                Text("← Queue for review     ·     Keep →").font(.caption).foregroundStyle(.secondary)
            } else {
                Spacer()
                ContentUnavailableView(store.isScanning ? "Finding your moments" : "All caught up", systemImage: "sparkles", description: Text(store.isScanning ? "Your library is being scanned." : "Your choices are saved. Review your queue, or reset kept decisions in Settings to start again."))
                Spacer()
            }
        }.padding(20).background(Color.lightlyBackground).navigationBarHidden(true)
            .sheet(item: $preview) { MediaPreview(item: $0) }
            .onAppear { PreviewCache.preheat(window) }
            .onChange(of: window.map(\.id)) { _, _ in PreviewCache.preheat(window) }
            .onDisappear { PreviewCache.stopPreheating() }
    }
}

/// Only this small view updates per gesture frame; the library and other tabs do not.
private struct SwipeCard: View {
    let item: MediaItem
    let open: () -> Void
    let decide: (ReviewDecision) -> Void
    @GestureState private var drag: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                AssetImage(item: item, large: true)
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom).allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 6) {
                    if item.favorite { Label("Favorite · confirmation required", systemImage: "heart.fill").font(.caption.bold()) }
                    Text(item.date.formatted(date: .abbreviated, time: .omitted)).font(.title3.bold())
                    Text("\(item.sizeLabel)\(item.kind == .video ? " · " + item.durationLabel : "")").font(.caption)
                    Label(item.kind == .video ? "Tap to play" : "Tap for a closer look", systemImage: "arrow.up.left.and.arrow.down.right").font(.caption)
                }.foregroundStyle(.white).padding(20)
                if abs(drag.width) > 40 {
                    Text(drag.width > 0 ? "KEEP" : (item.favorite ? "CONFIRM" : "QUEUE"))
                        .font(.title.bold()).padding(14).background(Color.lightlySurface, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(Color.lightlyInk)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: drag.width > 0 ? .topLeading : .topTrailing).padding(18)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 28))
                .offset(x: drag.width, y: drag.height * 0.16)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag.width / 30)))
                .contentShape(Rectangle()).onTapGesture(perform: open)
                .gesture(DragGesture(minimumDistance: 15)
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        if let choice = SwipeIntent.decision(horizontal: value.translation.width, vertical: value.translation.height,
                                                             predicted: value.predictedEndTranslation.width) { decide(choice) }
                    })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.kind.rawValue), \(item.date.formatted(date: .abbreviated, time: .omitted)), \(item.sizeLabel)\(item.favorite ? ", favorite, confirmation required for deletion" : "")")
                .accessibilityAction(named: "Keep") { decide(.keep) }
                .accessibilityAction(named: "Queue for review") { decide(.trash) }
                .accessibilityAction(named: "Open preview") { open() }
        }
    }
}

struct QueueView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var preview: MediaItem?
    @State private var confirm = false
    @State private var emptyConfirm = false
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("One final look.").font(.system(.largeTitle, design: .serif, weight: .medium))
                Text("Nothing here has been deleted. Tap a checkmark to put an item back.").font(.subheadline).foregroundStyle(.secondary)
                if store.queued.isEmpty {
                    ContentUnavailableView("A clean slate", systemImage: "tray", description: Text("Items you queue while swiping or browsing will appear here."))
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(store.queued.count) items · about \(store.queueEstimate)").font(.headline)
                        Text("Original media size, partly estimated. Actual space recovered can differ, especially with iCloud Photos. Recently Deleted can continue using space.").font(.caption).foregroundStyle(.secondary)
                    }.padding(18).background(Color.lightlySurface, in: RoundedRectangle(cornerRadius: 20))
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(store.queued) { item in MediaTile(item: item) { preview = item } }
                    }
                }
            }.padding(22)
        }.background(Color.lightlyBackground)
            .navigationTitle("Your review").navigationBarTitleDisplayMode(.inline)
            .toolbar { if !store.queued.isEmpty { Button("Restore all") { emptyConfirm = true }.disabled(store.isDeleting) } }
            .safeAreaInset(edge: .bottom) {
                if !store.queued.isEmpty {
                    Button(store.isDeleting ? "Removing…" : "Delete \(store.queued.count) reviewed items", systemImage: "trash") { confirm = true }
                        .buttonStyle(FilledButton()).disabled(store.isDeleting || store.isScanning).padding(20).background(.regularMaterial)
                }
            }
            .confirmationDialog("Delete \(store.queued.count) items from Photos?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Delete from photo library", role: .destructive) { Task { await store.deleteReviewed() } }
                Button("Keep reviewing", role: .cancel) { }
            } message: {
                Text("This changes your real Photos library. With iCloud Photos, deletion syncs to your other devices. Items normally remain recoverable in Recently Deleted for up to 30 days. iOS may ask you to confirm again.")
            }
            .confirmationDialog("Restore every queued item?", isPresented: $emptyConfirm, titleVisibility: .visible) {
                Button("Restore all to review") { store.emptyQueue() }
            } message: { Text("Your photos stay in Photos. This only clears Lightly’s queue.") }
            .sheet(item: $preview) { MediaPreview(item: $0) }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) var dismiss
    @State private var resetConfirm = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Your library") {
                    LabeledContent("Photos access", value: store.authorization == .limited ? "Selected items" : "Full access")
                    Button("Manage Photos permission") { openSettings() }
                    Button("Refresh library") { store.scan(); dismiss() }.disabled(store.isScanning)
                }
                Section {
                    Toggle("Allow Apple iCloud downloads", isOn: $store.allowCloud)
                } header: { Text("Cloud originals") } footer: {
                    Text("Off by default. Turning this on lets Photos download originals from your Apple iCloud account for deep scans and full previews. This may use mobile data, battery, and temporary storage. Lightly never uploads your library to its own server. Quick scans use available local previews.")
                }
                Section {
                    Button("Reset kept decisions") { resetConfirm = true }.disabled(store.isDeleting)
                    Text("Your review queue stays saved. Kept items return to swipe review.").font(.caption).foregroundStyle(.secondary)
                } header: { Text("Start fresh") }
                Section("How Lightly works") {
                    Label("Favorites require confirmation", systemImage: "heart")
                    Label("Decisions are saved on this iPhone", systemImage: "iphone")
                    Label("No login, ads, or subscription", systemImage: "leaf")
                    Text("Exact-copy checks compare original component data. Similar and blurry suggestions use small previews and can be wrong. Sizes are estimates until a deep scan measures available originals. Edits and iCloud optimization can affect appearance and storage.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Personal installation") {
                    Text("With a free Apple Account, the app’s signing expires after 7 days. Connect your iPhone to your Mac and run the same project in Xcode again. Keep the same bundle identifier and install over the existing app to retain decisions. Deleting the app removes its saved decisions.").font(.caption).foregroundStyle(.secondary)
                }
                Section { Text("Lightly 1.2.1 · Made for a lighter camera roll").font(.caption).foregroundStyle(.secondary) }
            }.scrollContentBackground(.hidden).background(Color.lightlyBackground).navigationTitle("Make it yours").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
                .confirmationDialog("Review kept items again?", isPresented: $resetConfirm, titleVisibility: .visible) {
                    Button("Reset kept decisions") { store.resetKept() }
                }
        }
    }
}

private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
}
