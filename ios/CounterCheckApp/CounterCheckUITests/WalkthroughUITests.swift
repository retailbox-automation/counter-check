import XCTest

/// The demo walkthrough, tap by tap, as a person would do it (recorded with `simctl io recordVideo` and
/// `-CCShowTouches YES`): car → schedule card → photo of the sheet from Photos → lines checked on the phone →
/// screen B → "Ask the cloud" (what leaves the phone) → send → questions for the service advisor.
/// Env: CC_UI_CLOUD=1 actually sends the cloud request (counts against the free Gemini quota), CC_UI_PAUSE=<s>
/// adds a pause after each step for the recording, CC_UI_SAMPLE=1 uses the sample sheet button instead of Photos.
@MainActor
final class WalkthroughUITests: XCTestCase {
    var pause: TimeInterval { TimeInterval(ProcessInfo.processInfo.environment["CC_UI_PAUSE"] ?? "") ?? 0.8 }
    var sendCloud: Bool { ProcessInfo.processInfo.environment["CC_UI_CLOUD"] == "1" }
    var useSample: Bool { ProcessInfo.processInfo.environment["CC_UI_SAMPLE"] == "1" }
    /// Pick another car from the menu first (part of its title, e.g. "RAV4").
    var vehicle: String? { ProcessInfo.processInfo.environment["CC_UI_VEHICLE"].flatMap { $0.isEmpty ? nil : $0 } }

    func beat(_ k: Double = 1) { Thread.sleep(forTimeInterval: pause * k) }

    /// CC_UI_CHARGES=<n>: the sheet prints n charges under the services. n > 0 → the Repair or fee group title counts
    /// them apart ("… lines + n charge"); 0 → no group title mentions a charge (counts as before). Unset → not checked.
    func checkGroupCounts(_ app: XCUIApplication) {
        guard let n = ProcessInfo.processInfo.environment["CC_UI_CHARGES"].flatMap({ Int($0) }) else { return }
        let titles = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'group.'")).allElementsBoundByIndex.map(\.label)
        print("CC-UI-GROUPS \(titles)")
        XCTAssertFalse(titles.isEmpty, "no group titles on screen B")
        if n == 0 {
            XCTAssertFalse(titles.contains { $0.contains("charge") }, "a group title mentions a charge: \(titles)")
        } else {
            // read from the same snapshot as `titles` (a second lookup by identifier failed to snapshot on 28.11)
            let fee = titles.first { $0.hasPrefix("Repair or fee ·") }
            XCTAssertNotNil(fee, "no Repair or fee group: \(titles)")
            XCTAssertTrue(fee?.contains("+ \(n) charge") == true, fee ?? "")
        }
    }

    func testWalkthrough() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-CCShowTouches", "YES", "-CCFirestoreCheck", "YES", "-CCDebugTotals", "YES"]
        // App Check debug token for the simulator: given to the test runner as TEST_RUNNER_FIRAAppCheckDebugToken
        // (kept outside the repo), handed to the app process here.
        if let t = ProcessInfo.processInfo.environment["FIRAAppCheckDebugToken"], !t.isEmpty {
            app.launchEnvironment["FIRAAppCheckDebugToken"] = t
        }
        app.launch()

        // 1. the schedule card for the car (Firestore with App Check)
        XCTAssertTrue(app.staticTexts["Counter Check"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["card.ready"].waitForExistence(timeout: 30), "schedule card did not load")
        beat(2)
        if let vehicle {
            app.buttons["vehicle.menu"].tap()
            beat()
            let item = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", vehicle)).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "no \(vehicle) in the car menu")
            item.tap()
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", vehicle)).firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.descendants(matching: .any)["card.ready"].waitForExistence(timeout: 30), "card for \(vehicle) did not load")
            beat(2)
        }

        // 2. a photo of the sheet
        if useSample {
            app.buttons["vehicle.sample"].tap()
        } else {
            app.buttons["vehicle.pickPhoto"].tap()
            beat(1.5)
            // the system photo picker: photos are images labelled "Photo, <date>"
            // the sheet added for this run: a photo from this year (its label has no year: "Photo, November 26, 7:48 PM";
            // the simulator's sample photos are labelled with older years)
            let thisYear = NSPredicate(format: "label BEGINSWITH 'Photo, ' AND NOT (label MATCHES %@)", ".*, (19|20)[0-9]{2},.*")
            let photo = app.images.matching(thisYear).firstMatch
            if !photo.waitForExistence(timeout: 15) {
                print("PICKER-HIERARCHY-BEGIN\n\(app.debugDescription)\nPICKER-HIERARCHY-END")
                XCTFail("Photos picker did not show the sheet")
                return
            }
            print("PICKER: picking label=\(photo.label)")
            beat()
            photo.tap()
        }

        // 3. read and checked on the phone → screen B
        if !app.descendants(matching: .any)["result.screen"].waitForExistence(timeout: 180) {
            print("RESULT-HIERARCHY-BEGIN\n\(app.debugDescription)\nRESULT-HIERARCHY-END")
            XCTFail("sheet was not checked")
            return
        }
        XCTAssertTrue(app.descendants(matching: .any)["total.sheet"].exists)
        checkGroupCounts(app)
        beat(3)
        let scroll = app.scrollViews.firstMatch
        scroll.swipeUp(velocity: .slow)
        beat(2)

        // 4. "Ask the cloud": what leaves the phone
        let ask = app.buttons["result.askCloud"]
        if ask.waitForExistence(timeout: 5) {
            if !ask.isHittable { scroll.swipeUp(velocity: .slow) }
            ask.tap()
            XCTAssertTrue(app.descendants(matching: .any)["cloud.lines"].waitForExistence(timeout: 10))
            beat(2.5)
            app.buttons["cloud.showPrompt"].tap()
            beat(1.5)
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
            beat(2)
            if sendCloud {
                let send = app.buttons["cloud.send"]
                if !send.isHittable { app.scrollViews.firstMatch.swipeUp() }
                send.tap()
                let badge = app.descendants(matching: .any)["badge.network"]
                let sent = NSPredicate(format: "label CONTAINS 'bytes sent' AND NOT (label CONTAINS ' 0 bytes')")
                let e = XCTNSPredicateExpectation(predicate: sent, object: badge)
                XCTAssertEqual(XCTWaiter().wait(for: [e], timeout: 90), .completed, "the cloud did not answer")
                beat(3)
            } else {
                app.buttons["cloud.cancel"].tap()
                beat()
            }
        }

        // 5. questions for the service advisor
        let q = app.buttons["result.questions"]
        for _ in 0..<4 where !q.isHittable { scroll.swipeUp(velocity: .slow) }
        q.tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: "question.0").firstMatch.waitForExistence(timeout: 10))
        beat(3)
        app.buttons["questions.done"].tap()
        beat()
    }

    /// A sheet that prints no price on each line (synthetic, made-up customer and example VIN): checked line by line on
    /// the phone, "no per-line prices" said on the screen, charges kept apart, the advisor asked to price each line.
    /// Put the sheet into Photos first (walkthrough.sh with CC_SHEET_IMAGE=…/sample-unpriced-sheet.jpg, ERASE=1).
    func testUnpricedSheet() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-CCShowTouches", "YES", "-CCDebugTotals", "YES"]
        if let t = ProcessInfo.processInfo.environment["FIRAAppCheckDebugToken"], !t.isEmpty {
            app.launchEnvironment["FIRAAppCheckDebugToken"] = t
        }
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["card.ready"].waitForExistence(timeout: 30), "schedule card did not load")
        beat(2)
        app.buttons["vehicle.pickPhoto"].tap()
        beat(1.5)
        let thisYear = NSPredicate(format: "label BEGINSWITH 'Photo, ' AND NOT (label MATCHES %@)", ".*, (19|20)[0-9]{2},.*")
        let photo = app.images.matching(thisYear).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "Photos picker did not show the sheet")
        beat()
        photo.tap()
        XCTAssertTrue(app.descendants(matching: .any)["result.screen"].waitForExistence(timeout: 180), "sheet was not checked")
        XCTAssertTrue(app.staticTexts["result.unpriced"].waitForExistence(timeout: 5), "no 'no per-line prices' note")
        beat(3)
        let scroll = app.scrollViews.firstMatch
        scroll.swipeUp(velocity: .slow)
        beat(2)
        scroll.swipeUp(velocity: .slow)
        beat(2)
        let q = app.buttons["result.questions"]
        for _ in 0..<4 where !q.isHittable { scroll.swipeUp(velocity: .slow) }
        q.tap()
        let first = app.staticTexts.matching(identifier: "question.0").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.label.hasPrefix("The sheet has no price for each line"), first.label)
        beat(3)
        app.buttons["questions.done"].tap()
        beat()
    }
}
