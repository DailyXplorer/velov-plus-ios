import XCTest

final class NavigationUITests: XCTestCase {
    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["VELOV_SHOT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func launch(_ screen: String, slow: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-VelovSample", "YES", "-VelovScreen", screen] + (slow ? ["-VelovSlow", "YES"] : [])
        app.launch()
        return app
    }

    private func swipeBack(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
    }

    private func header(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func assertSwipeBack(_ screen: String, page: String, parent: String) {
        let app = launch(screen)
        XCTAssertTrue(header(app, page).waitForExistence(timeout: 20), "\(screen) shows \(page)")
        sleep(2)
        swipeBack(app)
        let back = header(app, parent)
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.isHittable, "\(screen) swipes back to \(parent)")
        shot("swipe-\(screen)")
    }

    func testStatsSwipesBackToTrips() { assertSwipeBack("stats", page: "Statistiques", parent: "Trajets") }
    func testTripSwipesBackToTrips() { assertSwipeBack("tripSheet", page: "Trajet", parent: "Trajets") }
    func testBikeSwipesBackToTrip() { assertSwipeBack("bikePage", page: "Vélo 20449", parent: "Trajet") }
    func testProfileSwipesBackToAccount() { assertSwipeBack("profilePage", page: "Modifier mes coordonnées", parent: "Compte") }
    func testContactSwipesBackToAccount() { assertSwipeBack("contactPage", page: "Écrire au service client", parent: "Compte") }
    func testJournalSwipesBackToAccount() { assertSwipeBack("journalPage", page: "Journal technique", parent: "Compte") }

    private func shown(_ query: XCUIElementQuery, timeout: TimeInterval = 5) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let element = query.allElementsBoundByIndex.first(where: { $0.isHittable }) { return element }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        return nil
    }

    private func visible(_ app: XCUIApplication, _ predicate: NSPredicate, timeout: TimeInterval = 5) -> Bool {
        shown(app.staticTexts.matching(predicate), timeout: timeout) != nil
    }

    private func visible(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 5) -> Bool {
        visible(app, NSPredicate(format: "label == %@", label), timeout: timeout)
    }

    func testBikeInStationSheetSwipesBackToList() {
        let app = launch("bikeSheet")
        XCTAssertTrue(visible(app, "Vélo 20449", timeout: 30), "the bike page is pushed inside the bikes sheet")
        sleep(2)
        swipeBack(app)
        XCTAssertTrue(visible(app, "Bellecour / St Exupéry"), "the bike page swipes back to the station's bikes")
        shot("swipe-bikeSheet")
    }

    func testRecordsBikeSwipesBackToStats() {
        let app = launch("statsBike")
        XCTAssertTrue(visible(app, NSPredicate(format: "label MATCHES %@", "Vélo [0-9]+"), timeout: 30), "the favourite bike is pushed from Records")
        sleep(2)
        swipeBack(app)
        XCTAssertTrue(visible(app, "Records"), "the bike page swipes back to Statistiques")
        shot("swipe-statsBike")
    }

    func testEveryWayOutIsHeldWhileSending() {
        let app = launch("bookConfirm", slow: true)
        let confirm = app.buttons["Confirmer"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 30))
        confirm.tap()
        sleep(1)
        let title = header(app, "Réserver le vélo 20449\u{a0}?")
        XCTAssertTrue(title.exists, "dialog open while sending")
        XCTAssertFalse(app.buttons["Annuler"].isEnabled, "Annuler disabled while sending")
        for close in app.buttons.matching(NSPredicate(format: "label == %@", "Fermer")).allElementsBoundByIndex where close.isHittable { close.tap() }
        sleep(1)
        XCTAssertTrue(title.exists, "X does not close the dialog while sending")
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        sleep(1)
        XCTAssertTrue(title.exists, "drag down does not close the dialog while sending")
        swipeBack(app)
        sleep(1)
        XCTAssertTrue(title.exists, "an edge swipe does not close the dialog while sending")
        shot("held-while-sending")
        XCTAssertTrue(title.waitForNonExistence(timeout: 20), "the dialog closes itself once the booking is sent")
        XCTAssertTrue(visible(app, NSPredicate(format: "label BEGINSWITH %@", "Le vélo 20449 vous est réservé pendant")), "a banner confirms the booking")
        shot("booking-confirmed")
        tap(app, "Fermer")
        XCTAssertTrue(visible(app, "Vélo 20449"), "the edge swipe did not pop the bike page behind the dialog")
    }

    func testAGuestOnlySeesStationsAndIsAskedToSignInOnABike() {
        let app = launch("guestBikeSheet")
        let signIn = app.buttons["Se connecter pour réserver ou déverrouiller"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 30), "the bike page offers sign-in in place of its actions")
        XCTAssertFalse(app.buttons["Réserver"].exists || app.buttons["Déverrouiller"].exists, "a guest has no bike action")
        shot("guest-bike-page")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(signIn.waitForExistence(timeout: 10), "returning to the app starts no account request")
        signIn.tap()
        let guest = app.buttons["Continuer sans compte"]
        XCTAssertTrue(guest.waitForExistence(timeout: 10), "the link opens the login screen")
        guest.tap()
        XCTAssertTrue(guest.waitForNonExistence(timeout: 10), "Continuer sans compte leaves the login screen")
    }

    func testAGuestHasNoAccountTabs() {
        let app = launch("guestStations")
        let signIn = app.buttons["Se connecter"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 30) && signIn.isHittable, "Se connecter is in the Stations header")
        XCTAssertTrue(visible(app, "Stations"))
        for tab in ["Accueil", "Trajets", "Points", "Compte", "Se déconnecter"] {
            XCTAssertFalse(app.buttons[tab].exists, "a guest has no \(tab)")
        }
        shot("guest-stations")
        signIn.tap()
        XCTAssertTrue(app.buttons["Continuer sans compte"].waitForExistence(timeout: 10), "Se connecter opens the login screen")
    }

    private func bookingShown(_ app: XCUIApplication) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Vélo réservé")).count > 0 || app.buttons["Déverrouiller"].exists
    }

    func testAnExpiredSessionLeavesNothingOfTheAccountToTheGuest() {
        let app = launch("expiredSession")
        let guest = app.buttons["Continuer sans compte"]
        XCTAssertTrue(guest.waitForExistence(timeout: 30), "the expired session goes back to the login screen")
        XCTAssertTrue(visible(app, "Votre session a expiré. Reconnectez-vous."))
        sleep(2)
        guest.tap()
        XCTAssertTrue(visible(app, "Stations", timeout: 10), "Continuer sans compte opens the guest map")
        sleep(1)
        XCTAssertFalse(bookingShown(app), "the guest map shows no booking of the expired account")
        shot("expired-guest")
        app.terminate()
        app.launchArguments += ["-VelovRelaunch", "YES"]
        app.launch()
        XCTAssertTrue(visible(app, "Stations", timeout: 30), "the relaunch starts as guest")
        XCTAssertFalse(guest.exists, "the relaunch does not go back to the login screen")
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground, "the relaunch sends no account request")
        XCTAssertFalse(bookingShown(app))
    }

    func testABookedBikeUnlocksWhileTheAccountIsUnavailable() {
        let app = launch("bookingWithoutAccount")
        let unlock = app.buttons["Déverrouiller"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 30), "the booking banner shows although the account failed")
        unlock.tap()
        let confirm = app.buttons["Confirmer"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertFalse(visible(app, NSPredicate(format: "label CONTAINS %@", "ne peut pas suivre cette action"), timeout: 3), "the unlock is not refused as unsaved")
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10), "the unlock is sent once")
        XCTAssertTrue(visible(app, "Le vélo est déverrouillé"), "the sheet turns into the countdown at the dock")
        XCTAssertTrue(visible(app, NSPredicate(format: "label BEGINSWITH %@", "Il reste ")), "the seconds left are read aloud")
        shot("booking-without-account")
        app.buttons["J’ai mon vélo"].tap()
        XCTAssertTrue(app.buttons["J’ai mon vélo"].waitForNonExistence(timeout: 5), "the countdown closes")
    }

    private func assertUnlockFoundWithoutCountdown(_ screen: String, _ check: (XCUIApplication) -> Void = { _ in }) {
        let app = launch(screen)
        let unlock = app.buttons["Déverrouiller"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 30))
        unlock.tap()
        let confirm = app.buttons["Confirmer"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(visible(app, "Vérifiez le déverrouillage"), "the answer is lost")
        shot("\(screen)-lost")
        check(app)
        XCTAssertTrue(visible(app, NSPredicate(format: "label CONTAINS %@", "Votre trajet avec le vélo 20449 a commencé."), timeout: 10), "a sentence says the trip has started")
        shot("\(screen)-found")
        XCTAssertFalse(app.buttons["J’ai mon vélo"].exists, "no countdown: the bike has already left the dock")
        XCTAssertTrue(app.buttons["Vérifier"].waitForNonExistence(timeout: 5), "the sheet closes")
    }

    func testAnUnlockFoundByTheAutomaticCheckShowsNoCountdown() { assertUnlockFoundWithoutCountdown("unlockFollowed") }
    func testAnUnlockFoundByTheVerifyButtonShowsNoCountdown() { assertUnlockFoundWithoutCountdown("unlockChecked") { $0.buttons["Vérifier"].tap() } }

    func testEveryTabOffersToRefreshAndToSignOut() {
        let app = launch("overview")
        XCTAssertTrue(app.buttons["Explorer les stations"].waitForExistence(timeout: 30))
        for tab in ["Accueil", "Trajets", "Points", "Stations", "Compte"] {
            tap(app, tab)
            guard let refresh = shown(app.buttons.matching(identifier: "Actualiser")), let out = shown(app.buttons.matching(identifier: "Se déconnecter")) else {
                XCTFail("Actualiser and Se déconnecter are at the top of \(tab)")
                continue
            }
            XCTAssertEqual(refresh.frame.midY, out.frame.midY, accuracy: 1, "both buttons share one row on \(tab)")
            XCTAssertTrue(visible(app, NSPredicate(format: "label BEGINSWITH %@", "Mis à jour à "), timeout: 5), "\(tab) says when it was read")
        }
    }

    func testAFavouriteIsSavedInOneTap() {
        let app = launch("stationSheet")
        let add = app.buttons["Ajouter aux favoris"], remove = app.buttons["Retirer des favoris"]
        XCTAssertTrue(add.waitForExistence(timeout: 30) || remove.exists)
        let (star, other) = add.exists ? (add, remove) : (remove, add)
        star.tap()
        XCTAssertTrue(visible(app, NSPredicate(format: "label CONTAINS %@", "vos favoris")), "a sentence confirms the change")
        shot("favourite-saved")
        XCTAssertTrue(other.waitForExistence(timeout: 5), "the star shows the new state")
        XCTAssertFalse(app.buttons["Confirmer"].exists, "no question is asked")
        other.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(star.waitForExistence(timeout: 10), "the page below the banner still answers")
    }

    private func pin(_ app: XCUIApplication, _ station: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", "\(NSRegularExpression.escapedPattern(for: station)), [0-9]+\u{a0}vélos?")).firstMatch
    }

    private func labelled(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
    }

    func testAnUncertainFavouriteAsksOnlyOnItsOwnStation() {
        let app = launch("favoriteUncertain")
        let star = app.buttons["Retirer des favoris"]
        XCTAssertTrue(star.waitForExistence(timeout: 30), "Bellecour is a favourite")
        star.tap()
        XCTAssertTrue(app.buttons["Vérifier"].waitForExistence(timeout: 15), "the station still open offers to check")

        let moved = launch("favoriteUncertain")
        XCTAssertTrue(star.waitForExistence(timeout: 30))
        star.tap()
        let field = moved.textFields["Rechercher une station"]
        field.tap()
        field.typeText("perrache")
        let found = moved.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Perrache", "0\u{a0}place")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 5))
        found.tap()
        XCTAssertTrue(moved.buttons["Ajouter aux favoris"].waitForExistence(timeout: 5), "another station is open")
        XCTAssertTrue(visible(moved, NSPredicate(format: "label CONTAINS %@", "La station Bellecour / St Exupéry a peut-être été retirée de vos favoris."), timeout: 15), "a sentence names the station that was sent")
        shot("favourite-uncertain-elsewhere")
        XCTAssertFalse(moved.buttons["Vérifier"].exists || moved.buttons["Confirmer"].exists, "no question about the station now open")
        XCTAssertTrue(moved.buttons["Ajouter aux favoris"].exists, "the station now open is unchanged")
    }

    func testAnUncertainFavouriteAsksOnItsStationOpenedAgain() {
        let app = launch("favoriteUncertain")
        let star = app.buttons["Retirer des favoris"]
        XCTAssertTrue(star.waitForExistence(timeout: 30))
        star.tap()
        app.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForNonExistence(timeout: 5))
        let station = pin(app, "Bellecour / St Exupéry")
        XCTAssertTrue(station.waitForExistence(timeout: 5))
        station.tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Vérifier"].waitForExistence(timeout: 15), "the station opened again offers to check")
    }

    func testAFavouriteBeingSavedHoldsNoBike() {
        let app = launch("favoriteUncertain")
        let star = app.buttons["Retirer des favoris"]
        XCTAssertTrue(star.waitForExistence(timeout: 30))
        star.tap()
        labelled(app, "Voir les vélos").tap()
        let bike = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "20117")).firstMatch
        XCTAssertTrue(bike.waitForExistence(timeout: 5))
        bike.tap()
        let book = labelled(app, "Réserver")
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        let confirm = labelled(app, "Confirmer")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(visible(app, NSPredicate(format: "label BEGINSWITH %@", "Le vélo 20117 vous est réservé pendant"), timeout: 3), "the booking does not wait for the star")
        XCTAssertTrue(visible(app, NSPredicate(format: "label CONTAINS %@", "a peut-être été retirée de vos favoris."), timeout: 15), "a sentence tells the uncertain star")
        XCTAssertFalse(app.buttons["Vérifier"].exists, "no question over the bikes")
    }

    func testTheBikesStayOpenWhenTheirStationIsNoLongerAFavourite() {
        let app = launch("favoriteSlow")
        let station = pin(app, "Bellecour / St Exupéry")
        XCTAssertTrue(station.waitForExistence(timeout: 30))
        station.tap()
        let star = app.buttons["Retirer des favoris"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        labelled(app, "Voir les vélos").tap()
        let bikes = app.buttons["Actualiser les vélos"]
        XCTAssertTrue(bikes.waitForExistence(timeout: 5))
        XCTAssertTrue(visible(app, NSPredicate(format: "label CONTAINS %@", "vos favoris"), timeout: 12), "the star is saved")
        sleep(2)
        XCTAssertTrue(bikes.exists, "the bikes stay open")
    }

    func testTheBikesStayOpenWhenTheAccountComesBack() {
        let app = launch("accountReturns")
        let retry = app.buttons["Réessayer"]
        XCTAssertTrue(retry.waitForExistence(timeout: 30), "Accueil shows the map while the account fails")
        sleep(8)
        retry.tap()
        let station = pin(app, "Bellecour / St Exupéry")
        XCTAssertTrue(station.waitForExistence(timeout: 5))
        station.tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 5))
        labelled(app, "Voir les vélos").tap()
        let bikes = app.buttons["Actualiser les vélos"]
        XCTAssertTrue(bikes.waitForExistence(timeout: 5))
        sleep(13)
        XCTAssertTrue(bikes.exists, "the bikes stay open")
        app.navigationBars.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Explorer les stations"].waitForExistence(timeout: 5), "Accueil comes back once they are closed")
    }

    func testABookingUsedElsewhereIsGoneOnReturnWhileTheAccountFails() {
        let app = launch("bookingUsed")
        XCTAssertTrue(app.buttons["Déverrouiller"].waitForExistence(timeout: 30))
        XCUIDevice.shared.press(.home)
        sleep(16)
        app.activate()
        XCTAssertTrue(app.buttons["Déverrouiller"].waitForNonExistence(timeout: 10), "the bookings are read although the account fails")
    }

    func testRetryingARefutedUnlockNeverBooks() {
        let app = launch("unlockRefuted")
        let unlock = labelled(app, "Déverrouiller")
        XCTAssertTrue(unlock.waitForExistence(timeout: 30))
        unlock.tap()
        XCTAssertTrue(labelled(app, "Confirmer").waitForExistence(timeout: 5))
        labelled(app, "Confirmer").tap()
        XCTAssertTrue(visible(app, "Vérifiez le déverrouillage"), "the answer is lost")
        tap(app, "Fermer")
        XCTAssertTrue(app.buttons["Vérifier"].waitForNonExistence(timeout: 5))
        sleep(2)
        labelled(app, "Réserver").tap()
        XCTAssertTrue(visible(app, "Vérifiez le déverrouillage"), "the unlock comes first")
        app.buttons["Vérifier"].tap()
        XCTAssertTrue(visible(app, "Le déverrouillage n’a pas abouti"), "the refusal is about the unlock")
        shot("unlock-refuted")
        sleep(1)
        labelled(app, "Réessayer").tap()
        XCTAssertTrue(visible(app, "Vérifiez le déverrouillage"), "the unlock is sent again")
        XCTAssertFalse(visible(app, NSPredicate(format: "label CONTAINS %@", "vous est réservé pendant"), timeout: 2), "no booking is sent")
    }

    func testNoFavouriteBeforeTheAccountIsRead() {
        let app = launch("accountSlow")
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 30), "the station opens before the account is read")
        XCTAssertFalse(app.buttons["Ajouter aux favoris"].exists || app.buttons["Retirer des favoris"].exists, "no star while the favourites are unknown")
        XCTAssertTrue(app.buttons["Retirer des favoris"].waitForExistence(timeout: 20), "the star comes with the account")
    }

    func testTheBikesStayOpenWhenTheStationIsReadAgainAndHasNoneLeft() {
        let app = launch("stationEmptied")
        let bikes = app.buttons["Actualiser les vélos"]
        XCTAssertTrue(bikes.waitForExistence(timeout: 30))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(62)
        app.activate()
        sleep(4)
        XCTAssertTrue(bikes.exists, "the sheet opened from the station stays open")
        shot("bikes-after-return")
        app.navigationBars.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "0 mécaniques")).firstMatch.waitForExistence(timeout: 5), "the station was read again")
    }

    func testTheStationsAreReadOnReturnWhenTheFirstReadFailed() {
        let app = launch("stationsLate")
        XCTAssertTrue(visible(app, "Les stations sont momentanément indisponibles.", timeout: 30))
        XCUIDevice.shared.press(.home)
        sleep(12)
        app.activate()
        XCTAssertTrue(pin(app, "Bellecour / St Exupéry").waitForExistence(timeout: 10), "the pins come back without Réessayer")
    }

    func testALateLocationLeavesTheCountdownOpen() {
        let app = launch("locationSlow")
        let station = pin(app, "Bellecour / St Exupéry")
        XCTAssertTrue(station.waitForExistence(timeout: 30))
        sleep(1)
        app.buttons["Stations autour de moi"].tap()
        station.tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 5))
        labelled(app, "Voir les vélos").tap()
        let bike = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "20449")).firstMatch
        XCTAssertTrue(bike.waitForExistence(timeout: 5))
        bike.tap()
        XCTAssertTrue(labelled(app, "Déverrouiller").waitForExistence(timeout: 5))
        labelled(app, "Déverrouiller").tap()
        XCTAssertTrue(labelled(app, "Confirmer").waitForExistence(timeout: 5))
        labelled(app, "Confirmer").tap()
        let taken = labelled(app, "J’ai mon vélo")
        XCTAssertTrue(taken.waitForExistence(timeout: 5))
        sleep(14)
        shot("countdown-after-location")
        XCTAssertTrue(taken.exists, "the countdown of the released bike stays open")
        taken.tap()
        XCTAssertTrue(visible(app, "Bellecour / St Exupéry"), "the station of the bike is still open")
    }

    func testLocatingDuringASearchOpensTheNearestStation() {
        let app = launch("locationSlow")
        let field = app.textFields["Rechercher une station"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("bellecour\n")
        sleep(1)
        app.buttons["Stations autour de moi"].tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 18), "the nearest station opens")
        XCTAssertTrue(visible(app, "Terreaux / Hôtel de Ville"))
        shot("locate-during-search")
    }

    func testALateLocationLeavesANewSearch() {
        let app = launch("locationSlow")
        let field = app.textFields["Rechercher une station"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        XCTAssertTrue(pin(app, "Bellecour / St Exupéry").waitForExistence(timeout: 10))
        app.buttons["Stations autour de moi"].tap()
        field.tap()
        field.typeText("perrache")
        sleep(14)
        XCTAssertEqual(field.value as? String, "perrache", "the search typed since is kept")
        XCTAssertFalse(labelled(app, "Voir les vélos").exists, "no other station opens")
    }

    func testAFavouriteRefusedByAnExpiredSessionLeavesTheLoginScreenAlone() {
        let app = launch("favoriteExpired")
        let station = pin(app, "Bellecour / St Exupéry")
        XCTAssertTrue(station.waitForExistence(timeout: 30))
        station.tap()
        let star = app.buttons["Retirer des favoris"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        app.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(visible(app, NSPredicate(format: "label BEGINSWITH %@", "Votre session a expiré"), timeout: 12))
        sleep(1)
        shot("favourite-expired")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Touchez son étoile")).firstMatch.exists, "no star is named where there is none")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Votre session a expiré")).count, 1)
    }

    func testARideAlreadyOverIsNotSaidToHaveStarted() {
        let app = launch("unlockEnded")
        let check = app.buttons["Vérifier"]
        XCTAssertTrue(check.waitForExistence(timeout: 30))
        check.tap()
        XCTAssertTrue(visible(app, "Votre trajet avec le vélo 20449 est terminé."), "the ride is over")
        shot("unlock-ended")
    }

    func testARideStartedByAnUncertainUnlockIsStillAnnouncedOnceTheSheetIsClosed() {
        let app = launch("unlockClosed")
        XCTAssertTrue(visible(app, "Vérifiez le déverrouillage", timeout: 30))
        tap(app, "Fermer")
        XCTAssertTrue(visible(app, "Trajet terminé", timeout: 45), "the ride is followed without the sheet")
        shot("unlock-closed")
    }

    func testTheFiguresStayWhenTheStatisticsCannotBeReadAgain() {
        let app = launch("statsRefreshFails")
        XCTAssertTrue(visible(app, "Minutes à vélo", timeout: 30))
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(visible(app, NSPredicate(format: "label CONTAINS %@", "actualis"), timeout: 10), "a message says that the refresh failed")
        shot("stats-refresh-failed")
        XCTAssertTrue(visible(app, "Minutes à vélo"), "the figures stay on screen")
    }

    func testANewPriceIsAskedBeforeAnInvitationIsPaidAgain() {
        let app = launch("inviteRepriced")
        let price = { (points: Int) in NSPredicate(format: "label BEGINSWITH %@", "\(points) points sont débités") }
        tap(app, "Obtenir une invitation", scroll: true)
        XCTAssertTrue(visible(app, price(50)))
        tap(app, "Confirmer")
        XCTAssertTrue(app.buttons["Vérifier mes points"].waitForExistence(timeout: 10), "the first request is uncertain")
        tap(app, "Fermer")
        sleep(2)
        tap(app, "Obtenir une invitation", scroll: true)
        XCTAssertTrue(visible(app, price(50)), "the pending request keeps its own price")
        tap(app, "Vérifier mes points")
        XCTAssertTrue(app.buttons["Je n’ai pas été débité, réessayer"].waitForExistence(timeout: 10), "the history shows no debit")
        sleep(1)
        tap(app, "Je n’ai pas été débité, réessayer")
        XCTAssertTrue(visible(app, price(80)), "the new price is shown")
        XCTAssertTrue(app.buttons["Confirmer"].waitForExistence(timeout: 5), "nothing is paid without a new confirmation")
        shot("invite-repriced")
    }

    func testCoordinatesKeptDifferentlyByVelovAreShownInTheForm() {
        let app = launch("profileDiffers")
        let address = app.textFields["Adresse"]
        XCTAssertTrue(address.waitForExistence(timeout: 30))
        address.tap()
        address.typeText(" bis")
        tap(app, "Enregistrer", scroll: true)
        tap(app, "Confirmer")
        XCTAssertTrue(app.buttons["Vérifier"].waitForExistence(timeout: 10), "the change is uncertain")
        sleep(4)
        tap(app, "Vérifier")
        XCTAssertTrue(visible(app, NSPredicate(format: "label BEGINSWITH %@", "Vélo’v affiche des coordonnées différentes"), timeout: 10))
        tap(app, "Annuler")
        XCTAssertTrue(app.buttons["Confirmer"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(address.value as? String, "2 place de l’Exemple", "the form shows what Vélo’v kept")
        shot("profile-differs")
    }

    func testACancelledRideIsLeftOutOfTheCountOnBothPages() {
        let app = launch("tripsCancelled")
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Trajets, 5")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 30), "the overview counts five rides")
        card.tap()
        XCTAssertTrue(visible(app, NSPredicate(format: "label ==[c] %@", "5 trajets")), "the page gives the same count")
        shot("trips-cancelled")
    }

    func testAnUnlockAnsweredAfterAMinuteSaysTheDelayIsOver() {
        let app = launch("unlockLate")
        XCTAssertTrue(visible(app, "Le délai est dépassé", timeout: 100), "the sixty seconds were spent waiting")
        shot("unlock-late")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "a commencé")).firstMatch.exists)
    }

    func testAnUnlockAnsweredAfterItsRideSaysTheRideIsOver() {
        let app = launch("unlockLateEnded")
        XCTAssertTrue(visible(app, "Votre trajet avec le vélo 20449 est terminé.", timeout: 100), "the ride ended before the answer was read")
        shot("unlock-late-ended")
        XCTAssertFalse(app.staticTexts["Le délai est dépassé"].exists)
    }

    func testAPinOpensItsStationDuringASearch() {
        let app = launch("stations")
        let field = app.textFields["Rechercher une station"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("part dieu\n")
        let perrache = pin(app, "Perrache")
        XCTAssertTrue(perrache.waitForExistence(timeout: 5))
        sleep(1)
        perrache.tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 5), "a pin still opens its station")
        XCTAssertTrue(visible(app, "Perrache"), "the station of the pin opens")
        shot("pin-during-search")
    }

    func testABookedBikeRefusedAtTheDockLeadsToTheOtherBikesOfItsStation() {
        let app = launch("unlockRefused")
        let other = labelled(app, "Choisir un autre vélo")
        XCTAssertTrue(other.waitForExistence(timeout: 30), "the refusal proposes another bike")
        other.tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 10), "the station of the booking opens")
        XCTAssertTrue(visible(app, "Bellecour / St Exupéry"))
        shot("other-bike-from-booking")
    }

    func testTheStationOfARefusedBikeOpensOnceTheStationsAreRead() {
        let app = launch("stationsLate")
        let unlock = app.buttons["Déverrouiller"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 30))
        unlock.tap()
        XCTAssertTrue(labelled(app, "Confirmer").waitForExistence(timeout: 5))
        labelled(app, "Confirmer").tap()
        let other = labelled(app, "Choisir un autre vélo")
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        other.tap()
        sleep(10)
        app.buttons["Réessayer"].tap()
        XCTAssertTrue(labelled(app, "Voir les vélos").waitForExistence(timeout: 10), "the station of the booking opens")
        XCTAssertTrue(visible(app, "Bellecour / St Exupéry"))
    }

    func testABannerSaysItsTitleOnce() {
        let app = launch("ongoingBanner")
        let banner = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Trajet en cours depuis")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 30))
        XCTAssertEqual(banner.label.components(separatedBy: "Trajet en cours").count, 2, banner.label)
    }

    func testTheCountdownStartsWhenTheUnlockIsSent() {
        let app = launch("unlockConfirm", slow: true)
        let confirm = labelled(app, "Confirmer")
        XCTAssertTrue(confirm.waitForExistence(timeout: 30))
        confirm.tap()
        let left = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Il reste ")).firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 20))
        let seconds = Int(left.label.filter(\.isNumber)) ?? 60
        XCTAssertLessThanOrEqual(seconds, 52, "the 8 seconds spent waiting for the answer are gone")
    }

    func testTheStationsStayOpenWithoutFavouriteNorBookingWhenTheAccountFails() {
        let app = launch("accountFailureStations")
        let bikes = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Voir les vélos")).firstMatch
        XCTAssertTrue(bikes.waitForExistence(timeout: 30), "a station still opens")
        XCTAssertTrue(visible(app, NSPredicate(format: "label CONTAINS %@", "Les stations restent disponibles."), timeout: 5), "the failure says what still works")
        XCTAssertTrue(app.buttons["Réessayer"].exists)
        XCTAssertFalse(app.buttons["Ajouter aux favoris"].exists || app.buttons["Retirer des favoris"].exists, "no favourite without the account")
        bikes.tap()
        let bike = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "20449")).firstMatch
        XCTAssertTrue(bike.waitForExistence(timeout: 10), "the bikes are listed")
        bike.tap()
        XCTAssertTrue(visible(app, "Vélo 20449"), "the bike page opens")
        XCTAssertFalse(app.buttons["Réserver"].exists || app.buttons["Déverrouiller"].exists, "no booking nor unlock without the account")
    }

    func testATripLeadsToTheFreePlacesFromAnyPage() {
        let app = launch("ongoingTrips")
        let find = app.buttons["Trouver une place"]
        XCTAssertTrue(find.waitForExistence(timeout: 30), "the trip banner shows on Trajets")
        find.tap()
        XCTAssertTrue(app.textFields["Rechercher une station"].waitForExistence(timeout: 10), "Stations opens")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".+, [0-9]+\u{a0}places? libres?")).firstMatch.waitForExistence(timeout: 10), "the pins count free places")
        shot("find-a-place")
    }

    func testARefusedBikeLeadsBackToTheListAndAnUncertainOneOnlyOffersToCheck() {
        let app = launch("bookRefused")
        let other = app.buttons["Choisir un autre vélo"]
        XCTAssertTrue(other.waitForExistence(timeout: 30), "the refusal proposes another bike")
        XCTAssertTrue(app.buttons["Réessayer"].exists)
        other.tap()
        XCTAssertTrue(other.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Actualiser les vélos"].waitForExistence(timeout: 10), "the station's bikes are shown again")
        shot("other-bike")

        let uncertain = launch("bookUncertain")
        XCTAssertTrue(uncertain.buttons["Vérifier"].waitForExistence(timeout: 30))
        for label in ["Confirmer", "Réessayer", "Choisir un autre vélo"] {
            XCTAssertFalse(uncertain.buttons[label].exists, "an uncertain booking never offers \(label)")
        }
    }

    private func tap(_ app: XCUIApplication, _ label: String, scroll: Bool = false) {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label))
        XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 10), "\(label) is shown")
        for _ in 0..<5 {
            if let button = matches.allElementsBoundByIndex.last(where: { $0.isHittable }) { return button.tap() }
            if scroll { app.swipeUp() } else { sleep(1) }
        }
        XCTFail("\(label) can be tapped")
    }

    func testATripChosenForSupportIsForgottenAtLogout() {
        let app = launch("contactUncertain")
        let restart = app.buttons["Écrire un nouveau message"]
        XCTAssertTrue(restart.waitForExistence(timeout: 30), "the first message is uncertain")
        tap(app, "Fermer")
        tap(app, "Annuler")
        tap(app, "Ignorer")
        tap(app, "Trajets")
        let disputed = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Trajet de Terreaux")).firstMatch
        XCTAssertTrue(disputed.waitForExistence(timeout: 10), "the disputed trip is listed")
        disputed.tap()
        tap(app, "Écrire au service client", scroll: true)
        XCTAssertTrue(restart.waitForExistence(timeout: 10), "support asked from the disputed trip shows the uncertain message")
        tap(app, "Fermer")
        tap(app, "Se déconnecter")
        let title = header(app, "Se déconnecter\u{a0}?")
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        sleep(1)
        let below = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Se déconnecter")).allElementsBoundByIndex.filter { $0.frame.minY > title.frame.maxY }
        if let confirm = below.first { confirm.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() } else {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.72, dy: title.frame.midY + 66)).tap()
        }
        let email = app.textFields["Adresse e-mail"]
        XCTAssertTrue(email.waitForExistence(timeout: 10), "the logout opens the login screen")
        email.tap()
        email.typeText("person@example.com")
        let code = app.secureTextFields["Code secret"]
        code.tap()
        code.typeText("123456")
        tap(app, "Se connecter")
        tap(app, "Compte")
        tap(app, "Écrire au service client", scroll: true)
        XCTAssertTrue(restart.waitForExistence(timeout: 10))
        restart.tap()
        let tripField = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Trajet (facultatif)")).firstMatch
        XCTAssertTrue(tripField.waitForExistence(timeout: 10), "the new message form is open")
        XCTAssertEqual(tripField.label, "Trajet (facultatif), Aucun", "the trip chosen before the logout is not chosen for the next session")
        shot("contact-after-logout")
    }

    func testTypedCoordinatesAreSentAfterTheConfirmationAndCloseTheForm() {
        let app = launch("profilePage")
        let address = app.textFields["Adresse"]
        XCTAssertTrue(address.waitForExistence(timeout: 30))
        address.tap()
        address.typeText(" bis")
        XCTAssertEqual((address.value as? String)?.contains("bis"), true, "the field takes what is typed")
        tap(app, "Enregistrer", scroll: true)
        XCTAssertTrue(visible(app, "Enregistrer les modifications\u{a0}?"), "the change is confirmed first")
        tap(app, "Confirmer")
        XCTAssertTrue(address.waitForNonExistence(timeout: 10), "the form closes once the change is accepted")
        XCTAssertTrue(visible(app, "Compte"))
        shot("profile-typed")
    }

    func testAnEditedFormAsksBeforeItIsLeft() {
        let app = launch("profilePage")
        XCTAssertTrue(visible(app, "Modifier mes coordonnées", timeout: 30))
        let country = app.buttons["Pays, France"]
        XCTAssertTrue(country.waitForExistence(timeout: 5))
        country.tap()
        let belgium = app.buttons["Belgique"]
        XCTAssertTrue(belgium.waitForExistence(timeout: 5))
        belgium.tap()
        XCTAssertTrue(app.buttons["Pays, Belgique"].waitForExistence(timeout: 5), "the form is edited")
        let ask = header(app, "Ignorer les modifications\u{a0}?")
        let keep = { app.buttons["Continuer la saisie"].tap() }

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "the system back button asks before discarding")
        XCTAssertTrue(app.buttons["Ignorer"].isHittable && app.buttons["Continuer la saisie"].isHittable, "both choices are shown")
        shot("leave-back")
        keep()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 5), "Continuer la saisie keeps the edits")
        XCTAssertTrue(visible(app, "Modifier mes coordonnées"), "keeping the edits stays on the form")

        swipeBack(app)
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "swipe-back asks before discarding")
        keep()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 5))
        XCTAssertTrue(visible(app, "Modifier mes coordonnées"), "the swipe left the form in place")

        app.buttons["Accueil"].tap()
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "switching tab asks before discarding")
        app.buttons["Ignorer"].tap()
        XCTAssertTrue(visible(app, "Vue d’ensemble"), "discarding goes to the tapped tab")
        shot("leave-tab")
        app.buttons.matching(NSPredicate(format: "label == %@", "Compte")).firstMatch.tap()
        XCTAssertTrue(visible(app, "Compte"), "the discarded form is no longer on the Compte stack")
        XCTAssertFalse(visible(app, "Modifier mes coordonnées", timeout: 1))
    }
}
