import XCTest
@testable import VelovCore

@MainActor
final class TripEndTests: XCTestCase {
    final class Store: TripEndStore {
        var values: [String: Any] = [:]
        func string(forKey key: String) -> String? { values[key] as? String }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    let now = date("2026-10-29T12:00:00")

    func finished(_ id: String, endedMinutesAgo: Double, rated: Bool = false, status: String = "FINISHED") -> Trip {
        let end = now.addingTimeInterval(-endedMinutesAgo * 60)
        return Trip(id: id, status: status, startedAt: end.addingTimeInterval(-600), endedAt: end, bikeNumber: 20449, isRated: rated)
    }

    func testFiveAndFourStarsRecommendThreeAndTwoReportAMinorProblemOneASeriousOne() {
        XCTAssertEqual((1...5).map(StarRating.vote), [.warn(30), .warn(60), .warn(60), .recommend, .recommend])
        XCTAssertEqual((1...5).map { StarRating.labels[$0]! }, ["À réparer", "Décevant", "Moyen", "Bien", "Parfait"])
    }

    func testARatingPostsTheStarsVoteOnceAndKeepsTheRawStatusOfARefusal() async throws {
        let auth = WriteAuth(accountId: "acc-1", token: "app", identity: "user")
        let server = MockServer { _, _ in .json(["bikeId": 20449, "recommended": false, "contract": "lyon", "rating": 60]) }
        let ok = try await Writes.rate(auth, tripId: "trip-1", bikeNumber: 20449, vote: StarRating.vote(2), http: server.transport)
        XCTAssertTrue(ok.ok)
        XCTAssertEqual(server.calls.map(\.bodyText), [#"{"bikeId":20449,"recommended":false,"contract":"lyon","rating":60}"#])
        let refused = MockServer { _, _ in .json(["code": "trips.exception.rating", "message": "Already rated"], status: 409) }
        let outcome = try await Writes.rate(auth, tripId: "trip-1", bikeNumber: 20449, vote: .recommend, http: refused.transport)
        XCTAssertEqual([String(outcome.httpStatus), outcome.code, outcome.detail], ["409", "trips.exception.rating", "Already rated"])
        XCTAssertEqual(outcome.message, "Vélo’v a refusé cette note.")
        let lost = MockServer { _, _ in .failure(.networkConnectionLost) }
        let silent = try await Writes.rate(auth, tripId: "trip-1", bikeNumber: 20449, vote: .recommend, http: lost.transport)
        XCTAssertEqual([String(silent.httpStatus), silent.code, silent.message], ["0", "network", Messages.ratingUnconfirmed])
        XCTAssertEqual(lost.calls.count, 1)
    }

    func testTheGreetingOffersOnlyTheLatestFinishedRateableTripNeverDismissedHere() {
        let store = Store()
        let latest = finished("late", endedMinutesAgo: 30)
        let trips = [finished("early", endedMinutesAgo: 90), latest, finished("error", endedMinutesAgo: 5, status: "ERROR")]
        XCTAssertEqual(latestFinished(trips)?.id, "late")
        XCTAssertEqual(tripToGreet(trips, store: store, now: now)?.id, "late")
        dismissTrip(store, "late")
        XCTAssertTrue(wasDismissed(store, "late"))
        XCTAssertNil(tripToGreet(trips, store: store, now: now))
        XCTAssertNil(tripToGreet([finished("rated", endedMinutesAgo: 10, rated: true)], store: Store(), now: now))
        XCTAssertNil(tripToGreet([finished("old", endedMinutesAgo: 181)], store: Store(), now: now))
    }

    func testACancelledOrAlreadyClosedRideDeservesNoSheet() {
        let store = Store()
        dismissTrip(store, "closed")
        XCTAssertTrue(deservesSheet(finished("done", endedMinutesAgo: 1), store: store))
        XCTAssertTrue(deservesSheet(finished("error", endedMinutesAgo: 1, status: "ERROR"), store: store))
        XCTAssertFalse(deservesSheet(finished("cancelled", endedMinutesAgo: 1, status: "REVERSED"), store: store))
        XCTAssertFalse(deservesSheet(finished("closed", endedMinutesAgo: 1), store: store))
    }

    func testTheLaunchGreetingWaitsUntilTheTripsAndTheOngoingTripAreKnown() {
        let latest = finished("late", endedMinutesAgo: 30)
        XCTAssertEqual(greeting(trips: nil, ongoing: [], store: Store(), now: now), .undecided, "the history could not be read")
        XCTAssertEqual(greeting(trips: [latest], ongoing: nil, store: Store(), now: now), .undecided, "the ongoing trip could not be read")
        XCTAssertEqual(greeting(trips: [latest], ongoing: [], store: Store(), now: now), .trip(latest))
        XCTAssertEqual(greeting(trips: [latest], ongoing: [finished("ride", endedMinutesAgo: 0)], store: Store(), now: now), .nothing)
        XCTAssertEqual(greeting(trips: [], ongoing: [], store: Store(), now: now), .nothing)
    }

    final class Harness {
        var clock: Date
        var answers: [Result<TripCheck, Error>] = []
        var checks = 0
        var docked: [(String, Trip?)] = []
        var visible = true
        var timers: [(delay: TimeInterval, fire: @MainActor () async -> Void, cancelled: Bool)] = []
        init(clock: Date) { self.clock = clock }
        var pending: Int { timers.filter { !$0.cancelled }.count }
    }

    func watch(_ harness: Harness) -> DockWatch {
        DockWatch(check: {
            harness.checks += 1
            guard !harness.answers.isEmpty else { throw URLError(.notConnectedToInternet) }
            return try harness.answers.removeFirst().get()
        }, docked: { harness.docked.append(($0, $1)) }, visible: { harness.visible }, now: { harness.clock }, schedule: { delay, fire in
            harness.timers.append((delay, fire, false))
            let index = harness.timers.count - 1
            return { harness.timers[index].cancelled = true }
        })
    }

    func fire(_ harness: Harness) async {
        guard let index = harness.timers.lastIndex(where: { !$0.cancelled }) else { return XCTFail("no timer") }
        harness.timers[index].cancelled = true
        harness.clock += harness.timers[index].delay
        await harness.timers[index].fire()
    }

    func riding(_ id: String) -> TripCheck { TripCheck(ongoing: [Trip(id: id, status: "STARTED")], latest: nil) }

    func testAnOngoingTripIsPolledEvery20SecondsAndTheDockFiresOnceWithTheLatestTrip() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        XCTAssertEqual(harness.timers.map(\.delay), [20])
        harness.answers = [.success(riding("t-1")), .success(TripCheck(ongoing: [], latest: finished("t-1", endedMinutesAgo: 0)))]
        await fire(harness)
        XCTAssertEqual(harness.checks, 1)
        XCTAssertEqual(harness.pending, 1)
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])
        XCTAssertEqual(harness.docked.first?.1?.id, "t-1")
        XCTAssertFalse(watch.active)
        XCTAssertEqual(harness.pending, 0)
    }

    func testAFailedOrUnansweredCheckIsTriedAgainNextRoundAndNeverDocks() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        harness.answers = [.failure(URLError(.timedOut)), .success(TripCheck(ongoing: nil, latest: nil))]
        await fire(harness)
        await fire(harness)
        XCTAssertEqual(harness.checks, 2)
        XCTAssertEqual(harness.timers.map(\.delay), [20, 40, 80])
        XCTAssertTrue(harness.docked.isEmpty)
        XCTAssertTrue(watch.active)
        XCTAssertEqual(harness.pending, 1)
    }

    func testAfterAnUnlockTheWatchWaitsForTheTripThenGivesUpAfterTwoMinutes() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow(nil)
        harness.answers = Array(repeating: .success(TripCheck(ongoing: [], latest: finished("before", endedMinutesAgo: 1))), count: 6)
        for _ in 0..<5 { await fire(harness) }
        XCTAssertTrue(watch.active, "100 s after the unlock")
        await fire(harness)
        XCTAssertFalse(watch.active)
        XCTAssertTrue(harness.docked.isEmpty)

        let second = Harness(clock: now)
        let next = self.watch(second)
        next.follow(nil)
        second.answers = [.success(riding("t-2")), .success(TripCheck(ongoing: [], latest: finished("t-2", endedMinutesAgo: -1)))]
        await fire(second)
        await fire(second)
        XCTAssertEqual(second.docked.map(\.0), ["t-2"])

        let third = Harness(clock: now)
        let last = self.watch(third)
        last.follow(nil)
        let earlier = Trip(id: "earlier", status: "FINISHED", startedAt: now.addingTimeInterval(-Reconcile.startSlack - 1), endedAt: now.addingTimeInterval(60),
                           bikeNumber: 20449, isRated: false)
        third.answers = Array(repeating: .success(TripCheck(ongoing: [], latest: earlier)), count: 6)
        for _ in 0..<6 { await fire(third) }
        XCTAssertFalse(last.active)
        XCTAssertTrue(third.docked.isEmpty, "a trip started before the unlock window is not this unlock's")
    }

    func testARideOverBeforeTheUnlockIsAnsweredDocksFromTheHourItWasSent() async {
        for (sentAt, docked) in [(now.addingTimeInterval(-90), ["t-1"]), (nil, [])] as [(Date?, [String])] {
            let harness = Harness(clock: now)
            let watch = watch(harness)
            watch.follow(nil, bike: 20449, sentAt: sentAt)
            let ride = Trip(id: "t-1", status: "FINISHED", startedAt: now.addingTimeInterval(-85), endedAt: now.addingTimeInterval(-10), bikeNumber: 20449, isRated: false)
            harness.answers = [.success(TripCheck(ongoing: [], latest: ride))]
            await fire(harness)
            XCTAssertEqual(harness.docked.map(\.0), docked)
        }
    }

    func testAnUnlockIsGivenFiveMinutesOfClockDifference() {
        let ride = { (early: TimeInterval) in
            Trip(id: "t-1", status: "FINISHED", startedAt: self.now.addingTimeInterval(-early), endedAt: self.now.addingTimeInterval(60), bikeNumber: 7, isRated: false)
        }
        XCTAssertTrue(riddenSince(ride(299), bike: 7, sentAt: now))
        XCTAssertFalse(riddenSince(ride(301), bike: 7, sentAt: now))
    }

    func testARideHiddenInTheBackgroundAfterAnUnlockStillDocksWithTheTripThatStartedAfterIt() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow(nil)
        harness.clock += 5
        harness.visible = false
        await watch.visibilityChanged()
        XCTAssertEqual(harness.pending, 0)
        XCTAssertEqual(harness.checks, 0)
        harness.clock += 280
        let ride = Trip(id: "t-1", status: "FINISHED", startedAt: now.addingTimeInterval(10), endedAt: now.addingTimeInterval(240),
                        bikeNumber: 20449, isRated: false)
        harness.answers = [.success(TripCheck(ongoing: [], latest: ride))]
        harness.visible = true
        await watch.visibilityChanged()
        XCTAssertEqual(harness.checks, 1)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])
        XCTAssertEqual(harness.docked.first?.1?.id, "t-1")
        XCTAssertFalse(watch.active)
        XCTAssertEqual(harness.pending, 0)
    }

    func testAShortRideInsideTheUnlockGraceDocksOnTheFirstCheckThatSeesIt() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow(nil)
        harness.clock += 5
        harness.visible = false
        await watch.visibilityChanged()
        harness.clock += 85
        let ride = Trip(id: "t-1", status: "FINISHED", startedAt: now.addingTimeInterval(10), endedAt: now.addingTimeInterval(80),
                        bikeNumber: 20449, isRated: false)
        harness.answers = [.success(TripCheck(ongoing: [], latest: ride))]
        harness.visible = true
        await watch.visibilityChanged()
        XCTAssertEqual(harness.checks, 1)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])
        XCTAssertFalse(watch.active)
    }

    func testADockWaitsForTheTripToReachTheHistoryThenDocksAnywayAfterTwoMinutes() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        let lagging = TripCheck(ongoing: [], latest: finished("t-0", endedMinutesAgo: 30))
        harness.answers = [.success(lagging), .success(TripCheck(ongoing: [], latest: finished("t-1", endedMinutesAgo: -1)))]
        await fire(harness)
        XCTAssertTrue(harness.docked.isEmpty, "the history does not hold the trip yet")
        XCTAssertTrue(watch.active)
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])
        XCTAssertEqual(harness.docked.first?.1?.id, "t-1")
        XCTAssertFalse(watch.active)

        let second = Harness(clock: now)
        let late = self.watch(second)
        late.follow("t-1")
        second.answers = Array(repeating: .success(lagging), count: 7)
        for _ in 0..<6 { await fire(second) }
        XCTAssertTrue(second.docked.isEmpty, "100 s after the trip left the ongoing list")
        await fire(second)
        XCTAssertEqual(second.docked.map(\.0), ["t-1"])
        XCTAssertFalse(late.active)
    }

    func testInTheBackgroundNothingIsSentAndTheForegroundChecksAtOnce() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        harness.visible = false
        await fire(harness)
        XCTAssertEqual(harness.checks, 0)
        XCTAssertEqual(harness.pending, 0, "paused until the app comes back")
        harness.visible = true
        harness.answers = [.success(TripCheck(ongoing: [], latest: finished("t-1", endedMinutesAgo: 0)))]
        await watch.visibilityChanged()
        XCTAssertEqual(harness.checks, 1)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])
    }

    func testTheWatchStopsAfterThreeHours() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        harness.answers = Array(repeating: .success(riding("t-1")), count: 600)
        var rounds = 0
        while watch.active && rounds < 600 { await fire(harness); rounds += 1 }
        XCTAssertFalse(watch.active)
        XCTAssertEqual(harness.checks, 539, "3 h of 20 s rounds, the last one only stops")
        XCTAssertTrue(harness.docked.isEmpty)
    }

    func testComingBackAfterThreeHoursChecksAtOnceAndFollowsTheRideAgain() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        harness.visible = false
        await watch.visibilityChanged()
        harness.clock += 3 * 3600 + 35 * 60
        harness.visible = true
        harness.answers = [.success(TripCheck(ongoing: [], latest: finished("t-1", endedMinutesAgo: -210)))]
        await watch.visibilityChanged()
        XCTAssertEqual(harness.checks, 1)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])

        let longer = Harness(clock: now)
        let open = self.watch(longer)
        open.follow("t-2")
        longer.answers = Array(repeating: .success(riding("t-2")), count: 600)
        while open.active { await fire(longer) }
        XCTAssertEqual(longer.pending, 0, "nothing is sent after three hours on screen")
        longer.clock += 3600
        await open.visibilityChanged()
        XCTAssertTrue(open.active)
        XCTAssertEqual(longer.checks, 540)
        XCTAssertEqual(longer.pending, 1)
        while open.active { await fire(longer) }
        open.follow("t-2")
        XCTAssertTrue(open.active, "a refresh that still lists the ride starts the three hours again")
    }

    func testARideReturnedBeforeAnotherOneStartedIsStillAnnounced() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("a")
        harness.answers = Array(repeating: .success(riding("b")), count: 7) + [.success(TripCheck(ongoing: [], latest: finished("b", endedMinutesAgo: -3)))]
        for _ in 0..<6 { await fire(harness) }
        XCTAssertTrue(harness.docked.isEmpty, "the history has two minutes to show the first ride")
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["a"])
        XCTAssertTrue(watch.active, "the second ride is still followed")
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["a", "b"])
        XCTAssertFalse(watch.active)
        watch.follow("a")
        XCTAssertFalse(watch.active, "an announced ride is never followed again")
    }

    func testAnUnlockDuringARideKeepsBothFollowedAndIgnoresAnotherBikesEnd() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("a")
        watch.follow(nil, bike: 7)
        var first = finished("a", endedMinutesAgo: 0)
        first.startedAt = now
        var second = Trip(id: "b", status: "FINISHED", startedAt: now.addingTimeInterval(15), endedAt: now.addingTimeInterval(30), bikeNumber: 7, isRated: false)
        harness.answers = [.success(TripCheck(ongoing: [], latest: first)), .success(TripCheck(ongoing: [], latest: second))]
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["a"])
        XCTAssertTrue(watch.active, "bike 7 may still leave")
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["a", "b"])

        let other = Harness(clock: now)
        let next = self.watch(other)
        next.follow(nil, bike: 8)
        second.endedAt = now
        other.answers = [.success(TripCheck(ongoing: [], latest: second))]
        await fire(other)
        XCTAssertTrue(other.docked.isEmpty)
        XCTAssertTrue(next.active)
    }

    func testARideTheHistoryShowsLateIsAnnouncedOnceThen() {
        var late = LateEnds()
        late.wait("a")
        XCTAssertEqual(late.shown(in: nil), [])
        XCTAssertEqual(late.shown(in: [finished("b", endedMinutesAgo: 1)]), [])
        XCTAssertEqual(late.shown(in: [finished("b", endedMinutesAgo: 1), finished("a", endedMinutesAgo: 4)]).map(\.id), ["a"])
        XCTAssertEqual(late.shown(in: [finished("a", endedMinutesAgo: 4)]), [])
        late.wait("c")
        late.clear()
        XCTAssertEqual(late.shown(in: [finished("c", endedMinutesAgo: 1)]), [])
    }

    func testEveryEndedRideWaitsForItsOwnSheet() {
        var queue = EndedQueue()
        queue.add(finished("a", endedMinutesAgo: 9))
        queue.add(finished("b", endedMinutesAgo: 1))
        queue.add(finished("a", endedMinutesAgo: 9))
        XCTAssertEqual(queue.next()?.id, "a")
        queue.add(finished("c", endedMinutesAgo: 0))
        queue.remove("b")
        XCTAssertEqual(queue.next()?.id, "c")
        XCTAssertNil(queue.next())
    }

    func both(_ ids: String..., latest: Trip? = nil) -> Result<TripCheck, Error> {
        .success(TripCheck(ongoing: ids.map { Trip(id: $0, status: "STARTED") }, latest: latest))
    }

    func testTwoTripsAreWatchedTogetherAndEachDocksOnce() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        watch.follow("t-2")
        XCTAssertEqual(harness.pending, 1, "one check reads both")
        harness.answers = [both("t-1", "t-2")] + Array(repeating: both("t-2"), count: 7)
        for _ in 0..<7 { await fire(harness) }
        XCTAssertTrue(harness.docked.isEmpty, "the history is not read while a trip runs, so the first one waits two minutes")
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1"])
        XCTAssertTrue(watch.active)
        harness.answers = [both("t-1", "t-2"), .success(TripCheck(ongoing: [], latest: finished("t-2", endedMinutesAgo: 0)))]
        await fire(harness)
        watch.follow("t-1")
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["t-1", "t-2"], "an older answer never docks the same trip twice")
        XCTAssertFalse(watch.active)
    }

    func testASecondUnlockIsWatchedWhileTheFirstTripRuns() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        watch.follow(nil)
        let second = ride("t-2", from: 0.1, to: 0.9, bike: 20449)
        harness.answers = [both("t-1"), both("t-1", "t-2"), .success(TripCheck(ongoing: [], latest: second))]
        for _ in 0..<3 { await fire(harness) }
        XCTAssertEqual(harness.docked.map(\.0), ["t-2"])
        XCTAssertTrue(watch.active, "the first trip has not appeared in the history yet")
        harness.answers = [.success(TripCheck(ongoing: [], latest: finished("t-1", endedMinutesAgo: 0)))]
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["t-2", "t-1"])
        XCTAssertFalse(watch.active)
    }

    func ride(_ id: String, from start: Double, to end: Double, bike: Int, status: String = "FINISHED") -> Trip {
        Trip(id: id, status: status, startedAt: now.addingTimeInterval(start * 60), endedAt: now.addingTimeInterval(end * 60), bikeNumber: bike, isRated: false)
    }

    func riding(_ id: String, bike: Int? = nil) -> Result<TripCheck, Error> {
        .success(TripCheck(ongoing: [Trip(id: id, status: "STARTED", bikeNumber: bike)], latest: nil, historyRead: false))
    }

    func history(_ trips: Trip...) -> Result<TripCheck, Error> {
        .success(TripCheck(ongoing: [], latest: latestFinished(trips), recent: trips))
    }

    func sleep(_ harness: Harness, _ watch: DockWatch, minutes: Double, then answer: Result<TripCheck, Error>) async {
        harness.visible = false
        await watch.visibilityChanged()
        harness.clock += minutes * 60
        harness.visible = true
        harness.answers = [answer]
        await watch.visibilityChanged()
    }

    func testASecondRideThatEndedWhileTheAppSleptAndTheFirstWentOnStillGetsItsSheetOnce() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("first")
        watch.follow(nil, bike: 20449)
        await sleep(harness, watch, minutes: 12, then: riding("first"))
        harness.answers = [riding("first")]
        await fire(harness)
        XCTAssertTrue(harness.docked.isEmpty, "the history is not read while a ride goes on")
        harness.answers = [history(ride("first", from: -10, to: 12.5, bike: 111), ride("second", from: 0.5, to: 10, bike: 20449),
                                   ride("cancelled", from: 0.3, to: 1, bike: 20449, status: "ERROR"), ride("older", from: -30, to: -20, bike: 20449))]
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0).sorted(), ["first", "second"])
        XCTAssertFalse(watch.active)
    }

    func testARideTheHistoryStillHidesWhenTheAppWakesUpGetsItsSheetAsSoonAsItShows() async {
        for late in [1, 3, 5] {
            let harness = Harness(clock: now)
            let watch = watch(harness)
            watch.follow(nil, bike: 20449)
            await sleep(harness, watch, minutes: 15, then: history())
            for round in 1...8 where watch.active {
                harness.answers = [round >= late ? history(ride("slept", from: 0.5, to: 14, bike: 20449)) : history()]
                await fire(harness)
            }
            XCTAssertEqual(harness.docked.map { [$0.0, $0.1?.id] }, [["slept", "slept"]], "\(late * 20) s after the wake-up")
            XCTAssertFalse(watch.active)
        }
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow(nil, bike: 20449)
        await sleep(harness, watch, minutes: 15, then: history())
        harness.answers = Array(repeating: history(), count: 8)
        while watch.active { await fire(harness) }
        XCTAssertEqual(harness.checks, 7, "the history has two minutes, then the watch stops")
        XCTAssertTrue(harness.docked.isEmpty)
    }

    func testTwoBikesUnlockedBeforeTheFirstRideIsListedEachGetTheirSheet() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow(nil, bike: 111)
        harness.clock += 15
        watch.follow(nil, bike: 20449)
        await sleep(harness, watch, minutes: 14, then: history(ride("second", from: 0.6, to: 13, bike: 20449), ride("first", from: 0.2, to: 12, bike: 111)))
        XCTAssertEqual(harness.docked.map { [$0.0, $0.1?.id] }.sorted { $0[0]! < $1[0]! }, [["first", "first"], ["second", "second"]])
        XCTAssertFalse(watch.active)
    }

    func testAnUnlockNoHistoryAnsweredYetIsRememberedBesideANewerOne() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("long")
        watch.follow(nil, bike: 111)
        harness.answers = Array(repeating: riding("long"), count: 9)
        for _ in 0..<9 { await fire(harness) }
        watch.follow(nil, bike: 20449)
        let hidden = ride("hidden", from: 0.2, to: 2, bike: 111)
        harness.answers = [.success(TripCheck(ongoing: [Trip(id: "long", status: "STARTED")], latest: hidden))]
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["hidden"])
        XCTAssertTrue(watch.active)
    }

    func testTwoRidesThatEndedWhileTheAppSleptEachGetTheirSheetFromTheFirstAnswerWithTheirOwnTrip() async {
        for listed in [false, true] {
            let harness = Harness(clock: now)
            let watch = watch(harness)
            watch.follow("first")
            if listed { watch.follow("second") } else { watch.follow(nil, bike: 20449) }
            await sleep(harness, watch, minutes: 12, then: history(ride("first", from: -10, to: 10, bike: 111), ride("second", from: 0.5, to: 8, bike: 20449)))
            XCTAssertEqual(harness.docked.map { [$0.0, $0.1?.id] }, [["first", "first"], ["second", "second"]])
            XCTAssertFalse(watch.active)
        }
    }

    func testTheSameBikeTakenAgainIsWatchedEvenWhileItsPreviousRideIsStillListed() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("previous")
        watch.follow("previous", bike: 20449, sentAt: now)
        harness.answers = [riding("previous", bike: 20449), history(ride("previous", from: -20, to: -0.2, bike: 20449))]
        await fire(harness)
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["previous"])
        XCTAssertTrue(watch.active, "the new ride may take two minutes to be listed")
        harness.answers = [history(ride("next", from: 0.1, to: 0.8, bike: 20449), ride("previous", from: -20, to: -0.2, bike: 20449))]
        await fire(harness)
        XCTAssertEqual(harness.docked.map(\.0), ["previous", "next"])
        XCTAssertFalse(watch.active)
    }

    func testAWatchThatRestedSeesTheEndOfItsRideWhenTheAccountIsReadAgain() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("ride")
        harness.answers = Array(repeating: riding("ride"), count: 600)
        while watch.active { await fire(harness) }
        let sent = harness.checks
        watch.accountRead()
        harness.answers = [history(ride("ride", from: -10, to: 181, bike: 20449))]
        await fire(harness)
        XCTAssertEqual(harness.checks, sent + 1)
        XCTAssertEqual(harness.docked.map(\.0), ["ride"])
        let timers = harness.timers.count
        watch.accountRead()
        XCTAssertEqual(harness.timers.count, timers, "nothing left to follow, nothing planned")
    }

    func testOneCheckAtATimeAndAStopIgnoresTheAnswerInFlight() async {
        let harness = Harness(clock: now)
        var release: CheckedContinuation<Void, Never>?
        let watch = DockWatch(check: {
            harness.checks += 1
            await withCheckedContinuation { release = $0 }
            return TripCheck(ongoing: [], latest: nil)
        }, docked: { harness.docked.append(($0, $1)) }, visible: { true }, now: { harness.clock }, schedule: { delay, fire in
            harness.timers.append((delay, fire, false))
            return {}
        })
        watch.follow("t-1")
        harness.clock += 20
        let first = Task { await watch.visibilityChanged() }
        while release == nil { await Task.yield() }
        await watch.visibilityChanged()
        XCTAssertEqual(harness.checks, 1, "a second check waits for the first")
        watch.stop()
        release?.resume()
        await first.value
        XCTAssertTrue(harness.docked.isEmpty)
    }

    func testComingBackWaitsOnlyForWhatIsLeftOfTheDelay() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        harness.clock += 5
        harness.visible = false
        await watch.visibilityChanged()
        XCTAssertEqual(harness.pending, 0)
        harness.clock += 5
        harness.visible = true
        await watch.visibilityChanged()
        XCTAssertEqual(harness.checks, 0, "no check sooner than 20 s after the last plan")
        XCTAssertEqual(harness.timers.last?.delay, 10)
        harness.answers = [.success(riding("t-1"))]
        await fire(harness)
        XCTAssertEqual(harness.checks, 1)
        XCTAssertEqual(harness.timers.last?.delay, 20)
    }

    func testErrorsAndRateLimitsBackOffToTwoMinutesAndAnAnswerResetsTheRhythm() async {
        let harness = Harness(clock: now)
        let watch = watch(harness)
        watch.follow("t-1")
        harness.answers = Array(repeating: .failure(VelovError(.unavailable, "429")), count: 4) + [.success(TripCheck(ongoing: nil, latest: nil)), .success(riding("t-1"))]
        for _ in 0..<6 { await fire(harness) }
        XCTAssertEqual(harness.timers.map(\.delay), [20, 40, 80, 120, 120, 120, 20])
        XCTAssertTrue(harness.docked.isEmpty)
        watch.stop()
        watch.follow("t-1")
        XCTAssertEqual(harness.timers.last?.delay, 20)
    }

    func testARateLimitedPollAnswersNoOngoingListSoTheWatchBacksOff() async throws {
        let identity = Identity(accessToken: "user-access", email: "person@example.com")
        let accountId = WriteFlowsTests.accountId
        let server = MockServer { call, _ in
            if call.url.hasSuffix("/client_tokens") { return .json(["accessToken": "app"]) }
            if call.url.hasSuffix("/id") { return .json(accountId) }
            return call.url.hasSuffix("/trips/ongoing") ? .status(429, headers: ["Retry-After": "60"]) : .status(404)
        }
        let check = try await VelovAPI(transport: server.transport, pause: noPause).tripCheck(identity)
        XCTAssertNil(check.ongoing)
        XCTAssertFalse(server.calls.contains { $0.url.contains("status=FINISHED") })
    }

    func testOnlyASureRefusalMayBeConfirmedAgain() {
        let sure = [
            Outcome.refusal("local.no.subscription", "x"),
            Outcome(ok: false, httpStatus: 400, code: "booking.exception.bike.already.reserved"),
            Outcome(ok: false, httpStatus: 200, transactionState: "NOK"),
            Outcome(ok: false, httpStatus: 409, transactionState: "NOT_CONNECTED"),
            Outcome(ok: false, httpStatus: 401, code: "local.expired")
        ]
        let uncertain = [
            Outcome.refusal("network", "x"),
            Outcome(ok: false, httpStatus: 0, code: nil),
            Outcome(ok: false, httpStatus: 200, transactionState: "TIME_OUT"),
            Outcome(ok: false, httpStatus: 502, code: "gateway"),
            Outcome(ok: false, httpStatus: 500, transactionState: "NOK"),
            Outcome(ok: false, httpStatus: 400),
            Outcome(ok: false, httpStatus: 401),
            Outcome(ok: false, httpStatus: 200, code: "local.promo.unreadable")
        ]
        XCTAssertEqual(sure.filter(\.isUncertain), [])
        XCTAssertEqual(uncertain.filter { !$0.isUncertain }, [])
        XCTAssertFalse(Outcome(ok: true, httpStatus: 0).isUncertain)
    }

    func testNamesAreShownCapitalisedWithTheFrenchParticlesKeptLow() {
        let cases = [
            ("jean-pierre de la tour", "Jean-Pierre de la Tour"), ("D'ARTAGNAN", "D'Artagnan"), ("marie d’aubigné", "Marie d’Aubigné"),
            ("o'neil", "O'Neil"), ("  camille   martin ", "Camille Martin"), ("le goff", "Le Goff"), ("ÉLODIE", "Élodie"), ("", "")
        ]
        for (raw, shown) in cases { XCTAssertEqual(formatName(raw), shown, raw) }
    }

    func testNamesAreValidatedLikeTheWebAndSentFirstWithTheirOwnRefusalMessage() async throws {
        XCTAssertNil(ProfileBody(firstName: " Jean  Pierre ", lastName: "D’Artagnan-Lévêque").problem())
        XCTAssertEqual(ProfileBody(firstName: "Jean  Pierre").trimmedForSending.firstName, "Jean Pierre")
        let invalid: [(ProfileBody, ProfileField)] = [
            (ProfileBody(firstName: " "), .firstName), (ProfileBody(firstName: "-Jean"), .firstName), (ProfileBody(lastName: "R2D2"), .lastName),
            (ProfileBody(lastName: String(repeating: "a", count: 51)), .lastName), (ProfileBody(firstName: "Jean", lastName: "<b>"), .lastName)
        ]
        for (body, field) in invalid { XCTAssertEqual(body.problem(), field, "\(body)") }
        XCTAssertNil(ProfileBody(lastName: String(repeating: "a", count: 50)).problem())

        let auth = WriteAuth(accountId: "acc-1", token: "app", identity: "user")
        let server = MockServer { _, _ in .json([:]) }
        _ = try await Writes.setProfile(auth, ProfileBody(firstName: " Jean ", lastName: "Martin", city: "Lyon"), http: server.transport)
        XCTAssertEqual(server.calls.map(\.bodyText), [#"{"firstName":"Jean","lastName":"Martin","city":"Lyon"}"#])
        let refused = MockServer { _, _ in .json(["code": "accounts.exception.validation.failed"], status: 400) }
        let renamed = try await Writes.setProfile(auth, ProfileBody(lastName: "Martin"), http: refused.transport)
        XCTAssertEqual(renamed.message, "Vélo’v n’a pas accepté ce changement de nom.")
        let address = try await Writes.setProfile(auth, ProfileBody(city: "Lyon"), http: refused.transport)
        XCTAssertNotEqual(address.message, renamed.message)
    }

    func testThePollReadsTheOngoingTripsThenTheLatestFinishedOneOnlyOnceNoneIsLeft() async throws {
        let identity = Identity(accessToken: "user-access", email: "person@example.com")
        let accountId = WriteFlowsTests.accountId
        let ongoingTrips = MockLock<[Any]>([["id": "t-9", "status": "STARTED", "startStation": 2002, "startDateTime": "2026-10-29T10:00:00"]])
        let server = MockServer { call, _ in
            let url = call.url
            if url.hasSuffix("/client_tokens") { return .json(["accessToken": "app"]) }
            if url.hasSuffix("/accounts/person%40example.com/id") { return .json(accountId) }
            if url.hasSuffix("/trips/ongoing") { return .json(ongoingTrips.value) }
            if url.hasSuffix("/trips?status=FINISHED&status=ERROR&status=REVERSED") {
                return .json([["id": "t-8", "status": "FINISHED", "startDateTime": "2026-10-29T09:00:00", "endDateTime": "2026-10-29T09:20:00"],
                              ["id": "t-9", "status": "FINISHED", "startDateTime": "2026-10-29T10:00:00", "endDateTime": "2026-10-29T10:12:00"]])
            }
            if url.contains("/gbfs/v3/station_information") { return .json(UpstreamTests.information) }
            if url.contains("/gbfs/v3/station_status") { return .json(UpstreamTests.status) }
            return .status(404)
        }
        let api = VelovAPI(transport: server.transport, pause: noPause)
        let riding = try await api.tripCheck(identity)
        XCTAssertEqual(riding.ongoing?.map(\.id), ["t-9"])
        XCTAssertNil(riding.latest)
        XCTAssertFalse(riding.historyRead)
        XCTAssertFalse(server.calls.contains { $0.url.contains("status=FINISHED") })
        let asked = try await api.tripCheck(identity, history: true)
        XCTAssertEqual(asked.ongoing?.map(\.id), ["t-9"])
        XCTAssertEqual(asked.recent.map(\.id), ["t-8", "t-9"], "a check of a second unlock reads the history even while a ride goes on")
        XCTAssertTrue(asked.historyRead)
        ongoingTrips.value = []
        let docked = try await api.tripCheck(identity)
        XCTAssertEqual(docked.ongoing, [])
        XCTAssertEqual(docked.latest?.id, "t-9")
        XCTAssertEqual(docked.recent.map(\.id), ["t-8", "t-9"])
        XCTAssertEqual(server.calls.filter { $0.method != "GET" }.map(\.url), ["https://api.cyclocity.fr/auth/environments/PRD/client_tokens"])

        let down = MockServer { call, _ in
            if call.url.hasSuffix("/client_tokens") { return .json(["accessToken": "app"]) }
            if call.url.hasSuffix("/id") { return .json(accountId) }
            return call.url.hasSuffix("/trips/ongoing") ? .status(401) : .status(404)
        }
        do { _ = try await VelovAPI(transport: down.transport, pause: noPause).tripCheck(identity); XCTFail("no error") }
        catch { XCTAssertEqual((error as? VelovError)?.code, .expired) }

        let noHistory = MockServer { call, _ in
            if call.url.hasSuffix("/client_tokens") { return .json(["accessToken": "app"]) }
            if call.url.hasSuffix("/id") { return .json(accountId) }
            if call.url.hasSuffix("/trips/ongoing") { return .json([]) }
            return call.url.contains("status=FINISHED") ? .status(500) : .status(404)
        }
        let unread = try await VelovAPI(transport: noHistory.transport, pause: noPause).tripCheck(identity)
        XCTAssertEqual(unread.ongoing, [])
        XCTAssertFalse(unread.historyRead)
        let since = Date()
        XCTAssertEqual(unlockCheck(unread, bike: 7, since: since, now: since.addingTimeInterval(180)), .unknown)
        XCTAssertTrue(docked.historyRead)
    }
}

final class MockLock<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
