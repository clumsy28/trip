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

    /// The sign-up page has to feel loose under the finger: it stretches when pulled (even when everything fits),
    /// scrolling with the keyboard up keeps the keyboard, and only a pull down closes it, after the finger lifts,
    /// without the page jumping. Each drag is slow and holds before lifting, so the frames show what follows the
    /// finger and what moves on its own.
    func testM11WelcomeKeyboard() {
        let app = launch(["-showWelcome"])
        let name = el(app, "welcome.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        pause(3)
        let window = app.windows.firstMatch
        func drag(from: CGFloat, to: CGFloat, hold: Double = 0.6) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.1,
                       thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)),
                       withVelocity: .slow, thenHoldForDuration: hold)
        }
        step("welcome-stretch-closed", settle: 1.6) { drag(from: 0.3, to: 0.5) }
        step("welcome-focus-name", settle: 1.6) { name.tap() }
        name.typeText("Elif")
        pause(0.8)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists, "No keyboard after tapping the name")
        let button = el(app, "welcome.continue")
        XCTAssertLessThanOrEqual(button.frame.maxY, keyboard.frame.minY + 1, "The button is under the keyboard")
        XCTAssertLessThanOrEqual(name.frame.maxY, button.frame.minY, "The name field is behind the button")
        XCTAssertGreaterThan(name.frame.minY, 0, "The name field scrolled off the top")
        if !(ProcessInfo.processInfo.environment["TRIP_MOTION_ARGS"] ?? "").contains("Accessibility") {
            XCTAssertLessThanOrEqual(app.buttons["✈️"].frame.maxY, button.frame.minY, "The avatar row is behind the button")
        }
        step("welcome-drag-up-keyboard", settle: 1.6) { drag(from: 0.45, to: 0.2) }
        XCTAssertTrue(keyboard.exists, "Scrolling up closed the keyboard")
        step("welcome-drag-down-keyboard", settle: 2) { drag(from: 0.15, to: 0.45, hold: 1.0) }
        XCTAssertFalse(keyboard.exists, "Pulling down didn't close the keyboard")
        step("welcome-stretch-after", settle: 1.6) { drag(from: 0.3, to: 0.5) }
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

    /// Photo viewer gestures on drawn test photos (landscape, portrait, square): pinch around the fingers, pan
    /// within the photo's own edges (with a rubber band), double-tap to a spot and back, then paging and
    /// drag-down-to-close at fit size. A zoomed photo keeps sideways drags for panning: it doesn't page.
    func testM9ViewerGestures() {
        let app = launch(["-seedDemoData", "-seedPhotos", "-initialTab", "trips", "-openTrip"])
        let cell = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Fotoğraf,'")).firstMatch
        guard cell.waitForExistence(timeout: 10) else { return XCTFail("No photo cell") }
        pause(1)
        if !cell.isHittable { app.swipeUp(); pause(1) }
        cell.tap()
        let close = app.buttons["Kapat"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        pause(1.2)
        let page = app.windows.firstMatch
        let indicator = app.pageIndicators.firstMatch
        let photo = el(app, "viewer.photo")
        func state(_ name: String) {
            // TRIP_MOTION_SNAPS=<host folder>: a screenshot of each settled state, for checking edges by eye.
            if let dir = ProcessInfo.processInfo.environment["TRIP_MOTION_SNAPS"] {
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
            }
            let zoomed = photo.exists ? (photo.value as? String ?? "") : "?"
            let pageText = indicator.exists ? (indicator.value as? String ?? "") : "?"
            print("MOTION-STATE|\(name)|page=\(pageText)|zoom=\(zoomed)|open=\(close.exists)")
        }
        func isZoomed() -> Bool { (photo.value as? String) == "Yakınlaştırılmış" }
        func drag(_ from: CGVector, _ to: CGVector) {
            page.coordinate(withNormalizedOffset: from)
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: to))
        }
        let firstPage = indicator.value as? String

        // Photo 1, landscape.
        step("viewer-pinch-out", settle: 1.5) { page.pinch(withScale: 2.5, velocity: 2) }
        state("zoomed")
        XCTAssertTrue(isZoomed())
        step("viewer-drag-left-zoomed", settle: 1.5) { drag(CGVector(dx: 0.7, dy: 0.5), CGVector(dx: 0.3, dy: 0.5)) }
        XCTAssertEqual(indicator.value as? String, firstPage, "A sideways drag on a zoomed photo turned the page")
        // Far past the top-left corner: it gives a little, then settles with the photo's corner at the screen's
        // edge (a landscape photo is shorter than the screen, so it stays centered vertically).
        step("viewer-pan-to-edge-landscape", settle: 1.5) { drag(CGVector(dx: 0.15, dy: 0.2), CGVector(dx: 0.95, dy: 0.9)) }
        state("landscape-edge")
        XCTAssertTrue(close.exists, "Dragging a zoomed photo closed the viewer")
        step("viewer-pinch-more", settle: 1.5) { page.pinch(withScale: 1.6, velocity: 1) }
        step("viewer-double-tap-fit", settle: 1.5) { page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap() }
        state("fit")
        XCTAssertFalse(isZoomed())
        step("viewer-double-tap-spot", settle: 1.5) { page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)).doubleTap() }
        XCTAssertTrue(isZoomed())
        step("viewer-double-tap-back", settle: 1.5) { page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap() }

        // At fit size a sideways swipe pages: photo 2, portrait.
        step("viewer-page-at-fit", settle: 1.5) { page.swipeLeft() }
        state("page-2")
        XCTAssertNotEqual(indicator.value as? String, firstPage, "A swipe at fit size didn't turn the page")
        step("viewer-pinch-out-portrait", settle: 1.5) { page.pinch(withScale: 2.5, velocity: 2) }
        step("viewer-pan-to-edge-portrait", settle: 1.5) { drag(CGVector(dx: 0.9, dy: 0.85), CGVector(dx: 0.1, dy: 0.1)) }
        state("portrait-edge")
        step("viewer-double-tap-fit-portrait", settle: 1.5) { page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap() }

        if (ProcessInfo.processInfo.environment["TRIP_MOTION_ARGS"] ?? "").contains("-reduceMotion") {
            // The cross-fade presentation used with Reduce Motion has no drag-down-to-close: the button closes it.
            step("viewer-close-button", settle: 1.5) { close.tap() }
        } else {
            // At fit size a drag down closes the viewer into the photo's thumbnail.
            step("viewer-drag-down-at-fit", settle: 1.5) {
                page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                    .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)),
                           withVelocity: .fast, thenHoldForDuration: 0)
            }
        }
        state("closed")
        XCTAssertFalse(close.exists, "The viewer didn't close")
    }

    /// Map pinch and pan on both packs, zoomed far in (labels and stripes are the expensive part to draw).
    func testM10MapGestures() {
        let app = launch(["-seedDemoData"])
        let canvas = el(app, "map.canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        pause(1.5)
        for pack in ["Dünya", "Türkiye"] {
            app.segmentedControls.buttons[pack].tap()
            pause(1.2)
            step("map-\(pack)-pinch-out", settle: 0.8) {
                canvas.pinch(withScale: 3, velocity: 3)
                canvas.pinch(withScale: 3, velocity: 3)
            }
            step("map-\(pack)-pan", settle: 0.8) {
                for (dx, dy) in [(0.8, 0.5), (0.2, 0.5), (0.5, 0.8), (0.5, 0.2)] {
                    canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                        .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)),
                               withVelocity: 300, thenHoldForDuration: 0)
                }
            }
            step("map-\(pack)-pinch-in", settle: 0.8) {
                canvas.pinch(withScale: 0.2, velocity: -3)
            }
        }
    }
}
