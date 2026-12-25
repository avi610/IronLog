import XCTest

/// Uses the real app and storage. Run with `scripts/ui-test.sh`, which starts from an empty app.
@MainActor
final class LoggerFlowTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// Create a routine, log it, lose the app part way, resume, finish, then edit and repeat it from History.
    func testRoutineToHistoryAcrossAForcedQuit() {
        app.launch()

        // Routine, with exercises from the real picker.
        button("New routine", or: "Create routine").tap()
        let name = app.textFields["Name"].firstMatch
        wait(name).tap()
        name.typeText("Push day")
        button("Add exercise").tap()
        pick("bench press", row: "Bench Press")
        pick("lateral raise", row: "Dumbbell Lateral Raise")
        button("Add 2 exercises").tap()
        wait(starting("Bench Press, set 1 weight")).tap()
        press("6", "0", "Next", "8", "Done")
        button("Add set to Bench Press").tap()
        shot("routine")
        button("Save").tap()

        // Log: one tap for a set that hit its target, and typing for one that didn't.
        button("Start Push day").tap()
        checkbox("Set 1").tap()
        allowNotifications()
        XCTAssertEqual(checkbox("Set 1").value as? String, "Done")
        XCTAssertTrue(button("Skip rest").exists)
        wait(starting("Set 2 weight")).tap()
        press("Clear", "6", "5")
        shot("typing")

        // Lose the app while the pad is still open.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        app.launch()
        wait(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Push day' AND label CONTAINS 'Rest'")).firstMatch).tap()
        XCTAssertEqual(checkbox("Set 1").value as? String, "Done")
        XCTAssertTrue((starting("Set 2 weight").value as? String ?? "").hasPrefix("65"), "The typed weight was lost")
        XCTAssertTrue(button("Skip rest").exists, "The rest timer was lost")
        shot("resumed")

        // Swap an exercise through the picker, then finish.
        button("Options for Dumbbell Lateral Raise").tap()
        button("Replace exercise").tap()
        search("face pull")
        wait(starting("Face Pull")).tap()
        _ = button("Options for Face Pull")
        checkbox("Set 2").tap()
        button("Finish").tap()
        wait(app.alerts.firstMatch).buttons["Finish"].tap()
        wait(app.staticTexts["Workout complete"])
        shot("summary")
        button("Done").tap()

        // History shows it, and can add an exercise to it.
        app.tabBars.buttons["History"].tap()
        wait(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Push day'")).firstMatch).tap()
        button("Edit").tap()
        scrollTo("Add exercise").tap()
        pick("plank", row: "Plank")
        button("Add 1 exercise").tap()
        wait(app.staticTexts["Plank"])
        shot("history-edit")
        button("Cancel").tap()
        button("Discard changes").tap()
        XCTAssertFalse(app.staticTexts["Plank"].waitForExistence(timeout: 1))
        shot("history")

        // Repeat it, start something else over it, then discard.
        scrollTo("Repeat workout").tap()
        button("Minimise").tap()
        app.tabBars.buttons["Train"].tap()
        scrollTo("Start empty workout").tap()
        button("Discard it and start the new one").tap()
        button("Add exercise").tap()
        pick("squat", row: "Back Squat")
        button("Add 1 exercise").tap()
        _ = button("Options for Back Squat")
        scrollTo("Discard workout").tap()
        wait(app.alerts.firstMatch).buttons["Discard workout"].tap()
        XCTAssertTrue(app.tabBars.buttons["Train"].waitForExistence(timeout: 5))
    }

    // MARK: Helpers

    @discardableResult
    private func wait(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "Not found: \(element)", file: file, line: line)
        return element
    }

    private func button(
        _ label: String, or other: String? = nil, file: StaticString = #filePath, line: UInt = #line
    ) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label IN %@", [label, other ?? label]))
        return wait(matches.firstMatch, file: file, line: line)
    }

    private func starting(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    private func checkbox(_ label: String) -> XCUIElement { button(label) }

    private func scrollTo(_ label: String) -> XCUIElement {
        let element = button(label)
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        return element
    }

    private func press(_ keys: String...) {
        for key in keys { button(key).tap() }
    }

    private func search(_ text: String) {
        let field = wait(app.searchFields.firstMatch)
        field.tap()
        let clear = field.buttons.firstMatch
        if clear.exists { clear.tap() }
        field.typeText(text)
    }

    private func pick(_ text: String, row: String) {
        search(text)
        wait(starting(row)).tap()
    }

    private func allowNotifications() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
