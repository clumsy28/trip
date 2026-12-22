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
                VStack(spacing: 16) {
                    Picker("Harita", selection: $app.selectedPackID.animation()) {
                        ForEach(store.packs) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.segmented)

                    heroCard(pack: pack, progress: progress)
                    groupCard(pack: pack, progress: progress)

                    if stats.totalTrips > 0 {
                        highlights(stats)
                        TripCalendarCard(stats: stats, trips: trips)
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

    private func heroCard(pack: MapPack, progress: PackProgress) -> some View {
        let fraction = byArea ? progress.areaFraction : progress.fraction
        return VStack(spacing: 16) {
            HStack(spacing: 20) {
                ZStack {
                    ProgressRing(fraction: fraction, lineWidth: 16)
                    VStack(spacing: 0) {
                        Text(Format.percent(fraction))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(byArea ? "alan" : pack.unitName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 130, height: 130)
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: 6) {
                    Text(pack.name)
                        .font(.title2.weight(.bold))
                    if byArea {
                        Text("\(Format.number(Int(progress.visitedAreaKm2))) km² / \(Format.number(Int(progress.totalAreaKm2))) km²")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(progress.total) \(pack.unitName)den \(progress.visited) \(pack.unitName) gezildi")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    let remaining = progress.total - progress.visited
                    if remaining > 0 && !byArea {
                        Text("Keşfedilecek \(remaining) \(pack.unitName) daha var ✨")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 0)
            }
            Picker("Ölçü", selection: $byArea.animation(.snappy)) {
                Text("\(pack.unitName.capitalized(with: Format.locale)) sayısı").tag(false)
                Text("Yüzölçümü").tag(true)
            }
            .pickerStyle(.segmented)
        }
        .card()
    }

    /// One row per region/continent: name and count on top, a progress bar below. Plain stacks instead of a
    /// chart so labels can never collide with the bars, whatever the text size.
    private func groupCard(pack: MapPack, progress: PackProgress) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(pack.groupTitle == "Kıta" ? "Kıtalara göre" : "Bölgelere göre")
                .font(.headline)
            ForEach(progress.groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.name)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(group.visited)/\(group.total)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(group.visited > 0 ? .primary : .secondary)
                            .monospacedDigit()
                        Text(Format.percent(group.fraction))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(minWidth: 34, alignment: .trailing)
                    }
                    ProgressBar(fraction: group.fraction, height: 8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(group.name): \(group.total) \(pack.unitName)den \(group.visited)")
            }
        }
        .card()
    }

    private func highlights(_ stats: TripStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(systemImage: "suitcase.fill", value: Format.number(stats.totalTrips), label: "Gezi")
            StatTile(systemImage: "sun.max.fill", value: Format.number(stats.totalDays), label: "Yolda geçen gün",
                     tint: .orange)
            StatTile(systemImage: "mappin.and.ellipse", value: Format.number(stats.distinctRegions), label: "Farklı yer",
                     tint: Theme.home)
            StatTile(systemImage: "photo.stack.fill", value: Format.number(stats.totalMedia), label: "Fotoğraf ve video",
                     tint: .purple)
            if let most = stats.mostVisited {
                StatTile(systemImage: "heart.fill", value: most.name, label: "En çok gidilen · \(most.trips) gezi",
                         tint: .pink)
            }
            if let longest = stats.longestTrip {
                let days = TripStats.days(of: longest, calendar: .current).count
                StatTile(systemImage: "hourglass", value: longest.regionName, label: "En uzun gezi · \(days) gün",
                         tint: .teal)
            }
            if let latest = stats.latestNewRegion {
                StatTile(systemImage: "sparkles", value: latest.regionName,
                         label: "Son keşif · \(Format.monthYear(latest.start))", tint: .yellow)
            }
            if !wishes.isEmpty { wishTile }
        }
    }

    private var wishTile: some View {
        let visitedKeys = Set(marks.map(\.regionKey))
        let fulfilled = wishes.filter { visitedKeys.contains($0.regionKey) }.count
        return StatTile(systemImage: "heart.circle.fill", value: "\(fulfilled)/\(wishes.count)",
                        label: "İstek listesinden gerçekleşen", tint: Theme.wish)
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
            HStack(alignment: .firstTextBaseline) {
                Text("Gezi takvimi")
                    .font(.headline)
                Spacer()
                legend
            }

            Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    ForEach(0..<12, id: \.self) { m in
                        Text(Self.monthInitials[m])
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                ForEach(years, id: \.self) { year in
                    let row = byYear[year]
                    GridRow {
                        Text(String(year))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(row == nil ? .tertiary : .primary)
                            .gridColumnAlignment(.leading)
                        ForEach(0..<12, id: \.self) { m in
                            cell(Month(year: year, month: m + 1), count: row?.months[m] ?? 0, now: now)
                        }
                        Text(row.map { "\($0.trips)" } ?? "–")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(row == nil ? .tertiary : .secondary)
                            .frame(minWidth: 18, alignment: .trailing)
                            .gridColumnAlignment(.trailing)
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
            let busiest = busiestMonth
            Text(busiest.map { "Toplam \(stats.totalDays) gün yoldaydın · En hareketli ay: \(Self.monthNames[$0])" }
                 ?? "Toplam \(stats.totalDays) gün yoldaydın.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Month (0-based) with the most trips across all years, if any month stands out.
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
