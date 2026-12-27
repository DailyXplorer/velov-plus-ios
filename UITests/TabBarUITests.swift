import XCTest

final class TabBarUITests: XCTestCase {
    func testTabsSelectTheTappedPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-VelovSample", "YES", "-VelovScreen", "overview"]
        app.launch()
        let home = app.buttons["Accueil"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        sleep(2)
        for title in ["Compte", "Points", "Accueil", "Stations"] {
            let tab = app.buttons[title]
            tab.tap()
            wait(for: [expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: tab)], timeout: 10)
        }
    }
}
