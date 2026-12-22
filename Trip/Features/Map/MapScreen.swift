import SwiftData
import SwiftUI
import TripCore

struct MapScreen: View {
    @Environment(AppState.self) private var app
    @Environment(MapPackStore.self) private var store
    @Query private var marks: [VisitedRegion]
    @Query private var wishes: [WishlistItem]
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]

    @State private var selection: RegionRef?
    @State private var pendingSelection: RegionRef?
    @State private var showSearch = false
    /// Trip pages opened from the recent-trip cards.
    @State private var path: [Trip] = []

    var body: some View {
        let renderable = store.renderable(app.selectedPackID)
        let pack = renderable.pack
        let visual = MapVisualState(pack: pack, marks: marks, wishes: wishes, store: store, home: app.homeRegion)

        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header(pack: pack, progress: visual.progress)
                MapCanvasView(
                    map: renderable,
                    fills: visual.fills,
                    hatched: visual.hatched,
                    selectedID: selection?.packID == pack.id ? selection?.regionID : nil,
                    // Held while a sheet covers the map (the scan included), so the painting plays where it's seen.
                    paintEvent: selection == nil && !showSearch && !app.isAutoImportPresented ? app.paintEvent : nil,
                    onPaintConsumed: { app.paintEvent = nil },
                    onTap: { id in selection = RegionRef(packID: pack.id, regionID: id) })
                    .id(pack.id)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                GroupStrip(groups: visual.progress.groups)
                RecentTripsStrip(trips: recentTrips(in: pack))
                MapLegend(showHome: visual.hasHome, showWish: !visual.hatched.isEmpty)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
            }
            .background(Theme.ocean.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Trip.self) { TripDetailScreen(trip: $0) }
            .onChange(of: app.showMapRequest) {
                // Arriving from another tab: show the map itself, without a pop animation on the way in.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { path.removeAll() }
            }
            .task {
                #if DEBUG
                if let ref = LaunchOptions.takeOpenRegion() { selection = ref }
                #endif
            }
            .sheet(item: $selection) { ref in
                RegionSheet(ref: ref, onOpenPack: { packID in
                    selection = nil
                    withMotion(Motion.gentle) { app.selectedPackID = packID }
                })
                .presentationDetents([.medium, .large])
                // Opaque: at the medium detent the glass let the map and trip cards bleed through the text.
                .presentationBackground(Theme.background)
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showSearch, onDismiss: {
                selection = pendingSelection
                pendingSelection = nil
            }) {
                RegionPickerView(packIDs: [pack.id], title: "\(pack.name) içinde ara") { ref in
                    pendingSelection = ref
                }
            }
        }
    }

    /// Latest trips shown under the map: this pack's places (and, on the world map, everything).
    private func recentTrips(in pack: MapPack) -> [Trip] {
        let isWorld = pack.parentRegionID == nil
        return Array(trips.lazy.filter { isWorld || $0.regionRef?.packID == pack.id }.prefix(8))
    }

    private func header(pack: MapPack, progress: PackProgress) -> some View {
        @Bindable var app = app
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                FloatingButton(systemImage: "magnifyingglass", label: "Ara", identifier: "map.search") {
                    showSearch = true
                }
                Picker("Harita", selection: $app.selectedPackID.animation(Motion.resolve(Motion.gentle))) {
                    ForEach(store.packs) { pack in
                        Text(pack.name).tag(pack.id)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("map.packPicker")
                FloatingButton(systemImage: "photo.stack", label: "Fotoğraflarımdan bul", identifier: "map.autoImport") {
                    app.isAutoImportPresented = true
                }
            }
            ProgressPill(progress: progress, unitName: pack.unitName)
        }
        .padding(.top, 8)
        .padding(.bottom, 8) // breathing room between the pill and the (possibly zoomed) map
        .padding(.horizontal)
    }
}

/// Horizontal strip of the latest trips with their covers.
struct RecentTripsStrip: View {
    let trips: [Trip]
    @Environment(MapPackStore.self) private var store

    var body: some View {
        if !trips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(trips) { trip in
                        let place = store.name(of: trip.regionRef)
                        NavigationLink(value: trip) {
                            TripCoverView(trip: trip, placeName: place, size: 160)
                                .frame(width: 128, height: 86)
                                .overlay(alignment: .bottomLeading) {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(place)
                                            .font(.system(.subheadline, weight: .semibold))
                                            .lineLimit(1)
                                        Text(Format.monthYear(trip.startDate))
                                            .font(.caption2.weight(.medium))
                                            .opacity(0.9)
                                    }
                                    .foregroundStyle(.white)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)],
                                                               startPoint: .top, endPoint: .bottom))
                                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }
        }
    }
}

/// Horizontal strip of per-region/continent mini progress rings.
struct GroupStrip: View {
    let groups: [GroupProgress]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(groups) { group in
                    HStack(spacing: 10) {
                        ProgressRing(fraction: group.fraction, lineWidth: 4)
                            .frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(group.name)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text("\(group.visited)/\(group.total)")
                                .font(.number(.caption, weight: .medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
    }
}

/// Everything the map needs to draw one pack, derived from the user's marks.
struct MapVisualState {
    let fills: [String: Color]
    /// Wishlist places that aren't visited yet (drawn striped).
    let hatched: Set<String>
    let progress: PackProgress
    let hasHome: Bool

    init(pack: MapPack, marks: [VisitedRegion], wishes: [WishlistItem], store: MapPackStore, home: RegionRef?) {
        var tripCounts: [String: Int] = [:]
        for mark in marks where mark.packID == pack.id {
            tripCounts[mark.regionID, default: 0] += mark.trips?.count ?? 0
        }
        // Marks in a more detailed pack paint their parent here (İstanbul ⇒ Türkiye on the world map).
        for sub in store.packs where sub.id != pack.id {
            guard let parent = sub.parentRegionID, pack.region(parent) != nil else { continue }
            let subMarks = marks.filter { $0.packID == sub.id }
            if !subMarks.isEmpty {
                tripCounts[parent, default: 0] += subMarks.reduce(0) { $0 + ($1.trips?.count ?? 0) }
            }
        }
        var fills: [String: Color] = [:]
        for (id, count) in tripCounts { fills[id] = Theme.fill(tripCount: count) }
        var hasHome = false
        if let home, home.packID == pack.id {
            fills[home.regionID] = Theme.home
            hasHome = true
        }
        // A wished province also marks its country on the world map, unless that country is painted.
        var hatched = Set<String>()
        for wish in wishes {
            if wish.packID == pack.id {
                hatched.insert(wish.regionID)
            } else if let sub = store.pack(wish.packID), let parent = sub.parentRegionID, pack.region(parent) != nil {
                hatched.insert(parent)
            }
        }
        hatched.subtract(fills.keys)
        self.fills = fills
        self.hatched = hatched
        self.hasHome = hasHome
        let visited = ProgressCalculator.effectiveVisited(in: pack, marks: marks.map(\.ref), allPacks: store.packs)
        progress = ProgressCalculator.progress(of: pack, visited: visited)
    }
}

struct ProgressPill: View {
    let progress: PackProgress
    let unitName: String

    var body: some View {
        HStack(spacing: 12) {
            ProgressRing(fraction: progress.fraction, lineWidth: 5)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.percent(progress.fraction))
                    .font(.number(.title3))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: progress.fraction))
                Text("\(progress.visited)/\(progress.total) \(unitName)")
                    .font(.number(.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(progress.visited)))
            }
        }
        .padding(.vertical, 8)
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .background(Theme.card, in: Capsule())
        .motionAnimation(Motion.standard, value: progress.visited)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(progress.visited)/\(progress.total) \(unitName) gezildi")
        .accessibilityIdentifier("map.progress")
    }
}

struct MapLegend: View {
    var showHome: Bool
    var showWish = false

    var body: some View {
        // One row when it fits; otherwise two rows rather than breaking "Memleket" mid-word.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                counts
                extras
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) { counts }
                HStack(spacing: 10) { extras }
            }
        }
        .lineLimit(1)
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Map chrome: it keeps growing up to xxLarge, beyond that it would cover the map.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Renkler gezi sayısını gösterir")
    }

    @ViewBuilder private var counts: some View {
        item(Theme.visitRamp[0], "1")
        item(Theme.visitRamp[1], "2")
        item(Theme.visitRamp[2], "3+")
    }

    @ViewBuilder private var extras: some View {
        if showHome { item(Theme.home, "Memleket") }
        if showWish {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .imageScale(.small)
                    .foregroundStyle(Theme.wish)
                Text("Hedef")
            }
        }
    }

    private func item(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text)
        }
    }
}

struct FloatingButton: View {
    let systemImage: String
    let label: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(Theme.card, in: Circle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
