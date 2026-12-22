import PhotosUI
import SwiftData
import SwiftUI

struct TripDetailScreen: View {
    @Bindable var trip: Trip

    @Environment(MapPackStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var showEditor = false
    @State private var confirmDelete = false
    @State private var viewerStart: TripMedia?
    /// The photo the viewer shows now, so closing it zooms back into that thumbnail.
    @State private var viewerCurrent: UUID?
    @Namespace private var mediaZoom
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var isImporting = false
    /// The hero title has scrolled under the navigation bar: show the title there instead.
    @State private var heroCollapsed = false
    @State private var heroTextHeight: CGFloat = 100
    private static let heroHeight: CGFloat = 340

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    var body: some View {
        let place = store.name(of: trip.regionRef)
        let media = trip.mediaList
        let coverID = media.count > 1 ? trip.cover?.id : nil
        let title = trip.title.isEmpty ? Format.autoTitle(place: place, start: trip.startDate) : trip.title
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero(place: place, title: title)

                notesCard
                    .padding(.horizontal)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Fotoğraflar ve videolar").font(.headline)
                        if !media.isEmpty {
                            Text(Format.number(media.count))
                                .font(.number(.subheadline, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task { await openPicker() }
                        } label: {
                            Label("Ekle", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Theme.accentText)
                    }
                    .padding(.horizontal)

                    if isImporting { ProgressView().frame(maxWidth: .infinity) }

                    if media.isEmpty {
                        Text("Bu geziye henüz fotoğraf eklenmedi.")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    } else {
                        LazyVGrid(columns: columns, spacing: 3) {
                            ForEach(media) { item in
                                MediaThumbnail(media: item, size: 140)
                                    .aspectRatio(1, contentMode: .fit)
                                    .accessibilityElement()
                                    .accessibilityLabel(mediaLabel(item))
                                    .accessibilityAddTraits(.isButton)
                                    .overlay(alignment: .topTrailing) {
                                        if item.id == coverID {
                                            Image(systemName: "star.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.white)
                                                .padding(5)
                                                .shadow(radius: 2)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .matchedTransitionSource(id: item.id, in: mediaZoom)
                                    .onTapGesture {
                                        viewerCurrent = item.id
                                        viewerStart = item
                                    }
                                    .contextMenu {
                                        Button {
                                            withMotion { trip.coverMediaID = item.id }
                                        } label: {
                                            Label("Kapak fotoğrafı yap", systemImage: "star")
                                        }
                                        Button(role: .destructive) {
                                            remove(item)
                                        } label: {
                                            Label("Geziden kaldır", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 32)
        }
        .onScrollGeometryChange(for: Bool.self) { geo in
            // Collapse just before the top of the hero text reaches the navigation bar (~120 pt from the top).
            geo.contentOffset.y + geo.contentInsets.top > Self.heroHeight - 20 - heroTextHeight - 130
        } action: { _, collapsed in
            withAnimation(.easeOut(duration: 0.2)) { heroCollapsed = collapsed }
        }
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .navigationTitle(heroCollapsed ? title : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { showEditor = true } label: { Label("Düzenle", systemImage: "pencil") }
                    Button { Task { await openPicker() } } label: { Label("Fotoğraf ekle", systemImage: "photo.badge.plus") }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Geziyi sil", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEditor) { TripEditorView(mode: .edit(trip)) }
        .fullScreenCover(item: $viewerStart) { start in
            // Opens out of the tapped thumbnail and closes into the one being shown (Photos-style); with Reduce
            // Motion it fades in place instead of zooming or sliding up.
            MediaViewer(items: media, startID: start.id, current: $viewerCurrent)
                .mediaViewerTransition(sourceID: viewerCurrent ?? start.id, in: mediaZoom)
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItems,
                      matching: .any(of: [.images, .videos]), photoLibrary: .shared())
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await addPicked(items) }
        }
        .confirmationDialog("Gezi silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Geziyi sil", role: .destructive) {
                context.delete(trip)
                try? context.save()
                dismiss()
            }
        } message: {
            Text("Notların ve medya bağlantıları silinir. Galerindeki fotoğraflar silinmez. Yer haritada işaretli kalır.")
        }
    }

    private func hero(place: String, title: String) -> some View {
        TripCoverView(trip: trip, placeName: place, size: 800)
            .frame(height: Self.heroHeight)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay {
                // Scrim, not text shadow: keeps white text readable on any photo.
                LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.6), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.fullName(of: trip.regionRef).trUppercased)
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.85))
                    Text(title)
                        .heroTitleStyle()
                        .lineLimit(3)
                    Text(heroMeta)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .foregroundStyle(.white)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heroTextHeight = $0 }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(heroCollapsed ? 0 : 1)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            .overlay(alignment: .topTrailing) {
                if trip.source == .autoImport {
                    Label("Otomatik bulundu", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.35), in: Capsule())
                        .padding(.top, 110)
                        .padding(.trailing, 16)
                }
            }
    }

    /// "12–14 Ağustos 2025 · 3 gün · 8 fotoğraf"
    private var heroMeta: String {
        var parts = [Format.dateRange(trip.startDate, trip.endDate), "\(trip.dayCount) gün"]
        let count = trip.media?.count ?? 0
        if count > 0 { parts.append("\(count) medya") }
        return parts.joined(separator: " · ")
    }

    private func mediaLabel(_ item: TripMedia) -> String {
        let kind = item.kind == .video ? "Video" : "Fotoğraf"
        let date = item.captureDate.map { Format.day($0) }
        return [kind, date].compactMap { $0 }.joined(separator: ", ")
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Notlar", systemImage: "note.text")
                .font(.headline)
            if trip.notes.isEmpty {
                Button("Bu geziyi bir cümleyle anlat…") { showEditor = true }
                    .foregroundStyle(.secondary)
            } else {
                Text(trip.notes)
                    .font(.system(.body))
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        }
        .card()
    }

    private func openPicker() async {
        if PhotoLibrary.status == .notDetermined { _ = await PhotoLibrary.requestAccess() }
        showPicker = true
    }

    private func addPicked(_ items: [PhotosPickerItem]) async {
        isImporting = true
        defer { isImporting = false; pickerItems = [] }
        let imported = await MediaImporter.importItems(items)
        let added = withMotion {
            let added = MediaImporter.attach(imported, to: trip)
            try? context.save()
            return added
        }
        await MediaImporter.backfillThumbnails(added)
        try? context.save()
    }

    private func remove(_ item: TripMedia) {
        // Neighbours slide into the gap.
        withMotion {
            if trip.coverMediaID == item.id { trip.coverMediaID = nil }
            context.delete(item)
            try? context.save()
        }
    }
}

private extension View {
    @ViewBuilder
    func mediaViewerTransition(sourceID: UUID, in namespace: Namespace.ID) -> some View {
        if !Motion.isReduced {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else if #available(iOS 27.0, *) {
            navigationTransition(.crossFade)
        } else {
            self
        }
    }
}
