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
                            ZoomablePhoto(media: item, isActive: item.id == selection, isZoomed: $isZoomed)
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

/// One photo page: pinch to zoom around the fingers, double-tap to zoom in on a spot (or back out), drag to move
/// around while zoomed. Past the limits it gives a little (rubber band) and springs back.
private struct ZoomablePhoto: View {
    let media: TripMedia
    /// The page on screen. Pages that scroll away go back to fit size.
    let isActive: Bool
    @Binding var isZoomed: Bool

    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    /// Zoom state once a gesture has settled: what double-tap toggles and what the viewer is told (to block
    /// drag-down-to-close).
    @State private var zoomedIn = false
    /// Width ÷ height of the photo, so panning stops at the photo's edges rather than the screen's.
    @State private var aspect: CGFloat?
    @State private var pinchStart: (scale: CGFloat, offset: CGSize)?
    /// Offset that the pan's translation is added to. Taken afresh when a pan starts or a pinch ends mid-pan,
    /// so the photo never jumps by the distance the fingers travelled during the pinch.
    @State private var panBase: CGSize?
    /// Reset by SwiftUI however a gesture ends, also when it's cancelled and `onEnded` never runs.
    @GestureState private var pinching = false
    @GestureState private var panning = false

    private let maxScale: CGFloat = 5
    private let doubleTapScale: CGFloat = 2.5

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            AssetImageView(assetID: media.assetIdentifier,
                           fallbackData: media.imageData ?? media.thumbnailData,
                           targetSize: CGSize(width: size.width * 1.5, height: size.height * 1.5),
                           contentMode: .fit)
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(pinchGesture(in: size))
                // Only while zoomed (switched on as soon as a pinch passes 1×, so a finger left down after the pinch
                // can keep moving the photo). At fit size one-finger drags belong to paging and drag-down-to-close.
                .simultaneousGesture(panGesture(in: size), isEnabled: scale > 1.01)
                .onTapGesture(count: 2, coordinateSpace: .local) { location in toggleZoom(at: location, in: size) }
                .onChange(of: pinching) { _, active in if !active { settle(in: size) } }
                .onChange(of: panning) { _, active in if !active { endPan(nil, in: size) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)
                .accessibilityValue(zoomedIn ? "Yakınlaştırılmış" : "")
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier(isActive ? "viewer.photo" : "")
                .accessibilityZoomAction { action in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    switch action.direction {
                    case .zoomIn: zoom(to: min(maxScale, scale * 2), around: center, in: size)
                    case .zoomOut: zoom(to: scale > 2 ? scale / 2 : 1, around: center, in: size)
                    }
                }
        }
        // The whole screen, like Photos: a zoomed photo reaches under the status bar and the home indicator.
        .ignoresSafeArea()
        .onChange(of: isActive) { _, active in if !active { reset() } }
        .task(id: media.id) {
            if let id = media.assetIdentifier, let ratio = await PhotoLibrary.aspectRatio(of: id) {
                aspect = ratio
            } else if let data = media.imageData ?? media.thumbnailData {
                aspect = await ImageDecoding.aspectRatio(of: data)
            }
        }
    }

    private var accessibilityText: String {
        ["Fotoğraf", media.captureDate.map { Format.day($0) }].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Gestures

    private func pinchGesture(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinching) { _, active, _ in active = true }
            .onChanged { pinchChanged($0, in: size) }
            .onEnded { _ in settle(in: size) }
    }

    private func panGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($panning) { _, active, _ in active = true }
            .onChanged { panChanged($0, in: size) }
            .onEnded { endPan($0, in: size) }
    }

    private func pinchChanged(_ value: MagnifyGesture.Value, in size: CGSize) {
        let start = pinchStart ?? (scale, offset)
        if pinchStart == nil { pinchStart = start }
        panBase = nil
        let newScale = rubberBand(start.scale * value.magnification, lower: 1, upper: maxScale)
        // Keep the point under the fingers where it is.
        let anchor = CGSize(width: value.startLocation.x - size.width / 2, height: value.startLocation.y - size.height / 2)
        let k = newScale / start.scale
        scale = newScale
        offset = clamped(CGSize(width: anchor.width - (anchor.width - start.offset.width) * k,
                                height: anchor.height - (anchor.height - start.offset.height) * k),
                         scale: newScale, in: size)
    }

    private func panChanged(_ value: DragGesture.Value, in size: CGSize) {
        guard pinchStart == nil else { return }
        let base = panBase ?? CGSize(width: offset.width - value.translation.width,
                                     height: offset.height - value.translation.height)
        if panBase == nil { panBase = base }
        offset = rubberBanded(CGSize(width: base.width + value.translation.width,
                                     height: base.height + value.translation.height),
                              scale: scale, in: size)
    }

    /// Ends a pan: a flick glides on a little (like a scroll view; not with Reduce Motion), and an edge pulled
    /// too far springs back.
    private func endPan(_ value: DragGesture.Value?, in size: CGSize) {
        guard let base = panBase else { return }
        panBase = nil
        var target = clamped(offset, scale: scale, in: size)
        if let value, !Motion.isReduced {
            target = clamped(CGSize(width: base.width + value.predictedEndTranslation.width,
                                    height: base.height + value.predictedEndTranslation.height),
                             scale: scale, in: size)
        }
        if target != offset { withMotion(Motion.gentle) { offset = target } }
    }

    /// Ends a pinch: back inside the limits, and to fit size when it's barely zoomed.
    private func settle(in size: CGSize) {
        guard pinchStart != nil else { return }
        pinchStart = nil
        var targetScale = min(maxScale, max(1, scale))
        if targetScale < 1.05 { targetScale = 1 }
        let k = targetScale / scale
        let targetOffset = targetScale == 1 ? .zero
            : clamped(CGSize(width: offset.width * k, height: offset.height * k), scale: targetScale, in: size)
        if targetScale != scale || targetOffset != offset {
            withMotion { scale = targetScale; offset = targetOffset }
        }
        setZoomed(targetScale > 1)
    }

    private func toggleZoom(at location: CGPoint, in size: CGSize) {
        zoom(to: zoomedIn ? 1 : doubleTapScale, around: location, in: size)
    }

    /// Zooms so the content under `point` stays where it is (as far as the photo's edges allow).
    private func zoom(to target: CGFloat, around point: CGPoint, in size: CGSize) {
        let anchor = CGSize(width: point.x - size.width / 2, height: point.y - size.height / 2)
        let k = target / scale
        let targetOffset = target <= 1 ? .zero
            : clamped(CGSize(width: anchor.width - (anchor.width - offset.width) * k,
                             height: anchor.height - (anchor.height - offset.height) * k),
                      scale: target, in: size)
        pinchStart = nil
        panBase = nil
        withMotion { scale = target; offset = targetOffset }
        setZoomed(target > 1)
    }

    private func setZoomed(_ zoomed: Bool) {
        zoomedIn = zoomed
        if isActive { isZoomed = zoomed }
    }

    private func reset() {
        pinchStart = nil
        panBase = nil
        scale = 1
        offset = .zero
        zoomedIn = false
    }

    // MARK: Limits

    /// How far the photo can move each way: until its own edges (not the screen's) reach the screen's edges.
    private func limits(scale: CGFloat, in size: CGSize) -> CGSize {
        var fitted = size
        if let aspect, size.height > 0 {
            if size.width / size.height > aspect {
                fitted.width = size.height * aspect
            } else {
                fitted.height = size.width / aspect
            }
        }
        return CGSize(width: max(0, (fitted.width * scale - size.width) / 2),
                      height: max(0, (fitted.height * scale - size.height) / 2))
    }

    private func clamped(_ proposed: CGSize, scale: CGFloat, in size: CGSize) -> CGSize {
        let limit = limits(scale: scale, in: size)
        return CGSize(width: min(limit.width, max(-limit.width, proposed.width)),
                      height: min(limit.height, max(-limit.height, proposed.height)))
    }

    /// Like `clamped`, but past an edge the photo still follows the finger, with growing resistance.
    private func rubberBanded(_ proposed: CGSize, scale: CGFloat, in size: CGSize) -> CGSize {
        let limit = limits(scale: scale, in: size)
        func band(_ value: CGFloat, limit: CGFloat, dimension: CGFloat) -> CGFloat {
            let excess = abs(value) - limit
            guard excess > 0, dimension > 0 else { return value }
            let give = (1 - 1 / (excess * 0.55 / dimension + 1)) * dimension
            return (limit + give) * (value < 0 ? -1 : 1)
        }
        return CGSize(width: band(proposed.width, limit: limit.width, dimension: size.width),
                      height: band(proposed.height, limit: limit.height, dimension: size.height))
    }

    /// Scale past the limits gives way slowly, so a pinch never hits a wall.
    private func rubberBand(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        if value < lower { return lower - (lower - value) * 0.35 }
        if value > upper { return upper + (value - upper) * 0.2 }
        return value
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
