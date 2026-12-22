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

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        ProfileScreen()
                    } label: {
                        HStack(spacing: 14) {
                            AvatarView(profile: app.profile, size: 60)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.profile?.name ?? "Profil")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("Profil, gezgin kartı ve daha fazlası")
                                    .font(.subheadline)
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
                            row("Memleketim", "house.fill", .blue)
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
                        row("Memleketimi de dahil et", "house.and.flag.fill", .teal)
                    }
                    Button {
                        app.isAutoImportPresented = true
                    } label: {
                        row("Fotoğraflarımdan gezileri bul", "sparkles", .orange)
                    }
                    .tint(.primary)
                }

                Section("Galeri erişimi") {
                    HStack {
                        row("Durum", "photo.on.rectangle.angled", .green)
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
                        row("Tüm gezileri ve işaretleri sil", "trash.fill", .red)
                    }
                    #if DEBUG
                    Button {
                        DemoData.seed(into: context, appState: app)
                    } label: {
                        row("Demo verisi yükle", "wand.and.stars", .purple)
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
                        row("Kaynak kod (GitHub)", "chevron.left.forwardslash.chevron.right", .indigo)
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
                Text("Tüm geziler, notlar, işaretler ve istek listen silinir. Galerindeki fotoğraflar etkilenmez.")
            }
        }
    }

    /// Settings-app style row label: colored icon square + title.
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
