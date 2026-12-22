import SwiftUI
import UIKit

enum Theme {
    // MARK: Brand

    /// Coral. Fills, rings, tint – one primary action per screen.
    static let accent = Color.accentColor
    /// Coral as text on neutral surfaces (plain coral is too light for small text: 3:1 on white).
    static let accentText = Color(light: 0xBF3A4B, dark: 0xFF8A80)
    /// Label color on top of an accent fill (white on the light dark-mode coral is only 2.3:1).
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x3A0D12)
    /// Selected states, chips, soft washes.
    static let accentSoft = Color(light: 0xFDEDED, dark: 0x402E2E)

    // MARK: Map (neutral land so the painted places carry all the color)

    static let ocean = background
    static let land = Color(light: 0xDCDCE2, dark: 0x323236)
    static let border = background
    static let home = Color(light: 0x7DB9F5, dark: 0x5EA3E8)
    static let homeText = Color(light: 0x2A6FBF, dark: 0x7DB9F5)
    /// Wishlist ("gitmek istiyorum") places: soft lavender, drawn hatched on the map.
    static let wish = Color(light: 0xA48FEA, dark: 0x9F8CF0)
    /// Lavender strong enough for a white glyph on top.
    static let wishIcon = Color(hex: 0x8B74E0)
    static let wishText = Color(light: 0x7259D0, dark: 0xB8A8F5)
    static let wishSoft = Color(light: 0xF2EFFC, dark: 0x343044)
    /// Paint intensity by number of trips: 1, 2, 3+. In dark mode more trips = brighter, so the
    /// most-visited places stand out instead of receding.
    static let visitRamp: [Color] = [
        Color(light: 0xFDB58A, dark: 0xCF7A5C),
        Color(light: 0xFB9374, dark: 0xF07F63),
        Color(light: 0xE9586E, dark: 0xFFB0A8),
    ]

    static func fill(tripCount: Int) -> Color {
        visitRamp[min(max(tripCount, 1), visitRamp.count) - 1]
    }

    static let progressGradient = AngularGradient(
        colors: [Color(hex: 0xFFCF9E), Color(hex: 0xFB9374), Color(hex: 0xE9586E), Color(hex: 0xFFCF9E)],
        center: .center)

    static let barGradient = LinearGradient(colors: [Color(hex: 0xFFCF9E), Color(hex: 0xE9586E)],
                                            startPoint: .leading, endPoint: .trailing)

    // MARK: Surfaces – iOS grouped style (same as Settings); system colors so cards lift inside sheets.

    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    /// Tracks, placeholders, empty cells – one step below the card.
    static let placeholder = Color(light: 0xE9E9EE, dark: 0x2C2C2E)

    // MARK: Icon tiles (white glyph; every tint ≥ 3:1 against white)

    enum IconTint {
        static let coral = Color(hex: 0xF0686A)
        static let rose = Color(hex: 0xE9586E)
        static let apricot = Color(hex: 0xD9733F)
        static let lavender = Color(hex: 0x8B74E0)
        static let sky = Color(hex: 0x4A90D9)
        static let sage = Color(hex: 0x5A9E86)
        static let gray = Color(hex: 0x8E8E93)
    }

    /// Avatar backgrounds for profiles without a photo.
    static let avatarGradients: [(UInt32, UInt32)] = [
        (0xFFCF9E, 0xE9586E), (0x8EC5FC, 0x6A7FDB), (0xA8E6CF, 0x3BAF8F),
        (0xD4A5F9, 0x8E6CDB), (0xF6D365, 0xFDA085), (0x96E6A1, 0x4FB0C6),
    ]

    static func avatarGradient(_ index: Int) -> LinearGradient {
        let (a, b) = avatarGradients[abs(index) % avatarGradients.count]
        return LinearGradient(colors: [Color(hex: a), Color(hex: b)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Deterministic warm gradient used as a cover when a trip has no photos.
    static func coverGradient(for key: String) -> LinearGradient {
        let palettes: [(UInt32, UInt32)] = [
            (0xFFCF9E, 0xE9586E), (0xFDB58A, 0xD9733F), (0xF9C5C0, 0xE9586E),
            (0xFFD8A8, 0xFB9374), (0xF4B6C2, 0xC85A7C), (0xFAD0A0, 0xE07A5F),
        ]
        let hash = key.unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) }
        let (a, b) = palettes[abs(hash) % palettes.count]
        return LinearGradient(colors: [Color(hex: a), Color(hex: b)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Three type voices: serif for memories (places, trip titles, notes), rounded for numbers, SF for the rest.
extension View {
    /// The hero title voice. Display-size text stops growing at Accessibility 1: beyond that a long Turkish
    /// word ("fotoğraflarından") no longer fits the width and SwiftUI breaks it mid-word.
    func heroTitleStyle() -> some View {
        font(.heroTitle).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension Font {
    // System font only (SF): hierarchy comes from size and weight, never from a second typeface.
    /// Trip / region / welcome hero title.
    static let heroTitle = Font.system(.largeTitle, weight: .bold)
    /// Sheet and profile names.
    static let placeTitle = Font.system(.title2, weight: .bold)
    /// Row titles for places and trips.
    static let rowTitle = Font.system(.headline)
    /// Numbers in tiles and counters (pair with `.monospacedDigit()` where they change).
    static func number(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .system(style, weight: weight)
    }
}

extension String {
    /// Locale-correct Turkish uppercasing ("i" → "İ").
    var trUppercased: String { uppercased(with: Format.locale) }
}

// `nonisolated`: SwiftUI may resolve colors on its async render thread during animations. With the
// app's default MainActor isolation the dynamic-provider closure would be MainActor-bound and trap there.
nonisolated extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

nonisolated extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    init(light: UInt32, dark: UInt32) {
        let light = UIColor(hex: light)
        let dark = UIColor(hex: dark)
        self.init(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }
}

// MARK: - Formatting

enum Format {
    static let locale = Locale(identifier: "tr_TR")

    private static let intervalFormatter: DateIntervalFormatter = {
        let f = DateIntervalFormatter()
        f.locale = locale
        f.dateStyle = .long
        f.timeStyle = .none
        return f
    }()

    private static let shortIntervalFormatter: DateIntervalFormatter = {
        let f = DateIntervalFormatter()
        f.locale = locale
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    /// "12–15 Ağustos 2025"
    static func dateRange(_ start: Date, _ end: Date, short: Bool = false) -> String {
        (short ? shortIntervalFormatter : intervalFormatter).string(from: start, to: max(start, end))
    }

    /// "Ağustos 2025"
    static func monthYear(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year().locale(locale))
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year().locale(locale))
    }

    /// "%28" (Turkish puts the sign first)
    static func percent(_ fraction: Double) -> String {
        let value = fraction * 100
        let digits = value > 0 && value < 1 ? 1 : 0
        return "%" + value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    static func number(_ n: Int) -> String { n.formatted(.number.locale(locale)) }

    /// "2,6 milyon km²" / "783.562 km²"
    static func area(_ km2: Double) -> String {
        if km2 >= 1_000_000 {
            return (km2 / 1_000_000).formatted(.number.precision(.fractionLength(1)).locale(locale)) + " milyon km²"
        }
        return number(Int(km2.rounded())) + " km²"
    }

    /// Turkish accusative for proper names, with vowel harmony: Marmara'yı, Ege'yi, Akdeniz'i, Doğu Anadolu'yu.
    static func accusative(_ name: String) -> String {
        let vowels: Set<Character> = ["a", "e", "ı", "i", "o", "ö", "u", "ü"]
        let lower = name.lowercased(with: locale)
        guard let lastVowel = lower.last(where: { vowels.contains($0) }), let lastChar = lower.last else { return name }
        let suffix: String = switch lastVowel {
        case "a", "ı": "ı"
        case "e", "i": "i"
        case "o", "u": "u"
        default: "ü"
        }
        return "\(name)'\(vowels.contains(lastChar) ? "y" : "")\(suffix)"
    }

    static func autoTitle(place: String, start: Date) -> String {
        "\(place) · \(monthYear(start))"
    }
}

extension String {
    /// Turkish-aware search key: "İstanbul", "istanbul" and "ISTANBUL" all match; "Muğla" matches "mugla".
    var searchKey: String {
        var s = self
        for (from, to) in [("İ", "i"), ("I", "i"), ("ı", "i")] { s = s.replacingOccurrences(of: from, with: to) }
        return s.lowercased().folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    func turkishCompare(_ other: String) -> ComparisonResult {
        compare(other, options: [.caseInsensitive], range: nil, locale: Format.locale)
    }
}
