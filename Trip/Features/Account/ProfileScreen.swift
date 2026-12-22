import PhotosUI
import SwiftData
import SwiftUI
import TripCore

/// The account page: picture, name, a small traveler card, sign out.
struct ProfileScreen: View {
    @Environment(AppState.self) private var app
    @Environment(MapPackStore.self) private var store
    @Query private var marks: [VisitedRegion]
    @Query private var trips: [Trip]
    @Query private var wishes: [WishlistItem]

    @State private var name = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var confirmSignOut = false

    var body: some View {
        let profile = app.profile
        Form {
            Section {
                VStack(spacing: 10) {
                    AvatarView(profile: profile, size: 104)
                    Text(profile?.name ?? "")
                        .font(.placeTitle)
                    if let created = profile?.createdAt {
                        Text("Katılım: \(Format.monthYear(created))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    travelerCard
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section("Ad") {
                TextField("Adın", text: $name)
                    .textContentType(.name)
                    .submitLabel(.done)
                    .accessibilityIdentifier("profile.name")
            }

            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                    emojiChoice(nil)
                    ForEach(UserProfile.emojiChoices, id: \.self) { emojiChoice($0) }
                }
                .padding(.vertical, 4)
                HStack(spacing: 10) {
                    ForEach(Theme.avatarGradients.indices, id: \.self) { i in
                        Button {
                            update { $0.colorIndex = i }
                        } label: {
                            Circle()
                                .fill(Theme.avatarGradient(i))
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if profile?.colorIndex == i {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Renk \(i + 1)")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label {
                        Text(profile?.photoFile == nil ? "Fotoğraf seç" : "Fotoğrafı değiştir")
                    } icon: {
                        SettingsIcon(systemImage: "photo.fill", tint: Theme.IconTint.sage)
                    }
                }
                if profile?.photoFile != nil {
                    Button("Fotoğrafı kaldır", role: .destructive) {
                        ProfilePhotoStore.delete(named: profile?.photoFile)
                        update { $0.photoFile = nil }
                    }
                }
            } header: {
                Text("Profil resmi")
            } footer: {
                Text("Fotoğraf seçmezsen emoji ya da baş harflerin görünür.")
            }

            Section {
                Button(role: .destructive) {
                    confirmSignOut = true
                } label: {
                    Label {
                        Text("Çıkış yap")
                    } icon: {
                        SettingsIcon(systemImage: "rectangle.portrait.and.arrow.right", tint: Theme.IconTint.rose)
                    }
                }
                .accessibilityIdentifier("profile.signOut")
            } footer: {
                Text("Hesabın bu cihazda tutulur. Çıkış yapınca gezilerin, haritan ve gitmek istediğin yerler silinmez.")
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .swipeDownDismissesKeyboard()
        .background(Theme.background)
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = app.profile?.name ?? "" }
        .onChange(of: name) { _, new in
            let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { update { $0.name = trimmed } }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await setPhoto(item) }
        }
        .confirmationDialog("Çıkış yapılsın mı?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Çıkış yap", role: .destructive) { app.signOut() }
        } message: {
            Text("Gezilerin bu cihazda kalır. Tekrar girerken sadece adını yazman yeterli.")
        }
    }

    /// Provinces, countries, trips and wishes at a glance.
    private var travelerCard: some View {
        let refs = marks.map(\.ref)
        let provinces = store.pack("turkey").map {
            ProgressCalculator.effectiveVisited(in: $0, marks: refs, allPacks: store.packs).count
        } ?? 0
        let countries = store.pack("world").map {
            ProgressCalculator.effectiveVisited(in: $0, marks: refs, allPacks: store.packs).count
        } ?? 0
        // Top-aligned so the numbers stay on one line when a label wraps ("gitmek istediğin yer").
        return HStack(alignment: .top, spacing: 0) {
            stat(provinces, "il")
            Divider().frame(height: 34).padding(.top, 6)
            stat(countries, "ülke")
            Divider().frame(height: 34).padding(.top, 6)
            stat(trips.count, "gezi")
            Divider().frame(height: 34).padding(.top, 6)
            stat(wishes.count, "gitmek istediğin yer")
        }
        .padding(.vertical, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(Format.number(value))
                .font(.number(.title2))
                .monospacedDigit()
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func emojiChoice(_ value: String?) -> some View {
        let selected = app.profile?.emoji == value
        return Button {
            update { $0.emoji = value }
        } label: {
            Group {
                if let value {
                    Text(value).font(.title3)
                } else {
                    Text(app.profile?.initials ?? "Aa")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 40, height: 40)
            .background(Theme.placeholder, in: Circle())
            .overlay { Circle().strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value ?? "Baş harfler")
    }

    private func update(_ change: (inout UserProfile) -> Void) {
        guard var profile = app.profile else { return }
        change(&profile)
        if profile != app.profile { app.profile = profile }
    }

    private func setPhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let file = ProfilePhotoStore.save(image) else { return }
        let old = app.profile?.photoFile
        update { $0.photoFile = file }
        ProfilePhotoStore.delete(named: old)
    }
}
