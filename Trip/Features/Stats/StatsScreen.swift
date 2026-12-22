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
                    Picker("Harita", selection: $app.selectedPackID.animation(Motion.resolve(Motion.gentle))) {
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
                    Picker("Ölçü", selection: $byArea.animation(Motion.resolve(Motion.standard))) {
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
                        label: "Ulaştığın hedef", tint: Theme.wishIcon)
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
                .font(.system(size: size * 0.55, weight: .bold))
                .foregroundStyle(.secondary)
            Text(digits)
                .font(.system(size: size, weight: .bold))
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
/// One cell of the trip calendar.
struct CalendarMonth: Hashable {
    let year: Int
    let month: Int // 1...12
}

/// Years shown by the trip calendar, newest first: every year from the first trip to now, gap years included,
/// so a pause in travelling stays visible.
struct CalendarYears {
    let all: [Int]
    let byYear: [Int: TripStats.YearCount]

    init(stats: TripStats, now: Date = .now) {
        let currentYear = Calendar.current.component(.year, from: now)
        byYear = Dictionary(uniqueKeysWithValues: stats.perYear.map { ($0.year, $0) })
        let first = min(stats.perYear.first?.year ?? currentYear, currentYear)
        let last = max(stats.perYear.last?.year ?? currentYear, currentYear)
        all = Array((first...last).reversed())
    }
}

enum CalendarText {
    static let monthInitials: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Format.locale
        return cal.veryShortStandaloneMonthSymbols
    }()
    static let monthNames: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Format.locale
        return cal.standaloneMonthSymbols
    }()

    static func accessibilityLabel(year: Int, row: TripStats.YearCount?) -> String {
        guard let row else { return "\(year): gezi yok" }
        let months = row.months.enumerated().filter { $0.element > 0 }.map { "\(monthNames[$0.offset]) \($0.element)" }
        return "\(year): \(row.trips) gezi. " + months.joined(separator: ", ")
    }
}

/// "O Ş M N …" above the cells, lined up with the year and count columns of `CalendarYearRow`.
struct CalendarMonthHeader: View {
    @ScaledMetric(relativeTo: .caption) private var yearWidth: CGFloat = 34
    @ScaledMetric(relativeTo: .caption) private var countWidth: CGFloat = 20

    var body: some View {
        HStack(spacing: 4) {
            Color.clear.frame(width: yearWidth, height: 1)
            ForEach(0..<12, id: \.self) { m in
                Text(CalendarText.monthInitials[m])
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            Color.clear.frame(width: countWidth, height: 1)
        }
        .accessibilityHidden(true)
    }
}

/// Year label, 12 month cells and the year's trip count. Fixed-width side columns around flexible cells keep
/// every row exactly as wide as its container.
struct CalendarYearRow: View {
    let year: Int
    let row: TripStats.YearCount?
    @Binding var selected: CalendarMonth?
    var idPrefix = "calendar"

    @ScaledMetric(relativeTo: .caption) private var yearWidth: CGFloat = 34
    @ScaledMetric(relativeTo: .caption) private var countWidth: CGFloat = 20

    var body: some View {
        let now = Calendar.current.dateComponents([.year, .month], from: .now)
        HStack(spacing: 4) {
            Text(String(year))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(row == nil ? .tertiary : .primary)
                .frame(width: yearWidth, alignment: .leading)
            ForEach(0..<12, id: \.self) { m in
                cell(CalendarMonth(year: year, month: m + 1), count: row?.months[m] ?? 0, now: now)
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
        .accessibilityLabel(CalendarText.accessibilityLabel(year: year, row: row))
        // VoiceOver can't tap a single cell of the combined row; each month with trips is an action instead.
        .accessibilityActions {
            ForEach(Array((row?.months ?? []).enumerated()).filter { $0.element > 0 }.map(\.offset), id: \.self) { m in
                Button("\(CalendarText.monthNames[m]) gezilerini göster") {
                    selected = CalendarMonth(year: year, month: m + 1)
                }
            }
        }
        .accessibilityIdentifier("\(idPrefix).year.\(year)")
    }

    private func cell(_ month: CalendarMonth, count: Int, now: DateComponents) -> some View {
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
                withMotion(Motion.quick) { selected = isSelected ? nil : month }
            }
    }
}

/// "az ■■■ çok"
struct CalendarLegend: View {
    var body: some View {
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
}

/// Trips that overlap a calendar month.
func trips(_ trips: [Trip], in month: CalendarMonth) -> [Trip] {
    let calendar = Calendar.current
    guard let start = calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1)),
          let end = calendar.date(byAdding: .month, value: 1, to: start) else { return [] }
    return trips.filter { $0.startDate < end && $0.endDate >= start }.sorted { $0.startDate < $1.startDate }
}

/// The stats card: always the latest three years, so its height stays the same after ten or twenty years of
/// travel. The whole history opens in `TripCalendarSheet`.
struct TripCalendarCard: View {
    let stats: TripStats
    let trips: [Trip]

    @Environment(MapPackStore.self) private var store
    @State private var selected: CalendarMonth?
    @State private var showAllYears = false

    static let cardYears = 3

    var body: some View {
        let years = CalendarYears(stats: stats)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                CardHeader(eyebrow: "Gezi takvimi", title: busiestMonthTitle)
                Spacer()
                CalendarLegend()
            }

            VStack(spacing: 6) {
                CalendarMonthHeader()
                ForEach(cardYears(years), id: \.self) { year in
                    CalendarYearRow(year: year, row: years.byYear[year], selected: $selected)
                }
            }

            footer

            if years.all.count > cardYears(years).count {
                Divider()
                Button {
                    showAllYears = true
                } label: {
                    HStack {
                        Text("Tüm yılları gör")
                        Spacer()
                        Text("\(years.all.count) yıl")
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .font(.subheadline.weight(.semibold))
                    .contentShape(Rectangle())
                }
                .tint(Theme.accentText)
                .accessibilityIdentifier("calendar.allYears")
            }
        }
        .card()
        .sensoryFeedback(.selection, trigger: selected)
        .sheet(isPresented: $showAllYears) {
            TripCalendarSheet(stats: stats, trips: trips)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let selected {
            let inMonth = TripApp.trips(trips, in: selected)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(CalendarText.monthNames[selected.month - 1]) \(String(selected.year))")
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

    /// The latest year with a trip and the two years before it (gap years included). Someone whose last trip was
    /// years ago sees that trip here, not three empty rows; the sheet still lists every year up to now.
    private func cardYears(_ years: CalendarYears) -> [Int] {
        let start = years.all.firstIndex { years.byYear[$0] != nil } ?? 0
        return Array(years.all[start...].prefix(Self.cardYears))
    }

    /// Month (0-based) with the most trips across all years, if any month stands out.
    private var busiestMonthTitle: String? {
        var totals = Array(repeating: 0, count: 12)
        for year in stats.perYear { for m in 0..<12 { totals[m] += year.months[m] } }
        guard let best = totals.indices.max(by: { totals[$0] < totals[$1] }), totals[best] > 0,
              totals.filter({ $0 == totals[best] }).count == 1 else { return nil }
        return "En hareketli ay: \(CalendarText.monthNames[best])"
    }
}

/// Every year of the trip calendar. The month header stays pinned while the years scroll; tapping a month lists
/// its trips at the bottom, and each opens its detail.
struct TripCalendarSheet: View {
    let stats: TripStats
    let trips: [Trip]

    @Environment(\.dismiss) private var dismiss
    @Environment(MapPackStore.self) private var store
    @State private var selected: CalendarMonth?

    var body: some View {
        let years = CalendarYears(stats: stats)
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 6, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(years.all, id: \.self) { year in
                            CalendarYearRow(year: year, row: years.byYear[year], selected: $selected,
                                            idPrefix: "calendarSheet")
                        }
                    } header: {
                        CalendarMonthHeader()
                            .padding(.vertical, 8)
                            .background(Theme.background)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                // Same cap as the stats card: past xxLarge the 12 cells can't stay square.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { monthPanel }
            .background(Theme.background)
            .navigationTitle("Gezi takvimi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
            .navigationDestination(for: Trip.self) { TripDetailScreen(trip: $0) }
            .sensoryFeedback(.selection, trigger: selected)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }

    @ViewBuilder
    private var monthPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let selected {
                let inMonth = TripApp.trips(trips, in: selected)
                Text("\(CalendarText.monthNames[selected.month - 1]) \(String(selected.year))")
                    .font(.headline)
                if inMonth.isEmpty {
                    Text("Bu ay gezi yok.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(inMonth.prefix(3)) { trip in
                        NavigationLink(value: trip) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(trip.title.isEmpty ? Format.autoTitle(place: store.name(of: trip.regionRef), start: trip.startDate) : trip.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text(Format.dateRange(trip.startDate, trip.endDate))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("calendarSheet.trip")
                    }
                    if inMonth.count > 3 {
                        Text("+\(inMonth.count - 3) gezi daha")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack {
                    Text("Toplam \(stats.totalDays) gün yoldaydın. Bir aya dokun, o ayın gezilerini gör.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    CalendarLegend()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Theme.background)
    }
}

extension Sequence where Element: Hashable {
    /// Keeps the first occurrence of each element, in order.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
