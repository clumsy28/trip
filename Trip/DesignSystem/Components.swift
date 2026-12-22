import SwiftUI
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
        AssetImageView(assetID: media.assetIdentifier,
                       fallbackData: media.thumbnailData ?? media.imageData,
                       targetSize: CGSize(width: size, height: size))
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

/// A trip's cover photo, or a gradient with the place's initial.
struct TripCoverView: View {
    let trip: Trip
    var placeName: String
    var size: CGFloat = 400

    var body: some View {
        if let cover = trip.cover {
            MediaThumbnail(media: cover, size: size)
        } else {
            Theme.coverGradient(for: trip.regionRef?.key ?? trip.title)
                .overlay {
                    Text(String(placeName.prefix(1)))
                        .font(.system(size: 200, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.05)
                        .padding(size > 300 ? 40 : 14)
                        .foregroundStyle(.white.opacity(0.85))
                }
        }
    }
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
}

struct Chip: View {
    let text: String
    var systemImage: String?
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .foregroundStyle(tint)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Circular progress with the sunset gradient.
struct ProgressRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 14

    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.placeholder, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, shown))
                .stroke(Theme.progressGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .onAppear { withAnimation(.spring(duration: 1.1)) { shown = fraction } }
        .onChange(of: fraction) { _, new in withAnimation(.spring(duration: 0.8)) { shown = new } }
    }
}

struct StatTile: View {
    let systemImage: String
    let value: String
    let label: String
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsIcon(systemImage: systemImage, tint: tint, size: 34)
            Text(value)
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Settings-app style icon: a white glyph on a solid rounded square.
struct SettingsIcon: View {
    let systemImage: String
    var tint: Color = Theme.accent
    var size: CGFloat = 29

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Horizontal capsule progress bar with the sunset gradient.
struct ProgressBar: View {
    let fraction: Double
    var height: CGFloat = 10

    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.placeholder)
                if fraction > 0 {
                    // Keep a visible sliver for tiny fractions (1 of 54 countries).
                    Capsule()
                        .fill(Theme.barGradient)
                        .frame(width: max(height, geo.size.width * shown))
                }
            }
        }
        .frame(height: height)
        .onAppear { withAnimation(.spring(duration: 0.9)) { shown = fraction } }
        .onChange(of: fraction) { _, new in withAnimation(.spring(duration: 0.6)) { shown = new } }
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
                        .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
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
