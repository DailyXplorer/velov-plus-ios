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

    private func ride(bike: Int = 20449, start: TimeInterval, end: TimeInterval? = nil) -> Trip {
        Trip(id: "t", status: end == nil ? "STARTED" : "FINISHED", startedAt: sent.addingTimeInterval(start), endedAt: end.map(sent.addingTimeInterval), bikeNumber: bike)
    }

    private func departure(after delay: TimeInterval, listed: [Trip]? = [], limit: TimeInterval = 10, read: @escaping @Sendable () async throws -> TripCheck) async -> Departure {
        await VelovCore.departure(ongoing: listed, bike: 20449, sentAt: sent, limit: limit, now: { self.sent.addingTimeInterval(delay) }, read: read)
    }

    func testAClearAnswerReadAfterItsRideFindsTheRideOver() async {
        let over = TripCheck(ongoing: [], latest: ride(start: 20, end: 900))
        let found = await departure(after: 1200) { over }
        XCTAssertEqual(found, over.latest.map(Departure.over))
        let unlisted = await departure(after: 1200, listed: nil) { over }
        XCTAssertEqual(unlisted, over.latest.map(Departure.over), "the list that came with the answer was lost")
        let riding = ride(start: 20)
        let pulled = await departure(after: 70) { TripCheck(ongoing: [riding], latest: nil) }
        XCTAssertEqual(pulled, .riding(riding), "the bike was pulled after the first list")
    }

    func testALateAnswerProvesNothingWithoutARideOfThisBikeSinceTheRequest() async {
        for trips in [TripCheck(ongoing: [], latest: nil), TripCheck(ongoing: nil, latest: nil),
                      TripCheck(ongoing: [], latest: ride(start: -90, end: -30)), TripCheck(ongoing: [], latest: ride(start: -3600, end: 5)),
                      TripCheck(ongoing: [], latest: ride(bike: 7, start: 20, end: 900)), TripCheck(ongoing: [ride(bike: 7, start: 20)], latest: nil)] {
            let found = await departure(after: 1200) { trips }
            XCTAssertEqual(found, .unseen)
        }
        let failed = await departure(after: 1200) { throw VelovError(.unavailable, "x") }
        XCTAssertEqual(failed, .unseen)
    }

    func testTheTripsAreReadAgainOnlyAfterTheDelayAndNeverForLong() async {
        let riding = ride(start: 5)
        let early = await departure(after: 59) { XCTFail("the bike may still leave the dock"); throw CancellationError() }
        XCTAssertEqual(early, .unseen)
        let listed = await departure(after: 1200, listed: [riding]) { XCTFail("the ride is already known"); throw CancellationError() }
        XCTAssertEqual(listed, .riding(riding))
        let other = await departure(after: 12, listed: [ride(bike: 7, start: 5)]) { throw CancellationError() }
        XCTAssertEqual(other, .unseen, "the ride of another bike is not this one")
        let started = Date()
        let slow = await departure(after: 1200, limit: 0.1) {
            try await Task.sleep(for: .seconds(20))
            return TripCheck(ongoing: [], latest: nil)
        }
        XCTAssertEqual(slow, .unseen)
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testAReadSharedWithAnotherScreenDoesNotHoldTheAnswer() async {
        let shared = Task { try? await Task.sleep(for: .seconds(3)) }
        defer { shared.cancel() }
        let started = Date()
        let found = await departure(after: 1200, limit: 0.1) {
            await shared.value
            return TripCheck(ongoing: [], latest: nil)
        }
        XCTAssertEqual(found, .unseen)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2, "a shared read goes on when one of its readers leaves")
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
