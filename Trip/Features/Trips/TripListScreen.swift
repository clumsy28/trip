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
                    Picker("Görünüm", selection: $mode.animation(.snappy)) {
                        Text("Gezilerim").tag(TripListMode.trips)
                        Text("İstek listem").tag(TripListMode.wishlist)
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
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: mode == .trips ? "Gezi, şehir veya not ara" : "İstek listende ara")
            .navigationTitle("Geziler")
            .navigationDestination(for: Trip.self) { TripDetailScreen(trip: $0) }
            .toolbar {
                if mode == .trips {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            app.isAutoImportPresented = true
                        } label: {
                            Label("Fotoğraflarımdan bul", systemImage: "sparkles")
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if mode == .trips { showEditor = true } else { showWishPicker = true }
                    } label: {
                        Label(mode == .trips ? "Yeni gezi" : "İstek listesine ekle", systemImage: "plus")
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
                        context.insert(WishlistItem(ref: ref))
                        try? context.save()
                    }
                }
            }
            .sheet(item: $openWish) { ref in
                RegionSheet(ref: ref, onOpenPack: { packID in
                    openWish = nil
                    app.selectedPackID = packID
                    app.selectedTab = .map
                })
                .presentationDetents([.medium, .large])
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
                    Label("Fotoğraflarımdan bul", systemImage: "sparkles")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.primary)
                .fixedSize()
                Button("Elle gezi ekle") { showEditor = true }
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
                Label("İstek listen boş", systemImage: "heart")
            } description: {
                Text("Gitmek istediğin il ve ülkeleri ekle. Haritada çizgili görünürler; gittikçe burada işaretlenir.")
            } actions: {
                Button {
                    showWishPicker = true
                } label: {
                    Label("Yer ekle", systemImage: "plus")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.primary)
                .fixedSize()
                .accessibilityIdentifier("wishlist.emptyAdd")
            }
            .listRowBackground(Color.clear)
        } else {
            if key.isEmpty {
                Section { wishSummary(total: wishes.count, fulfilled: wishes.filter(isFulfilled).count) }
            }
            if shown.isEmpty {
                ContentUnavailableView.search(text: query)
                    .listRowBackground(Color.clear)
            }
            if !open.isEmpty {
                Section("Gidilecekler (\(open.count))") {
                    ForEach(open) { wish in
                        wishButton(wish, fulfilled: false)
                            .swipeActions(edge: .leading) {
                                Button {
                                    context.markVisited(wish.ref)
                                    try? context.save()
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
                Section("Gerçekleşenler (\(done.count))") {
                    ForEach(done) { wish in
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
            context.delete(wish)
            try? context.save()
        } label: {
            Label("Sil", systemImage: "trash")
        }
    }

    private func wishSummary(total: Int, fulfilled: Int) -> some View {
        let oldestOpen = wishes.filter { w in !(effectiveVisited()[w.packID]?.contains(w.regionID) ?? false) }
            .min { $0.addedAt < $1.addedAt }
        return HStack(spacing: 14) {
            ZStack {
                ProgressRing(fraction: total == 0 ? 0 : Double(fulfilled) / Double(total), lineWidth: 6)
                Text("\(fulfilled)/\(total)")
                    .font(.number(.caption, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .padding(6)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(fulfilled == 0 ? "\(total) hayal seni bekliyor" : "\(total) hayalinden \(fulfilled) tanesi gerçekleşti")
                    .font(.headline)
                Text(oldestOpen.map { "En eski hayalin \(store.name(of: $0.ref)). Ne zaman gidiyoruz?" }
                     ?? "Hepsini gezdin! Yeni hayaller ekle.")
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
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(fulfilled ? "Gittin!" : wish.addedAt.formatted(.relative(presentation: .named).locale(Format.locale)))
                .font(.caption.weight(fulfilled ? .semibold : .regular))
                .foregroundStyle(fulfilled ? AnyShapeStyle(Theme.accentText) : AnyShapeStyle(.secondary))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        guard let region = store.region(wish.ref) else { return "" }
        let full = store.fullName(of: wish.ref)
        let parent = full.split(separator: ",").dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) }
        return parent.map { "\(region.group) · \($0)" } ?? region.group
    }
}
