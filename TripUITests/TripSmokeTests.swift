import XCTest

@MainActor
final class TripSmokeTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Search a province, add a trip to it, and check the map's progress updates.
    func testAddTripPaintsProvince() {
        let app = launch()
        let progress = element(app, "map.progress")
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        XCTAssertTrue(progress.label.hasPrefix("0/81"), progress.label)

        element(app, "map.search").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("izmir") // Turkish-aware matching: "izmir" finds "İzmir"
        let row = element(app, "region.TR-35")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()

        let newTrip = element(app, "region.newTrip")
        XCTAssertTrue(newTrip.waitForExistence(timeout: 5))
        newTrip.tap()

        let save = element(app, "editor.save")
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled)
        save.tap()

        // The trip shows up in the region sheet.
        XCTAssertTrue(app.staticTexts["İzmir · " + currentMonthYear()].waitForExistence(timeout: 5))

        app.swipeDown(velocity: .fast)
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let painted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH '1/81'"), object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [painted], timeout: 5), .completed, progress.label)

        // The trips tab lists it too.
        app.tabBars.buttons["Geziler"].tap()
        XCTAssertTrue(app.staticTexts["İzmir · " + currentMonthYear()].waitForExistence(timeout: 5))
    }

    /// Sign-up: name → skip home → add trips manually → lands on the map, profile shows in Settings.
    func testWelcomeFlowCreatesAccount() {
        let app = launch(["-showWelcome"])
        let name = element(app, "welcome.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let create = element(app, "welcome.continue")
        XCTAssertFalse(create.isEnabled, "Name is required")
        name.tap()
        name.typeText("Ayşe Kaya")

        // The keyboard must not cover the primary button, and scrolling down must dismiss it.
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3),
                      "Software keyboard didn't appear (is the simulator's hardware keyboard connected?)")
        if keyboard.exists {
            XCTAssertLessThanOrEqual(create.frame.maxY, keyboard.frame.minY + 1, "Button hidden behind the keyboard")
            let avatar = app.buttons["✈️"]
            XCTAssertLessThanOrEqual(avatar.frame.maxY, create.frame.minY, "Avatar row hidden behind the button")
            app.staticTexts["Trip'e hoş geldin"].swipeDown()
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
            XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 3), .completed, "Swiping down didn't dismiss the keyboard")
        }
        XCTAssertTrue(create.isEnabled)
        create.tap()

        let skipHome = element(app, "welcome.skipHome")
        XCTAssertTrue(skipHome.waitForExistence(timeout: 5))
        skipHome.tap()
        let manual = element(app, "welcome.manual")
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()

        XCTAssertTrue(element(app, "map.progress").waitForExistence(timeout: 5))
        app.tabBars.buttons["Ayarlar"].tap()
        XCTAssertTrue(app.staticTexts["Ayşe Kaya"].waitForExistence(timeout: 5))
    }

    /// Wishlist: add a province from its sheet, then find it under Geziler → İstek listem.
    func testWishlistFromRegionSheet() {
        let app = launch(["-openRegion", "turkey:TR-36"])
        let wish = element(app, "region.wish")
        XCTAssertTrue(wish.waitForExistence(timeout: 10))
        wish.tap()
        XCTAssertTrue(app.staticTexts["Gitmek istiyorsun"].waitForExistence(timeout: 5))

        app.swipeDown(velocity: .fast)
        app.tabBars.buttons["Geziler"].tap()
        let mode = app.segmentedControls["trips.mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.buttons["Gitmek istediğim yerler"].tap()
        XCTAssertTrue(element(app, "wish.TR-36").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Kars"].exists)
    }

    /// Requires geotagged photos in the simulator library (see Tools/make_test_photos.swift) and photo access.
    func testAutoImportSuggestsTripsFromPhotos() throws {
        let app = launch(["-autoImport"])

        // The photo permission prompt belongs to SpringBoard. An interruption monitor only runs on the next
        // interaction with the app, and nothing interacts while we wait for the scan, so answer it directly.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowLabels = ["Tam Erişime İzin Ver", "Allow Full Access", "Allow Access to All Photos"]
        let apply = element(app, "autoImport.apply")
        let none = app.staticTexts["Yeni gezi bulunamadı"]
        let deadline = Date().addingTimeInterval(45)
        let denied = app.staticTexts["Galeri erişimi gerekiyor"]
        while Date() < deadline, !apply.exists, !none.exists, !denied.exists {
            prompt: for host in [springboard, app] {
                for label in allowLabels {
                    let allow = host.buttons[label].firstMatch
                    if allow.exists {
                        allow.tap()
                        break prompt
                    }
                }
            }
            _ = apply.waitForExistence(timeout: 1)
        }
        if denied.exists {
            throw XCTSkip("Photo access for Trip is denied on this simulator (Settings > Trip > Photos)")
        }
        let appeared = apply.exists || none.exists
        XCTAssertTrue(appeared, "Scan did not finish")
        if !apply.exists {
            throw XCTSkip("No geotagged test photos in this simulator's library")
        }

        // Trip's fixture photos are mostly in Türkiye; Apple's default sample library has none there.
        let turkish = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Türkiye"))
        if !turkish.firstMatch.exists {
            throw XCTSkip("This library has geotagged photos, but not Trip's test photos (Tools/make_test_photos.swift)")
        }
        XCTAssertTrue(app.staticTexts["İzmir, Türkiye"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Fransa"].firstMatch.exists)
        apply.tap()

        let showOnMap = app.buttons["Haritada gör"]
        XCTAssertTrue(showOnMap.waitForExistence(timeout: 10))
        showOnMap.tap()

        let progress = element(app, "map.progress")
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertFalse(progress.label.hasPrefix("0/81"), progress.label)
        sleep(1)
        attachScreenshot(app, "map-after-import")

        app.tabBars.buttons["Geziler"].tap()
        let izmir = app.staticTexts["İzmir · Ağustos 2025"]
        XCTAssertTrue(izmir.waitForExistence(timeout: 5))
        attachScreenshot(app, "trips-after-import")
        izmir.tap()
        sleep(2) // let thumbnails load
        attachScreenshot(app, "trip-detail-after-import")
    }

    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func currentMonthYear() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.setLocalizedDateFormatFromTemplate("MMMMy")
        return f.string(from: .now)
    }
}
