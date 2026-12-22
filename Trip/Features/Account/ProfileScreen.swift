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
    /// The saved name when editing began: the field saves as you type, so emptying it must not leave the
    /// last remaining letter as the name.
    @State private var nameBeforeEditing = ""
    @FocusState private var nameFocused: Bool
    @State private var editingAvatar = false
    @State private var confirmSignOut = false

    var body: some View {
        let profile = app.profile
        Form {
            Section {
                VStack(spacing: 0) {
                    Button {
                        editingAvatar = true
                    } label: {
                        AvatarView(profile: profile, size: 104)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.onAccent)
                                    .frame(width: 32, height: 32)
                                    .background(Theme.accent, in: Circle())
                                    .overlay { Circle().strokeBorder(Theme.background, lineWidth: 3) }
                                    .offset(x: 2, y: 2)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Profil resmi")
                    .accessibilityHint("Değiştirmek için düzenleyiciyi açar")
                    .accessibilityIdentifier("profile.avatar")

                    Button {
                        editingAvatar = true
                    } label: {
                        Text("Profil resmini düzenle")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .padding(.horizontal, 12)
                            .contentShape(Rectangle())
                    }
                    // Borderless (like the avatar's plain style): in a Form row, default-style buttons make the whole
                    // row one tap target, so tapping the name or the counters would open the editor too.
                    .buttonStyle(.borderless)
                    .tint(Theme.accentText)
                    .padding(.top, 2)
                    .accessibilityIdentifier("profile.editAvatar")

                    Text(profile?.name ?? "")
                        .font(.placeTitle)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                    if let created = profile?.createdAt {
                        Text("Katılım: \(Format.monthYear(created))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                    travelerCard
                        .padding(.top, 18)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section("Ad") {
                TextField("Adın", text: $name)
                    .textContentType(.name)
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .accessibilityIdentifier("profile.name")
            }

            Section {
                Button(role: .destructive) {
                    confirmSignOut = true
                } label: {
                    SettingsRow(title: "Çıkış yap", icon: "rectangle.portrait.and.arrow.right", tint: Theme.IconTint.rose)
                }
                .accessibilityIdentifier("profile.signOut")
            } footer: {
                Text("Hesabın bu cihazda tutulur. Çıkış yapınca gezilerin, haritan ve hedeflerin silinmez.")
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .swipeDownDismissesKeyboard()
        .background(Theme.background)
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = app.profile?.name ?? "" }
        // Signed out and in as someone else while this page stayed open: show the new name.
        .onChange(of: app.profile?.createdAt) { name = app.profile?.name ?? "" }
        .onChange(of: name) { _, new in
            let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { update { $0.name = trimmed } }
        }
        .onChange(of: nameFocused) { _, focused in
            if focused { nameBeforeEditing = app.profile?.name ?? "" } else { restoreNameIfEmpty() }
        }
        .onDisappear { restoreNameIfEmpty() }
        .sheet(isPresented: $editingAvatar) {
            if let profile {
                AvatarEditorSheet(profile: profile)
            }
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
        // Top-aligned so the numbers stay on one line if a label wraps at large text sizes.
        return HStack(alignment: .top, spacing: 0) {
            stat(provinces, "il")
            Divider().frame(height: 34).padding(.top, 6)
            stat(countries, "ülke")
            Divider().frame(height: 34).padding(.top, 6)
            stat(trips.count, "gezi")
            Divider().frame(height: 34).padding(.top, 6)
            stat(wishes.count, "hedef")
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

    /// An emptied field goes back to the name it had before editing.
    private func restoreNameIfEmpty() {
        guard name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !nameBeforeEditing.isEmpty else { return }
        name = nameBeforeEditing
        update { $0.name = nameBeforeEditing }
    }

    private func update(_ change: (inout UserProfile) -> Void) {
        guard var profile = app.profile else { return }
        change(&profile)
        if profile != app.profile { app.profile = profile }
    }
}
