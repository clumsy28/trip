import SwiftData
import SwiftUI
import TripCore

/// Sign-up in three light steps: name (+ optional avatar) → home town → scan photos. Only the name is
/// required; everything else is one tap to skip.
struct WelcomeFlow: View {
    private enum Step: Int, CaseIterable {
        case name, home, photos
    }

    @Environment(AppState.self) private var app
    @Environment(MapPackStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query private var trips: [Trip]

    @State private var step: Step = .name
    @State private var name = ""
    @State private var emoji: String?
    @State private var colorIndex = Int.random(in: 0..<Theme.avatarGradients.count)
    @State private var home: RegionRef?
    @State private var showHomePicker = false
    @FocusState private var nameFocused: Bool

    /// Existing users (trips already on the device) don't need the photo scan pitch.
    private var steps: [Step] { trips.isEmpty ? Step.allCases : [.name, .home] }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var draftProfile: UserProfile { UserProfile(name: trimmedName, emoji: emoji, colorIndex: colorIndex) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch step {
                case .name: nameStep
                case .home: homeStep
                case .photos: photosStep
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            if home == nil { home = app.homeRegion }
        }
        .sheet(isPresented: $showHomePicker) {
            RegionPickerView(packIDs: MapPackStore.bundledPackIDs, title: "Nerede yaşıyorsun?") { home = $0 }
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack {
            Button {
                go(to: steps[max(0, (steps.firstIndex(of: step) ?? 0) - 1)])
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Theme.card, in: Circle())
            }
            .opacity(step == .name ? 0 : 1)
            .disabled(step == .name)
            .accessibilityLabel("Geri")

            Spacer()
            HStack(spacing: 6) {
                ForEach(steps, id: \.self) { s in
                    Capsule()
                        .fill(s.rawValue <= step.rawValue ? Theme.accent : Theme.placeholder)
                        .frame(width: s == step ? 22 : 8, height: 8)
                }
            }
            .animation(.snappy, value: step)
            .accessibilityHidden(true)
            Spacer()
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.top, 8)
        .tint(.primary)
    }

    private func primaryButton(_ title: String, identifier: String, enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }

    private func secondaryButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.body.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityIdentifier(identifier)
    }

    // MARK: Step 1 – name & avatar

    private var nameStep: some View {
        VStack(spacing: 20) {
            PaintingMapPreview()
                .frame(minHeight: 60, maxHeight: 190)
                .layoutPriority(-1)

            VStack(spacing: 8) {
                Text("Trip'e hoş geldin")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Gezdiğin yerleri boya, anılarını şehir şehir sakla.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    AvatarView(profile: draftProfile, size: 56)
                        .animation(.snappy, value: draftProfile)
                    TextField("Adın", text: $name, prompt: Text("Sana nasıl seslenelim?"))
                        .font(.title3.weight(.semibold))
                        .textContentType(.givenName)
                        .submitLabel(.continue)
                        .focused($nameFocused)
                        .onSubmit { if !trimmedName.isEmpty { go(to: .home) } }
                        .accessibilityIdentifier("welcome.name")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        avatarChoice(nil)
                        ForEach(UserProfile.emojiChoices, id: \.self) { avatarChoice($0) }
                    }
                    .padding(.vertical, 2)
                }
                .scrollClipDisabled()
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                primaryButton("Hesabımı oluştur", identifier: "welcome.continue", enabled: !trimmedName.isEmpty) {
                    go(to: .home)
                }
                Label("Şifre yok, e-posta yok. Hesabın bu cihazda tutulur.", systemImage: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func avatarChoice(_ value: String?) -> some View {
        let selected = emoji == value
        return Button {
            withAnimation(.snappy) {
                if emoji == value, value != nil { colorIndex = (colorIndex + 1) % Theme.avatarGradients.count }
                emoji = value
            }
        } label: {
            Group {
                if let value {
                    Text(value).font(.title3)
                } else {
                    Text(draftProfile.initials.isEmpty ? "Aa" : draftProfile.initials)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 42, height: 42)
            .background(Theme.placeholder, in: Circle())
            .overlay { Circle().strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value ?? "Baş harfler")
    }

    // MARK: Step 2 – home town

    private static let quickHomes = ["TR-34", "TR-06", "TR-35", "TR-16", "TR-07", "TR-01"]

    private var homeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Nerede yaşıyorsun?")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Memleketin haritada mavi görünür; orada çektiğin fotoğraflar gezi sayılmaz.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 24)

            let quick = Self.quickHomes.map { RegionRef(packID: "turkey", regionID: $0) }
            let options = home.map { quick.contains($0) ? quick : [$0] + quick.dropLast() } ?? quick
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(options, id: \.self) { ref in
                    homeChip(ref)
                }
            }
            Button {
                showHomePicker = true
            } label: {
                Label("Başka bir il veya ülke seç", systemImage: "magnifyingglass")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .accessibilityIdentifier("welcome.searchHome")

            Spacer(minLength: 0)

            VStack(spacing: 4) {
                primaryButton("Devam", identifier: "welcome.homeContinue", enabled: home != nil) { advanceFromHome() }
                secondaryButton("Şimdilik geç", identifier: "welcome.skipHome") {
                    home = nil
                    advanceFromHome()
                }
            }
        }
    }

    private func homeChip(_ ref: RegionRef) -> some View {
        let selected = home == ref
        return Button {
            withAnimation(.snappy) { home = selected ? nil : ref }
        } label: {
            HStack {
                Text(store.name(of: ref))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.home : Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Theme.home : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func advanceFromHome() {
        if steps.contains(.photos) { go(to: .photos) } else { finish(scanPhotos: false) }
    }

    // MARK: Step 3 – photos

    private var photosStep: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            Image(systemName: "sparkles.rectangle.stack.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.accent)
                .symbolEffect(.pulse)
            VStack(spacing: 10) {
                Text("Gezilerini fotoğraflarından bulalım mı?")
                    .font(.system(.title, design: .rounded, weight: .bold))
                Text("Fotoğraflarının konum ve tarihinden hangi şehirde ne zaman olduğunu çıkarırız. Tarama telefonunda yapılır, hiçbir şey dışarı gönderilmez.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                primaryButton("Fotoğraflarımı tara", identifier: "welcome.scan") { finish(scanPhotos: true) }
                secondaryButton("Kendim eklerim", identifier: "welcome.manual") { finish(scanPhotos: false) }
            }
        }
    }

    // MARK: Flow

    private func go(to next: Step) {
        nameFocused = false
        withAnimation(.snappy(duration: 0.35)) { step = next }
    }

    private func finish(scanPhotos: Bool) {
        if let home {
            app.homeRegionKey = home.key
            context.markVisited(home)
            try? context.save()
        }
        app.hasCompletedOnboarding = true
        app.profile = draftProfile // dismisses this cover
        if scanPhotos {
            Task {
                try? await Task.sleep(for: .milliseconds(650)) // let the cover finish dismissing
                app.isAutoImportPresented = true
            }
        }
    }
}

/// A small Türkiye map whose provinces get painted one after another, on a loop.
struct PaintingMapPreview: View {
    @Environment(MapPackStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    private static let sequence = ["TR-34", "TR-35", "TR-07", "TR-06", "TR-50", "TR-61", "TR-48", "TR-16",
                                   "TR-27", "TR-47", "TR-53", "TR-17", "TR-01", "TR-42", "TR-25", "TR-65"]
    private static let step = 0.32
    private static let cycle = 0.4 + Double(sequence.count) * step + 2.2

    var body: some View {
        let map = store.renderable("turkey")
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = reduceMotion ? Self.cycle - 1 : timeline.date.timeIntervalSince(start)
                    .truncatingRemainder(dividingBy: Self.cycle)
                let aspect = CGFloat(map.projected.aspectRatio)
                let base = min(size.width / aspect, size.height)
                ctx.translateBy(x: (size.width - aspect * base) / 2, y: (size.height - base) / 2)
                ctx.scaleBy(x: base, y: base)
                for path in map.paths {
                    ctx.fill(path, with: .color(Theme.land), style: FillStyle(eoFill: true))
                }
                let fadeOut = min(1, max(0, (Self.cycle - t) / 0.6))
                for (k, id) in Self.sequence.enumerated() {
                    let appear = 0.4 + Double(k) * Self.step
                    guard t > appear, let i = map.indexByID[id] else { continue }
                    var layer = ctx
                    layer.opacity = min(1, (t - appear) / 0.35) * fadeOut
                    let color = id == "TR-34" ? Theme.home : Theme.visitRamp[k % Theme.visitRamp.count]
                    layer.fill(map.paths[i], with: .color(color), style: FillStyle(eoFill: true))
                }
                for path in map.paths {
                    ctx.stroke(path, with: .color(Theme.background), lineWidth: 0.8 / base)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
