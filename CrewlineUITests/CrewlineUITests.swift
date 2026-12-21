import XCTest

final class CrewlineUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTechnicianSignInAndTodayListGoldenPath() throws {
        let app = XCUIApplication()
        app.launch()

        let demoButton = app.buttons["demoRole_technician"]
        XCTAssertTrue(demoButton.waitForExistence(timeout: 5))
        demoButton.tap()

        let firstJob = app.buttons["jobCard_WO-4081"]
        XCTAssertTrue(firstJob.waitForExistence(timeout: 5))
        firstJob.tap()

        let primaryButton = app.buttons["primaryTransitionButton"]
        XCTAssertTrue(primaryButton.waitForExistence(timeout: 5))
    }
}
