#if DEBUG
import Foundation
import SwiftData
import TripCore
import UIKit

/// Sample trips for previews, screenshots and manual testing (`-seedDemoData`).
enum DemoData {
    private struct Sample {
        let pack: String
        let region: String
        let start: String
        let days: Int
        let title: String
        let notes: String
    }

    private static let samples: [Sample] = [
        .init(pack: "turkey", region: "TR-35", start: "2025-08-12", days: 4, title: "",
              notes: "Kordon'da gün batımı, Alaçatı'da bir gün. Boyoz ve gevrek şart!"),
        .init(pack: "turkey", region: "TR-35", start: "2024-04-20", days: 2, title: "Şirince kaçamağı", notes: ""),
        .init(pack: "turkey", region: "TR-07", start: "2024-07-03", days: 6, title: "Kaş & Kalkan",
              notes: "Kaputaş plajı, Kaş'ta dalış. Meis'e feribot."),
        .init(pack: "turkey", region: "TR-50", start: "2024-10-11", days: 3, title: "Kapadokya balonları",
              notes: "Sabah 5'te kalkıp balonları izledik. Ihlara vadisi yürüyüşü."),
        .init(pack: "turkey", region: "TR-48", start: "2022-07-15", days: 7, title: "Bodrum", notes: ""),
        .init(pack: "turkey", region: "TR-48", start: "2023-08-01", days: 5, title: "Fethiye & Ölüdeniz", notes: ""),
        .init(pack: "turkey", region: "TR-48", start: "2025-06-20", days: 4, title: "Datça", notes: "Knidos'ta gün batımı."),
        .init(pack: "turkey", region: "TR-61", start: "2025-06-02", days: 3, title: "Uzungöl", notes: ""),
        .init(pack: "turkey", region: "TR-53", start: "2025-06-05", days: 2, title: "Ayder yaylası", notes: "Çay bahçeleri!"),
        .init(pack: "turkey", region: "TR-06", start: "2025-03-14", days: 2, title: "", notes: ""),
        .init(pack: "turkey", region: "TR-26", start: "2025-03-16", days: 1, title: "Odunpazarı", notes: ""),
        .init(pack: "turkey", region: "TR-16", start: "2023-02-10", days: 2, title: "Uludağ", notes: ""),
        .init(pack: "turkey", region: "TR-17", start: "2024-05-18", days: 2, title: "Truva & Assos", notes: ""),
        .init(pack: "turkey", region: "TR-47", start: "2025-10-04", days: 3, title: "Mardin", notes: "Taş evler, Midyat."),
        .init(pack: "turkey", region: "TR-27", start: "2025-10-07", days: 2, title: "Gaziantep lezzet turu", notes: ""),
        .init(pack: "turkey", region: "TR-22", start: "2023-11-04", days: 1, title: "Edirne", notes: ""),
        .init(pack: "turkey", region: "TR-41", start: "2024-01-13", days: 1, title: "Kartepe", notes: ""),
        .init(pack: "world", region: "FRA", start: "2024-09-05", days: 5, title: "Paris", notes: ""),
        .init(pack: "world", region: "ITA", start: "2023-05-12", days: 6, title: "Roma & Floransa", notes: ""),
        .init(pack: "world", region: "GRC", start: "2025-09-10", days: 4, title: "Atina", notes: ""),
        .init(pack: "world", region: "JPN", start: "2025-04-01", days: 10, title: "Tokyo & Kyoto", notes: "Sakura zamanı 🌸"),
        .init(pack: "world", region: "DEU", start: "2022-12-10", days: 4, title: "Berlin", notes: ""),
    ]

    static func seed(into context: ModelContext, appState: AppState) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let home = RegionRef(packID: "turkey", regionID: "TR-34")
        appState.homeRegionKey = home.key
        context.markVisited(home)
        for sample in samples {
            guard let start = formatter.date(from: sample.start) else { continue }
            let ref = RegionRef(packID: sample.pack, regionID: sample.region)
            let region = context.markVisited(ref, at: start)
            let end = Calendar.current.date(byAdding: .day, value: sample.days - 1, to: start) ?? start
            let trip = Trip(title: sample.title, startDate: start, endDate: end, notes: sample.notes)
            context.insert(trip)
            trip.region = region
        }
        // Wishlist: some still dreams, two already came true (Kapadokya, Japonya).
        let wishes: [(String, String, Int)] = [
            ("turkey", "TR-36", 3), ("turkey", "TR-65", 20), ("turkey", "TR-08", 40), ("turkey", "TR-50", 400),
            ("world", "ISL", 10), ("world", "PER", 60), ("world", "MAR", 90), ("world", "JPN", 500),
        ]
        for (pack, region, daysAgo) in wishes {
            let ref = RegionRef(packID: pack, regionID: region)
            guard context.wish(for: ref) == nil else { continue }
            context.insert(WishlistItem(ref: ref, addedAt: .now.addingTimeInterval(-Double(daysAgo) * 86400)))
        }
        if LaunchOptions.seedPhotos { attachTestPhotos(into: context) }
        try? context.save()
    }

    /// `-seedPhotos`: three drawn photos (landscape, portrait, square) on "Mardin", the trip `-openTrip` opens.
    /// Stored as image data, so the photo viewer can be tested without anything in the photo library; a numbered
    /// grid shows every zoom and pan in a screen recording.
    private static func attachTestPhotos(into context: ModelContext) {
        let descriptor = FetchDescriptor<Trip>(predicate: #Predicate { $0.title == "Mardin" })
        guard let trip = try? context.fetch(descriptor).first else { return }
        let sizes = [CGSize(width: 1600, height: 1200), CGSize(width: 1200, height: 1600), CGSize(width: 1400, height: 1400)]
        let hues: [CGFloat] = [0.55, 0.08, 0.33]
        for (i, size) in sizes.enumerated() {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor(hue: hues[i], saturation: 0.35, brightness: 0.95, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                UIColor(white: 0, alpha: 0.25).setStroke()
                let step: CGFloat = 100
                for x in stride(from: 0, through: size.width, by: step) {
                    ctx.cgContext.move(to: CGPoint(x: x, y: 0)); ctx.cgContext.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: 0, through: size.height, by: step) {
                    ctx.cgContext.move(to: CGPoint(x: 0, y: y)); ctx.cgContext.addLine(to: CGPoint(x: size.width, y: y))
                }
                ctx.cgContext.setLineWidth(3)
                ctx.cgContext.strokePath()
                let label = NSAttributedString(string: "\(i + 1)", attributes: [
                    .font: UIFont.systemFont(ofSize: 420, weight: .bold), .foregroundColor: UIColor(white: 0, alpha: 0.55),
                ])
                let labelSize = label.size()
                label.draw(at: CGPoint(x: (size.width - labelSize.width) / 2, y: (size.height - labelSize.height) / 2))
            }
            let day = Calendar.current.date(byAdding: .day, value: i, to: trip.startDate) ?? trip.startDate
            let media = TripMedia(assetIdentifier: nil, kind: .photo, captureDate: day, location: nil,
                                  imageData: image.jpegData(compressionQuality: 0.8))
            media.thumbnailData = image.preparingThumbnail(of: CGSize(width: 240, height: 240 * size.height / size.width))?
                .jpegData(compressionQuality: 0.7)
            context.insert(media)
            media.trip = trip
        }
    }

    /// Trips over `years` years ending this year, 1–3 a year in varying months; with 6+ years the two years in
    /// the middle stay empty, like a real library with a gap.
    static func seedHistory(into context: ModelContext, years: Int) {
        let calendar = Calendar.current
        let thisYear = calendar.component(.year, from: .now)
        let provinces = ["TR-35", "TR-07", "TR-48", "TR-50", "TR-61", "TR-16", "TR-17", "TR-47", "TR-27", "TR-22", "TR-06", "TR-53"]
        var pick = 0
        for offset in 0..<max(years, 1) {
            let year = thisYear - offset
            if years >= 6, offset == years / 2 || offset == years / 2 + 1 { continue }
            for k in 0..<(1 + (year % 3)) {
                let month = 1 + (year * 5 + k * 4) % 12
                guard let start = calendar.date(from: DateComponents(year: year, month: month, day: 3 + k * 7)),
                      start < .now else { continue }
                let ref = RegionRef(packID: "turkey", regionID: provinces[pick % provinces.count])
                pick += 1
                let region = context.markVisited(ref, at: start)
                let end = calendar.date(byAdding: .day, value: 2, to: start) ?? start
                let trip = Trip(title: "", startDate: start, endDate: end, notes: "")
                context.insert(trip)
                trip.region = region
            }
        }
        try? context.save()
    }
}
#endif
