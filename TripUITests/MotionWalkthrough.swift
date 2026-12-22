import XCTest

/// Drives every animated state change once, with time stamps, while the screen is being recorded from the host
/// (`xcrun simctl io <udid> recordVideo`). Each step prints `MOTION-MARK|<name>|<epoch>` right before its
/// action; the frames after each mark show whether the change animated, jumped, or restarted.
///
///   TEST_RUNNER_TRIP_MOTION=1 xcodebuild test -only-testing:TripUITests/MotionWalkthrough …
/// Extra launch arguments (e.g. `-reduceMotion`) go in TEST_RUNNER_TRIP_MOTION_ARGS.
final class MotionWalkthrough: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TRIP_MOTION"] == "1",
                          "Motion walkthrough: set TEST_RUNNER_TRIP_MOTION=1")
    }

    // MARK: Helpers

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        let extra = ProcessInfo.processInfo.environment["TRIP_MOTION_ARGS"]?
            .split(separator: " ").map(String.init) ?? []
        app.launchArguments = ["-uiTesting", "-appearance", "light"] + args + extra
        app.launch()
        return app
    }

    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func pause(_ seconds: Double = 1.2) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// Prints the mark, runs the action, then waits long enough for any animation to settle.
    private func step(_ name: String, settle: Double = 1.4, _ action: () -> Void) {
        print("MOTION-MARK|\(name)|\(Date().timeIntervalSince1970)")
        action()
        pause(settle)
    }

    private func tapWhenReady(_ element: XCUIElement, timeout: TimeInterval = 5) {
        if element.waitForExistence(timeout: timeout) { element.tap() } else { XCTFail("Missing \(element)") }
    }

    // MARK: Walkthrough

    func testM1RegionSheet() {
        let app = launch(["-seedDemoData", "-openRegion", "turkey:TR-58"]) // Sivas: not visited, not wished
        XCTAssertTrue(el(app, "region.wish").waitForExistence(timeout: 10))
        pause(1.5)
        step("region-wish-add") { el(app, "region.wish").tap() }
        step("region-wish-remove") { el(app, "region.wish").tap() }
        step("region-wish-double") {
            el(app, "region.wish").tap()
            el(app, "region.wish").tap()
        }
        step("region-mark") { el(app, "region.mark").tap() }
        step("region-unmark") { app.buttons["İşareti kaldır"].tap() }
    }

    func testM2Wishlist() {
        let app = launch(["-seedDemoData", "-initialTab", "trips", "-tripsMode", "wishlist"])
        let kars = el(app, "wish.TR-36")
        XCTAssertTrue(kars.waitForExistence(timeout: 10))
        pause(1.5)
        kars.swipeRight()
        pause(0.8)
        step("wish-gittim", settle: 1.8) { tapWhenReady(app.buttons["Gittim"]) }
        let izlanda = el(app, "wish.ISL")
        if izlanda.waitForExistence(timeout: 3) {
            izlanda.swipeLeft()
            pause(0.8)
            step("wish-delete", settle: 1.8) { tapWhenReady(app.buttons["Sil"]) }
        }
        step("trips-mode-switch") { app.segmentedControls["trips.mode"].buttons["Gezilerim"].tap() }
    }

    func testM3SettingsAndProfile() {
        let app = launch(["-seedDemoData", "-initialTab", "settings"])
        XCTAssertTrue(el(app, "settings.profile").waitForExistence(timeout: 10))
        pause(1.5)
        step("settings-remove-home") { app.buttons["Memleketi kaldır"].tap() }
        el(app, "settings.profile").tap()
        pause(1.2)
        tapWhenReady(el(app, "profile.editAvatar"))
        pause(1.2)
        step("avatar-emoji") { app.buttons["🦊"].tap() }
        step("avatar-color") { app.buttons["Renk 3"].tap() }
        step("avatar-mode-photo") { app.segmentedControls["avatar.mode"].buttons["Fotoğraf"].tap() }
        step("avatar-mode-emoji") { app.segmentedControls["avatar.mode"].buttons["Emoji"].tap() }
        step("avatar-save", settle: 1.8) { el(app, "avatar.save").tap() }
    }

    func testM4StatsAndMap() {
        let app = launch(["-seedDemoData", "-initialTab", "stats"])
        pause(2.5) // first-appearance fill
        step("stats-pack-world") { app.segmentedControls.firstMatch.buttons["Dünya"].tap() }
        step("stats-pack-turkey") { app.segmentedControls.firstMatch.buttons["Türkiye"].tap() }
        app.tabBars.buttons["Harita"].tap()
        pause(1.5)
        app.tabBars.buttons["İstatistik"].tap()
        step("stats-revisit", settle: 1.6) {} // must not replay the fill
        app.tabBars.buttons["Harita"].tap()
        pause(1.5)
        step("map-pack-world", settle: 1.6) { app.segmentedControls["map.packPicker"].buttons["Dünya"].tap() }
        step("map-pack-turkey", settle: 1.6) { app.segmentedControls["map.packPicker"].buttons["Türkiye"].tap() }
    }

    func testM5Calendar() {
        let app = launch(["-seedYears", "20", "-initialTab", "stats"])
        let allYears = el(app, "calendar.allYears")
        for _ in 0..<6 where !(allYears.exists && allYears.isHittable) {
            app.swipeUp()
            pause(0.4)
        }
        pause(1)
        allYears.tap()
        pause(1.2)
        let year = Calendar.current.component(.year, from: .now)
        let row = el(app, "calendarSheet.year.\(year)")
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        let f = row.frame
        let cell = (f.width - 34 - 20 - 4 * 13) / 12
        func tapMonth(_ index: Int) {
            let x = 34 + 4 + (cell + 4) * CGFloat(index) + cell / 2
            row.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: f.height / 2)).tap()
        }
        step("calendar-month-select") { tapMonth(2) }
        step("calendar-month-change") { tapMonth(6) }
        step("calendar-month-clear") { tapMonth(6) }
    }

    func testM6AutoImportAndMedia() throws {
        let app = launch(["-autoImport"])
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seçilenleri ekle'")).firstMatch
        try XCTSkipUnless(add.waitForExistence(timeout: 30), "No suggestions from the simulator's photos")
        pause(1)
        step("autoimport-finish", settle: 1.8) { add.tap() }
        tapWhenReady(app.buttons["Haritada gör"])
        pause(1.5)
        app.tabBars.buttons["Geziler"].tap()
        pause(1)
        tapWhenReady(app.staticTexts["İzmir · Ağustos 2025"])
        pause(2)
        app.swipeUp()
        pause(1.5)
        let photo = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Fotoğraf,' OR label BEGINSWITH 'Video,'")).firstMatch
        guard photo.waitForExistence(timeout: 5) else { return XCTFail("No photo cell") }
        step("media-open", settle: 1.6) { photo.tap() }
        step("media-close", settle: 1.6) { tapWhenReady(app.buttons["Kapat"]) }
        // Page to the next photo, then close: the viewer should shrink into that photo's thumbnail.
        photo.tap()
        pause(1.6)
        app.swipeLeft()
        pause(1.2)
        step("media-close-other", settle: 1.6) { tapWhenReady(app.buttons["Kapat"]) }
        photo.press(forDuration: 1.0)
        pause(0.8)
        step("media-remove", settle: 1.8) { tapWhenReady(app.buttons["Geziden kaldır"]) }
    }

    func testM7Welcome() {
        let app = launch(["-showWelcome"])
        let name = el(app, "welcome.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        pause(4)
        step("welcome-focus-name") { name.tap() } // the map preview folds away
        name.typeText("Elif")
        step("welcome-emoji") { app.buttons["✈️"].tap() }
        step("welcome-dismiss-keyboard") { app.swipeDown() }
        step("welcome-step-home", settle: 1.6) { el(app, "welcome.continue").tap() }
        step("welcome-pick-home") { app.staticTexts["İzmir"].tap() }
        step("welcome-step-photos", settle: 1.6) { el(app, "welcome.homeContinue").tap() }
        step("welcome-finish", settle: 2) { el(app, "welcome.manual").tap() }
    }

    /// The zoom transition gives the viewer the system's interactive dismiss; the photo's own pinch-to-zoom must
    /// still win. Needs the simulator's geotagged test photos (İzmir trip).
    func testM8ViewerGestures() throws {
        let app = launch(["-autoImport"])
        let apply = el(app, "autoImport.apply")
        try XCTSkipUnless(apply.waitForExistence(timeout: 40), "No geotagged test photos")
        apply.tap()
        tapWhenReady(app.buttons["Haritada gör"])
        pause(1.2)
        app.tabBars.buttons["Geziler"].tap()
        tapWhenReady(app.staticTexts["İzmir · Ağustos 2025"])
        pause(1.5)
        app.swipeUp()
        pause(1.2)
        let photo = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Fotoğraf,'")).firstMatch
        guard photo.waitForExistence(timeout: 5) else { return XCTFail("No photo cell") }
        photo.tap()
        let close = app.buttons["Kapat"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        pause(1.2)
        let page = app.windows.firstMatch
        step("viewer-pinch-out", settle: 1.5) { page.pinch(withScale: 2.5, velocity: 2) }
        XCTAssertTrue(close.exists, "Pinching out closed the viewer")
        step("viewer-drag-zoomed", settle: 1.5) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                .press(forDuration: 0.1, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        }
        print("MOTION-STATE|after-drag-zoomed|viewer-open=\(close.exists)")
        XCTAssertTrue(close.exists, "Dragging a zoomed photo closed the viewer instead of panning")
        if !close.exists { return }
        step("viewer-pinch-in-zoomed", settle: 1.5) { page.pinch(withScale: 0.4, velocity: -2) }
        print("MOTION-STATE|after-pinch-in-zoomed|viewer-open=\(close.exists)")
        if !close.exists { return }
        step("viewer-pinch-in-fit", settle: 1.5) { page.pinch(withScale: 0.4, velocity: -2) }
        print("MOTION-STATE|after-pinch-in-fit|viewer-open=\(close.exists)")
        if !close.exists { return }
        step("viewer-drag-down", settle: 1.5) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                .press(forDuration: 0.1, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        }
        print("MOTION-STATE|after-drag-down|viewer-open=\(close.exists)")
    }
}
