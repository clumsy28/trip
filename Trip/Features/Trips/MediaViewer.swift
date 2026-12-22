import AVKit
import SwiftUI

/// Full-screen pager for a trip's photos and videos. Videos never autoplay and start muted.
struct MediaViewer: View {
    let items: [TripMedia]
    @State var selection: UUID
    /// Mirrors `selection` back to the presenter (it closes the viewer into this item's thumbnail).
    var current: Binding<UUID?>?
    @Environment(\.dismiss) private var dismiss

    init(items: [TripMedia], startID: UUID, current: Binding<UUID?>? = nil) {
        self.items = items
        self.current = current
        _selection = State(initialValue: startID)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            TabView(selection: $selection) {
                ForEach(items) { item in
                    Group {
                        if item.kind == .video, let id = item.assetIdentifier {
                            VideoPage(assetID: id)
                        } else {
                            ZoomablePhoto(media: item, isZoomed: $isZoomed)
                        }
                    }
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .automatic : .never))
            .ignoresSafeArea()
            .onChange(of: selection) { _, new in
                current?.wrappedValue = new
                isZoomed = false
            }

            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Kapat")
                Spacer()
                if let current = items.first(where: { $0.id == selection }), let date = current.captureDate {
                    Text(Format.day(date))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
            .padding()
        }
        // Opened with a zoom transition, the viewer can be dragged down to close (like Photos) – but not while a
        // photo is zoomed in: then a drag moves around the photo.
        .interactiveDismissDisabled(isZoomed)
    }

    @State private var isZoomed = false
}

private struct ZoomablePhoto: View {
    let media: TripMedia
    @Binding var isZoomed: Bool
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            AssetImageView(assetID: media.assetIdentifier,
                           fallbackData: media.imageData ?? media.thumbnailData,
                           targetSize: CGSize(width: geo.size.width * 1.5, height: geo.size.height * 1.5),
                           contentMode: .fit)
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            scale = max(1, min(5, lastScale * value.magnification))
                            offset = clamped(lastOffset, in: geo.size)
                        }
                        .onEnded { _ in settle(in: geo.size) }
                )
                // Only while zoomed: at fit size the drag belongs to paging and to drag-down-to-close.
                .simultaneousGesture(scale > 1.01 ? pan(in: geo.size) : nil)
                .onTapGesture(count: 2) {
                    withMotion {
                        scale = scale > 1 ? 1 : 2.5
                        offset = .zero
                    }
                    settle(in: geo.size)
                }
        }
        .onDisappear { isZoomed = false }
    }

    private func pan(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                offset = clamped(CGSize(width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height), in: size)
            }
            .onEnded { _ in lastOffset = offset }
    }

    /// Keeps the zoomed photo covering the screen: it can't be dragged past its own edges.
    private func clamped(_ proposed: CGSize, in size: CGSize) -> CGSize {
        let maxX = max(0, (size.width * scale - size.width) / 2)
        let maxY = max(0, (size.height * scale - size.height) / 2)
        return CGSize(width: min(maxX, max(-maxX, proposed.width)), height: min(maxY, max(-maxY, proposed.height)))
    }

    private func settle(in size: CGSize) {
        lastScale = scale
        if scale <= 1.01 {
            withMotion { scale = 1; offset = .zero }
            lastScale = 1
        }
        lastOffset = clamped(offset, in: size)
        isZoomed = scale > 1.01
    }
}

private struct VideoPage: View {
    let assetID: String
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task {
            guard player == nil, let asset = await PhotoLibrary.videoAsset(for: assetID) else { return }
            let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            player.isMuted = true // the user can unmute from the controls
            self.player = player
        }
        .onDisappear { player?.pause() }
    }
}
