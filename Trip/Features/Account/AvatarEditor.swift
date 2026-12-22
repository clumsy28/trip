import PhotosUI
import SwiftUI

/// Edits the profile picture as a draft: emoji (or initials) on a color, or a photo framed in a circle.
/// Nothing is written until "Kaydet", so cancelling never leaves a stray photo file behind.
struct AvatarEditorSheet: View {
    enum Mode: Hashable { case emoji, photo }

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    private let original: UserProfile
    /// What the profile shows now (a photo file that can no longer be read counts as no photo).
    private let originalMode: Mode
    @State private var mode: Mode
    @State private var emoji: String?
    @State private var colorIndex: Int
    @State private var photo: UIImage?
    @State private var photoChanged = false

    @State private var showPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var cropItem: CropItem?
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var confirmDiscard = false

    init(profile: UserProfile) {
        original = profile
        let current = profile.photo
        originalMode = current == nil ? .emoji : .photo
        _mode = State(initialValue: originalMode)
        _emoji = State(initialValue: profile.emoji)
        _colorIndex = State(initialValue: profile.colorIndex)
        _photo = State(initialValue: current)
    }

    private var hasChanges: Bool {
        mode != originalMode || emoji != original.emoji
            || colorIndex != original.colorIndex || photoChanged
    }

    private var canSave: Bool { hasChanges && (mode == .emoji || photo != nil) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    preview
                    Picker("Profil resmi türü", selection: $mode.animation(Motion.resolve(Motion.standard))) {
                        Text("Emoji").tag(Mode.emoji)
                        Text("Fotoğraf").tag(Mode.photo)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("avatar.mode")

                    switch mode {
                    case .emoji: emojiChoices.transition(.opacity)
                    case .photo: photoChoices.transition(.opacity)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Profil resmi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        if hasChanges { confirmDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                        .accessibilityIdentifier("avatar.save")
                }
            }
            .confirmationDialog("Değişiklikler kaydedilmedi", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Kaydetmeden çık", role: .destructive) { dismiss() }
                Button("Düzenlemeye devam et", role: .cancel) {}
            }
            .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await load(item) }
            }
            .fullScreenCover(item: $cropItem) { item in
                // Its own navigation bar: the system places it below the status bar on every presentation.
                NavigationStack {
                    AvatarCropView(image: item.image) { cropped in
                        withMotion {
                            photo = cropped
                            photoChanged = true
                            mode = .photo
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .presentationBackground(Theme.background)
    }

    // MARK: Preview

    private var preview: some View {
        var draft = original
        draft.emoji = emoji
        draft.colorIndex = colorIndex
        draft.photoFile = nil
        return ZStack {
            if mode == .photo && photo == nil {
                Circle()
                    .fill(Theme.placeholder)
                    .overlay {
                        Image(systemName: isLoading ? "hourglass" : "photo")
                            .font(.system(size: 40, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 132, height: 132)
            } else {
                AvatarView(profile: draft, size: 132, previewPhoto: mode == .photo ? photo : nil)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityElement()
        .accessibilityLabel("Önizleme")
    }

    // MARK: Emoji

    private var emojiChoices: some View {
        VStack(alignment: .leading, spacing: 20) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 12) {
                emojiButton(nil)
                ForEach(UserProfile.emojiChoices, id: \.self) { emojiButton($0) }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Arka plan")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(Theme.avatarGradients.indices, id: \.self) { i in
                        Button {
                            withMotion(Motion.quick) { colorIndex = i }
                        } label: {
                            Circle()
                                .fill(Theme.avatarGradient(i))
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if colorIndex == i {
                                        Image(systemName: "checkmark")
                                            .font(.footnote.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Renk \(i + 1)")
                        .accessibilityAddTraits(colorIndex == i ? .isSelected : [])
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func emojiButton(_ value: String?) -> some View {
        let selected = emoji == value
        return Button {
            withMotion(Motion.quick) { emoji = value }
        } label: {
            Group {
                if let value {
                    Text(value).font(.title2)
                } else {
                    Text(original.initials.isEmpty ? "Aa" : original.initials)
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 52, height: 52)
            .background(Theme.placeholder, in: Circle())
            .overlay { Circle().strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2.5) }
            .frame(maxWidth: .infinity)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value ?? "Baş harfler")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Photo

    @ViewBuilder
    private var photoChoices: some View {
        VStack(spacing: 12) {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Fotoğraf hazırlanıyor…").foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if photo == nil {
                Button {
                    showPicker = true
                } label: {
                    Label("Galeriden fotoğraf seç", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("avatar.pickPhoto")
                Text(loadFailed
                     ? "Bu fotoğraf açılamadı. Başka bir tane dene."
                     : "Seçtikten sonra daire içinde kaydırıp yakınlaştırarak yerleştirebilirsin.")
                    .font(.footnote)
                    .foregroundStyle(loadFailed ? Theme.accentText : .secondary)
                    .multilineTextAlignment(.center)
            } else {
                VStack(spacing: 0) {
                    Button {
                        showPicker = true
                    } label: {
                        SettingsRow(title: "Başka fotoğraf seç", icon: "photo.on.rectangle", tint: Theme.IconTint.sage)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("avatar.pickPhoto")
                    Divider().padding(.leading, 41)
                    Button(role: .destructive) {
                        withMotion {
                            photo = nil
                            photoChanged = original.photoFile != nil
                            mode = .emoji
                        }
                    } label: {
                        SettingsRow(title: "Fotoğrafı kaldır", icon: "trash.fill", tint: Theme.IconTint.rose)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .tint(.red)
                    .accessibilityIdentifier("avatar.removePhoto")
                }
                .padding(.horizontal, 16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        withMotion {
            isLoading = true
            loadFailed = false
        }
        defer {
            withMotion { isLoading = false }
            pickerItem = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data)?.normalizedForCropping() else {
            withMotion { loadFailed = true }
            return
        }
        cropItem = CropItem(image: image)
    }

    // MARK: Save

    private func save() {
        guard var profile = app.profile else { return dismiss() }
        let oldFile = profile.photoFile
        profile.emoji = emoji
        profile.colorIndex = colorIndex
        switch mode {
        case .emoji:
            profile.photoFile = nil
            withMotion { app.profile = profile }
            ProfilePhotoStore.delete(named: oldFile)
        case .photo:
            if photoChanged, let photo {
                guard let file = ProfilePhotoStore.save(photo) else { return }
                profile.photoFile = file
                withMotion { app.profile = profile }
                if oldFile != file { ProfilePhotoStore.delete(named: oldFile) }
            } else {
                withMotion { app.profile = profile }
            }
        }
        dismiss()
    }
}

private struct CropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Full-screen "Taşı ve ölçekle": drag and pinch the photo under a circle; the circle is always covered.
/// Returns a 600 × 600 square of what is inside the circle.
struct AvatarCropView: View {
    let image: UIImage
    let onChoose: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var zoomAtStart: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetAtStart: CGSize = .zero
    @State private var layout = CropLayout(side: 1, base: 1)

    private static let maxZoom: CGFloat = 5

    struct CropLayout: Equatable {
        var side: CGFloat
        var base: CGFloat
    }

    var body: some View {
        GeometryReader { geo in
            let side = max(1, min(geo.size.width - 40, geo.size.height - 40))
            let base = max(side / image.size.width, side / image.size.height)
            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: image.size.width * base * zoom, height: image.size.height * base * zoom)
                    .offset(offset)
                    .accessibilityHidden(true)
                CircleHole(diameter: side)
                    .fill(.black.opacity(0.62), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                Circle()
                    .strokeBorder(.white.opacity(0.8), lineWidth: 1)
                    .frame(width: side, height: side)
                    .allowsHitTesting(false)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = clamped(CGSize(width: offsetAtStart.width + value.translation.width,
                                                height: offsetAtStart.height + value.translation.height),
                                         side: side, base: base, zoom: zoom)
                    }
                    .onEnded { _ in offsetAtStart = offset }
                    .simultaneously(with: MagnifyGesture()
                        .onChanged { value in
                            zoom = min(max(zoomAtStart * value.magnification, 1), Self.maxZoom)
                            offset = clamped(offset, side: side, base: base, zoom: zoom)
                        }
                        .onEnded { _ in
                            zoomAtStart = zoom
                            offsetAtStart = offset
                        })
            )
            .onTapGesture(count: 2) {
                withMotion { setZoom(zoom > 1.01 ? 1 : 2) }
            }
            .onAppear { layout = CropLayout(side: side, base: base) }
            .onChange(of: CropLayout(side: side, base: base)) { _, new in
                layout = new
                offset = clamped(offset, side: new.side, base: new.base, zoom: zoom)
                offsetAtStart = offset
            }
        }
        .background(Color.black.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Text("İki parmakla yakınlaştır, sürükleyerek yerleştir.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
        }
        .navigationTitle("Taşı ve ölçekle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Vazgeç") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Seç") {
                    onChoose(cropped(side: layout.side, base: layout.base))
                    dismiss()
                }
                .fontWeight(.semibold)
                .accessibilityIdentifier("avatar.cropChoose")
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityAction(named: "Yakınlaştır") { setZoom(zoom * 1.5) }
        .accessibilityAction(named: "Uzaklaştır") { setZoom(zoom / 1.5) }
    }

    private func setZoom(_ value: CGFloat) {
        zoom = min(max(value, 1), Self.maxZoom)
        zoomAtStart = zoom
        offset = clamped(offset, side: layout.side, base: layout.base, zoom: zoom)
        offsetAtStart = offset
    }

    /// Keeps the photo covering the whole circle.
    private func clamped(_ proposed: CGSize, side: CGFloat, base: CGFloat, zoom: CGFloat) -> CGSize {
        let maxX = max(0, (image.size.width * base * zoom - side) / 2)
        let maxY = max(0, (image.size.height * base * zoom - side) / 2)
        return CGSize(width: min(max(proposed.width, -maxX), maxX), height: min(max(proposed.height, -maxY), maxY))
    }

    /// The square of the photo that sits inside the circle, rendered at 600 × 600.
    private func cropped(side: CGFloat, base: CGFloat) -> UIImage {
        let scale = base * zoom
        let length = side / scale
        let origin = CGPoint(x: image.size.width / 2 - offset.width / scale - length / 2,
                             y: image.size.height / 2 - offset.height / scale - length / 2)
        let output: CGFloat = 600
        let k = output / length
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: output, height: output), format: format).image { _ in
            image.draw(in: CGRect(x: -origin.x * k, y: -origin.y * k, width: image.size.width * k, height: image.size.height * k))
        }
    }
}

/// The whole rect minus a centered circle (fill with `eoFill`): dims everything outside the crop circle.
private nonisolated struct CircleHole: Shape {
    let diameter: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addEllipse(in: CGRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2, width: diameter, height: diameter))
        return path
    }
}

extension UIImage {
    /// Upright (EXIF orientation applied), scale 1 and at most 2048 px on the long side, so that `size` is in
    /// pixels and cropping math stays simple.
    func normalizedForCropping(maxPixel: CGFloat = 2048) -> UIImage {
        let pixelWidth = size.width * scale
        let pixelHeight = size.height * scale
        let factor = min(1, maxPixel / max(pixelWidth, pixelHeight))
        let target = CGSize(width: (pixelWidth * factor).rounded(), height: (pixelHeight * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
