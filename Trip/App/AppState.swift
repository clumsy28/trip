import Foundation
import Observation
import TripCore

enum AppTab: String, Hashable {
    case map, trips, stats, settings
}

/// A region that has just been painted; the map plays a short "pop" animation for it.
struct PaintEvent: Equatable {
    let ref: RegionRef
    let id = UUID()
}

/// App-wide UI state and lightweight preferences (persisted in UserDefaults).
@Observable
final class AppState {
    private enum Keys {
        static let pack = "trip.selectedPackID"
        static let home = "trip.homeRegionKey"
        static let includeHome = "trip.includeHomeInAutoImport"
        static let onboarded = "trip.hasCompletedOnboarding"
        static let profile = "trip.profile"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var selectedTab: AppTab = .map
    var isAutoImportPresented = false
    /// Set by the welcome flow's "Fotoğraflarımı tara": the scan opens once the welcome cover has gone.
    var scanAfterWelcome = false
    var paintEvent: PaintEvent?
    /// Bumped by `showMap`: the map tab drops a trip page it still had open.
    var showMapRequest = 0

    /// "Haritada gör", "… haritasında aç": switch to the map tab at its root, optionally on another pack.
    func showMap(pack packID: String? = nil) {
        if let packID { selectedPackID = packID }
        showMapRequest += 1
        selectedTab = .map
    }

    var selectedPackID: String {
        didSet { defaults.set(selectedPackID, forKey: Keys.pack) }
    }

    /// The user's home town ("memleket"), e.g. `turkey:TR-34`.
    var homeRegionKey: String? {
        didSet { defaults.set(homeRegionKey, forKey: Keys.home) }
    }

    var includeHomeInAutoImport: Bool {
        didSet { defaults.set(includeHomeInAutoImport, forKey: Keys.includeHome) }
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarded) }
    }

    /// The signed-in local account; nil shows the welcome / sign-up flow.
    var profile: UserProfile? {
        didSet {
            if let profile, let data = try? JSONEncoder().encode(profile) {
                defaults.set(data, forKey: Keys.profile)
            } else {
                defaults.removeObject(forKey: Keys.profile)
            }
        }
    }

    var homeRegion: RegionRef? { homeRegionKey.flatMap(RegionRef.init(key:)) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedPackID = defaults.string(forKey: Keys.pack) ?? "turkey"
        homeRegionKey = defaults.string(forKey: Keys.home)
        includeHomeInAutoImport = defaults.bool(forKey: Keys.includeHome)
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarded)
        profile = defaults.data(forKey: Keys.profile).flatMap { try? JSONDecoder().decode(UserProfile.self, from: $0) }
    }

    /// Signs out of the local account. Trips, marks and the wishlist stay on the device.
    func signOut() {
        ProfilePhotoStore.delete(named: profile?.photoFile)
        profile = nil
    }

    func paint(_ ref: RegionRef) {
        paintEvent = PaintEvent(ref: ref)
    }
}

/// Debug/test launch arguments.
enum LaunchOptions {
    private static let arguments = ProcessInfo.processInfo.arguments

    /// In-memory store, fresh preferences, no onboarding.
    static var isUITesting: Bool { arguments.contains("-uiTesting") }
    /// Fill the store with sample trips (DEBUG builds only).
    static var seedDemoData: Bool { arguments.contains("-seedDemoData") }
    static var initialTab: AppTab? { value(after: "-initialTab").flatMap(AppTab.init(rawValue:)) }
    static var initialPack: String? { value(after: "-initialPack") }
    /// UI tests: show the welcome / sign-up flow instead of starting signed in.
    static var showWelcome: Bool { arguments.contains("-showWelcome") }

    #if DEBUG
    /// `-mapZoom 3` starts the map zoomed in (for screenshots of the zoomed state).
    static var mapZoom: CGFloat? { value(after: "-mapZoom").flatMap(Double.init).map { CGFloat($0) } }
    /// `-seedYears 12` fills the store with trips spread over that many years (a two-year gap in the middle
    /// when there are 6 or more) – for the trip calendar's long-history layout.
    static var seedYears: Int? { value(after: "-seedYears").flatMap(Int.init) }
    /// `-seedPhotos` (with `-seedDemoData`) adds three drawn photos to a sample trip, for the photo viewer.
    static var seedPhotos: Bool { arguments.contains("-seedPhotos") }
    /// `-tripsMode wishlist` opens the trips tab on the wishlist.
    static var tripsMode: String? { value(after: "-tripsMode") }
    /// `-reduceMotion` behaves as if Reduce Motion were on (motion walkthrough; the simulator setting needs a reboot).
    static var reduceMotion: Bool { arguments.contains("-reduceMotion") }
    /// `-appearance dark|light` forces a color scheme (screenshots and audits, independent of the simulator).
    static var appearance: String? { value(after: "-appearance") }

    private static var openRegionConsumed = false
    private static var openTripConsumed = false

    /// `-openRegion turkey:TR-35` opens that region's sheet once (for screenshots).
    static func takeOpenRegion() -> RegionRef? {
        guard !openRegionConsumed else { return nil }
        openRegionConsumed = true
        return value(after: "-openRegion").flatMap(RegionRef.init(key:))
    }

    /// `-autoImport` opens the auto-import sheet and starts scanning right away.
    static var autoImport: Bool { arguments.contains("-autoImport") }
    private static var autoImportConsumed = false
    static func takeAutoImportStart() -> Bool {
        guard !autoImportConsumed else { return false }
        autoImportConsumed = true
        return autoImport
    }

    /// `-openTrip` pushes a sample trip's detail screen once (for screenshots).
    static func takeOpenTrip() -> Bool {
        guard !openTripConsumed else { return false }
        openTripConsumed = true
        return arguments.contains("-openTrip")
    }
    #endif

    private static func value(after flag: String) -> String? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }
}
