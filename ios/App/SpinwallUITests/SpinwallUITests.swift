import XCTest

/// The app on a simulated iPhone, with invented albums and no network (see TestCatalogue.swift).
final class SpinwallUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func open(wall: Int, queue: Int = 0, offline: Bool = false, extra: [String] = []) {
        app.launchArguments = ["-invented", "\(wall)", "-queue", "\(queue)", "-shareName", "", "-shareStars", "NO"] + extra + (offline ? ["-offline"] : [])
        app.launch()
    }

    private var wall: XCUIElement { app.descendants(matching: .any)["wall"].firstMatch }

    private func shows(_ text: String, within seconds: TimeInterval = 8, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: seconds), "“\(text)” is not on screen", line: line)
    }

    private func waitFor(_ element: XCUIElement, _ format: String, line: UInt = #line) {
        let e = expectation(for: NSPredicate(format: format), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter().wait(for: [e], timeout: 8), .completed, "\(format): it is “\(element.label)”, “\(element.value ?? "")”", line: line)
    }

    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5) // colours and glass settle
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func reach(_ element: XCUIElement) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
    }

    func testBrowseAndTurnACover() {
        open(wall: 12)
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        XCTAssertEqual(wall.value as? String, "1 of 12")
        wall.swipeLeft(velocity: .slow)
        waitFor(wall, "value != '1 of 12'")
        // A tap on a side cover brings it to the centre.
        let before = wall.label
        wall.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        waitFor(wall, "label != '\(before)'")
        for _ in 0..<3 where wall.value as? String != "5 of 12" { wall.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); Thread.sleep(forTimeInterval: 0.8) }
        picture("1-wall")

        wall.tap()
        let song = app.buttons["Play a 30-second preview of The Long Corridor"]
        XCTAssertTrue(song.waitForExistence(timeout: 8))
        waitFor(song, "isHittable == true")
        song.tap()
        XCTAssertTrue(app.buttons["Pause the preview of The Long Corridor"].waitForExistence(timeout: 8))
        picture("2-songs")
        app.buttons["Pause the preview of The Long Corridor"].tap()
        XCTAssertTrue(app.buttons["Play the preview of The Long Corridor"].waitForExistence(timeout: 8))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Turn back to the cover'")).firstMatch.tap()
        XCTAssertTrue(wall.waitForExistence(timeout: 8))
    }

    func testNotesStayAfterClosingTheirAlbum() {
        open(wall: 3)
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        shows("It does not exist") // the description arrives
        let note = app.descendants(matching: .any)["note"].firstMatch
        reach(note)
        note.tap()
        note.typeText("Rain on the roof")
        app.buttons["Done"].firstMatch.tap()
        picture("3-notes")
        for _ in 0..<4 where !wall.isHittable { app.swipeDown() }
        wall.swipeLeft(velocity: .slow)
        waitFor(wall, "value != '1 of 3'")
        for _ in 0..<4 where wall.value as? String != "1 of 3" { wall.swipeRight(velocity: .slow); Thread.sleep(forTimeInterval: 0.8) }
        shows("Rain on the roof")
    }

    func testFindAnAlbumAndAddIt() {
        open(wall: 0)
        shows("Your wall is empty", within: 20)
        picture("4-empty")
        app.buttons["Add your first album"].tap()
        let field = app.textFields["search"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("imre")
        let add = app.buttons["Add: Quarter to Blue"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        XCTAssertTrue(app.buttons["Added: Quarter to Blue"].waitForExistence(timeout: 8))
        picture("5-search")
        app.buttons["Done"].firstMatch.tap()
        waitFor(wall, "label == 'Quarter to Blue by Imre Solano Quartet'")
    }

    func testListenToAnAlbumAndMoveIt() {
        open(wall: 4, queue: 2)
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'To listen'")).firstMatch.tap()
        waitFor(wall, "value == '1 of 2'")
        let album = wall.label
        picture("6-to-listen")
        let heard = app.buttons["I’ve listened to it"]
        reach(heard)
        heard.tap()
        for _ in 0..<4 where !wall.isHittable { app.swipeDown() }
        waitFor(wall, "value == '1 of 1'")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My wall'")).firstMatch.tap()
        waitFor(wall, "value ENDSWITH 'of 5'")
        XCTAssertFalse(album.isEmpty)
    }

    func testShareAndOpenASharedWall() {
        open(wall: 24)
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        app.buttons["Share"].tap()
        XCTAssertTrue(app.buttons["Send link"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Copy link"].exists)
        let image = app.images["picture"]
        for _ in 0..<4 where !image.isHittable { app.swipeUp() }
        XCTAssertTrue(image.waitForExistence(timeout: 15))
        picture("7-share")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["Settings"].tap()
        let link = app.textFields["link"]
        for _ in 0..<5 where !link.isHittable { app.swipeUp() }
        link.tap()
        link.typeText("#wall=ntukdk-ntukdl-1&from=it&stars=50&name=Ada\n")
        shows("Ada’s wall")
        shows("2 you also have")
        shows("1 not in Apple")
        shows("Ada gave it 5 stars")
        picture("8-visit")
        app.buttons["Go to my wall"].tap()
        waitFor(wall, "value ENDSWITH 'of 24'")
    }

    func testSettings() {
        open(wall: 2)
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        app.buttons["Settings"].tap()
        shows("Not imported yet")
        XCTAssertTrue(app.buttons["Import files"].exists)
        picture("9-settings")
        reach(app.buttons["Save a backup"])
        app.buttons["Save a backup"].tap()
        // The system's own window for choosing where to save.
        let save = app.buttons.matching(NSPredicate(format: "label IN {'Save', 'Move', 'Export'}")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20))
    }

    func testWithoutAConnection() {
        open(wall: 0, offline: true)
        shows("Your wall is empty", within: 20)
        app.buttons["Add your first album"].tap()
        let field = app.textFields["search"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("ferns")
        shows("Can’t search right now")
    }

    func testLargeTextAndAccessibility() throws {
        open(wall: 5, extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        shows("It does not exist")
        picture("10-large-text")
        app.terminate()
        open(wall: 5)
        XCTAssertTrue(wall.waitForExistence(timeout: 20))
        shows("It does not exist")
        // Contrast is left out: the audit can't measure text on glass over a picture.
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .dynamicType])
    }
}
