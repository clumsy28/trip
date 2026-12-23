import SwiftUI
import TripCore
import UIKit

/// Shows a Photos library asset (or a stored fallback), filling its frame and clipping.
///
/// Scrolling performance: nothing heavy runs on the main thread. The asset lookup, the PhotoKit request and
/// JPEG decoding all happen off the main actor, the stored fallback bytes are only read (from disk) when the
/// library can't provide the image, and already-loaded thumbnails come straight from the cache on first render.
struct AssetImageView: View {
    let assetID: String?
    private let fallbackData: () -> Data?
    let targetSize: CGSize
    let contentMode: ContentMode

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var failed = false

    init(assetID: String?, fallbackData: @autoclosure @escaping () -> Data? = nil,
         targetSize: CGSize = CGSize(width: 360, height: 360), contentMode: ContentMode = .fill) {
        self.assetID = assetID
        self.fallbackData = fallbackData
        self.targetSize = targetSize
        self.contentMode = contentMode
        _image = State(initialValue: Self.cacheKey(assetID, targetSize).flatMap(ImageCache.shared.image(for:)))
    }

    private static func cacheKey(_ assetID: String?, _ size: CGSize) -> String? {
        assetID.map { "\($0)#\(Int(size.width))x\(Int(size.height))" }
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else {
                    Theme.placeholder
                        .overlay {
                            if failed {
                                Image(systemName: "photo.badge.exclamationmark")
                                    .foregroundStyle(.secondary)
                            }
                        }
                }
            }
            .clipped()
            .task(id: Self.cacheKey(assetID, targetSize) ?? "fallback") { await load() }
    }

    private func load() async {
        let key = Self.cacheKey(assetID, targetSize)
        if let key, let cached = ImageCache.shared.image(for: key) {
            image = cached
            return
        }
        let pixels = CGSize(width: targetSize.width * displayScale, height: targetSize.height * displayScale)
        if let assetID, PhotoLibrary.canRead,
           let loaded = await PhotoLibrary.image(for: assetID, targetSize: pixels,
                                                 contentMode: contentMode == .fill ? .aspectFill : .aspectFit) {
            if let key { ImageCache.shared.set(loaded, for: key) }
            image = loaded
            return
        }
        guard !Task.isCancelled else { return }
        if let data = fallbackData() {
            image = await ImageDecoding.decode(data, maxPixel: max(pixels.width, pixels.height))
        }
        failed = image == nil
    }
}

/// Thumbnail for a stored media item, with a video badge.
struct MediaThumbnail: View {
    let media: TripMedia
    var size: CGFloat = 120

    var body: some View {
        // Large sizes (the trip cover) use the stored copy rather than the 360 px thumbnail, which looked soft.
        let large = size > 360
        AssetImageView(assetID: media.assetIdentifier,
                       fallbackData: large ? (media.imageData ?? media.thumbnailData) : (media.thumbnailData ?? media.imageData),
                       targetSize: CGSize(width: size, height: size))
            // A new identity per photo: copied photos (no library ID) share one load key, so without it the image
            // view kept showing the previous cover after "Kapak fotoğrafı yap" or after removing the cover photo.
            .id(media.id)
            .overlay(alignment: .bottomLeading) {
                if media.kind == .video {
                    Image(systemName: "video.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .padding(5)
                        .shadow(radius: 2)
                }
            }
    }
}

/// A trip's cover photo, or a warm gradient with the place's own silhouette.
struct TripCoverView: View {
    let trip: Trip
    var placeName: String
    var size: CGFloat = 400

    var body: some View {
        if let cover = trip.cover {
            MediaThumbnail(media: cover, size: size)
        } else {
            Theme.coverGradient(for: trip.regionRef?.key ?? trip.title)
                .overlay { RegionSilhouette(ref: trip.regionRef).padding(size > 300 ? 36 : 12) }
        }
    }
}

/// The outline of a province / country from the bundled map, as a soft white shape.
struct RegionSilhouette: View {
    let ref: RegionRef?
    var opacity: Double = 0.32

    @Environment(MapPackStore.self) private var store

    var body: some View {
        Canvas { ctx, size in
            guard let ref, let map = Optional(store.renderable(ref.packID)),
                  let i = map.indexByID[ref.regionID] else { return }
            let path = map.paths[i]
            let box = path.boundingRect
            guard box.width > 0, box.height > 0 else { return }
            let scale = min(size.width / box.width, size.height / box.height)
            ctx.translateBy(x: (size.width - box.width * scale) / 2 - box.minX * scale,
                            y: (size.height - box.height * scale) / 2 - box.minY * scale)
            ctx.scaleBy(x: scale, y: scale)
            ctx.fill(path, with: .color(.white.opacity(opacity)), style: FillStyle(eoFill: true))
        }
        .accessibilityHidden(true)
    }
}

/// The one loud button on a screen: coral capsule, label in `onAccent`, 40% when disabled.
struct PrimaryButtonStyle: ButtonStyle {
    /// Full width by default; `compact` hugs its label (empty states), so no `.fixedSize()` is needed.
    var compact = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        // Disabled: a soft pink pill with muted coral text – clearly "not yet", still legible in dark mode.
        let fill: Color = !isEnabled ? Theme.accentSoft : (contrast == .increased ? Color(hex: 0xC43D4D) : Theme.accent)
        let label: Color = !isEnabled ? Theme.accentText.opacity(0.6) : (contrast == .increased ? .white : Theme.onAccent)
        return configuration.label
            .font(.headline)
            .foregroundStyle(label)
            .labelStyle(.titleAndIcon)
            .multilineTextAlignment(.center)
            // Past this a long word ("Fotoğraflarımı tara") broke mid-word inside the capsule.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            // Side room so the capsule's round ends never cut into the text.
            .padding(.horizontal, 24)
            .frame(maxWidth: compact ? nil : .infinity)
            .padding(.vertical, compact ? 13 : 16)
            .background(fill, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .motionAnimation(Motion.quick, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var primaryCompact: PrimaryButtonStyle { PrimaryButtonStyle(compact: true) }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }

    /// Inside a sheet whose swipe-to-close is disabled (unsaved changes), a downward swipe never reaches the
    /// scroll view, so `.scrollDismissesKeyboard` alone doesn't fire. This closes the keyboard on that swipe too,
    /// fast or slow. A drag that starts inside `excluded` (a multi-line text field's frame in global coordinates)
    /// is moving the caret or a selection handle, so it keeps the keyboard.
    func swipeDownDismissesKeyboard(excluding excluded: CGRect? = nil) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .global).onEnded { value in
                // A little extra room above and below for the selection handles.
                if let excluded, excluded.insetBy(dx: 0, dy: -16).contains(value.startLocation) { return }
                let dy = value.translation.height
                guard dy > 30, dy > abs(value.translation.width) * 1.5 else { return }
                // Pulled down, then pushed back up before lifting: the user changed their mind. A pull that pauses
                // before lifting (no speed at all) still closes.
                guard value.velocity.height > -150 else { return }
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        )
    }

    /// Forms (sign-up, profile, trip editor): the keyboard stays while the page is scrolled up or around, and a
    /// pull down closes it once the finger lifts; dragged into the keyboard, the keyboard follows the finger.
    /// `.immediately` closed it on the first move in any direction, so the page couldn't be looked around with
    /// the keyboard up. Search lists keep `.immediately`: there, scrolling means looking at the results.
    func pullDownDismissesKeyboard(excluding excluded: CGRect? = nil) -> some View {
        scrollDismissesKeyboard(.interactively)
            .swipeDownDismissesKeyboard(excluding: excluded)
    }
}

struct Chip: View {
    enum Style { case accent, home, wish, neutral }

    let text: String
    var systemImage: String?
    var style: Style = .accent
    /// Sentence-like chips may wrap between words; name chips stay on one line.
    var wraps = false

    private var colors: (text: Color, fill: Color) {
        switch style {
        case .accent: (Theme.accentText, Theme.accentSoft)
        case .home: (Theme.homeText, Theme.home.opacity(0.16))
        case .wish: (Theme.wishText, Theme.wishSoft)
        case .neutral: (.secondary, Theme.placeholder)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .contentTransition(.symbolEffect(.replace))
            }
            Text(text)
                // One line: at large text a chip must never break a word in two ("Hedefle/rinde"). It shrinks a
                // little only if it alone is wider than the screen.
                .lineLimit(wraps ? nil : 1)
                .minimumScaleFactor(wraps ? 1 : 0.75)
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .foregroundStyle(colors.text)
        .background(colors.fill, in: Capsule())
    }
}

/// Chips side by side, or stacked when they don't fit on one line (large text, long names).
struct ChipRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content.fixedSize() }
            VStack(alignment: .leading, spacing: 6) { content }
        }
    }
}

/// Circular progress with the sunset gradient.
struct ProgressRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 14

    /// Rings animate in the first time they appear in a session, then show their value directly.
    private static var hasAnimated = false
    @State private var shown: Double = ProgressRing.hasAnimated ? -1 : 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.placeholder, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown < 0 ? fraction : shown)
                .stroke(Theme.progressGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .onAppear {
            guard shown >= 0 else { return }
            // Fills in once per session; Reduce Motion shows the value directly.
            if reduceMotion || Motion.isReduced { shown = fraction } else { withAnimation(Motion.fill) { shown = fraction } }
            ProgressRing.hasAnimated = true
        }
        .onChange(of: fraction) { _, new in
            if reduceMotion || Motion.isReduced { shown = new } else { withAnimation(Motion.gentle) { shown = new } }
        }
    }
}

struct StatTile: View {
    let systemImage: String
    let value: String
    let label: String
    var tint: Color = Theme.IconTint.coral
    /// Place names are set in the serif "memory" voice; numbers in rounded.
    var valueIsPlace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsIcon(systemImage: systemImage, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(valueIsPlace ? .system(.title3, weight: .semibold) : .number(.title2))
                    .monospacedDigit()
                    .lineLimit(2)
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Settings-app style icon: a white glyph on a solid rounded square.
/// Settings-app style icon tile. Every glyph is fitted into the same box, so wide symbols (house + flag) and
/// narrow ones (info) read as the same optical size instead of following their font metrics.
struct SettingsIcon: View {
    let systemImage: String
    var tint: Color = Theme.accent
    var size: CGFloat = 29

    var body: some View {
        Image(systemName: systemImage)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .frame(width: size * 0.6, height: size * 0.6)
            .frame(width: size, height: size)
            .background(tint, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A Settings-style row: icon tile + title, and optionally a value on the trailing side. Without an icon (an
/// action such as "Memleketi kaldır") the title still starts at the same edge as the titles above it. At
/// accessibility text sizes the value moves under the title so neither breaks mid-word.
struct SettingsRow<Value: View>: View {
    let title: String
    var icon: String?
    var tint: Color
    let value: Value

    @Environment(\.dynamicTypeSize) private var typeSize

    init(title: String, icon: String? = nil, tint: Color = Theme.IconTint.gray, @ViewBuilder value: () -> Value) {
        self.title = title
        self.icon = icon
        self.tint = tint
        self.value = value()
    }

    var body: some View {
        Label {
            if Value.self == EmptyView.self {
                Text(title)
            } else if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    HStack(spacing: 4) { value }
                }
            } else {
                HStack(spacing: 4) {
                    Text(title)
                    Spacer(minLength: 12)
                    value
                }
            }
        } icon: {
            if let icon {
                SettingsIcon(systemImage: icon, tint: tint)
            } else {
                Color.clear.frame(width: 29, height: 29)
            }
        }
    }
}

extension SettingsRow where Value == EmptyView {
    init(title: String, icon: String? = nil, tint: Color = Theme.IconTint.gray) {
        self.init(title: title, icon: icon, tint: tint) { EmptyView() }
    }
}

/// Horizontal capsule progress bar with the sunset gradient.
struct ProgressBar: View {
    let fraction: Double
    var height: CGFloat = 10

    /// Like the ring: bars grow in during the first second the app shows any of them, then appear filled. Data
    /// people come back to read shouldn't replay an animation on every visit.
    private static var firstShown: Date?
    private static var shouldAnimateIn: Bool {
        if Motion.isReduced { return false }
        let now = Date.now
        if firstShown == nil { firstShown = now }
        return now.timeIntervalSince(firstShown ?? now) < 1
    }
    @State private var shown: Double = -1

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.placeholder)
                if fraction > 0 {
                    // Keep a visible sliver for tiny fractions (1 of 54 countries).
                    Capsule()
                        .fill(Theme.barGradient)
                        .frame(width: max(height, geo.size.width * (shown < 0 ? fraction : shown)))
                }
            }
        }
        .frame(height: height)
        .onAppear {
            guard Self.shouldAnimateIn else { return }
            shown = 0
            withAnimation(Motion.fill) { shown = fraction }
        }
        .onChange(of: fraction) { _, new in
            guard shown >= 0 else { return }
            withMotion(Motion.gentle) { shown = new }
        }
    }
}

/// The user's profile picture: their photo, or an emoji / initials on a soft gradient.
struct AvatarView: View {
    let profile: UserProfile?
    var size: CGFloat = 56
    /// A photo picked in the editor but not saved yet.
    var previewPhoto: UIImage?

    var body: some View {
        ZStack {
            if let photo = previewPhoto ?? profile?.photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else {
                Theme.avatarGradient(profile?.colorIndex ?? 0)
                if let emoji = profile?.emoji, !emoji.isEmpty {
                    Text(emoji).font(.system(size: size * 0.5))
                } else if let initials = profile?.initials, !initials.isEmpty {
                    Text(initials)
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.42))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // Hairline edge: a dark photo on the dark background would otherwise have no outline.
        .overlay { Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// Opaque in the middle, fading to clear near the edges (points). Use with `.mask`.
struct EdgeFadeMask: View {
    var vertical: CGFloat = 16
    var horizontal: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let v = min(0.45, vertical / max(geo.size.height, 1))
            let h = min(0.45, horizontal / max(geo.size.width, 1))
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: v),
                                   .init(color: .black, location: 1 - v), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: h),
                                           .init(color: .black, location: 1 - h), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
        }
    }
}
