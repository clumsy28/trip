import SwiftData
import SwiftUI
import TripCore

enum TripListMode: String, Hashable {
    case trips, wishlist
}

struct TripListScreen: View {
    @Environment(AppState.self) private var app
    @Environment(MapPackStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @Query(sort: \WishlistItem.addedAt, order: .reverse) private var wishes: [WishlistItem]
    @Query private var marks: [VisitedRegion]
    @State private var mode: TripListMode = .trips
    @State private var query = ""
    @State private var showEditor = false
    @State private var showWishPicker = false
    @State private var openWish: RegionRef?
    @State private var path: [Trip] = []

    private var searchKey: String { query.trimmingCharacters(in: .whitespaces).searchKey }

    private var filtered: [Trip] {
        let key = searchKey
        guard !key.isEmpty else { return trips }
        return trips.filter {
            $0.title.searchKey.contains(key) || store.name(of: $0.regionRef).searchKey.contains(key)
                || $0.notes.searchKey.contains(key)
        }
    }

    private var years: [(year: Int, trips: [Trip])] {
        let grouped = Dictionary(grouping: filtered) { Calendar.current.component(.year, from: $0.startDate) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Picker("Görünüm", selection: $mode.animation(Motion.resolve(Motion.standard))) {
                        Text("Gezilerim").tag(TripListMode.trips)
                        Text("Hedeflerim").tag(TripListMode.wishlist)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("trips.mode")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                switch mode {
                case .trips: tripSections
                case .wishlist: wishlistSections
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: mode == .trips ? "Gezi, şehir veya not ara" : "Hedeflerinde ara")
            .navigationTitle("Geziler")
            .navigationDestination(for: Trip.self) { TripDetailScreen(trip: $0) }
            .toolbar {
                if mode == .trips {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            app.isAutoImportPresented = true
                        } label: {
                            Label("Fotoğraflarımdan bul", systemImage: "photo.stack")
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if mode == .trips { showEditor = true } else { showWishPicker = true }
                    } label: {
                        Label(mode == .trips ? "Yeni gezi" : "Hedef ekle", systemImage: "plus")
                    }
                    .accessibilityIdentifier(mode == .trips ? "trips.add" : "wishlist.add")
                }
            }
            .sheet(isPresented: $showEditor) {
                TripEditorView(mode: .create(region: nil))
            }
            .sheet(isPresented: $showWishPicker) {
                RegionPickerView(packIDs: MapPackStore.bundledPackIDs, title: "Nereye gitmek istiyorsun?") { ref in
                    if context.wish(for: ref) == nil {
                        withMotion { context.insert(WishlistItem(ref: ref)) }
                        try? context.save()
                    }
                }
            }
            .sheet(item: $openWish) { ref in
                RegionSheet(ref: ref, onOpenPack: { packID in
                    openWish = nil
                    app.showMap(pack: packID)
                })
                .presentationDetents([.medium, .large])
                // Opaque: at the medium detent the glass let the map and trip cards bleed through the text.
                .presentationBackground(Theme.background)
                .presentationDragIndicator(.visible)
            }
            .task {
                #if DEBUG
                if LaunchOptions.tripsMode == "wishlist" { mode = .wishlist }
                if LaunchOptions.takeOpenTrip(), let trip = trips.first(where: { !$0.notes.isEmpty }) ?? trips.first {
                    path = [trip]
                }
                #endif
            }
        }
    }

    // MARK: Trips

    @ViewBuilder
    private var tripSections: some View {
        if trips.isEmpty {
            ContentUnavailableView {
                Label("Henüz gezi yok", systemImage: "suitcase.rolling")
            } description: {
                Text("Haritada bir yere dokunup gezi ekleyebilir ya da fotoğraflarından gezilerini otomatik bulabilirsin.")
            } actions: {
                Button {
                    app.isAutoImportPresented = true
                } label: {
                    Label("Fotoğraflarımdan bul", systemImage: "photo.stack")
                }
                .buttonStyle(.primaryCompact)
                Button("Elle gezi ekle") { showEditor = true }
                    // Borderless: a default-style button in a List row makes the whole row its tap target, so
                    // tapping the explanation above opened the editor.
                    .buttonStyle(.borderless)
                    .tint(Theme.accentText)
            }
            .listRowBackground(Color.clear)
        } else if filtered.isEmpty {
            ContentUnavailableView.search(text: query)
                .listRowBackground(Color.clear)
        } else {
            ForEach(years, id: \.year) { group in
                Section {
                    ForEach(group.trips) { trip in
                        NavigationLink(value: trip) {
                            TripRow(trip: trip)
                        }
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(String(group.year))
                            .font(.number(.title2))
                            .foregroundStyle(.primary)
                        Text("\(group.trips.count) gezi")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .textCase(nil)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Wishlist

    @ViewBuilder
    private var wishlistSections: some View {
        let visited = effectiveVisited()
        let isFulfilled = { (wish: WishlistItem) in visited[wish.packID]?.contains(wish.regionID) ?? false }
        let key = searchKey
        let shown = wishes.filter { key.isEmpty || store.name(of: $0.ref).searchKey.contains(key) }
        let open = shown.filter { !isFulfilled($0) }
        let done = shown.filter(isFulfilled)

        if wishes.isEmpty {
            ContentUnavailableView {
                Label("Henüz hedefin yok", systemImage: "heart")
            } description: {
                Text("Gitmek istediğin il ve ülkeleri ekle. Haritada çizgili görünürler; gittikçe burada işaretlenir.")
            } actions: {
                Button {
                    showWishPicker = true
                } label: {
                    Label("Yer ekle", systemImage: "plus")
                }
                .buttonStyle(.primaryCompact)
                .accessibilityIdentifier("wishlist.emptyAdd")
            }
            .listRowBackground(Color.clear)
        } else {
            if key.isEmpty {
                // No search here, so `open` is every wish not reached yet.
                Section { wishSummary(total: wishes.count, fulfilled: done.count, oldestOpen: open.min { $0.addedAt < $1.addedAt }) }
            }
            if shown.isEmpty {
                ContentUnavailableView.search(text: query)
                    .listRowBackground(Color.clear)
            }
            if !open.isEmpty {
                // Each section keys its rows separately: "Gittim" removes the row here (neighbours close the gap)
                // and inserts it below, instead of a cross-section move that leaves the swiped cell stale.
                Section("Henüz gitmediklerin (\(open.count))") {
                    ForEach(open, id: \.openRowID) { wish in
                        wishButton(wish, fulfilled: false)
                            .swipeActions(edge: .leading) {
                                Button {
                                    withMotion {
                                        context.markVisited(wish.ref)
                                        try? context.save()
                                    }
                                    app.paint(wish.ref)
                                } label: {
                                    Label("Gittim", systemImage: "checkmark")
                                }
                                .tint(Theme.accent)
                            }
                            .swipeActions(edge: .trailing) { deleteAction(wish) }
                    }
                }
            }
            if !done.isEmpty {
                Section("Gittiklerin (\(done.count))") {
                    ForEach(done, id: \.doneRowID) { wish in
                        wishButton(wish, fulfilled: true)
                            .swipeActions(edge: .trailing) { deleteAction(wish) }
                    }
                }
            }
        }
    }

    private func wishButton(_ wish: WishlistItem, fulfilled: Bool) -> some View {
        Button {
            openWish = wish.ref
        } label: {
            WishRow(wish: wish, fulfilled: fulfilled)
        }
        .tint(.primary)
        .accessibilityIdentifier("wish.\(wish.regionID)")
    }

    private func deleteAction(_ wish: WishlistItem) -> some View {
        Button(role: .destructive) {
            withMotion {
                context.delete(wish)
                try? context.save()
            }
        } label: {
            Label("Sil", systemImage: "trash")
        }
    }

    private func wishSummary(total: Int, fulfilled: Int, oldestOpen: WishlistItem?) -> some View {
        HStack(spacing: 14) {
            ZStack {
                ProgressRing(fraction: total == 0 ? 0 : Double(fulfilled) / Double(total), lineWidth: 6)
                Text("\(fulfilled)/\(total)")
                    .font(.number(.caption, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .padding(6)
                    // The ring has a fixed size; past this the count was cut to "2…" (the summary text beside it
                    // still grows and says the same numbers).
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(fulfilled == 0 ? "\(total) hedef seni bekliyor" : "\(total) hedeften \(fulfilled) tanesine ulaştın")
                    .font(.headline)
                Text(oldestOpen.map { "En çok beklettiğin yer \(store.name(of: $0.ref)). Ne zaman gidiyoruz?" }
                     ?? "Hepsine ulaştın. Yeni hedefler ekle.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    /// Visited region IDs per pack, including parents painted by sub-packs (İstanbul ⇒ Türkiye).
    private func effectiveVisited() -> [String: Set<String>] {
        let refs = marks.map(\.ref)
        var result: [String: Set<String>] = [:]
        for pack in store.packs {
            result[pack.id] = ProgressCalculator.effectiveVisited(in: pack, marks: refs, allPacks: store.packs)
        }
        return result
    }
}

/// A wishlist entry: heart (or check once visited), place, where it is, when it was added.
struct WishRow: View {
    let wish: WishlistItem
    let fulfilled: Bool

    @Environment(MapPackStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(systemImage: fulfilled ? "checkmark" : "heart.fill",
                         tint: fulfilled ? Theme.IconTint.coral : Theme.wishIcon, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(of: wish.ref))
                    .font(.rowTitle)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                // Accessibility sizes: the date goes under the place, so the place name keeps the full width.
                if typeSize.isAccessibilitySize { age }
            }
            if !typeSize.isAccessibilitySize {
                Spacer(minLength: 8)
                age
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var age: some View {
        Text(fulfilled ? "Gittin" : wish.addedAt.formatted(.relative(presentation: .named).locale(Format.locale)))
            .font(.caption.weight(fulfilled ? .semibold : .regular))
            .foregroundStyle(fulfilled ? AnyShapeStyle(Theme.accentText) : AnyShapeStyle(.secondary))
    }

    private var subtitle: String {
        guard let region = store.region(wish.ref) else { return "" }
        let full = store.fullName(of: wish.ref)
        let parent = full.split(separator: ",").dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) }
        return parent.map { "\(region.group) · \($0)" } ?? region.group
    }
}

/// A wishlist row's identity within its section (see `wishlistSections`).
private struct WishRowID: Hashable {
    let fulfilled: Bool
    let item: PersistentIdentifier
}

private extension WishlistItem {
    var openRowID: WishRowID { WishRowID(fulfilled: false, item: persistentModelID) }
    var doneRowID: WishRowID { WishRowID(fulfilled: true, item: persistentModelID) }
}
