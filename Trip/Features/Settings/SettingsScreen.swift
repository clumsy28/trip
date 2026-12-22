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
    @Environment(\.scenePhase) private var scenePhase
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
                                    .font(.system(.title3, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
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
                        SettingsRow(title: "Memleketim", icon: "house.fill", tint: Theme.IconTint.sky) {
                            Text(app.homeRegion.map { store.fullName(of: $0) } ?? "Seçilmedi")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("settings.home")
                    if app.homeRegion != nil {
                        Button(role: .destructive) {
                            withMotion { app.homeRegionKey = nil }
                        } label: {
                            SettingsRow(title: "Memleketi kaldır")
                        }
                    }
                } header: {
                    Text("Yaşadığın yer")
                } footer: {
                    Text("Memleketin haritada mavi görünür ve otomatik gezi önerilerine dahil edilmez.")
                }

                Section {
                    Toggle(isOn: $app.includeHomeInAutoImport) {
                        SettingsRow(title: "Memleketimi de dahil et", icon: "mappin.and.ellipse", tint: Theme.IconTint.sky)
                    }
                    Button {
                        app.isAutoImportPresented = true
                    } label: {
                        SettingsRow(title: "Fotoğraflarımdan gezileri bul", icon: "photo.stack.fill", tint: Theme.IconTint.coral)
                    }
                    .tint(.primary)
                    Button {
                        if photoStatus == .notDetermined {
                            Task {
                                let status = await PhotoLibrary.requestAccess()
                                withMotion { photoStatus = status }
                            }
                        } else if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        SettingsRow(title: "Galeri erişimi", icon: "photo.fill", tint: Theme.IconTint.sage) {
                            if photoStatus == .notDetermined {
                                Text("İzin ver").foregroundStyle(Theme.accentText)
                            } else {
                                Text(statusText).foregroundStyle(.secondary)
                                Image(systemName: "arrow.up.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("settings.photoAccess")
                } header: {
                    Text("Otomatik gezi bulma")
                } footer: {
                    Text("Galeri erişimini iOS Ayarları'ndan değiştirebilirsin.")
                }

                Section("Veriler") {
                    Button(role: .destructive) {
                        confirmReset = true
                    } label: {
                        SettingsRow(title: "Tüm gezileri ve işaretleri sil", icon: "trash.fill", tint: Theme.IconTint.rose)
                    }
                    #if DEBUG
                    Button {
                        DemoData.seed(into: context, appState: app)
                    } label: {
                        SettingsRow(title: "Demo verisi yükle", icon: "wand.and.stars", tint: Theme.IconTint.gray)
                    }
                    .tint(.primary)
                    #endif
                }

                Section {
                    LabeledContent {
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                    } label: {
                        SettingsRow(title: "Sürüm", icon: "info.circle", tint: Theme.IconTint.gray)
                    }
                    Link(destination: URL(string: "https://github.com/clumsy28/trip")!) {
                        SettingsRow(title: "Kaynak kod (GitHub)", icon: "link", tint: Theme.IconTint.gray)
                    }
                    .tint(.primary)
                } header: {
                    Text("Hakkında")
                } footer: {
                    Text("Harita sınırları Natural Earth verisinden üretilmiştir (public domain). Fotoğrafların cihazından dışarı çıkmaz.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Ayarlar")
            .onAppear { photoStatus = PhotoLibrary.status }
            // Access can change in the scan sheet or in iOS Settings while this screen stays open.
            .onChange(of: app.isAutoImportPresented) { photoStatus = PhotoLibrary.status }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { photoStatus = PhotoLibrary.status }
            }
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
                Text("Tüm geziler, notlar, işaretler ve hedeflerin silinir. Galerindeki fotoğraflar etkilenmez.")
            }
        }
    }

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
