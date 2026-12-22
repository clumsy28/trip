import Photos
import SwiftData
import SwiftUI
import TripCore

struct SettingsScreen: View {
    @Environment(AppState.self) private var app
    @Environment(MapPackStore.self) private var store
    @Environment(\.modelContext) private var context
    @State private var showHomePicker = false
    @State private var confirmReset = false
    @State private var photoStatus = PhotoLibrary.status
    @Query private var marks: [VisitedRegion]
    @Query private var trips: [Trip]
    private var tripCount: Int { trips.count }

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        ProfileScreen()
                    } label: {
                        HStack(spacing: 14) {
                            AvatarView(profile: app.profile, size: 64)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.profile?.name ?? "Profil")
                                    .font(.system(.title3, design: .serif, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(travelSummary)
                                    .font(.number(.subheadline, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .accessibilityIdentifier("settings.profile")
                }

                Section {
                    Button {
                        showHomePicker = true
                    } label: {
                        HStack {
                            row("Memleketim", "house.fill", Theme.IconTint.sky)
                            Spacer()
                            Text(app.homeRegion.map { store.fullName(of: $0) } ?? "Seçilmedi")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(.primary)
                    if app.homeRegion != nil {
                        Button("Memleketi kaldır", role: .destructive) { app.homeRegionKey = nil }
                    }
                } header: {
                    Text("Yaşadığın yer")
                } footer: {
                    Text("Memleketin haritada mavi görünür ve otomatik gezi önerilerine dahil edilmez.")
                }

                Section("Otomatik gezi bulma") {
                    Toggle(isOn: $app.includeHomeInAutoImport) {
                        row("Memleketimi de dahil et", "house.and.flag.fill", Theme.IconTint.sky)
                    }
                    Button {
                        app.isAutoImportPresented = true
                    } label: {
                        row("Fotoğraflarımdan gezileri bul", "sparkles", Theme.IconTint.coral)
                    }
                    .tint(.primary)
                }

                Section("Galeri erişimi") {
                    HStack {
                        row("Durum", "photo.on.rectangle.angled", Theme.IconTint.sage)
                        Spacer()
                        Text(statusText).foregroundStyle(.secondary)
                    }
                    if photoStatus == .notDetermined {
                        Button("İzin ver") {
                            Task { photoStatus = await PhotoLibrary.requestAccess() }
                        }
                    } else {
                        Button("Ayarlarda değiştir") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                }

                Section("Veriler") {
                    Button(role: .destructive) {
                        confirmReset = true
                    } label: {
                        row("Tüm gezileri ve işaretleri sil", "trash.fill", Theme.IconTint.rose)
                    }
                    #if DEBUG
                    Button {
                        DemoData.seed(into: context, appState: app)
                    } label: {
                        row("Demo verisi yükle", "wand.and.stars", Theme.IconTint.gray)
                    }
                    .tint(.primary)
                    #endif
                }

                Section("Hakkında") {
                    LabeledContent {
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                    } label: {
                        row("Sürüm", "info", .gray)
                    }
                    Link(destination: URL(string: "https://github.com/clumsy28/trip")!) {
                        row("Kaynak kod (GitHub)", "chevron.left.forwardslash.chevron.right", Theme.IconTint.gray)
                    }
                    .tint(.primary)
                    Text("Harita sınırları Natural Earth verisinden üretilmiştir (public domain). Fotoğrafların cihazından dışarı çıkmaz.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Ayarlar")
            .onAppear { photoStatus = PhotoLibrary.status }
            .sheet(isPresented: $showHomePicker) {
                RegionPickerView(packIDs: MapPackStore.bundledPackIDs, title: "Nerede yaşıyorsun?") { ref in
                    app.homeRegionKey = ref.key
                    context.markVisited(ref)
                    try? context.save()
                }
            }
            .confirmationDialog("Her şey silinsin mi?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Tümünü sil", role: .destructive) {
                    context.deleteEverything()
                    app.homeRegionKey = nil
                }
            } message: {
                Text("Tüm geziler, notlar, işaretler ve gitmek istediğin yerler silinir. Galerindeki fotoğraflar etkilenmez.")
            }
        }
    }

    /// Settings-app style row label: colored icon square + title.
    /// "15 il · 6 ülke · 22 gezi"
    private var travelSummary: String {
        let refs = marks.map(\.ref)
        let provinces = store.pack("turkey").map {
            ProgressCalculator.effectiveVisited(in: $0, marks: refs, allPacks: store.packs).count
        } ?? 0
        let countries = store.pack("world").map {
            ProgressCalculator.effectiveVisited(in: $0, marks: refs, allPacks: store.packs).count
        } ?? 0
        return "\(provinces) il · \(countries) ülke · \(tripCount) gezi"
    }

    private func row(_ title: String, _ icon: String, _ tint: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            SettingsIcon(systemImage: icon, tint: tint)
        }
    }

    private var statusText: String {
        switch photoStatus {
        case .authorized: "Tam erişim"
        case .limited: "Sınırlı erişim"
        case .denied: "Kapalı"
        case .restricted: "Kısıtlı"
        case .notDetermined: "Sorulmadı"
        @unknown default: "Bilinmiyor"
        }
    }
}
