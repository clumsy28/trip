import SwiftData
import SwiftUI
import TripCore

struct StatsScreen: View {
    @Environment(AppState.self) private var app
    @Environment(MapPackStore.self) private var store
    @Query private var marks: [VisitedRegion]
    @Query private var wishes: [WishlistItem]
    @Query(sort: \Trip.startDate) private var trips: [Trip]
    @State private var byArea = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        @Bindable var app = app
        let pack = store.pack(app.selectedPackID) ?? store.packs[0]
        let visited = ProgressCalculator.effectiveVisited(in: pack, marks: marks.map(\.ref), allPacks: store.packs)
        let progress = ProgressCalculator.progress(of: pack, visited: visited)
        let stats = TripStats(trips: trips.compactMap { trip in
            trip.regionRef.map {
                TripSummary(region: $0, regionName: store.name(of: $0), start: trip.startDate, end: trip.endDate,
                            mediaCount: trip.media?.count ?? 0)
            }
        })

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Harita", selection: $app.selectedPackID.animation()) {
                        ForEach(store.packs) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.segmented)

                    heroCard(pack: pack, progress: progress)
                    groupCard(pack: pack, progress: progress)

                    if stats.totalTrips > 0 {
                        highlights(stats)
                        TripCalendarCard(stats: stats, trips: trips)
                            // 14 columns can't grow with accessibility text sizes; cap the card's type size.
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    } else {
                        if !wishes.isEmpty { wishTile.frame(maxWidth: .infinity) }
                        ContentUnavailableView("Grafikler seni bekliyor",
                                               systemImage: "chart.bar.xaxis",
                                               description: Text("İlk gezini eklediğinde burada gezi takvimini ve en çok gittiğin yerleri göreceksin."))
                            .card()
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("İstatistik")
        }
    }

    // MARK: Cards

    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 34

    private func heroCard(pack: MapPack, progress: PackProgress) -> some View {
        let fraction = byArea ? progress.areaFraction : progress.fraction
        let remaining = progress.total - progress.visited
        // Ring beside the text normally; stacked for accessibility text sizes so nothing pushes past the screen.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
        return layout {
            ZStack {
                ProgressRing(fraction: fraction, lineWidth: 14)
                PercentText(fraction: fraction, size: heroSize)
            }
            .frame(width: 128, height: 128)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(pack.name): \(Format.percent(fraction)) \(byArea ? "yüzölçümü" : "")")

            VStack(alignment: .leading, spacing: 4) {
                if byArea {
                    Text("\(Format.area(progress.visitedAreaKm2)) gezdin")
                        .font(.title3.weight(.semibold))
                    Text("Toplam \(Format.area(progress.totalAreaKm2))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(progress.visited) \(pack.unitName) gezdin")
                        .font(.title3.weight(.semibold))
                    Text(remaining > 0 ? "\(remaining) \(pack.unitName) daha seni bekliyor" : "Hepsini gezdin!")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Menu {
                    Picker("Ölçü", selection: $byArea.animation(.snappy)) {
                        Text("\(pack.unitName.capitalized(with: Format.locale)) sayısına göre").tag(false)
                        Text("Yüzölçümüne göre").tag(true)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(byArea ? "Yüzölçümüne göre" : "\(pack.unitName.capitalized(with: Format.locale)) sayısına göre")
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .lineLimit(2)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("stats.measure")
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    /// One row per region/continent: name and count on top, a progress bar below. Plain stacks instead of a
    /// chart so labels can never collide with the bars, whatever the text size.
    private func groupCard(pack: MapPack, progress: PackProgress) -> some View {
        let isWorld = pack.groupTitle == "Kıta"
        let top = progress.groups.filter { $0.visited > 0 }.max { $0.fraction < $1.fraction }
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(eyebrow: isWorld ? "Kıtalara göre" : "Bölgelere göre",
                       title: top.map { "En çok \(Format.accusative($0.name)) gezdin" })
            ForEach(progress.groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(group.visited > 0 ? .primary : .secondary)
                        Spacer()
                        Text("\(group.visited)/\(group.total)")
                            .font(.number(.subheadline, weight: .semibold))
                            .foregroundStyle(group.visited > 0 ? .primary : .secondary)
                            .monospacedDigit()
                    }
                    ProgressBar(fraction: group.fraction, height: 6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(group.name): \(group.total) \(pack.unitName)den \(group.visited)")
            }
        }
        .card()
    }

    private func highlights(_ stats: TripStats) -> some View {
        let perRow = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        // Flexible grid columns always split the available width (a plain Grid sizes columns to the longest label).
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: perRow),
                         spacing: 12) {
            ForEach(Array(highlightTiles(stats).enumerated()), id: \.offset) { $0.element }
        }
    }

    private func highlightTiles(_ stats: TripStats) -> [StatTile] {
        typealias T = Theme.IconTint
        var tiles = [
            StatTile(systemImage: "suitcase.fill", value: Format.number(stats.totalTrips), label: "Gezi", tint: T.coral),
            StatTile(systemImage: "sun.max.fill", value: Format.number(stats.totalDays), label: "Yolda geçen gün", tint: T.apricot),
            StatTile(systemImage: "mappin.and.ellipse", value: Format.number(stats.distinctRegions), label: "Farklı yer", tint: T.sky),
            StatTile(systemImage: "photo.stack.fill", value: Format.number(stats.totalMedia), label: "Fotoğraf ve video", tint: T.sage),
        ]
        if let most = stats.mostVisited {
            tiles.append(StatTile(systemImage: "star.fill", value: most.name, label: "En çok gidilen · \(most.trips) gezi",
                                  tint: T.rose, valueIsPlace: true))
        }
        if let longest = stats.longestTrip {
            let days = TripStats.days(of: longest, calendar: .current).count
            tiles.append(StatTile(systemImage: "hourglass", value: longest.regionName, label: "En uzun gezi · \(days) gün",
                                  tint: T.apricot, valueIsPlace: true))
        }
        if let latest = stats.latestNewRegion {
            tiles.append(StatTile(systemImage: "sparkles", value: latest.regionName,
                                  label: "Son keşif · \(Format.monthYear(latest.start))", tint: T.coral, valueIsPlace: true))
        }
        if !wishes.isEmpty { tiles.append(wishTile) }
        return tiles
    }

    private var wishTile: StatTile {
        let visitedKeys = Set(marks.map(\.regionKey))
        let fulfilled = wishes.filter { visitedKeys.contains($0.regionKey) }.count
        return StatTile(systemImage: "heart.circle.fill", value: "\(fulfilled)/\(wishes.count)",
                        label: "Gitmek istediğin yerlerden gittiklerin", tint: Theme.wishIcon)
    }
}

/// "%19" with the sign drawn smaller, Turkish style (sign first).
struct PercentText: View {
    let fraction: Double
    var size: CGFloat = 34

    var body: some View {
        let digits = String(Format.percent(fraction).dropFirst())
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("%")
                .font(.system(size: size * 0.55, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
            Text(digits)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: fraction))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 14)
    }
}

/// Card heading: a small uppercase eyebrow and, when there is something to say, a one-line summary.
struct CardHeader: View {
    let eyebrow: String
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow.trUppercased)
                .font(.footnote.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            if let title {
                Text(title)
                    .font(.headline)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Year × month heat map: which months you were on the road. Works for one trip as well as for ten years
/// of trips, and shows seasons at a glance. Tap a month to see where you went.
struct TripCalendarCard: View {
    let stats: TripStats
    let trips: [Trip]

    @Environment(MapPackStore.self) private var store
    @State private var selected: Month?
    @State private var showAllYears = false

    struct Month: Hashable {
        let year: Int
        let month: Int // 1...12
    }

    private let calendar = Calendar.current
    private static let maxYears = 5
    @ScaledMetric(relativeTo: .caption) private var yearWidth: CGFloat = 34
    @ScaledMetric(relativeTo: .caption) private var countWidth: CGFloat = 20
    private static let monthInitials: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Format.locale
        return cal.veryShortStandaloneMonthSymbols
    }()
    private static let monthNames: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Format.locale
        return cal.standaloneMonthSymbols
    }()

    var body: some View {
        let now = calendar.dateComponents([.year, .month], from: .now)
        let currentYear = now.year ?? 2026
        let byYear = Dictionary(uniqueKeysWithValues: stats.perYear.map { ($0.year, $0) })
        let first = min(stats.perYear.first?.year ?? currentYear, currentYear)
        let last = max(stats.perYear.last?.year ?? currentYear, currentYear)
        let allYears = Array((first...last).reversed())
        let years = showAllYears ? allYears : Array(allYears.prefix(Self.maxYears))

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                CardHeader(eyebrow: "Gezi takvimi", title: busiestMonthTitle)
                Spacer()
                legend
            }

            // Rows of fixed-width year / count columns around 12 flexible cells: always exactly as wide as the card.
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Color.clear.frame(width: yearWidth, height: 1)
                    ForEach(0..<12, id: \.self) { m in
                        Text(Self.monthInitials[m])
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    Color.clear.frame(width: countWidth, height: 1)
                }
                .accessibilityHidden(true)
                ForEach(years, id: \.self) { year in
                    let row = byYear[year]
                    HStack(spacing: 4) {
                        Text(String(year))
                            .font(.number(.caption, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(row == nil ? .tertiary : .primary)
                            .frame(width: yearWidth, alignment: .leading)
                        ForEach(0..<12, id: \.self) { m in
                            cell(Month(year: year, month: m + 1), count: row?.months[m] ?? 0, now: now)
                        }
                        Text(row.map { "\($0.trips)" } ?? "–")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(row == nil ? .tertiary : .secondary)
                            .frame(width: countWidth, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityLabel(year: year, row: row))
                }
            }

            if allYears.count > Self.maxYears {
                Button(showAllYears ? "Daha az göster" : "Tüm yılları göster (\(allYears.count))") {
                    withAnimation(.snappy) { showAllYears.toggle() }
                }
                .font(.footnote.weight(.semibold))
            }

            footer
        }
        .card()
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func cell(_ month: Month, count: Int, now: DateComponents) -> some View {
        let isFuture = month.year > (now.year ?? 0) || (month.year == now.year && month.month > (now.month ?? 0))
        let isCurrent = month.year == now.year && month.month == now.month
        let isSelected = selected == month
        let fill: Color = count == 0 ? Theme.placeholder : Theme.fill(tripCount: count)
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(fill.opacity(isFuture ? 0.4 : 1))
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                if isSelected || isCurrent {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isSelected ? Color.primary : Theme.accent.opacity(0.8), lineWidth: isSelected ? 2 : 1.5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard !isFuture else { return }
                withAnimation(.snappy) { selected = isSelected ? nil : month }
            }
    }

    private var legend: some View {
        HStack(spacing: 3) {
            Text("az").font(.caption2).foregroundStyle(.secondary)
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Theme.visitRamp[i])
                    .frame(width: 10, height: 10)
            }
            Text("çok").font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var footer: some View {
        if let selected {
            let inMonth = tripsIn(selected)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Self.monthNames[selected.month - 1]) \(String(selected.year))")
                    .font(.footnote.weight(.semibold))
                Text(inMonth.isEmpty ? "Bu ay gezi yok" : inMonth.map { store.name(of: $0.regionRef) }.uniqued().joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .transition(.opacity)
        } else {
            Text("Toplam \(stats.totalDays) gün yoldaydın. Bir aya dokun, nereye gittiğini gör.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Month (0-based) with the most trips across all years, if any month stands out.
    private var busiestMonthTitle: String? {
        busiestMonth.map { "En hareketli ay: \(Self.monthNames[$0])" }
    }

    private var busiestMonth: Int? {
        var totals = Array(repeating: 0, count: 12)
        for year in stats.perYear { for m in 0..<12 { totals[m] += year.months[m] } }
        guard let best = totals.indices.max(by: { totals[$0] < totals[$1] }), totals[best] > 0 else { return nil }
        return totals.filter { $0 == totals[best] }.count == 1 ? best : nil
    }

    private func tripsIn(_ month: Month) -> [Trip] {
        guard let start = calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1)),
              let end = calendar.date(byAdding: .month, value: 1, to: start) else { return [] }
        return trips.filter { $0.startDate < end && $0.endDate >= start }
    }

    private func accessibilityLabel(year: Int, row: TripStats.YearCount?) -> String {
        guard let row else { return "\(year): gezi yok" }
        let months = row.months.enumerated().filter { $0.element > 0 }.map { "\(Self.monthNames[$0.offset]) \($0.element)" }
        return "\(year): \(row.trips) gezi. " + months.joined(separator: ", ")
    }
}

extension Sequence where Element: Hashable {
    /// Keeps the first occurrence of each element, in order.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
