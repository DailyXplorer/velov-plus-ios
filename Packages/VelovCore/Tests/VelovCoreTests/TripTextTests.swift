import XCTest
@testable import VelovCore

final class TripTextTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_791_787_320)

    private func trip(from: String? = "Bellecour", to: String? = "Part-Dieu", ended: Bool = true, earned: Double = 0, spent: Double = 0) -> Trip {
        Trip(id: "t", startedAt: start, endedAt: ended ? start.addingTimeInterval(19 * 60) : nil, startStation: from, endStation: to,
             bikeType: .electrical, duration: 19, price: 0, pointsEarned: earned, pointsSpent: spent)
    }

    func testATripSaysItsDateAndTimesInOneSentence() {
        XCTAssertEqual(tripTimes(trip()), "12 octobre 2026, de 08:42 à 09:01")
        XCTAssertEqual(tripTimes(trip(ended: false)), "12 octobre 2026, à 08:42")
        XCTAssertEqual(tripTimes(Trip(id: "x")), "Date indisponible")
    }

    func testThePointsAreASentenceAndSilentWhenThereAreNone() {
        XCTAssertNil(tripPoints(trip()))
        XCTAssertEqual(tripPoints(trip(earned: 1)), "Vous avez gagné 1\u{a0}point.")
        XCTAssertEqual(tripPoints(trip(spent: 30)), "Vous avez dépensé 30\u{a0}points.")
        XCTAssertEqual(tripPoints(trip(earned: 5, spent: 10)), "Vous avez gagné 5\u{a0}points et dépensé 10\u{a0}points.")
    }

    func testAMissingStationIsSaidInsteadOfInvented() {
        XCTAssertEqual(TripStops(trip()).end, "Part-Dieu")
        XCTAssertTrue(TripStops(trip()).complete)
        XCTAssertEqual(TripStops(trip(to: nil)).end, "La station d’arrivée n’est pas connue")
        XCTAssertEqual(TripStops(trip(from: nil, to: nil)).end, "Les stations ne sont pas connues")
        XCTAssertFalse(TripStops(trip(from: nil, to: nil)).complete)
    }

    func testVoiceOverReadsTheWholeTrip() {
        let spoken = spokenTrip(trip())
        XCTAssertTrue(spoken.hasPrefix("Trajet de Bellecour à Part-Dieu. Vélo électrique. "), spoken)
        XCTAssertTrue(spokenTrip(trip(to: nil)).hasPrefix("Trajet depuis Bellecour. La station d’arrivée n’est pas connue."))
        XCTAssertTrue(spokenTrip(trip(from: nil, to: nil)).hasPrefix("Trajet Vélo’v. Les stations ne sont pas connues."))
    }
}
