import CoreLocation
import Foundation
import VelovCore

enum SampleData {
    static let now = Date()
    static func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    static let stations: [Station] = [
        Station(id: "2002", number: 2002, name: "Bellecour / St Exupéry", address: "Place Bellecour", lat: 45.7578, lon: 4.8320, mechanical: 6, electrical: 3, stands: 11, open: true),
        Station(id: "2010", number: 2010, name: "Confluence / Darse", address: "", lat: 45.7413, lon: 4.8183, mechanical: 2, electrical: 1, stands: 17, open: true),
        Station(id: "1001", number: 1001, name: "Opéra", address: "", lat: 45.7676, lon: 4.8363, mechanical: 0, electrical: 0, stands: 20, open: true),
        Station(id: "1002", number: 1002, name: "Terreaux / Hôtel de Ville", address: "", lat: 45.7672, lon: 4.8336, mechanical: 8, electrical: 2, stands: 4, open: true),
        Station(id: "3001", number: 3001, name: "Part-Dieu", address: "", lat: 45.7606, lon: 4.8594, mechanical: 12, electrical: 5, stands: 9, open: true),
        Station(id: "3003", number: 3003, name: "Part-Dieu Villette / Boulevard Vivier-Merle", address: "", lat: 45.7593, lon: 4.8617, mechanical: 4, electrical: 2, stands: 14, open: true),
        Station(id: "7002", number: 7002, name: "Jean Macé", address: "", lat: 45.7456, lon: 4.8420, mechanical: 4, electrical: 0, stands: 14, open: true),
        Station(id: "2004", number: 2004, name: "Ampère / Victor Hugo", address: "", lat: 45.7531, lon: 4.8290, mechanical: 1, electrical: 4, stands: 8, open: true),
        Station(id: "6003", number: 6003, name: "Brotteaux", address: "", lat: 45.7672, lon: 4.8590, mechanical: 3, electrical: 3, stands: 12, open: true),
        Station(id: "1003", number: 1003, name: "Saint-Paul", address: "", lat: 45.7663, lon: 4.8270, mechanical: 5, electrical: 1, stands: 6, open: true),
        Station(id: "7001", number: 7001, name: "Guillotière", address: "", lat: 45.7553, lon: 4.8422, mechanical: 0, electrical: 2, stands: 15, open: true),
        Station(id: "2007", number: 2007, name: "Perrache", address: "", lat: 45.7493, lon: 4.8262, mechanical: 7, electrical: 0, stands: 0, open: true),
        Station(id: "4001", number: 4001, name: "Croix-Rousse", address: "", lat: 45.7745, lon: 4.8320, mechanical: 2, electrical: 6, stands: 10, open: true)
    ]
    static var byNumber: [Int: Station] { Dictionary(uniqueKeysWithValues: stations.map { ($0.number, $0) }) }

    static func trip(_ id: String, _ from: Int, _ to: Int, hoursAgo: Double, minutes: Double, price: Double, type: BikeType, bike: Int, earned: Double = 0, litigious: Bool = false, rated: Bool? = true) -> Trip {
        let start = ago(hoursAgo)
        let distance = Int(haversine(byNumber[from]!.point, byNumber[to]!.point).rounded())
        return Trip(id: id, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60), startStation: byNumber[from]!.name, endStation: byNumber[to]!.name,
                    startStationNumber: from, endStationNumber: to, startStand: 4, endStand: 12, distance: distance, bikeNumber: bike, bikeType: type,
                    duration: minutes, price: price, fullPrice: price, discount: 0, pointsEarned: earned, pointsSpent: 0, litigious: litigious, isRated: rated,
                    token: "TK\(id.uppercased())0000000000", origin: 4)
    }

    static let trips: [Trip] = [
        trip("a1", 2002, 3001, hoursAgo: 1.5, minutes: 14, price: 0, type: .electrical, bike: 20449, earned: 5, rated: false),
        trip("a2", 3001, 1002, hoursAgo: 26, minutes: 18, price: 0, type: .mechanical, bike: 11872),
        trip("a3", 1002, 2004, hoursAgo: 50, minutes: 37, price: 100, type: .electrical, bike: 20117, litigious: true),
        trip("a4", 2004, 7002, hoursAgo: 75, minutes: 9, price: 0, type: .mechanical, bike: 10533),
        trip("a5", 7002, 2002, hoursAgo: 98, minutes: 12, price: 0, type: .mechanical, bike: 12204),
        trip("a6", 2002, 4001, hoursAgo: 140, minutes: 24, price: 0, type: .electrical, bike: 20981)
    ]

    static let dashboard = Dashboard(
        profile: Profile(firstName: "jeanne", lastName: "doe", email: "contact@example.com", locked: false, complete: true,
                         phoneNumber: "+33600000000", address: "1 place de l’Exemple", addressComplement: nil, zipCode: "69002", city: "Lyon", country: "FR", favorites: [2002, 3001, 3003]),
        rewards: Rewards(balance: 85, total: 1240, autoSpend: true, movements: [
            RewardMovement(id: "m1", date: ago(1.2), label: "Vélo évalué", amount: 5),
            RewardMovement(id: "m2", date: ago(30), label: "Arrivée dans une station vide", amount: 10),
            RewardMovement(id: "m3", date: ago(80), label: "Réservation d’un vélo", amount: -10),
            RewardMovement(id: "m4", date: ago(120), label: "Départ d’une station pleine", amount: 10)
        ], rules: [
            RewardRule(name: "RATE_BIKE", label: "Vélo évalué", points: 5, kind: .earn),
            RewardRule(name: "START_STATION_FULL", label: "Départ d’une station pleine", points: 10, kind: .earn),
            RewardRule(name: "END_STATION_EMPTY", label: "Arrivée dans une station vide", points: 10, kind: .earn),
            RewardRule(name: "PROMOCODE", label: "Invitation d’un proche", points: 50, kind: .spend)
        ]),
        subscription: .current(Subscription(id: "sub-1", title: "Vélo’v Plus 1 an – paiement comptant", type: "LT", validUntil: now.addingTimeInterval(200 * 86_400), active: true, autoRenewal: true, autoRenewalAllowed: true)),
        paymentValid: true,
        receipts: [
            Receipt(subscriptionId: "sub-1", periodId: "p-2", title: "Vélo’v Plus 1 an", start: now.addingTimeInterval(-165 * 86_400), end: now.addingTimeInterval(200 * 86_400)),
            Receipt(subscriptionId: "sub-0", periodId: "p-1", title: "Ticket 24h", start: now.addingTimeInterval(-400 * 86_400), end: now.addingTimeInterval(-399 * 86_400))
        ],
        trips: trips, ongoing: [], bookings: 0, updatedAt: now, warnings: [])

    static let rideId = "ride"
    static let promoCode = "EXEMPLE-0000"

    static func promos(_ screen: SnapshotScreen?) -> InMemoryPromoBacking {
        let backing = InMemoryPromoBacking()
        guard let screen, [.secondCode, .secondUnsure, .secondRefused, .secondSent, .secondMaxed].contains(screen) else { return backing }
        for code in screen == .secondRefused ? [promoCode, "EXEMPLE-0001"] : [promoCode] {
            _ = try? PromoStore.save(backing, key: PromoStore.key(account: dashboard.profile.email), code: code)
        }
        return backing
    }

    static var secondRide: Trip {
        var trip = ride(startedAt: ago(4 / 60))
        trip.id = "ride-2"
        trip.bikeNumber = 14210
        return trip
    }

    static func ride(startedAt: Date) -> Trip {
        Trip(id: rideId, startedAt: startedAt, endedAt: nil, startStation: byNumber[2002]!.name, endStation: nil,
             startStationNumber: 2002, endStationNumber: nil, startStand: 2, endStand: nil, distance: nil, bikeNumber: 20449, bikeType: .electrical,
             duration: nil, price: nil, fullPrice: nil, discount: 0, pointsEarned: 0, pointsSpent: 0, litigious: false, isRated: nil,
             token: nil, origin: 4)
    }

    static func slowLocation() async throws -> CLLocation {
        try await Task.sleep(for: .seconds(12))
        return CLLocation(latitude: 45.7672, longitude: 4.8336)
    }

    static func booking(bike: Int = 20449, minutesLeft: Double = 12.6) -> Booking {
        let station = byNumber[2002]!
        return Booking(id: "bk-sample", stationNumber: station.number, stationName: station.name, standNumber: 2, bikeNumber: bike,
                       endsAt: now.addingTimeInterval(minutesLeft * 60), lat: station.lat, lon: station.lon)
    }

    static let bikes: [Bike] = [
        Bike(number: 20449, type: .electrical, standNumber: 2, statusLabel: "Accroché", rating: .init(value: 92, count: 31, lastAt: ago(5)), batteryPercent: 88, frameId: "FR-0042-2044", lastTripAt: ago(2), lastControlAt: ago(200), nextCheckAt: ago(18 * 24), lastSignalAt: ago(0.1), nextReviewAt: now.addingTimeInterval(60 * 86_400)),
        Bike(number: 11872, type: .mechanical, standNumber: 5, statusLabel: "Accroché", rating: .init(value: 88, count: 24, lastAt: ago(20)), lastTripAt: ago(6), lastControlAt: ago(300), nextCheckAt: now.addingTimeInterval(86_400)),
        Bike(number: 12204, type: .mechanical, standNumber: 7, statusLabel: "Accroché", rating: .init(value: 79, count: 12, lastAt: ago(40)), lastTripAt: ago(30)),
        Bike(number: 20117, type: .electrical, standNumber: 9, statusLabel: "Accroché", rating: .init(value: 84, count: 9, lastAt: ago(60)), batteryPercent: 46, lastTripAt: ago(14)),
        Bike(number: 10533, type: .mechanical, standNumber: 11, statusLabel: "Accroché", rating: nil, lastTripAt: ago(50)),
        Bike(number: 20981, type: .electrical, standNumber: 13, statusLabel: "Accroché", rating: .init(value: 70, count: 15, lastAt: ago(90)), batteryPercent: 12, lastTripAt: ago(20)),
        Bike(number: 13090, type: .mechanical, standNumber: 15, statusLabel: "Accroché", rating: .init(value: 52, count: 8, lastAt: ago(100)), lastTripAt: ago(120))
    ]
}

extension SampleData {
    static var hurried: Date { now.addingTimeInterval(Date().timeIntervalSince(now) * 60 - 86_400) }

    static let guestSuite = "velov-sample-guest"
    static let forgottenKey = "sample.session.forgotten"

    static var sessionForgotten: Bool { UserDefaults(suiteName: guestSuite)?.bool(forKey: forgottenKey) == true }

    static func guestStore(_ screen: SnapshotScreen?, relaunch: Bool = false) -> GuestStore {
        let defaults = UserDefaults(suiteName: guestSuite) ?? .standard
        if relaunch { return GuestStore(defaults: defaults) }
        defaults.removePersistentDomain(forName: guestSuite)
        let store = GuestStore(defaults: defaults)
        if screen?.asGuest == true {
            store.remember(true)
            store.setFavorite(2002, true)
        }
        return store
    }

    static let journal: TechnicalJournal = {
        let defaults = UserDefaults(suiteName: "velov-sample-journal") ?? .standard
        let journal = TechnicalJournal(defaults: defaults, key: "sample")
        journal.clear()
        let base = "https://api.cyclocity.fr/contracts/lyon"
        let calls: [(String, String, Int?, Int?, TimeInterval, Double)] = [
            ("GET", "\(base)/bikes?stationNumber=2002", 200, nil, 0.21, 0.3),
            ("GET", "\(base)/accounts/00000000-0000-0000-0000-000000000000/bookings", 200, nil, 0.34, 0.2),
            ("GET", "\(base)/accounts/00000000-0000-0000-0000-000000000000/trips?page=0", nil, -1001, 30, 0.1),
            ("GET", "\(base)/gbfs/v3/station_status.json", 502, nil, 0.12, 0.05)
        ]
        for (method, url, status, error, duration, hours) in calls {
            var request = URLRequest(url: URL(string: url)!)
            request.httpMethod = method
            journal.record(request, status: status, error: error, duration: duration, at: ago(hours))
        }
        return journal
    }()
}

final class SampleCalls: @unchecked Sendable {
    enum Call { case stats, promo, profile, unlock }
    private let lock = NSLock()
    private var dates: [Call: Date] = [:]
    func made(_ call: Call) { lock.withLock { dates[call] = Date() } }
    func date(_ call: Call) -> Date? { lock.withLock { dates[call] } }
}

struct SampleService: VelovService {
    static let calls = SampleCalls()
    let screen: SnapshotScreen?
    var slow = false

    private var booking: Booking? { screen?.withBooking == true || screen == .expiredSession || screen == .bookingWithoutAccount ? SampleData.booking(minutesLeft: screen == .bookingExpired ? 0 : 12.6) : nil }
    private var riding: Bool { screen?.riding == true || screen == .ongoingLong }
    func account() {
        precondition(screen?.asGuest != true, "An account request started while browsing without an account")
        precondition(!SampleData.sessionForgotten, "An account request started after the session was forgotten")
    }
    private var sinceLaunch: TimeInterval { Date().timeIntervalSince(SampleData.now) }
    private func pause() async { if slow { try? await Task.sleep(for: .seconds(8)) } }
    private func lost(_ message: String) -> Outcome {
        var lost = Outcome.refusal("network", message)
        lost.detail = NetworkFailure(code: URLError.timedOut.rawValue, elapsed: 30).line
        return lost
    }

    func hasSession() async -> Bool { screen?.signedOut != true && !SampleData.sessionForgotten }
    func accountEmail() async -> String? { await hasSession() ? SampleData.dashboard.profile.email : nil }
    func forgetSession() async -> Bool {
        guard screen != .guestFailed else { return false }
        UserDefaults(suiteName: SampleData.guestSuite)?.set(true, forKey: SampleData.forgottenKey)
        return true
    }
    func signIn(email: String, code: String) async throws {}
    func logout() async -> Bool { true }
    func dashboard() async throws -> Dashboard {
        account()
        if screen == .accountReturns {
            if sinceLaunch < 8 { throw NetworkFailure(code: URLError.timedOut.rawValue, elapsed: 30) }
            try? await Task.sleep(for: .seconds(12))
        }
        if screen == .accountSlow { try? await Task.sleep(for: .seconds(12)) }
        if screen == .expiredSession { throw VelovError(.expired, Messages.sessionExpired) }
        if screen?.failsAccount == true { throw NetworkFailure(code: URLError.timedOut.rawValue, elapsed: 30) }
        var data = SampleData.dashboard
        if screen == .stationsEmptyFilter { data.profile.favorites = [] }
        if screen == .tripsUnknown {
            data.trips?[0].endStation = nil
            data.trips?[1].startStation = nil
            data.trips?[1].endStation = nil
        }
        if screen == .noSubscription { data.subscription = .none }
        if screen == .tripsCancelled { data.trips?[1].status = "REVERSED" }
        if screen == .inviteRepriced, Self.calls.date(.promo) != nil {
            data.rewards.rules = [RewardRule(name: "PROMOCODE", label: "Invitation d’un proche", points: 80, kind: .spend)]
        }
        if screen == .profileDiffers, Self.calls.date(.profile) != nil { data.profile.address = "2 place de l’Exemple" }
        if screen == .bigBalance { data.rewards.balance = 128_450; data.rewards.total = 254_300 }
        guard riding else { return data }
        data.ongoing = [SampleData.ride(startedAt: SampleData.ago(screen == .ongoingLong ? 83 / 60 : 23 / 60))]
        if screen == .secondBanners { data.ongoing?.append(SampleData.secondRide) }
        return data
    }
    func stations() async throws -> StationData {
        if screen == .stationsFailure || screen == .stationsLate && sinceLaunch < 10 { throw NetworkFailure(code: URLError.notConnectedToInternet.rawValue, elapsed: 0.4) }
        var stations = SampleData.stations
        if screen == .stationEmptied, sinceLaunch > 30 {
            stations[0].mechanical = 0
            stations[0].electrical = 0
        }
        return StationData(stations: stations, updatedAt: SampleData.now)
    }
    func stationBikes(_ station: Int) async throws -> [Bike] {
        if screen == .bikeListFailure { throw NetworkFailure(code: URLError.notConnectedToInternet.rawValue, elapsed: 0.4) }
        return screen == .bikeAvoidList ? SampleData.bikes.suffix(4) : SampleData.bikes
    }
    func bike(_ number: Int) async throws -> Bike? { SampleData.bikes.first { $0.number == number } ?? SampleData.bikes[0] }
    func bookings() async throws -> [Booking] {
        account()
        if screen == .unlockClosed, Self.calls.date(.unlock) != nil { return [] }
        if screen == .bookingUsed { return sinceLaunch < 15 ? [SampleData.booking(minutesLeft: 0.75)] : [] }
        return booking.map { [$0] } ?? []
    }
    func forgetStats() async { Self.calls.made(.stats) }
    func rewardLedger() async throws -> RewardLedger {
        account()
        return RewardLedger(movements: SampleData.dashboard.rewards.movements ?? [], complete: true)
    }

    func book(stationNumber: Int, bikeNumber: Int) async throws -> (outcome: Outcome, booking: Booking?) {
        account()
        await pause()
        if screen == .bookUncertain { return (lost(Messages.bookingNoAnswer), nil) }
        if screen == .bookRefused { return (bookingOutcome(httpStatus: 409, code: "booking.exception.bike.already.reserved", detail: nil), nil) }
        return (Outcome(ok: true, httpStatus: 200), SampleData.booking(bike: bikeNumber, minutesLeft: 15))
    }
    func invitation() async throws -> InvitationStatus {
        account()
        if screen == .secondFailed { throw NetworkFailure(code: URLError.timedOut.rawValue, elapsed: 30) }
        return InvitationStatus(riding: true, ready: screen == .secondReady, cost: 50, balance: screen == .secondShort ? 38 : 85)
    }
    func spendInvitation(code: String) async throws -> InvitationResult {
        account()
        await pause()
        if screen == .secondUnsure { return InvitationResult(outcome: lost(Messages.ticketNoAnswer), converted: false) }
        if screen == .secondRefused {
            return InvitationResult(outcome: .refusal("local.invitation.refused", "Vélo’v n’a pas accepté cette invitation. Elle reste enregistrée."), converted: false)
        }
        return InvitationResult(outcome: Outcome(ok: true, httpStatus: 200), converted: true)
    }
    func unlock(stationNumber: Int, standNumber: Int, bikeNumber: Int, second: Bool) async throws -> (outcome: Outcome, ongoing: [Trip]?) {
        account()
        await pause()
        if screen == .unlockClosed { Self.calls.made(.unlock); return (lost(Messages.unlockNoAnswer), nil) }
        if screen == .secondMaxed, !second { return (releaseOutcome(httpStatus: 400, code: Messages.maxBikes, detail: nil, transactionState: nil), nil) }
        if screen == .unlockLate || screen == .unlockLateEnded { try? await Task.sleep(for: .seconds(61)) }
        if screen == .unlockUncertain || screen == .unlockFollowed || screen == .unlockChecked || screen == .unlockEnded || screen == .unlockRefuted { return (lost(Messages.unlockNoAnswer), nil) }
        if screen == .unlockRefused || screen == .stationsLate { return (releaseOutcome(httpStatus: 404, code: "trips.exception.bookings.already.reserved", detail: nil, transactionState: nil), nil) }
        return (Outcome(ok: true, httpStatus: 200, transactionState: "OK"), [])
    }
    func watchUnlock(bikeNumber: Int) async throws -> Trip? {
        account()
        try? await Task.sleep(for: .seconds(2))
        return SampleData.ride(startedAt: Date())
    }
    func tripCheck(history: Bool) async throws -> TripCheck {
        account()
        if screen == .unlockClosed, let sentAt = Self.calls.date(.unlock) {
            var ended = SampleData.ride(startedAt: sentAt.addingTimeInterval(3))
            ended.endedAt = sentAt.addingTimeInterval(9)
            return TripCheck(ongoing: [], latest: ended)
        }
        if screen == .unlockEnded || screen == .unlockLateEnded {
            var ended = SampleData.ride(startedAt: Date().addingTimeInterval(-60))
            ended.endedAt = Date()
            return TripCheck(ongoing: [], latest: ended)
        }
        return TripCheck(ongoing: screen == .unlockChecked ? [SampleData.ride(startedAt: Date())] : [], latest: nil)
    }
    func rate(tripId: String, bikeNumber: Int, vote: RateVote) async throws -> Outcome {
        account()
        return Outcome(ok: true, httpStatus: 200)
    }
    func setAutoSpend(_ value: Bool) async throws -> (outcome: Outcome, autoSpend: Bool?) {
        await pause()
        return (Outcome(ok: true, httpStatus: 200), value)
    }
    func setFavorite(station: Int, on: Bool) async throws -> Outcome {
        account()
        if screen == .favoriteSlow { try? await Task.sleep(for: .seconds(8)) }
        if screen == .favoriteExpired {
            try? await Task.sleep(for: .seconds(6))
            return accountOutcome(httpStatus: 401, readable: true, code: nil, detail: nil, failed: "", unsure: Messages.changeNoAnswer)
        }
        if screen == .favoriteUncertain {
            try? await Task.sleep(for: .seconds(10))
            return lost(Messages.changeNoAnswer)
        }
        return Outcome(ok: true, httpStatus: 204)
    }
    func receipt(subscriptionId: String, periodId: String) async throws -> (outcome: Outcome, filename: String?, pdf: Data?) {
        (Outcome(ok: false, httpStatus: 0, code: "sample", message: "Pas de reçu dans les données d’exemple."), nil, nil)
    }
    func updateProfile(_ body: ProfileBody) async throws -> Outcome {
        guard screen == .profileDiffers else { return Outcome(ok: true, httpStatus: 200) }
        Self.calls.made(.profile)
        return lost(Messages.changeNoAnswer)
    }
    func setAutoRenewal(subscriptionId: String, autoRenewal: Bool) async throws -> AutoRenewalResult {
        AutoRenewalResult(outcome: Outcome(ok: true, httpStatus: 200), autoRenewal: autoRenewal, autoRenewalAllowed: true, verified: true)
    }
    func requestExtraTime(stationNumber: Int, tripId: String) async throws -> Outcome {
        screen == .viaUncertain ? lost(Messages.viaNoAnswer) : Outcome(ok: true, httpStatus: 200, transactionState: "OK")
    }
    func contactSupport(_ body: ContactBody) async throws -> Outcome {
        screen == .contactUncertain ? lost(Messages.contactNoAnswer) : Outcome(ok: true, httpStatus: 200)
    }
    func consumePromoCode(expectedCost: Int) async throws -> PromoResult {
        if screen == .inviteRepriced { Self.calls.made(.promo) }
        if screen == .inviteRepriced || screen == .secondHeld { return PromoResult(outcome: lost(Messages.promoNoAnswer), promoCode: nil) }
        return PromoResult(outcome: Outcome(ok: true, httpStatus: 200), promoCode: SampleData.promoCode)
    }
}
