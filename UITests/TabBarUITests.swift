import XCTest

final class TabBarUITests: XCTestCase {
    private func launch(_ screen: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-VelovSample", "YES"] + (screen.map { ["-VelovScreen", $0] } ?? [])
        app.launch()
        return app
    }

    private func assertOnTheMap(_ app: XCUIApplication, _ message: String) {
        let stations = app.buttons["Stations"]
        XCTAssertTrue(stations.waitForExistence(timeout: 20), message)
        XCTAssertTrue(stations.isSelected, message)
        XCTAssertFalse(app.buttons["Accueil"].isSelected, message)
        XCTAssertTrue(app.textFields["Rechercher une station"].waitForExistence(timeout: 10), message)
        XCTAssertTrue(app.maps.firstMatch.exists, message)
    }

    func testTheAppOpensOnTheMap() {
        assertOnTheMap(launch(), "the app opens on the map")
    }

    func testSigningInAgainOpensTheMap() {
        let app = launch("logoutDialog")
        XCTAssertTrue(app.buttons["Compte"].waitForExistence(timeout: 20))
        let confirm = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Se déconnecter"))
        XCTAssertTrue(app.buttons["Annuler"].waitForExistence(timeout: 10))
        confirm.allElementsBoundByIndex.last { $0.isHittable }?.tap()
        let email = app.textFields["Adresse e-mail"]
        XCTAssertTrue(email.waitForExistence(timeout: 10), "signing out goes back to the login screen")
        email.tap()
        email.typeText("contact@example.com")
        let code = app.secureTextFields["Code secret"]
        code.tap()
        code.typeText("000000")
        app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Se connecter")).firstMatch.tap()
        assertOnTheMap(app, "signing in again opens the map, not the page left before")
    }

    func testTabsSelectTheTappedPage() {
        let app = launch("overview")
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
