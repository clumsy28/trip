import SwiftData
import SwiftUI
import TripCore

/// Searchable list of regions from one or more packs (Turkish-aware matching: "mugla" finds "Muğla").
struct RegionPickerView: View {
    let packIDs: [String]
    var title = "Yer seç"
    let onPick: (RegionRef) -> Void

    @Environment(MapPackStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query private var marks: [VisitedRegion]
    @Query private var wishes: [WishlistItem]
    @State private var query = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let visited = Set(marks.map(\.regionKey))
        let wished = Set(wishes.map(\.regionKey))
        NavigationStack {
            List {
                ForEach(packIDs.compactMap(store.pack)) { pack in
                    let regions = filtered(pack)
                    if !regions.isEmpty {
                        Section(packIDs.count > 1 ? pack.name : "") {
                            ForEach(regions) { region in
                                let ref = RegionRef(packID: pack.id, regionID: region.id)
                                Button {
                                    onPick(ref)
                                    dismiss()
                                } label: {
                                    HStack {
                                        // At accessibility sizes the group goes under the name, so the name keeps
                                        // the full width ("Afyonkara / hisar" otherwise).
                                        if dynamicTypeSize.isAccessibilitySize {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(region.name)
                                                Text(region.group)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer(minLength: 0)
                                        } else {
                                            Text(region.name)
                                            Spacer()
                                            Text(region.group)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if visited.contains(ref.key) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Theme.accent)
                                        } else if wished.contains(ref.key) {
                                            Image(systemName: "heart.fill")
                                                .foregroundStyle(Theme.wish)
                                        }
                                    }
                                }
                                // A List button paints its label in the tint (coral, failing contrast): names are text.
                                .tint(.primary)
                                .accessibilityIdentifier("region.\(region.id)")
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "İl veya ülke ara")
            .scrollDismissesKeyboard(.immediately)
            .swipeDownDismissesKeyboard()
            // While a search is typed, a swipe closes the keyboard instead of the whole picker.
            .interactiveDismissDisabled(!query.isEmpty)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
            }
        }
    }

    private func filtered(_ pack: MapPack) -> [MapRegion] {
        let key = query.trimmingCharacters(in: .whitespaces).searchKey
        return pack.regions
            .filter { key.isEmpty || $0.name.searchKey.contains(key) }
            .sorted { $0.name.turkishCompare($1.name) == .orderedAscending }
    }
}
