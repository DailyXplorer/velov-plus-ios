import XCTest
@testable import VelovCore

final class ToastTests: XCTestCase {
    func testANewToastReplacesTheShownOne() {
        var slot = ToastSlot()
        let first = slot.show("Votre position est introuvable pour le moment.")
        let second = slot.show("Les vélos de cette station sont momentanément indisponibles.")
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(slot.current, second)
    }

    func testTheTimerOfAReplacedToastDoesNotCloseTheNewOne() {
        var slot = ToastSlot()
        let first = slot.show("La localisation a pris trop de temps. Réessayez.")
        let second = slot.show("La localisation a pris trop de temps. Réessayez.")
        slot.dismiss(first.id)
        XCTAssertEqual(slot.current, second)
        slot.dismiss(second.id)
        XCTAssertNil(slot.current)
    }

    func testTheActionTravelsWithTheToast() {
        var slot = ToastSlot()
        slot.show(LocationFailure.denied.message, action: LocationFailure.denied.action)
        XCTAssertEqual(slot.current?.action, .openSettings)
    }

    func testAConfirmationHasItsOwnToneAndANoticeKeepsTheDefaultOne() {
        var slot = ToastSlot()
        XCTAssertEqual(slot.show("Réessayez dans un instant.").tone, .notice)
        let done = slot.show(favoriteSaved("Bellecour", on: true), tone: .done)
        XCTAssertEqual(slot.current, done)
        XCTAssertEqual(done.tone, .done)
        XCTAssertEqual(done.message, "La station Bellecour a été ajoutée à vos favoris.")
        XCTAssertEqual(favoriteSaved("Bellecour", on: false), "La station Bellecour a été retirée de vos favoris.")
        XCTAssertEqual(favoriteUnsure("Bellecour", on: true), "Vélo’v ne répond pas. La station Bellecour a peut-être été ajoutée à vos favoris. Touchez son étoile pour vérifier.")
        XCTAssertEqual(favoriteUnsure("Bellecour", on: false), "Vélo’v ne répond pas. La station Bellecour a peut-être été retirée de vos favoris. Touchez son étoile pour vérifier.")
    }
}
