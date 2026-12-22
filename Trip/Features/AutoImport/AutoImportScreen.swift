import Photos
import SwiftData
import SwiftUI
import TripCore

/// Scans the photo library (on device, offline) and suggests trips from photo locations and dates.
@Observable
final class AutoImportModel {
    enum Phase: Equatable {
        case intro
        case denied
        case scanning(done: Int, total: Int)
        case results
        case finished(trips: Int, photos: Int, newPlaces: Int)
    }

    var phase: Phase = .intro

    /// The phase without its progress numbers: screens animate when this changes, not on every scan tick.
    var stage: Int {
        switch phase {
        case .intro: 0
        case .denied: 1
        case .scanning: 2
        case .results: 3
        case .finished: 4
        }
    }
    var suggestions: [TripSuggestion] = []
    var selected: Set<String> = []
    var likelyHome: [RegionRef] = []
    var scannedCount = 0
    var locatedCount = 0
    @ObservationIgnored private var samplesByID: [String: PhotoSample] = [:]

    func start(store: MapPackStore, app: AppState, context: ModelContext) async {
        var status = PhotoLibrary.status
        if status == .notDetermined { status = await PhotoLibrary.requestAccess() }
        guard status == .authorized || status == .limited else {
            phase = .denied
            return
        }
        phase = .scanning(done: 0, total: 0)

        let existing = ((try? context.fetch(FetchDescriptor<Trip>())) ?? []).compactMap { trip -> ExistingTrip? in
            guard let ref = trip.regionRef else { return nil }
            return ExistingTrip(id: trip.id, region: ref, start: trip.startDate, end: trip.endDate,
                                assetIDs: Set((trip.media ?? []).compactMap(\.assetIdentifier)))
        }
        var options = ClusterOptions()
        if let home = app.homeRegion, !app.includeHomeInAutoImport { options.excludedRegions = [home] }

        let scan = await Self.scan(packs: store.packs, existing: existing, options: options) { done, total in
            Task { @MainActor in
                if case .scanning = self.phase { self.phase = .scanning(done: done, total: total) }
            }
        }
        guard !Task.isCancelled else { return } // the sheet was closed mid-scan
        samplesByID = scan.samplesByID
        scannedCount = scan.scanned
        locatedCount = scan.samplesByID.count
        suggestions = scan.result.suggestions
        likelyHome = scan.result.likelyHomeRegions.filter { $0 != app.homeRegion }
        selected = Set(suggestions.map(\.id))
        phase = .results
    }

    struct ScanOutput: Sendable {
        let result: TripClusterResult
        let samplesByID: [String: PhotoSample]
        let scanned: Int
    }

    @concurrent
    nonisolated static func scan(packs: [MapPack], existing: [ExistingTrip], options: ClusterOptions,
                                 progress: @escaping @Sendable (Int, Int) -> Void) async -> ScanOutput {
        let library = await PhotoLibrary.locatedLibrarySamples(progress: progress)
        let resolver = RegionResolver(packs: packs)
        let result = TripClusterer.suggest(samples: library.samples, existing: existing, options: options,
                                           resolve: resolver.resolve)
        var byID: [String: PhotoSample] = [:]
        for s in library.samples { byID[s.id] = s }
        return ScanOutput(result: result, samplesByID: byID, scanned: library.scanned)
    }

    func setHome(_ ref: RegionRef, app: AppState, context: ModelContext) {
        app.homeRegionKey = ref.key
        context.markVisited(ref)
        try? context.save()
        withMotion { likelyHome.removeAll { $0 == ref } }
        if !app.includeHomeInAutoImport {
            withMotion { suggestions.removeAll { $0.region == ref } }
            selected = selected.intersection(suggestions.map(\.id))
        }
    }

    func apply(store: MapPackStore, app: AppState, context: ModelContext) {
        var tripCount = 0, photoCount = 0
        var newPlaces: [RegionRef] = []
        var added: [TripMedia] = []
        for suggestion in suggestions where selected.contains(suggestion.id) {
            let media = MediaImporter.media(from: suggestion.sampleIDs.compactMap { samplesByID[$0] })
            switch suggestion.kind {
            case .newTrip:
                if context.visitedRegion(for: suggestion.region) == nil { newPlaces.append(suggestion.region) }
                let region = context.markVisited(suggestion.region, at: suggestion.start)
                let trip = Trip(title: "", startDate: suggestion.start, endDate: suggestion.end, source: .autoImport)
                context.insert(trip)
                trip.region = region
                added += MediaImporter.attach(media, to: trip)
                tripCount += 1
            case .addToExisting(let tripID):
                guard let trip = context.trip(id: tripID) else { continue }
                trip.startDate = min(trip.startDate, suggestion.start)
                trip.endDate = max(trip.endDate, suggestion.end)
                added += MediaImporter.attach(media, to: trip)
            }
            photoCount += media.count
        }
        try? context.save()
        if let first = newPlaces.first { app.paint(first) }
        phase = .finished(trips: tripCount, photos: photoCount, newPlaces: newPlaces.count)
        Task {
            await MediaImporter.backfillThumbnails(added)
            try? context.save()
        }
    }
}

struct AutoImportScreen: View {
    @Environment(MapPackStore.self) private var store
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model = AutoImportModel()
    /// The scan, cancelled when the sheet goes away.
    @State private var scanTask: Task<Void, Never>?
    @State private var confirmClose = false

    /// Reviewed suggestions that haven't been added yet.
    private var hasUnsavedSelection: Bool { model.stage == 3 && !model.selected.isEmpty }

    var body: some View {
        NavigationStack {
            // A real container (not Group) so the stage animation sees the old screen leave and the new one arrive.
            ZStack {
                switch model.phase {
                case .intro: intro.transition(.opacity)
                case .denied: denied.transition(.opacity)
                case .scanning(let done, let total): scanning(done: done, total: total).transition(.opacity)
                case .results: results.transition(.opacity)
                case .finished(let trips, let photos, let places):
                    finished(trips: trips, photos: photos, places: places).transition(.opacity)
                }
            }
            .motionAnimation(Motion.gentle, value: model.stage)
            .navigationTitle("Gezilerini bul")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                #if DEBUG
                if LaunchOptions.takeAutoImportStart() {
                    await model.start(store: store, app: app, context: context)
                }
                #endif
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        if hasUnsavedSelection { confirmClose = true } else { dismiss() }
                    }
                    .confirmationDialog("Seçtiğin geziler eklenmedi", isPresented: $confirmClose, titleVisibility: .visible) {
                        Button("Eklemeden kapat", role: .destructive) { dismiss() }
                        Button("Seçime dön", role: .cancel) {}
                    }
                }
            }
        }
        // A swipe down must not throw away a scan in progress or the suggestions being reviewed.
        .interactiveDismissDisabled(model.stage == 2 || hasUnsavedSelection)
        .onDisappear { scanTask?.cancel() }
    }

    // MARK: Phases

    /// One screen of content, centred when it fits and scrolling when it doesn't (at large text sizes the intro
    /// was cut to "Fotoğrafları…"), with its button pinned at the bottom.
    private func centeredPage<Content: View, Action: View>(
        spacing: CGFloat, @ViewBuilder content: () -> Content, @ViewBuilder action: () -> Action
    ) -> some View {
        let content = VStack(spacing: spacing) { content() }
        return ViewThatFits(in: .vertical) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView {
                content
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 24)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            action()
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 24)
                // Scrolled text passes under the button, not around it (resolves to the sheet's own colour).
                .background(Color(uiColor: .systemBackground))
        }
    }

    private var intro: some View {
        centeredPage(spacing: 24) {
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, options: .nonRepeating)
                .symbolEffectsRemoved(Motion.isReduced)
            VStack(spacing: 10) {
                Text("Fotoğraflarından gezilerini bulalım")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    // Like the other big titles: past this, "Fotoğraflarından" broke mid-word.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                Text("Fotoğraf ve videolarının konum ve tarih bilgisine bakıp hangi şehirde ne zaman bulunduğunu çıkarıyoruz. Tarama tamamen telefonunda yapılır, hiçbir şey internete gönderilmez.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 12) {
                bullet("calendar", "Aynı şehirde 48 saatten kısa aralıklarla çekilen fotoğraflar tek gezi sayılır.")
                bullet("car.fill", "Yoldan geçerken çekilen 1–2 fotoğraf gezi sayılmaz.")
                bullet("house.fill", app.homeRegion == nil
                       ? "Haftalarca aynı yerde çekilen fotoğraflardan memleketini tahmin ederiz."
                       : "Memleketin (\(store.name(of: app.homeRegion))) gezi olarak önerilmez.")
            }
            .padding()
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } action: {
            Button {
                scanTask = Task { await model.start(store: store, app: app, context: context) }
            } label: {
                Text("Galerimi tara")
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("autoImport.start")
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 22)
            Text(text).font(.subheadline)
        }
    }

    private var denied: some View {
        ContentUnavailableView {
            Label("Galeri erişimi gerekiyor", systemImage: "lock.fill")
        } description: {
            Text("Gezilerini bulabilmemiz için Ayarlar > Trip > Fotoğraflar bölümünden erişim izni vermelisin.")
        } actions: {
            Button("Ayarları aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.primaryCompact)
        }
    }

    private func scanning(done: Int, total: Int) -> some View {
        VStack(spacing: 16) {
            ProgressView(value: total > 0 ? Double(done) / Double(total) : nil)
                .frame(maxWidth: 240)
            Text(total > 0 ? "\(Format.number(done)) / \(Format.number(total)) fotoğraf inceleniyor…" : "Galeri hazırlanıyor…")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var results: some View {
        List {
            Section {
                Text("\(Format.number(model.scannedCount)) medyanın \(Format.number(model.locatedCount)) tanesinde konum bulundu.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(model.likelyHome) { ref in
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("\(store.name(of: ref)) senin memleketin mi?", systemImage: "house.fill")
                            .font(.headline)
                            .foregroundStyle(Theme.home)
                        Text("Burada haftalarca kesintisiz fotoğraf çekmişsin. Memleketin olarak ayarlarsan buradaki fotoğraflar gezi olarak önerilmez.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Memleketim olarak ayarla") { model.setHome(ref, app: app, context: context) }
                            .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 4)
                }
            }
            if model.suggestions.isEmpty {
                ContentUnavailableView("Yeni gezi bulunamadı", systemImage: "binoculars",
                                       description: Text("Konum bilgisi olan yeni fotoğraf bulunamadı ya da hepsi zaten gezilerinde."))
            } else {
                Section("\(model.suggestions.count) öneri") {
                    ForEach(model.suggestions) { suggestion in
                        SuggestionRow(suggestion: suggestion, isSelected: model.selected.contains(suggestion.id)) {
                            withMotion(Motion.quick) {
                                if model.selected.contains(suggestion.id) {
                                    model.selected.remove(suggestion.id)
                                } else {
                                    model.selected.insert(suggestion.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !model.suggestions.isEmpty {
                Button {
                    model.apply(store: store, app: app, context: context)
                } label: {
                    Text("Seçilenleri ekle (\(model.selected.count))")
                }
                .buttonStyle(.primary)
                .disabled(model.selected.isEmpty)
                .padding()
                .background(.bar)
                .accessibilityIdentifier("autoImport.apply")
            }
        }
    }

    private func finished(trips: Int, photos: Int, places: Int) -> some View {
        centeredPage(spacing: 20) {
            Image(systemName: "party.popper.fill")
                .font(.system(size: 60))
                .foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, options: .nonRepeating)
                .symbolEffectsRemoved(Motion.isReduced)
            Text(trips > 0 ? "Gezilerin eklendi" : "Fotoğrafların eklendi")
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            Text("\(trips) gezi oluşturuldu, \(photos) fotoğraf/video eklendi" + (places > 0 ? ", \(places) yeni yer boyandı." : "."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        } action: {
            Button {
                app.showMap()
                dismiss()
            } label: {
                Text("Haritada gör")
            }
            .buttonStyle(.primary)
        }
    }
}

private struct SuggestionRow: View {
    let suggestion: TripSuggestion
    let isSelected: Bool
    let toggle: () -> Void

    @Environment(MapPackStore.self) private var store

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.fullName(of: suggestion.region))
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(Format.dateRange(suggestion.start, suggestion.end))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .contentTransition(.symbolEffect(.replace))
                        .font(.title2)
                        .foregroundStyle(isSelected ? Theme.accent : Color.secondary)
                }
                HStack(spacing: 4) {
                    ForEach(suggestion.sampleIDs.prefix(5), id: \.self) { id in
                        AssetImageView(assetID: id, targetSize: CGSize(width: 64, height: 64))
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    if suggestion.sampleIDs.count > 5 {
                        Text("+\(suggestion.sampleIDs.count - 5)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44)
                    }
                }
                switch suggestion.kind {
                case .newTrip:
                    Chip(text: "Yeni gezi · \(suggestion.sampleIDs.count) medya", systemImage: "plus", wraps: true)
                case .addToExisting:
                    Chip(text: "Mevcut geziye \(suggestion.sampleIDs.count) medya ekle", systemImage: "arrow.down.circle",
                         style: .home, wraps: true)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
