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

    /// Scrolls until `element` is fully above the tab bar (large text pushes rows under it, and a swipe that lands
    /// on the tab bar switches tabs instead of revealing row actions).
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let tabBarTop = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
        for _ in 0..<5 where !element.exists || !element.isHittable || element.frame.maxY > tabBarTop - 8 {
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)))
            pause(0.5)
        }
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
        tap(app.segmentedControls["trips.mode"].buttons["Hedeflerim"])
        pause()
        shot(app, "wishlist")
        audit(app, "wishlist")

        let kars = el(app, "wish.TR-36")
        if kars.waitForExistence(timeout: 5) {
            reveal(kars, in: app)
            kars.swipeRight()
            pause()
            shot(app, "wishlist-swipe-actions")
            if app.buttons["Gittim"].exists { app.buttons["Gittim"].tap() }
            pause(1)
            shot(app, "wishlist-after-gittim")
        }
        reveal(el(app, "wish.TR-65"), in: app)
        if el(app, "wish.TR-65").waitForExistence(timeout: 3) {
            el(app, "wish.TR-65").tap()
            pause(1.2)
            shot(app, "wish-region-sheet")
            app.swipeUp()
            pause()
            shot(app, "wish-region-sheet-large")
            for _ in 0..<4 where el(app, "region.wish").exists {
                app.swipeDown(velocity: .fast)
                pause(0.6)
            }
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
        // Only the avatar and "Profil resmini düzenle" open the editor, not the rest of the header row.
        app.staticTexts["Deniz Yılmaz"].firstMatch.tap()
        pause(0.8)
        XCTAssertFalse(el(app, "avatar.save").exists, "Tapping the name opened the avatar editor")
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
        // Profile picture: nothing changes until "Kaydet".
        tap(el(app, "profile.editAvatar"))
        pause(1)
        shot(app, "avatar-editor")
        audit(app, "avatar-editor")
        XCTAssertFalse(el(app, "avatar.save").isEnabled, "Kaydet is enabled before any change")
        tap(app.buttons["🐢"])
        pause(0.5)
        XCTAssertTrue(el(app, "avatar.save").isEnabled, "Kaydet stays disabled after picking an emoji")
        tap(app.segmentedControls["avatar.mode"].buttons["Fotoğraf"])
        pause(0.6)
        shot(app, "avatar-editor-photo")
        XCTAssertFalse(el(app, "avatar.save").isEnabled, "Kaydet is enabled in photo mode without a photo")
        tap(app.segmentedControls["avatar.mode"].buttons["Emoji"])
        pause(0.4)
        tap(el(app, "avatar.save"))
        pause(1)
        XCTAssertFalse(el(app, "avatar.save").exists, "Avatar editor didn't close after Kaydet")
        shot(app, "profile-after-avatar")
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

    // MARK: T7 – trip calendar with a long history

    func testT7LongCalendar() {
        thread = "T7"
        let years = ProcessInfo.processInfo.environment["TRIP_AUDIT_YEARS"] ?? "20"
        let app = launch(["-seedYears", years, "-initialTab", "stats"])
        pause(1.5)
        let allYears = el(app, "calendar.allYears")
        for _ in 0..<6 where !(allYears.exists && allYears.isHittable) {
            app.swipeUp()
            pause(0.4)
        }
        pause()
        shot(app, "calendar-card")
        guard allYears.exists else { return }
        tap(allYears)
        pause(1)
        shot(app, "calendar-sheet")
        audit(app, "calendar-sheet")
        app.swipeUp()
        pause()
        shot(app, "calendar-sheet-large")
        // March of this year has a seeded trip: tap that cell (3rd of 12) and follow the link to the trip.
        let year = Calendar.current.component(.year, from: .now)
        let row = el(app, "calendarSheet.year.\(year)")
        XCTAssertTrue(row.waitForExistence(timeout: 3), "No row for \(year) in the calendar sheet")
        let f = row.frame
        let yearWidth: CGFloat = 34, countWidth: CGFloat = 20, gap: CGFloat = 4
        let cell = (f.width - yearWidth - countWidth - gap * 13) / 12
        let x = yearWidth + gap + (cell + gap) * 2 + cell / 2
        row.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: f.height / 2)).tap()
        pause(0.8)
        shot(app, "calendar-sheet-month")
        let link = el(app, "calendarSheet.trip")
        XCTAssertTrue(link.waitForExistence(timeout: 3), "Tapping a month with a trip didn't list it")
        if link.exists {
            link.tap()
            pause(1)
            shot(app, "calendar-trip-detail")
            app.navigationBars.buttons.firstMatch.tap()
            pause(0.8)
        }
        app.swipeUp()
        pause()
        shot(app, "calendar-sheet-scrolled")
        tap(app.buttons["Bitti"])
        pause()
    }

    // MARK: T8 – profile photo: pick, frame, cancel, save (needs photo access and a few photos)

    func testT8ProfilePhoto() throws {
        thread = "T8"
        let app = launch(["-seedDemoData", "-initialTab", "settings"])
        tap(el(app, "settings.profile"))
        tap(el(app, "profile.avatar"))
        tap(app.segmentedControls["avatar.mode"].buttons["Fotoğraf"])
        tap(el(app, "avatar.pickPhoto"))
        pause(2.5)
        shot(app, "picker")
        let photo = app.scrollViews.images.firstMatch.exists ? app.scrollViews.images.firstMatch : app.images.firstMatch
        try XCTSkipUnless(photo.waitForExistence(timeout: 5), "No photo in the picker (library empty or no access)")
        photo.tap()
        XCTAssertTrue(app.staticTexts["Taşı ve ölçekle"].waitForExistence(timeout: 8), "Crop screen didn't open")
        pause()
        shot(app, "crop")
        app.windows.firstMatch.pinch(withScale: 1.8, velocity: 1)
        app.windows.firstMatch.swipeLeft()
        pause()
        shot(app, "crop-zoomed")
        tap(el(app, "avatar.cropChoose"))
        pause(1)
        shot(app, "editor-with-photo")
        XCTAssertTrue(el(app, "avatar.save").isEnabled, "Kaydet disabled after choosing a photo")

        // Cancel asks first and leaves the profile as it was.
        tap(app.buttons["Vazgeç"])
        pause(0.6)
        shot(app, "cancel-confirm")
        tap(app.buttons["Kaydetmeden çık"])
        pause(1)
        shot(app, "profile-after-cancel")
        XCTAssertFalse(el(app, "avatar.save").exists, "Editor still open after discarding")

        // Pick again and save.
        tap(el(app, "profile.editAvatar"))
        tap(app.segmentedControls["avatar.mode"].buttons["Fotoğraf"])
        tap(el(app, "avatar.pickPhoto"))
        pause(2.5)
        let again = app.scrollViews.images.firstMatch.exists ? app.scrollViews.images.firstMatch : app.images.firstMatch
        tap(again)
        XCTAssertTrue(app.staticTexts["Taşı ve ölçekle"].waitForExistence(timeout: 8))
        tap(el(app, "avatar.cropChoose"))
        pause(0.8)
        tap(el(app, "avatar.save"))
        pause(1.2)
        shot(app, "profile-with-photo")

        // The editor now opens on the photo, with "Fotoğrafı kaldır".
        tap(el(app, "profile.avatar"))
        pause(0.8)
        shot(app, "editor-existing-photo")
        tap(el(app, "avatar.removePhoto"))
        pause(0.6)
        shot(app, "editor-photo-removed")
        tap(el(app, "avatar.save"))
        pause(1)
        shot(app, "profile-photo-removed")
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
            pause(1)
            // Grid cells are labelled "Fotoğraf, <date>" / "Video, <date>".
            let firstPhoto = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH 'Fotoğraf,' OR label BEGINSWITH 'Video,'")).firstMatch
            if tap(firstPhoto) {
                pause(1.5)
                shot(app, "media-viewer")
                XCTAssertTrue(app.buttons["Kapat"].waitForExistence(timeout: 3), "Media viewer didn't open")
                app.buttons["Kapat"].tap()
                pause(1)
            }
        }
    }

    // MARK: T9 – stress: search without Turkish letters, long text with emoji, leaving mid-form,
    // pulling an edited sheet down, a double tap on Kaydet, a long profile name

    func testT9Stress() {
        thread = "T9"
        let app = launch(["-seedDemoData"])
        XCTAssertTrue(el(app, "map.progress").waitForExistence(timeout: 10))
        tap(el(app, "map.search"))
        let search = app.searchFields.firstMatch
        tap(search)
        search.typeText("igdir")
        pause()
        shot(app, "search-igdir")
        XCTAssertTrue(el(app, "region.TR-76").exists, "'igdir' didn't find Iğdır")
        tap(el(app, "region.TR-76"))
        pause(1.2)
        tap(el(app, "region.newTrip"))
        pause(1.2)
        let long = "Iğdır'dan Ağrı Dağı'na uzun bir yol: Doğubayazıt, İshak Paşa Sarayı ve Çıldır Gölü 🏔️🚙"
        let title = el(app, "editor.title")
        if tap(title) { title.typeText(long) }
        pause()
        shot(app, "editor-long-title")

        // Leave mid-form and come back.
        XCUIDevice.shared.press(.home)
        pause(1.5)
        app.activate()
        pause(1.2)
        shot(app, "editor-after-home")
        XCTAssertTrue(el(app, "editor.save").exists, "The editor closed after going to the home screen")
        XCTAssertEqual(title.value as? String, long, "The title changed after going to the home screen")

        // Pulling the edited sheet down must not throw the text away.
        app.swipeDown()  // first closes the keyboard
        pause(0.5)
        let bar = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        bar.press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: 500)), withVelocity: .fast,
                  thenHoldForDuration: 0)
        pause()
        shot(app, "editor-pulled-down")
        XCTAssertTrue(el(app, "editor.save").exists, "Pulling the sheet down closed the editor and lost the text")
        tap(app.buttons["Vazgeç"])
        pause(0.6)
        shot(app, "editor-discard-confirm")
        // iOS 27 shows this dialog as a popover without its cancel button; a tap outside closes it.
        if app.buttons["Düzenlemeye devam et"].exists {
            app.buttons["Düzenlemeye devam et"].tap()
        } else {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        }
        pause(1)
        XCTAssertFalse(app.buttons["Kaydetmeden çık"].exists, "The discard dialog didn't close")

        // A quick double tap on Kaydet makes one trip.
        el(app, "editor.save").doubleTap()
        pause(1.5)
        shot(app, "region-after-double-save")
        // The region sheet counts its trips in the section title ("Geziler (1)"); one trip row has several
        // elements carrying the title, so counting labels overcounts.
        let header = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Geziler ('")).firstMatch
        let shown = header.exists ? header.label : "(no trips header)"
        let note = XCTAttachment(string: "Region sheet after a double tap on Kaydet: \(shown)")
        note.name = "T9-double-save-count"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertEqual(shown, "Geziler (1)", "A double tap on Kaydet saved more than one trip")
        let trip = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'İshak Paşa'")).firstMatch
        if tap(trip) {
            pause(1.5)
            shot(app, "trip-detail-long-title")
            audit(app, "trip-detail-long-title")
        }

        // The long title in the trips list.
        app.navigationBars.buttons.firstMatch.tap()
        pause()
        for _ in 0..<3 where el(app, "region.newTrip").exists {
            app.swipeDown(velocity: .fast)
            pause(0.6)
        }
        tab(app, "Geziler")
        shot(app, "trips-with-long-title")

        // A long profile name with emoji.
        tab(app, "Ayarlar")
        tap(el(app, "settings.profile"))
        pause(1)
        let name = el(app, "profile.name")
        if tap(name) {
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20)
                          + "Şebnem Güzelçağlayan-Öztürkoğulları 🌍")
        }
        app.swipeDown()
        pause()
        shot(app, "profile-long-name")
        app.navigationBars.buttons.firstMatch.tap()
        pause()
        shot(app, "settings-long-name")
    }

    // MARK: T10 – photo access turned off. Run after `xcrun simctl privacy <udid> revoke photos com.clumsy28.trip`
    // and grant it again afterwards.

    func testT10PhotosDenied() {
        thread = "T10"
        let app = launch(["-seedDemoData", "-initialTab", "settings"])
        pause(1.2)
        shot(app, "settings-access-off")
        tab(app, "Geziler")
        tap(app.segmentedControls["trips.mode"].buttons["Gezilerim"]) // the mode is remembered across launches
        pause(0.6)
        // By name: the first cell is the Gezilerim | Hedeflerim row, and tapping its middle switched the mode.
        let first = app.staticTexts["Kapadokya balonları"]
        reveal(first, in: app)
        if tap(first) {
            pause(1.2)
            shot(app, "trip-detail-access-off")
            if tap(app.buttons["Ekle"].firstMatch) {
                pause(4) // the system picker loads its grid
                shot(app, "picker-access-off")
                // The picker runs out of process: pick by position, the first two grid cells, then the ✓ top right.
                let window = app.windows.firstMatch
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.42)).tap()
                pause(0.4)
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
                pause(0.6)
                shot(app, "picker-picked")
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.115)).tap()
                pause(4)
                shot(app, "trip-detail-after-pick-access-off")
            }
        }
        // Auto-import explains why it can't run.
        tab(app, "Ayarlar")
        let autoImport = app.buttons.matching(NSPredicate(format: "label CONTAINS 'gezileri bul'")).firstMatch
        if tap(autoImport) { pause(1.2) }
        shot(app, "autoimport-access-off")
        if tap(el(app, "autoImport.start")) { pause(1.5) }
        shot(app, "autoimport-denied")
    }

    // MARK: T11 – navigation checks: a deleted trip's open detail, the empty trips row, signing in again

    func testT11NavigationChecks() {
        thread = "T11"
        // A trip open in Geziler is deleted from the map (unmarking its place).
        var app = launch(["-seedDemoData", "-initialTab", "trips"])
        let trip = app.staticTexts["Kapadokya balonları"]
        reveal(trip, in: app)
        if tap(trip) {
            pause(1.2)
            shot(app, "detail-open")
            tab(app, "Harita")
            tap(el(app, "map.search"))
            let search = app.searchFields.firstMatch
            tap(search)
            search.typeText("nevs")
            pause()
            tap(el(app, "region.TR-50"))
            pause(1.2)
            tap(app.buttons["İşareti kaldır"])
            pause(0.6)
            shot(app, "unmark-confirm")
            tap(app.buttons["1 geziyle birlikte sil"])
            pause(1)
            for _ in 0..<3 where el(app, "region.newTrip").exists {
                app.swipeDown(velocity: .fast)
                pause(0.6)
            }
            tab(app, "Geziler")
            pause(1)
            shot(app, "detail-after-delete")
            let note = XCTAttachment(string: "app state \(app.state.rawValue); deleted trip's title still on screen: \(app.staticTexts["Kapadokya balonları"].exists)")
            note.name = "T11-deleted-trip"
            note.lifetime = .keepAlways
            add(note)
            XCTAssertEqual(app.state, .runningForeground, "The app isn't running after the trip was deleted")
            XCTAssertFalse(app.staticTexts["Kapadokya balonları"].exists, "The deleted trip's detail is still open")
        }
        app.terminate()

        // Empty trips: tapping the explanation text must not open anything.
        app = launch(["-initialTab", "trips"])
        pause(1.2)
        shot(app, "trips-empty")
        let text = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Haritada bir yere'")).firstMatch
        if tap(text) {
            pause(1.2)
            shot(app, "trips-empty-after-text-tap")
            XCTAssertFalse(el(app, "editor.save").exists, "Tapping the empty-state text opened the trip editor")
            XCTAssertFalse(app.staticTexts["Gezilerini bul"].exists, "Tapping the empty-state text opened auto-import")
        }
        app.terminate()

        // Sign out from the profile, sign up again: the profile shows the new name.
        app = launch(["-seedDemoData", "-initialTab", "settings"])
        tap(el(app, "settings.profile"))
        pause(1)
        tap(el(app, "profile.signOut"))
        pause(0.6)
        let confirm = app.sheets.buttons["Çıkış yap"].exists
            ? app.sheets.buttons["Çıkış yap"] : app.buttons.matching(identifier: "Çıkış yap").element(boundBy: 1)
        if confirm.exists { confirm.tap() }
        let name = el(app, "welcome.name")
        if name.waitForExistence(timeout: 8) {
            name.tap()
            name.typeText("Ali Kaya")
            app.swipeDown()
            pause(0.5)
            tap(el(app, "welcome.continue"))
            pause(1)
            if el(app, "welcome.homeContinue").exists && !el(app, "welcome.homeContinue").isEnabled {
                tap(app.staticTexts["İzmir"])
            }
            tap(el(app, "welcome.homeContinue"))
            pause(1)
            // A returning user may skip the photos step.
            if el(app, "welcome.manual").waitForExistence(timeout: 2) { el(app, "welcome.manual").tap() }
            pause(1.5)
        }
        shot(app, "after-sign-in-again")
        let field = el(app, "profile.name")
        let shown = (field.exists ? field.value as? String : nil) ?? "(no profile screen)"
        let note = XCTAttachment(string: "After signing in again as Ali Kaya the screen shows: \(shown)")
        note.name = "T11-profile-after-sign-in"
        note.lifetime = .keepAlways
        add(note)
        if field.exists { XCTAssertEqual(field.value as? String, "Ali Kaya", "The profile still shows the old name") }
    }

    // MARK: T12 – checks for the fixes: Kaydet tapped twice at normal speed, the cover of copied photos, an emptied
    // profile name, a trip page open while everything is deleted, the scan sheet, "Haritada gör" from another tab

    func testT12FixChecks() {
        thread = "T12"
        // Kaydet, then Kaydet again a quarter second later: one trip.
        var app = launch(["-seedDemoData", "-initialTab", "map"])
        tap(el(app, "map.search"))
        let search = app.searchFields.firstMatch
        tap(search)
        search.typeText("igdir")
        pause()
        tap(el(app, "region.TR-76"))
        pause(1.2)
        tap(el(app, "region.newTrip"))
        let title = el(app, "editor.title")
        if tap(title) {
            title.typeText("Iki dokunus")
            // A screen coordinate, not the button: the second tap must land even if the editor is already closing.
            let frame = el(app, "editor.save").frame
            let save = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            save.tap()
            Thread.sleep(forTimeInterval: 0.25)
            save.tap() // usually lands on whatever is under Kaydet once the editor has closed
            pause(1.5)
            shot(app, "two-taps")
            tab(app, "Geziler")
            pause(1)
            shot(app, "two-taps-trips")
            let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Iki dokunus'")).count
            let note = XCTAttachment(string: "Trip rows titled 'Iki dokunus' after two taps on Kaydet: \(rows)")
            note.name = "T12-two-taps-count"
            note.lifetime = .keepAlways
            add(note)
            XCTAssertEqual(rows, 1, "Two taps on Kaydet didn't save exactly one trip")
        }
        app.terminate()

        // Copied photos (no library reference): choosing another cover changes the header.
        app = launch(["-seedDemoData", "-seedPhotos", "-initialTab", "trips", "-openTrip"])
        pause(2)
        shot(app, "cover-before")
        let second = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Fotoğraf,'")).element(boundBy: 1)
        reveal(second, in: app)
        if second.exists {
            second.press(forDuration: 1.0)
            if tap(app.buttons["Kapak fotoğrafı yap"]) {
                pause(1)
                app.swipeDown()
                pause(1)
                shot(app, "cover-after")
            }
        }
        app.terminate()

        // Emptying the profile name and leaving the field keeps the old name, not its last letter.
        app = launch(["-seedDemoData", "-initialTab", "settings"])
        tap(el(app, "settings.profile"))
        pause(1)
        let field = el(app, "profile.name")
        if tap(field) {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30))
            pause(0.5)
            shot(app, "name-emptied")
            app.swipeDown()
            pause(1)
            shot(app, "name-after-leaving-field")
            let value = field.value as? String ?? ""
            let note = XCTAttachment(string: "name field after emptying it and leaving: '\(value)'")
            note.name = "T12-emptied-name"
            note.lifetime = .keepAlways
            add(note)
            XCTAssertEqual(value, "Deniz Yılmaz", "An emptied name field didn't go back to the saved name")
        }
        app.terminate()

        // A trip page open in Geziler while "Tüm gezileri ve işaretleri sil" runs in Ayarlar.
        app = launch(["-seedDemoData", "-initialTab", "trips"])
        let kapadokya = app.staticTexts["Kapadokya balonları"]
        reveal(kapadokya, in: app)
        if tap(kapadokya) {
            pause(1.2)
            tab(app, "Ayarlar")
            let reset = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tüm gezileri'")).firstMatch
            reveal(reset, in: app)
            tap(reset)
            pause(0.6)
            tap(app.buttons["Tümünü sil"])
            pause(1)
            tab(app, "Geziler")
            pause(1.2)
            shot(app, "detail-after-delete-everything")
            XCTAssertEqual(app.state, .runningForeground, "The app isn't running after deleting everything")
            XCTAssertFalse(app.staticTexts["Kapadokya balonları"].exists, "The deleted trip's page is still open")
        }
        app.terminate()

        // A trip page open on the map tab, then the scan: its results survive a swipe down, and
        // "Haritada gör" lands on the map itself.
        app = launch(["-seedDemoData", "-initialTab", "map"])
        pause(1.5)
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mardin'")).firstMatch
        if tap(card) {
            pause(1.2)
            shot(app, "map-tab-trip-page")
        }
        tab(app, "Ayarlar")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'gezileri bul'")).firstMatch)
        pause(1)
        tap(el(app, "autoImport.start"))
        let apply = el(app, "autoImport.apply")
        if apply.waitForExistence(timeout: 40) {
            pause(1)
            slowDragDown(from: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)), by: 500)
            pause(1.2)
            shot(app, "results-after-swipe-down")
            XCTAssertTrue(apply.exists, "Swiping down closed the scan results")
            apply.tap()
            pause(1.5)
            tap(app.buttons["Haritada gör"])
            pause(2)
            shot(app, "after-show-on-map")
            XCTAssertTrue(el(app, "map.search").exists, "\"Haritada gör\" didn't land on the map itself")
        } else {
            shot(app, "scan-no-results")
        }
    }

    // MARK: T13 – first run: pick a home town (scrolling at large text sizes), then "Fotoğraflarımı tara" opens the
    // scan once the welcome cover has gone, and the map's scan button still works afterwards

    func testT13WelcomeScan() {
        thread = "T13"
        let app = launch(["-showWelcome"])
        let name = el(app, "welcome.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Elif")
        app.swipeDown()
        pause(0.5)
        tap(el(app, "welcome.continue"))
        pause(1.2)
        shot(app, "home-step")
        let izmir = app.buttons.matching(NSPredicate(format: "label CONTAINS 'İzmir'")).firstMatch
        // Drag inside the visible content (above the pinned buttons), like a thumb would.
        let window = app.windows.firstMatch
        let pinnedTop = el(app, "welcome.homeContinue").frame.minY
        func onScreen() -> Bool { izmir.exists && izmir.frame.maxY < pinnedTop && izmir.frame.minY > 0 }
        for _ in 0..<8 where !onScreen() {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
            pause(0.6)
        }
        shot(app, "home-step-scrolled")
        let reachable = onScreen()
        let note = XCTAttachment(string: "İzmir chip reachable by scrolling: \(reachable)")
        note.name = "T13-home-chip-reachable"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertTrue(reachable, "The home town chips can't be reached")
        if reachable { izmir.tap() }
        pause(0.5)
        shot(app, "home-picked")
        tap(el(app, "welcome.homeContinue"))
        pause(1.2)
        shot(app, "photos-step")
        tap(el(app, "welcome.scan"))
        let start = el(app, "autoImport.start")
        XCTAssertTrue(start.waitForExistence(timeout: 6), "\"Fotoğraflarımı tara\" didn't open the scan")
        pause(0.8)
        shot(app, "scan-opened")
        // At large sizes the rules sit below the fold: they should scroll up from under the pinned button.
        for _ in 0..<2 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            pause(0.8)
        }
        shot(app, "scan-scrolled")
        tap(app.buttons["Kapat"])
        pause(1.2)
        tap(el(app, "map.autoImport"))
        XCTAssertTrue(start.waitForExistence(timeout: 5), "The map's scan button didn't open the scan afterwards")
        shot(app, "scan-from-map")
    }
}
