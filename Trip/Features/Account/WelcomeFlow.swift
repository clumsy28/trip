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
    @State private var actionsHeight: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var nameFocused: Bool

    /// Existing users (trips already on the device) don't need the photo scan pitch.
    private var steps: [Step] { trips.isEmpty ? Step.allCases : [.name, .home] }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var draftProfile: UserProfile { UserProfile(name: trimmedName, emoji: emoji, colorIndex: colorIndex) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 24)
            ZStack {
                switch step {
                case .name: nameStep
                case .home: homeStep
                case .photos: photosStep
                }
            }
            .frame(maxHeight: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            if home == nil { home = app.homeRegion }
        }
        .sheet(isPresented: $showHomePicker) {
            RegionPickerView(packIDs: MapPackStore.bundledPackIDs, title: "Nerede yaşıyorsun?") { home = $0 }
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion || Motion.isReduced { return .opacity }
        return .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                           removal: .move(edge: .leading).combined(with: .opacity))
    }

    /// One step: scrollable content with the actions pinned above the keyboard / home indicator. Content is
    /// vertically centred when it fits and always stretches under the finger. When the keyboard comes up, the
    /// page scrolls the view with id `keepInView` (the name card) to right above the button, so the map slides
    /// up out of the way, and it comes back as the keyboard goes down: nothing is added or removed, so nothing
    /// jumps. Scrolling up keeps the keyboard; a pull down closes it when the finger lifts.
    private func stepPage<Content: View, Actions: View>(
        keepInView: String? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions
    ) -> some View {
        let content = content()
        let actions = actions()
        return GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    content
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - actionsHeight))
                }
                .pullDownDismissesKeyboard()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    actions
                        .padding(.horizontal, 24)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                        .background(Theme.background)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
                }
                // The page only gets shorter when the keyboard comes up. (`defaultScrollAnchor(.bottom, for:
                // .sizeChanges)` did this only if the page had been scrolled before.)
                .onChange(of: geo.size.height) { old, new in
                    guard new < old, let keepInView else { return }
                    withMotion { proxy.scrollTo(keepInView, anchor: .bottom) }
                }
            }
        }
        .transition(stepTransition)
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
            .motionAnimation(Motion.gentle, value: step)
            .accessibilityHidden(true)
            Spacer()
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.top, 8)
        .tint(.primary)
    }

    private func primaryButton(_ title: String, identifier: String, enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.primary)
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

    /// Existing users (trips already on the device) are adding a profile, not starting from scratch.
    private var isReturningUser: Bool { !trips.isEmpty }

    private var nameStep: some View {
        stepPage(keepInView: "welcome.nameCard") {
            VStack(spacing: 24) {
                // Stays while typing: the page scrolls it up out of the way instead (see stepPage). Folding it
                // away made the page jump when the keyboard came up and again when it went down.
                PaintingMapPreview()
                    .frame(height: 170)
                    .padding(.horizontal, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text(isReturningUser ? "Profilini oluştur" : "Trip'e hoş geldin")
                        .heroTitleStyle()
                    Text(isReturningUser ? "Gezilerin ve haritan yerinde. Sana nasıl seslenelim?"
                                         : "Gezdiğin yerleri boya, anılarını şehir şehir sakla.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 16) {
                    HStack(spacing: 14) {
                        // Keyed on the picture only: typing the name must not animate every keystroke.
                        AvatarView(profile: draftProfile, size: 56)
                            .motionAnimation(Motion.quick, value: emoji)
                            .motionAnimation(Motion.quick, value: colorIndex)
                        TextField("Adın", text: $name, prompt: Text("Adın"))
                            .font(.title3.weight(.semibold))
                            .textContentType(.givenName)
                            .submitLabel(.continue)
                            .focused($nameFocused)
                            .onSubmit { if !trimmedName.isEmpty { go(to: .home) } }
                            .accessibilityIdentifier("welcome.name")
                    }
                    HStack(spacing: 0) {
                        avatarChoice(nil).frame(maxWidth: .infinity)
                        ForEach(Self.welcomeEmojis, id: \.self) { avatarChoice($0).frame(maxWidth: .infinity) }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .id("welcome.nameCard")

                // At accessibility sizes the note scrolls with the content: pinned under the button it took
                // four lines of the little room left for the name field.
                if dynamicTypeSize.isAccessibilitySize { lockNote }
            }
        } actions: {
            VStack(spacing: 10) {
                primaryButton(isReturningUser ? "Devam" : "Hesabımı oluştur", identifier: "welcome.continue",
                              enabled: !trimmedName.isEmpty) {
                    go(to: .home)
                }
                if !dynamicTypeSize.isAccessibilitySize { lockNote }
            }
        }
    }

    private var lockNote: some View {
        Label("Şifre yok, e-posta yok. Hesabın bu cihazda tutulur.", systemImage: "lock.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    /// A short pick here; the full set lives on the profile page.
    private static let welcomeEmojis = Array(UserProfile.emojiChoices.prefix(5))

    private func avatarChoice(_ value: String?) -> some View {
        let selected = emoji == value
        return Button {
            withMotion(Motion.quick) {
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
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Step 2 – home town

    private static let quickHomes = ["TR-34", "TR-06", "TR-35", "TR-16", "TR-07", "TR-01"]

    private var homeStep: some View {
        let quick = Self.quickHomes.map { RegionRef(packID: "turkey", regionID: $0) }
        let options = home.map { quick.contains($0) ? quick : [$0] + quick.dropLast() } ?? quick
        return stepPage {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nerede yaşıyorsun?")
                        .heroTitleStyle()
                    Text("Memleketin haritada mavi görünür; orada çektiğin fotoğraflar gezi sayılmaz.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                // Plain Grid (not lazy) so the chips slide in with the rest of the page; one column for large text.
                let perRow = dynamicTypeSize.isAccessibilitySize ? 1 : 2
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(0..<(options.count / perRow), id: \.self) { row in
                        GridRow {
                            ForEach(0..<perRow, id: \.self) { col in homeChip(options[row * perRow + col]) }
                        }
                    }
                }
                Button {
                    showHomePicker = true
                } label: {
                    Label("Başka bir il veya ülke seç", systemImage: "magnifyingglass")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .accessibilityIdentifier("welcome.searchHome")
            }
        } actions: {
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
            withMotion(Motion.quick) { home = selected ? nil : ref }
        } label: {
            HStack {
                Text(store.name(of: ref))
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.home : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Theme.home : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func advanceFromHome() {
        if steps.contains(.photos) { go(to: .photos) } else { finish(scanPhotos: false) }
    }

    // MARK: Step 3 – photos

    private var photosStep: some View {
        stepPage {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.bounce, options: .nonRepeating)
                    .symbolEffectsRemoved(reduceMotion || Motion.isReduced)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Gezilerini fotoğraflarından bulalım mı?")
                        .heroTitleStyle()
                    Text("Fotoğraflarının konum ve tarihinden hangi şehirde ne zaman olduğunu çıkarırız. Tarama telefonunda yapılır, hiçbir şey dışarı gönderilmez.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } actions: {
            VStack(spacing: 4) {
                primaryButton("Fotoğraflarımı tara", identifier: "welcome.scan") { finish(scanPhotos: true) }
                secondaryButton("Kendim eklerim", identifier: "welcome.manual") { finish(scanPhotos: false) }
            }
        }
    }

    // MARK: Flow

    private func go(to next: Step) {
        nameFocused = false
        withMotion(Motion.gentle) { step = next }
    }

    private func finish(scanPhotos: Bool) {
        if let home {
            app.homeRegionKey = home.key
            context.markVisited(home)
            try? context.save()
        }
        app.hasCompletedOnboarding = true
        app.scanAfterWelcome = scanPhotos // RootView opens the scan when the cover has dismissed
        app.profile = draftProfile // dismisses this cover
    }
}

/// A small Türkiye map whose provinces get painted one after another, then stay painted.
struct PaintingMapPreview: View {
    @Environment(MapPackStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var finished = false

    private static let sequence = ["TR-34", "TR-35", "TR-07", "TR-06", "TR-50", "TR-61", "TR-48", "TR-16",
                                   "TR-27", "TR-47", "TR-53", "TR-17", "TR-01", "TR-42", "TR-25", "TR-65"]
    private static let step = 0.22
    private static let fade = 0.35
    private static let duration = 0.3 + Double(sequence.count) * step + fade

    var body: some View {
        let map = store.renderable("turkey")
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: finished || reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = (finished || reduceMotion) ? Self.duration : timeline.date.timeIntervalSince(start)
                let aspect = CGFloat(map.projected.aspectRatio)
                let base = min(size.width / aspect, size.height)
                ctx.translateBy(x: (size.width - aspect * base) / 2, y: (size.height - base) / 2)
                ctx.scaleBy(x: base, y: base)
                for path in map.paths {
                    ctx.fill(path, with: .color(Theme.land), style: FillStyle(eoFill: true))
                }
                for (k, id) in Self.sequence.enumerated() {
                    let appear = 0.3 + Double(k) * Self.step
                    guard t > appear, let i = map.indexByID[id] else { continue }
                    var layer = ctx
                    layer.opacity = min(1, (t - appear) / Self.fade)
                    let color = id == "TR-34" ? Theme.home : Theme.visitRamp[k % Theme.visitRamp.count]
                    layer.fill(map.paths[i], with: .color(color), style: FillStyle(eoFill: true))
                }
                for path in map.paths {
                    ctx.stroke(path, with: .color(Theme.background), lineWidth: 0.8 / base)
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.duration + 0.1))
            finished = true
        }
        .accessibilityHidden(true)
    }
}
