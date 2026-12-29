import XCTest

final class SecondRideUITests: XCTestCase {
    private func element(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }

    private func launch(_ screen: String, until label: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-VelovSample", "YES", "-VelovScreen", screen]
        app.launch()
        XCTAssertTrue(element(app, label).waitForExistence(timeout: 30), "\(screen) shows \(label)")
        return app
    }

    private func confirm(_ app: XCUIApplication) {
        app.buttons["Confirmer"].firstMatch.tap()
        XCTAssertTrue(app.buttons["J’ai mon vélo"].firstMatch.waitForExistence(timeout: 15), "one confirmation converts the invitation and unlocks the bike")
    }

    func testASavedInvitationUnlocksTheSecondBike() {
        confirm(launch("secondCode", until: "ce vélo utilisera votre invitation"))
    }

    func testPointsUnlockTheSecondBike() {
        confirm(launch("secondPoints", until: "ce vélo utilisera une invitation à 50"))
    }

    func testAnUnseenTripIsOfferedAfterTheRefusal() {
        confirm(launch("secondMaxed", until: "ce vélo utilisera votre invitation"))
    }

    func testARefusalStillSaysWhatTheNextTryUses() {
        let app = launch("secondRefused", until: "Elle reste enregistrée")
        XCTAssertTrue(element(app, "ce vélo utilisera votre invitation").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Réessayer"].exists)
    }

    func testMissingPointsLeaveNothingToConfirm() {
        let app = launch("secondShort", until: "Il vous manque 12")
        XCTAssertFalse(app.buttons["Confirmer"].exists)
    }

    func testAnUnconfirmedPurchaseLeadsToThePoints() {
        let app = launch("secondHeld", until: "Vérifier mes points")
        XCTAssertFalse(app.buttons["Confirmer"].exists)
        app.buttons["Vérifier mes points"].firstMatch.tap()
        XCTAssertTrue(element(app, "Total gagné").waitForExistence(timeout: 10))
    }

    func testEachTripHasItsBanner() {
        let app = launch("secondBanners", until: "Trajet avec le vélo 20449")
        XCTAssertTrue(element(app, "Trajet avec le vélo 14210").exists)
        XCTAssertEqual(app.buttons.matching(identifier: "15 minutes de plus").count, 2)
    }
}
