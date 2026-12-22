import SwiftUI
import TripCore

/// Draws a map pack with `Canvas`. Geometry lives in unit space; pinch/pan only changes the transform,
/// so borders stay crisp at every zoom level and nothing is re-tessellated while gesturing.
struct MapCanvasView: View {
    let map: RenderableMap
    /// Fill per region ID; regions not in the dictionary use `Theme.land`.
    let fills: [String: Color]
    /// Wishlist places: drawn with lavender stripes ("not yet, but soon").
    var hatched: Set<String> = []
    var selectedID: String?
    /// Region to "pop" when it gets painted.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var paintEvent: PaintEvent?
    var onPaintConsumed: () -> Void = {}
    var onTap: (String) -> Void

    private let maxZoom: CGFloat = 12

    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var pinchStart: (zoom: CGFloat, offset: CGSize)?
    /// Offset that the drag's translation is added to. Taken afresh when a drag starts or a pinch ends with a
    /// finger still down, so the map doesn't jump by the distance the fingers moved during the pinch.
    @State private var dragBase: CGSize?
    /// Reset by SwiftUI however a gesture ends, also when it's cancelled and `onEnded` never runs.
    @GestureState private var pinching = false
    @GestureState private var dragging = false
    @State private var painting: (index: Int, start: Date)?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            TimelineView(.animation(paused: painting == nil)) { timeline in
                Canvas { ctx, canvasSize in
                    draw(in: &ctx, size: canvasSize, now: timeline.date)
                }
            }
            // Soft edges: when zoomed in, the map fades out instead of being cut off hard under the header.
            .mask { EdgeFadeMask(vertical: 22, horizontal: 8) }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in handleTap(at: value.location, size: size) })
            .simultaneousGesture(magnifyGesture(size: size))
            .simultaneousGesture(dragGesture(size: size))
            .overlay(alignment: .topTrailing) {
                ZStack {
                    if zoom > 1.05 {
                        Button {
                            withMotion(Motion.gentle) { zoom = 1; offset = .zero }
                        } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.subheadline.weight(.semibold))
                                .padding(10)
                                .background(.regularMaterial, in: Circle())
                        }
                        .padding(12)
                        .motionTransition(.scale(scale: 0.6).combined(with: .opacity))
                        .accessibilityLabel("Yakınlaştırmayı sıfırla")
                    }
                }
                // Zoom changes come from the pinch (no transaction), so the button's appearance animates here.
                .motionAnimation(Motion.quick, value: zoom > 1.05)
            }
            .onChange(of: pinching) { _, active in if !active { pinchStart = nil } }
            .onChange(of: dragging) { _, active in if !active { endDrag() } }
            .onChange(of: paintEvent) { _, event in startPainting(event) }
            .onAppear {
                #if DEBUG
                if let initial = LaunchOptions.mapZoom, zoom == 1 {
                    zoom = min(maxZoom, max(1, initial))
                    offset = clampedOffset(CGSize(width: size.width * 0.35, height: size.height * 0.2), size: size, zoom: zoom)
                }
                #endif
                startPainting(paintEvent)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(map.pack.name) haritası")
        .accessibilityIdentifier("map.canvas")
    }

    // MARK: Transform

    /// Unit space → view space for the current zoom/pan.
    private func transform(for size: CGSize) -> CGAffineTransform {
        let aspect = CGFloat(map.projected.aspectRatio)
        let base = min(size.width / aspect, size.height) * 0.92
        let origin = CGPoint(x: (size.width - aspect * base) / 2, y: (size.height - base) / 2)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        // view = center + offset + (origin + u * base - center) * zoom
        return CGAffineTransform.identity
            .translatedBy(x: center.x + offset.width, y: center.y + offset.height)
            .scaledBy(x: zoom, y: zoom)
            .translatedBy(x: origin.x - center.x, y: origin.y - center.y)
            .scaledBy(x: base, y: base)
    }

    private func clampedOffset(_ proposed: CGSize, size: CGSize, zoom: CGFloat) -> CGSize {
        let aspect = CGFloat(map.projected.aspectRatio)
        let base = min(size.width / aspect, size.height) * 0.92
        let maxX = max(0, (aspect * base * zoom - size.width) / 2) + size.width * 0.2
        let maxY = max(0, (base * zoom - size.height) / 2) + size.height * 0.2
        return CGSize(width: min(maxX, max(-maxX, proposed.width)), height: min(maxY, max(-maxY, proposed.height)))
    }

    // MARK: Drawing

    private func draw(in ctx: inout GraphicsContext, size: CGSize, now: Date) {
        let t = transform(for: size)
        let scale = t.a // uniform
        var mapCtx = ctx
        mapCtx.concatenate(t)

        let regions = map.projected.regions
        let paintProgress = painting.map { min(1, now.timeIntervalSince($0.start) / 0.9) }
        // Zoomed in, most regions are off screen: skip them (the visible rect in unit space, with a margin).
        let visible = CGRect(origin: .zero, size: size).insetBy(dx: -8, dy: -8).applying(t.inverted())

        for (i, region) in regions.enumerated() {
            guard map.rects[i].intersects(visible) || painting?.index == i else { continue }
            let fill = fills[region.id] ?? Theme.land
            if let painting, painting.index == i, let p = paintProgress {
                // Pop: grow slightly and settle back while the color fades in.
                let k = reduceMotion ? 1 : 1 + 0.18 * sin(p * .pi)
                let c = CGPoint(x: region.bounds.minX + region.bounds.width / 2, y: region.bounds.minY + region.bounds.height / 2)
                let pop = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: k, y: k).translatedBy(x: -c.x, y: -c.y)
                mapCtx.fill(map.paths[i], with: .color(Theme.land), style: FillStyle(eoFill: true))
                var popCtx = mapCtx
                popCtx.opacity = 0.35 + 0.65 * p
                popCtx.fill(map.paths[i].applying(pop), with: .color(fill), style: FillStyle(eoFill: true))
            } else {
                mapCtx.fill(map.paths[i], with: .color(fill), style: FillStyle(eoFill: true))
            }
        }

        drawWishes(in: &mapCtx, scale: scale, visible: visible)

        let hairline = 0.9 / scale
        for (i, path) in map.paths.enumerated() where map.rects[i].intersects(visible) {
            mapCtx.stroke(path, with: .color(Theme.border), lineWidth: hairline)
        }

        if !reduceMotion, let painting, let p = paintProgress, p < 1 {
            var glow = mapCtx
            glow.opacity = 1 - p
            glow.stroke(map.paths[painting.index], with: .color(Theme.accent), lineWidth: (2 + 10 * p) / scale)
        }

        if let selectedID, let i = map.indexByID[selectedID] {
            mapCtx.stroke(map.paths[i], with: .color(.primary.opacity(0.85)),
                          style: StrokeStyle(lineWidth: 2.2 / scale, lineJoin: .round))
        }

        drawLabels(in: &ctx, transform: t, scale: scale)
    }

    /// Light lavender wash plus diagonal stripes, clipped to each wished region. Stripe spacing and width are
    /// fixed in screen points, so the pattern looks the same at every zoom level.
    private func drawWishes(in ctx: inout GraphicsContext, scale: CGFloat, visible: CGRect) {
        guard !hatched.isEmpty else { return }
        let spacing = 5.5 / scale
        for id in hatched {
            guard let i = map.indexByID[id], map.rects[i].intersects(visible) else { continue }
            let path = map.paths[i]
            let b = map.projected.regions[i].bounds
            var layer = ctx
            layer.clip(to: path, style: FillStyle(eoFill: true))
            layer.fill(path, with: .color(Theme.wish.opacity(0.28)), style: FillStyle(eoFill: true))
            var stripes = Path()
            let width = CGFloat(b.width), height = CGFloat(b.height)
            var x = CGFloat(b.minX) - height
            var count = 0
            while x < CGFloat(b.minX) + width, count < 1500 {
                stripes.move(to: CGPoint(x: x, y: CGFloat(b.minY) + height))
                stripes.addLine(to: CGPoint(x: x + height, y: CGFloat(b.minY)))
                x += spacing
                count += 1
            }
            layer.stroke(stripes, with: .color(Theme.wish.opacity(0.85)), lineWidth: 1.3 / scale)
        }
    }

    private func drawLabels(in ctx: inout GraphicsContext, transform t: CGAffineTransform, scale: CGFloat) {
        let isWorld = map.pack.parentRegionID == nil
        let minSize: CGFloat = isWorld ? 90 : 52
        // Labels are centered on their point; one whose center is this far off screen can't show.
        let visible = ctx.clipBoundingRect.insetBy(dx: -120, dy: -30)
        for region in map.projected.regions where CGFloat(region.size) * scale >= minSize {
            let point = CGPoint(x: region.label.x, y: region.label.y).applying(t)
            guard visible.contains(point), let name = map.pack.region(region.id)?.name else { continue }
            let screenWidth = CGFloat(region.mainBounds.width) * scale
            let fontSize = min(isWorld ? 11 : 13, 8 + CGFloat(region.size) * scale / 40)
            let resolved = ctx.resolve(
                Text(name)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.62)))
            // Only label regions wide enough to hold their name.
            guard resolved.measure(in: CGSize(width: 1000, height: 100)).width <= screenWidth * 0.8 else { continue }
            ctx.draw(resolved, at: point)
        }
    }

    // MARK: Interaction

    private func handleTap(at location: CGPoint, size: CGSize) {
        let t = transform(for: size)
        let u = location.applying(t.inverted())
        let tolerance = 10 / t.a // ~10pt
        if let id = map.projected.hitTest(x: u.x, y: u.y, tolerance: tolerance) {
            UISelectionFeedbackGenerator().selectionChanged()
            onTap(id)
        }
    }

    private func magnifyGesture(size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinching) { _, active, _ in active = true }
            .onChanged { value in
                let start = pinchStart ?? (zoom, offset)
                if pinchStart == nil { pinchStart = start }
                dragBase = nil
                let newZoom = min(maxZoom, max(1, start.zoom * value.magnification))
                // Keep the point under the fingers fixed.
                let k = newZoom / start.zoom
                let anchor = CGSize(width: value.startLocation.x - size.width / 2, height: value.startLocation.y - size.height / 2)
                let proposed = CGSize(width: anchor.width - (anchor.width - start.offset.width) * k,
                                      height: anchor.height - (anchor.height - start.offset.height) * k)
                zoom = newZoom
                offset = clampedOffset(proposed, size: size, zoom: newZoom)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                guard pinchStart == nil else { return }
                let base = dragBase ?? CGSize(width: offset.width - value.translation.width,
                                              height: offset.height - value.translation.height)
                if dragBase == nil { dragBase = base }
                offset = clampedOffset(CGSize(width: base.width + value.translation.width,
                                              height: base.height + value.translation.height),
                                       size: size, zoom: zoom)
            }
            .onEnded { _ in endDrag() }
    }

    private func endDrag() {
        dragBase = nil
        if zoom <= 1.01, offset != .zero { withMotion { offset = .zero } }
    }

    private func startPainting(_ event: PaintEvent?) {
        guard let event, event.ref.packID == map.pack.id, let index = map.indexByID[event.ref.regionID] else { return }
        onPaintConsumed()
        painting = (index, .now)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            try? await Task.sleep(for: .seconds(1))
            painting = nil
        }
    }
}
