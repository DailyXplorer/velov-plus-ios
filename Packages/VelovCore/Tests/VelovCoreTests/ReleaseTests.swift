import XCTest
@testable import VelovCore

final class ReleaseTests: XCTestCase {
    private let sent = Date(timeIntervalSince1970: 1_790_000_000)

    private func release(after delay: TimeInterval) -> Release? {
        Release(stationName: "Bellecour", standNumber: 2, bikeNumber: 20449, sentAt: sent, now: sent.addingTimeInterval(delay))
    }

    func testTheSecondsLeftAreCountedFromTheRequestNotFromTheAnswer() {
        let release = release(after: 12)
        XCTAssertEqual(release?.until, sent.addingTimeInterval(60))
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(12)), 48)
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(59.8)), 0)
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(90)), 0)
        XCTAssertEqual(release?.secondsLeft(at: sent.addingTimeInterval(-30)), 60, "a clock set back never shows more than the whole delay")
    }

    func testAnUnlockConfirmedAfterTheDelayShowsNoCountdown() {
        XCTAssertNil(release(after: 60))
        XCTAssertNotNil(release(after: 59))
    }

    @MainActor
    func testTheRequestTimeSurvivesAnUncertainAnswerThatComesMuchLater() async {
        var now = sent
        let operations = Operations(backing: InMemoryOperationBacking(), account: "contact@example.com", now: { now })
        _ = await operations.runOnce(OperationKey.unlock(20449), meta: Intent.sent(at: sent)) {
            now = sent.addingTimeInterval(30)
            return noAnswer(Messages.unlockNoAnswer)
        }
        let held = operations.get(OperationKey.unlock(20449))
        XCTAssertEqual(held?.at, sent.addingTimeInterval(30))
        XCTAssertEqual(held.flatMap { Intent.sentAt($0.meta) }, sent)
        XCTAssertNil(Intent.sentAt([:]))
    }

    func testAnotherBikeIsProposedOnlyWhenTheRefusalIsAboutThisOne() {
        XCTAssertFalse(bookingOutcome(httpStatus: 409, code: "booking.exception.bike.already.reserved", detail: nil).allowsSameBike)
        XCTAssertTrue(Outcome.refusal("local.unavailable", Messages.notSent).allowsSameBike)
        XCTAssertTrue(Outcome.refusal("network", Messages.notApplied).allowsSameBike)
    }
}
