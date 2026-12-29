import XCTest
@testable import VelovCore

final class ProfileDraftTests: XCTestCase {
    let profile = Profile(firstName: "jean-pierre", lastName: "de la tour", email: "jp@example.com", locked: false, complete: true, phoneNumber: "+33600000000",
                          address: "1 rue Exemple", addressComplement: nil, zipCode: "69002", city: "Lyon", country: "FR", favorites: [])

    func testTheDraftShowsTheNamesCapitalisedAndSendsNothingUntouched() {
        let draft = ProfileDraft(profile)
        XCTAssertEqual([draft.firstName, draft.lastName], ["Jean-Pierre", "De la Tour"])
        XCTAssertNil(reviewProfile(profile, draft))
        var spaced = draft
        spaced.firstName = "  Jean-Pierre "
        XCTAssertNil(reviewProfile(profile, spaced), "only the capitals differ from what Vélo’v stores")
    }

    func testAChangedNameIsSentCleanedAndAloneOrRefusedWithItsMessage() throws {
        var draft = ProfileDraft(profile)
        draft.lastName = " Dupont   Lajoie "
        XCTAssertEqual(try reviewProfile(profile, draft)?.get(), ProfileBody(lastName: "Dupont Lajoie"))
        draft.lastName = " "
        XCTAssertEqual(reviewProfile(profile, draft).map { if case .failure(let problem) = $0 { problem.message } else { "" } }, "Saisissez votre nom.")
        draft.lastName = "Dupont"
        draft.firstName = "J3an"
        guard case .failure(let problem)? = reviewProfile(profile, draft) else { return XCTFail("accepted") }
        XCTAssertEqual(problem.message, "Ce prénom n’est pas valide. Utilisez uniquement des lettres, des espaces, des apostrophes et des traits d’union, avec 50\u{a0}caractères au plus.")
    }

    func testAnUntouchedCountryIsNotSentWhenTheAccountHasNone() {
        var stored = profile
        stored.country = nil
        let draft = ProfileDraft(stored)
        XCTAssertEqual(draft.country, "FR")
        XCTAssertNil(reviewProfile(stored, draft))
    }

    func testARefreshedAccountKeepsWhatIsBeingTypedAndUpdatesTheRest() throws {
        var draft = ProfileDraft(profile)
        draft.city = "Villeurbanne"
        var stored = profile
        stored.address = "2 rue Exemple"
        stored.country = "BE"
        let next = draft.rebased(from: profile, to: stored)
        XCTAssertEqual([next.address, next.city, next.country], ["2 rue Exemple", "Villeurbanne", "BE"])
        XCTAssertEqual(try reviewProfile(stored, next)?.get(), ProfileBody(city: "Villeurbanne"))
    }

    func testTheFieldsVelovKeptDifferentlyShowItsValuesAndTheOthersWhatWasTyped() {
        var stored = profile
        stored.address = "2 RUE EXEMPLE"
        stored.phoneNumber = "+33698765432"
        var draft = ProfileDraft(profile)
        draft.address = "2 rue de l’Exemple"
        draft.phone = "06 98 76 54 33"
        draft.city = "Villeurbanne"
        let sent = ProfileBody(address: ProfileAddress(name: "2 rue de l’Exemple", complement: ""), phoneNumber: "+33698765433")
        let early = draft.dropping(sent, for: profile).rebased(from: profile, to: stored)
        let late = draft.rebased(from: profile, to: stored).dropping(sent, for: stored)
        for next in [early, late] { XCTAssertEqual([next.address, next.phone, next.city], ["2 RUE EXEMPLE", "+33698765432", "Villeurbanne"]) }
    }

    func testTheOtherFieldsKeepTheirChecksAndOnlyWhatChangedIsSent() throws {
        var draft = ProfileDraft(profile)
        draft.city = "Villeurbanne"
        draft.phone = "06 12 34 56 78"
        XCTAssertEqual(try reviewProfile(profile, draft)?.get(), ProfileBody(city: "Villeurbanne", phoneNumber: "+33612345678"))
        draft.address = ""
        guard case .failure(let problem)? = reviewProfile(profile, draft) else { return XCTFail("accepted") }
        XCTAssertEqual(problem.message, "Saisissez une adresse.")
    }
}
