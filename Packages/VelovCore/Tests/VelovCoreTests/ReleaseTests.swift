import XCTest
@testable import VelovCore

final class ReleaseTests: XCTestCase {
    private let sent = Date(timeIntervalSince1970: 1_790_000_000)

    private func release(after delay: TimeInterval, tripListed: Bool = false) -> Release? {
        Release(stationName: "Bellecour", standNumber: 2, bikeNumber: 20449, sentAt: sent, tripListed: tripListed, now: sent.addingTimeInterval(delay))
    }

    func testTheSecondsLeftAreCountedFromTheRequestNotFromTheAnswer() {
        let release = release(after: 12)
        XCTAssertEqual(release?.until, sent.addingTimeInterval(60))
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(12)), 48)
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(59.8)), 0)
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(90)), 0)
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(-30)), 60, "a clock set back never shows more than the whole delay")
    }

    func testAClearAnswerReadAfterTheDelaySaysSoUnlessTheTripIsListed() {
        XCTAssertEqual(release(after: 61)?.secondsLeft(at: sent.addingTimeInterval(61)), 0, "nothing proves that the bike left the dock")
        XCTAssertNil(release(after: 60, tripListed: true), "the bike has left the dock")
        XCTAssertNotNil(release(after: 59, tripListed: true))
    }

    func testAnotherBikeIsProposedOnlyWhenTheRefusalIsAboutThisOne() {
        XCTAssertFalse(bookingOutcome(httpStatus: 409, code: "booking.exception.bike.already.reserved", detail: nil).allowsSameBike)
        XCTAssertTrue(Outcome.refusal("local.unavailable", Messages.notSent).allowsSameBike)
        XCTAssertTrue(Outcome.refusal("network", Messages.notApplied).allowsSameBike)
        for code in ["trips.exception.bookings.already.reserved", "kiwi.exception.no.release.bike"] {
            XCTAssertFalse(releaseOutcome(httpStatus: 404, code: code, detail: nil, transactionState: nil).allowsSameBike, code)
        }
        XCTAssertFalse(releaseOutcome(httpStatus: 200, code: nil, detail: nil, transactionState: "NOT_CONNECTED").allowsSameBike)
        XCTAssertFalse(Outcome.refusal("local.bike.gone", "x").allowsSameBike)
    }

    func testARefusalAboutTheAccountNeverProposesAnotherBike() {
        for code in ["trips.exception.invalid.customer.maxBikesRented", "kiwi.exception.customer.rent.time.limit", "kiwi.exception.customer.insuffisant.right",
                     "kiwi.exception.customer.paymentmode.not.valid", "trips.exception.invalid.customer.credit"] {
            XCTAssertTrue(releaseOutcome(httpStatus: 403, code: code, detail: nil, transactionState: nil).allowsSameBike, code)
        }
        XCTAssertTrue(bookingOutcome(httpStatus: 403, code: "bookings.exception.not.authorized", detail: nil).allowsSameBike)
        XCTAssertTrue(Outcome.refusal("local.no.subscription", "x").allowsSameBike)
        XCTAssertTrue(Outcome.refusal("local.expired", Messages.sessionExpired).allowsSameBike)
        XCTAssertTrue(releaseOutcome(httpStatus: 403, code: "other", detail: nil, transactionState: nil).allowsSameBike)
    }
}
