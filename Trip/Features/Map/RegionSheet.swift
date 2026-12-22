import SwiftData
import SwiftUI
import TripCore

/// Bottom sheet for a tapped region: status, its trips, mark/unmark, new trip.
struct RegionSheet: View {
    let ref: RegionRef
    var onOpenPack: ((String) -> Void)?

    @Environment(MapPackStore.self) private var store
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var matches: [VisitedRegion]
    @Query private var wishMatches: [WishlistItem]
    @Query private var allMarks: [VisitedRegion]
    @State private var showEditor = false
    @State private var confirmUnmark = false
    @State private var wishFeedback: Bool?

    init(ref: RegionRef, onOpenPack: ((String) -> Void)? = nil) {
        self.ref = ref
        self.onOpenPack = onOpenPack
        let key = ref.key
        _matches = Query(filter: #Predicate<VisitedRegion> { $0.regionKey == key })
        _wishMatches = Query(filter: #Predicate<WishlistItem> { $0.regionKey == key })
    }

    @State private var headerHeight: CGFloat = 0

    private var mark: VisitedRegion? { matches.first }
    private var region: MapRegion? { store.region(ref) }
    private var trips: [Trip] { mark?.tripList ?? [] }
    private var isHome: Bool { app.homeRegionKey == ref.key }
    private var isWished: Bool { !wishMatches.isEmpty }
    /// Visited directly or through a more detailed map (a province of Türkiye ⇒ Türkiye).
    private var isVisited: Bool {
        guard let pack = store.pack(ref.packID) else { return mark != nil }
        return ProgressCalculator.effectiveVisited(in: pack, marks: allMarks.map(\.ref), allPacks: store.packs)
            .contains(ref.regionID)
    }

    private enum Status {
        case home, reachedWish, visited, wished, notVisited

        var chip: (text: String, symbol: String, style: Chip.Style) {
            switch self {
            case .home: ("Memleketin", "house.fill", .home)
            case .reachedWish: ("Hedefine ulaştın", "sparkles", .accent)
            case .visited: ("Gidildi", "checkmark.seal.fill", .accent)
            case .wished: ("Hedeflerinde", "heart.fill", .wish)
            case .notVisited: ("Henüz gidilmedi", "circle.dashed", .neutral)
            }
        }
    }
    private var status: Status {
        if isHome { return .home }
        if isVisited { return isWished ? .reachedWish : .visited }
        return isWished ? .wished : .notVisited
    }
    @State private var shownStatus: Status?

    var body: some View {
        NavigationStack {
            List {
                // Default row insets: the title and chips line up with the section headers and row text below.
                Section { header }
                    .listRowBackground(Color.clear)

                if let sub = store.subpack(for: ref) {
                    subpackSection(sub)
                }

                Section {
                    ForEach(trips) { trip in
                        NavigationLink(value: trip) {
                            TripRow(trip: trip, showPlace: false)
                        }
                    }
                    Button {
                        showEditor = true
                    } label: {
                        Label("Yeni gezi ekle", systemImage: "plus.circle.fill")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityIdentifier("region.newTrip")
                } header: {
                    Text(trips.isEmpty ? "Geziler" : "Geziler (\(trips.count))")
                } footer: {
                    if trips.isEmpty {
                        Text("Aynı yere farklı tarihlerde birden fazla gezi ekleyebilirsin.")
                    }
                }

                Section {
                    Button {
                        let wished = withMotion {
                            let wished = context.toggleWish(ref)
                            try? context.save()
                            return wished
                        }
                        wishFeedback = wished
                    } label: {
                        Label {
                            Text(isWished ? "Hedeflerimden çıkar" : "Hedeflerime ekle")
                        } icon: {
                            Image(systemName: isWished ? "heart.slash" : "heart")
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .accessibilityIdentifier("region.wish")
                    if mark == nil {
                        Button {
                            withMotion {
                                context.markVisited(ref)
                                try? context.save()
                            }
                            app.paint(ref)
                        } label: {
                            Label("Gittim olarak işaretle", systemImage: "checkmark.circle")
                        }
                        .accessibilityIdentifier("region.mark")
                    } else {
                        Button(role: .destructive) {
                            if trips.isEmpty { unmark() } else { confirmUnmark = true }
                        } label: {
                            Label("İşareti kaldır", systemImage: "xmark.circle")
                        }
                    }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            // SwiftData can deliver a delete in a later update than the tap's transaction, which made un-marking
            // snap while marking faded. The chip follows its own copy of the status, always changed with motion.
            // Observed here, not on the header row, so it also updates while that row is scrolled away.
            .onChange(of: status) { _, new in withMotion { shownStatus = new } }
            .sensoryFeedback(.success, trigger: wishFeedback) { _, new in new == true }
            .navigationDestination(for: Trip.self) { TripDetailScreen(trip: $0) }
            .sheet(isPresented: $showEditor) {
                TripEditorView(mode: .create(region: ref))
            }
            .confirmationDialog("İşaret kaldırılsın mı?", isPresented: $confirmUnmark, titleVisibility: .visible) {
                Button("\(trips.count) geziyle birlikte sil", role: .destructive) { unmark() }
            } message: {
                Text("Bu yere ait geziler, notlar ve eklenen medya kayıtları silinecek. Galerindeki fotoğraflar silinmez.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(region?.name ?? ref.regionID)
                .heroTitleStyle()
                .accessibilityAddTraits(.isHeader)
            ChipRow {
                if let region { Chip(text: region.group, systemImage: "mappin.and.ellipse", style: .neutral) }
                // One chip that changes its text, symbol and color in place: swapping two chips put both in the
                // row for a moment, which cut the cross-fade short.
                let chip = (shownStatus ?? status).chip
                Chip(text: chip.text, systemImage: chip.symbol, style: chip.style)
            }
        }

        .frame(maxWidth: .infinity, alignment: .leading)
        // Whole-point height: with a fractional title height the rows below land between pixels and a 1 px
        // seam of the sheet background shows between two trip rows. The natural height is measured before the
        // frame, so the header can also shrink again (measured after it, a tall moment during the sheet's
        // resize stuck as a big gap above "Geziler").
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            let rounded = height.rounded(.up)
            if rounded != headerHeight { headerHeight = rounded }
        }
        .frame(minHeight: headerHeight, alignment: .top)
    }

    private func subpackSection(_ sub: MapPack) -> some View {
        let visited = ProgressCalculator.effectiveVisited(in: sub, marks: allMarks.map(\.ref), allPacks: store.packs)
        let progress = ProgressCalculator.progress(of: sub, visited: visited)
        return Section {
            Button {
                onOpenPack?(sub.id)
            } label: {
                HStack(spacing: 12) {
                    ProgressRing(fraction: progress.fraction, lineWidth: 5)
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading) {
                        Text("\(sub.name) haritasında aç")
                            .font(.body.weight(.semibold))
                        Text("\(progress.total) \(sub.unitName)den \(progress.visited) \(sub.unitName) gezildi")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .tint(.primary)
        }
    }

    private func unmark() {
        withMotion {
            context.unmark(ref)
            try? context.save()
        }
    }
}

/// Compact trip row with cover, title, place and dates.
struct TripRow: View {
    let trip: Trip
    var showPlace = true

    @Environment(MapPackStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// "Muğla · 20–23 Haz 2025 · 12 fotoğraf" – place only when the title doesn't already say it.
    private func subtitle(place: String) -> String {
        var parts: [String] = []
        let shownTitle = trip.title.isEmpty ? Format.autoTitle(place: place, start: trip.startDate) : trip.title
        if showPlace && !shownTitle.localizedCaseInsensitiveContains(place) { parts.append(place) }
        parts.append(Format.dateRange(trip.startDate, trip.endDate, short: true))
        let count = trip.media?.count ?? 0
        if count > 0 { parts.append("\(count) medya") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let place = store.name(of: trip.regionRef)
        // At accessibility text sizes the cover goes above the text, which then gets the full row width
        // (beside it, names broke mid-word: "Gaziant / ep").
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            TripCoverView(trip: trip, placeName: place, size: 72)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(trip.title.isEmpty ? Format.autoTitle(place: place, start: trip.startDate) : trip.title)
                    .font(.rowTitle)
                    .lineLimit(2)
                Text(subtitle(place: place))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
