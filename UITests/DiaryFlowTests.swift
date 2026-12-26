import XCTest

final class DiaryFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor func testWordsSurviveARestart() {
        var app = launch("--sample", "--fresh")
        let title = app.textFields["day-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText("Rode in, taxi out")
        let text = app.textViews["day-text"]
        text.tap()
        text.typeText("One\nTwo\nThree\nFour\nFive\nSix")
        XCTAssertGreaterThan(text.frame.height, 150, "the field grows with the text")
        app.terminate()
        app = launch("--sample")
        XCTAssertTrue(app.textFields["day-title"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["day-title"].value as? String, "Rode in, taxi out")
        XCTAssertEqual(app.textViews["day-text"].value as? String, "One\nTwo\nThree\nFour\nFive\nSix")
        app.buttons["Contents"].tap()
        XCTAssertTrue(app.staticTexts["Inside cover"].waitForExistence(timeout: 5))
    }

    @MainActor func testWhatIfIsOptionalAndLeavesItsAnswerOnTheDay() {
        let app = launch("--sample", "--fresh")
        let ask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'What if'")).firstMatch
        XCTAssertTrue(app.textFields["day-title"].waitForExistence(timeout: 10))
        for _ in 0..<4 where !ask.isHittable { app.swipeUp(velocity: .slow) }
        ask.tap()
        app.buttons["Go another way"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Walk'")).firstMatch.tap()
        app.buttons["Back to diary"].tap()
        XCTAssertTrue(app.buttons["Hypothetical: I would walk"].waitForExistence(timeout: 5))
    }
}
