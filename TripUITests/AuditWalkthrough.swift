import XCTest

/// Screenshot walkthrough for UX audits: walks each user thread with real taps and typing, saves a
/// screenshot of every state and runs Apple's accessibility audit on every screen.
///
/// Skipped in normal runs. Run with:
///   TEST_RUNNER_TRIP_AUDIT=1 xcodebuild test -scheme Trip -only-testing:TripUITests/AuditWalkthrough …
/// Extra launch arguments (e.g. a Dynamic Type size) can be passed with TEST_RUNNER_TRIP_AUDIT_ARGS.
@MainActor
final class AuditWalkthrough: XCTestCase {
    private var step = 0
    private var thread = ""
    private var issues: [String] = []

    override func setUp() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["TRIP_AUDIT"] == "1", "Audit walkthrough: set TEST_RUNNER_TRIP_AUDIT=1")
        continueAfterFailure = true
    }

    override func tearDown() async throws {
        let text = issues.isEmpty ? "No accessibility issues" : issues.joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = "\(thread)-a11y-issues"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Helpers

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        let extra = ProcessInfo.processInfo.environment["TRIP_AUDIT_ARGS"]?
            .split(separator: " ").map(String.init) ?? []
        app.launchArguments = ["-uiTesting"] + args + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        step += 1
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(thread)-\(String(format: "%02d", step))-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func audit(_ app: XCUIApplication, _ screen: String) {
        do {
            try app.performAccessibilityAudit(for: .all) { issue in
                let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' id=\($0.identifier)" } ?? "-"
                self.issues.append("[\(screen)] \(issue.compactDescription) — \(element)")
                return true // record, don't fail
            }
        } catch {
            issues.append("[\(screen)] audit could not run: \(error.localizedDescription)")
        }
    }

    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @discardableResult
    private func tap(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        guard element.waitForExistence(timeout: timeout) else {
            XCTFail("Missing: \(element.description)")
            return false
        }
        element.tap()
        return true
    }

    /// A slow pull that pauses before lifting – how people often drag a keyboard away. Unlike `swipeDown()`
    /// it has no release velocity, so it catches a dismissal that only reacts to flicks.
    private func slowDragDown(from start: XCUICoordinate, by points: CGFloat = 200) {
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: points)),
                    withVelocity: 140, thenHoldForDuration: 0.6)
    }

    private func pause(_ seconds: Double = 0.8) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func tab(_ app: XCUIApplication, _ name: String) {
        tap(app.tabBars.buttons[name])
        pause()
    }

    // MARK: T1 – sign up

    func testT1SignUp() {
        thread = "T1"
        let app = launch(["-showWelcome"])
        let name = el(app, "welcome.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        pause(4) // let the map finish painting
        shot(app, "welcome")
        audit(app, "welcome")

        name.tap()
        name.typeText("Elif Demir")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        pause(1)
        shot(app, "welcome-keyboard")
        tap(app.buttons["✈️"])
        pause(0.4)
        shot(app, "welcome-avatar-picked")
        app.swipeDown()
        pause()
        shot(app, "welcome-keyboard-dismissed")

        tap(el(app, "welcome.continue"))
        pause(0.12)
        shot(app, "home-transition-midway")
        pause(1)
        shot(app, "home-step")
        audit(app, "welcome-home")
        tap(app.staticTexts["İzmir"])
        pause(0.4)
        shot(app, "home-picked")
        tap(el(app, "welcome.homeContinue"))
        pause(1)
        shot(app, "photos-step")
        audit(app, "welcome-photos")
        tap(el(app, "welcome.manual"))
        pause(1.5)
        shot(app, "map-after-signup")
        audit(app, "map-first-run")
    }

    // MARK: T2 – mark a place, add a trip with notes

    func testT2MapAndTrip() {
        thread = "T2"
        let app = launch([])
        XCTAssertTrue(el(app, "map.progress").waitForExistence(timeout: 10))
        pause()
        shot(app, "map-empty")
        audit(app, "map-empty")

        tap(el(app, "map.search"))
        pause()
        shot(app, "search-sheet")
        audit(app, "search")
        let search = app.searchFields.firstMatch
        tap(search)
        search.typeText("ant")
        pause()
        shot(app, "search-typed")
        app.swipeDown()
        pause()
        shot(app, "search-after-swipe")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Swipe didn't dismiss the keyboard on region search")
        XCTAssertTrue(el(app, "region.TR-07").exists, "Swipe closed the region search")
        tap(el(app, "region.TR-07"))
        pause(1.2)
        shot(app, "region-sheet")
        audit(app, "region-sheet")

        tap(el(app, "region.newTrip"))
        pause(1.2)
        shot(app, "editor")
        audit(app, "editor")
        let title = el(app, "editor.title")
        if tap(title) {
            title.typeText("Kaş'ta dalış & Meis")
        }
        let notes = el(app, "editor.notes")
        if tap(notes) {
            notes.typeText("Kaputaş'ta yüzdük, akşam Kaş'ta balık. Çok güzeldi, şimdiden özledim! ")
        }
        pause()
        shot(app, "editor-typed-keyboard")
        // A slow drag inside the notes (moving the caret / a selection handle) must not close the keyboard.
        let from = notes.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2))
        let to = notes.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
        from.press(forDuration: 0.6, thenDragTo: to, withVelocity: 60, thenHoldForDuration: 0.3)
        pause(0.5)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Dragging inside the notes closed the keyboard")
        // A slow pull that starts outside the notes closes it.
        slowDragDown(from: el(app, "Başlangıç").coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        pause()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A slow pull didn't dismiss the keyboard in the editor")
        XCTAssertTrue(el(app, "editor.save").exists, "A slow pull closed the editor")
        // And so does a quick swipe.
        tap(notes)
        pause()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "Keyboard didn't come back on the notes")
        el(app, "Bitiş").coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: el(app, "Bitiş").coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 6)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        pause()
        shot(app, "editor-after-swipe")
        XCTAssertTrue(el(app, "editor.save").exists, "Swipe closed the editor and lost the typed text")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Swipe didn't dismiss the keyboard")
        tap(el(app, "editor.save"))
        pause(1.2)
        shot(app, "region-sheet-with-trip")

        tap(app.staticTexts["Kaş'ta dalış & Meis"])
        pause(1.5)
        shot(app, "trip-detail-empty")
        audit(app, "trip-detail-empty")
        app.swipeUp()
        pause()
        shot(app, "trip-detail-scrolled")
        app.navigationBars.buttons.firstMatch.tap()
        pause()
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        pause(1.5)
        shot(app, "map-painted")

        tap(app.segmentedControls["map.packPicker"].buttons["Dünya"])
        pause(1.2)
        shot(app, "map-world")
        audit(app, "map-world")
        tab(app, "Geziler")
        shot(app, "trips-one")
        audit(app, "trips")
    }

    // MARK: T3 – wishlist

    func testT3Wishlist() {
        thread = "T3"
        let app = launch(["-seedDemoData"])
        XCTAssertTrue(el(app, "map.progress").waitForExistence(timeout: 10))
        pause()
        shot(app, "map-demo")
        audit(app, "map-demo")
        tab(app, "Geziler")
        shot(app, "trips-demo")
        app.swipeUp()
        pause()
        shot(app, "trips-demo-scrolled")
        app.swipeDown()
        app.swipeDown()
        pause()
        tap(app.segmentedControls["trips.mode"].buttons["Gitmek istediğim yerler"])
        pause()
        shot(app, "wishlist")
        audit(app, "wishlist")

        let kars = el(app, "wish.TR-36")
        if kars.waitForExistence(timeout: 5) {
            kars.swipeRight()
            pause()
            shot(app, "wishlist-swipe-actions")
            if app.buttons["Gittim"].exists { app.buttons["Gittim"].tap() }
            pause(1)
            shot(app, "wishlist-after-gittim")
        }
        if el(app, "wish.TR-65").waitForExistence(timeout: 3) {
            el(app, "wish.TR-65").tap()
            pause(1.2)
            shot(app, "wish-region-sheet")
            app.swipeDown(velocity: .fast)
            pause()
        }
        pause(1)
        tap(el(app, "wishlist.add"))
        XCTAssertTrue(app.staticTexts["Nereye gitmek istiyorsun?"].waitForExistence(timeout: 5), "Wish picker didn't open")
        pause()
        let search = app.searchFields["İl veya ülke ara"]
        tap(search)
        search.typeText("norv")
        pause()
        shot(app, "wish-add-search")
        app.swipeDown()
        pause()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Swipe didn't dismiss the keyboard on wish search")
        XCTAssertTrue(el(app, "region.NOR").exists, "Swipe closed the wish picker")
        if el(app, "region.NOR").waitForExistence(timeout: 3) { el(app, "region.NOR").tap() }
        pause(1)
        shot(app, "wishlist-added")

        tab(app, "Harita")
        shot(app, "map-with-wishes")
        tap(app.segmentedControls["map.packPicker"].buttons["Dünya"])
        pause(1.2)
        shot(app, "world-with-wishes")
    }

    // MARK: T4 – stats

    func testT4Stats() {
        thread = "T4"
        let app = launch(["-seedDemoData", "-initialTab", "stats"])
        pause(1.5)
        shot(app, "stats-top")
        audit(app, "stats")
        app.swipeUp()
        pause()
        shot(app, "stats-middle")
        app.swipeUp()
        pause()
        shot(app, "stats-bottom")
        app.swipeUp()
        pause()
        shot(app, "stats-end")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        pause()
        tap(app.segmentedControls.firstMatch.buttons["Dünya"])
        pause(1)
        shot(app, "stats-world")
        tap(el(app, "stats.measure"))
        pause(0.6)
        tap(app.buttons["Yüzölçümüne göre"])
        pause(1)
        shot(app, "stats-world-area")
        audit(app, "stats-world")
    }

    // MARK: T5 – settings, profile, sign out

    func testT5SettingsProfile() {
        thread = "T5"
        let app = launch(["-seedDemoData", "-initialTab", "settings"])
        pause(1.2)
        shot(app, "settings")
        audit(app, "settings")
        app.swipeUp()
        pause()
        shot(app, "settings-bottom")
        app.swipeDown(velocity: .fast)
        pause()
        tap(el(app, "settings.profile"))
        pause(1.2)
        shot(app, "profile")
        audit(app, "profile")
        let name = el(app, "profile.name")
        if tap(name) {
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "Zeynep Ağaoğlu")
        }
        pause()
        shot(app, "profile-name-keyboard")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard didn't appear on the profile name")
        slowDragDown(from: name.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -70)))
        pause()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A slow pull didn't dismiss the keyboard on the profile")
        tap(name)
        pause()
        app.swipeDown()
        pause()
        shot(app, "profile-after-swipe")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Swipe didn't dismiss the keyboard on the profile")
        if app.buttons["🐢"].exists { app.buttons["🐢"].tap() }
        pause(0.5)
        app.swipeUp()
        pause()
        shot(app, "profile-bottom")
        tap(el(app, "profile.signOut"))
        pause()
        shot(app, "signout-confirm")
        let confirm = app.sheets.buttons["Çıkış yap"].exists
            ? app.sheets.buttons["Çıkış yap"] : app.buttons.matching(identifier: "Çıkış yap").element(boundBy: 1)
        if confirm.exists { confirm.tap() }
        pause(1.5)
        shot(app, "after-signout")
    }

    // MARK: T6 – trip with photos (needs the generated test photos + photo access)

    func testT6PhotoTrip() throws {
        thread = "T6"
        let app = launch(["-autoImport"])
        let apply = el(app, "autoImport.apply")
        guard apply.waitForExistence(timeout: 40) else {
            shot(app, "autoimport-no-results")
            throw XCTSkip("No geotagged test photos")
        }
        pause()
        shot(app, "autoimport-results")
        audit(app, "autoimport-results")
        apply.tap()
        pause(1.5)
        shot(app, "autoimport-done")
        if app.buttons["Haritada gör"].exists { app.buttons["Haritada gör"].tap() }
        pause(1.5)
        tab(app, "Geziler")
        let izmir = app.staticTexts["İzmir · Ağustos 2025"]
        if tap(izmir) {
            pause(2.5)
            shot(app, "photo-trip-detail")
            audit(app, "trip-detail-photos")
            app.swipeUp()
            pause(1.5)
            shot(app, "photo-trip-detail-scrolled")
            app.swipeDown()
            pause(1)
            let firstPhoto = app.scrollViews.firstMatch.images.firstMatch
            if firstPhoto.exists {
                firstPhoto.tap()
                pause(1.5)
                shot(app, "media-viewer")
            }
        }
    }
}
