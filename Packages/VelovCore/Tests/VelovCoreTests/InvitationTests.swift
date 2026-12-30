import XCTest
@testable import VelovCore

final class InvitationTests: XCTestCase {
    let identity = Identity(accessToken: "user-access", email: "person@example.com")
    let auth = WriteAuth(accountId: "account/test", token: "app", identity: "user")
    let now = date("2026-12-28T09:30:00Z")
    static let accountId = "0b6e1f6c-1d2e-4f3a-9b8c-7d6e5f4a3b2c"
    let account = "https://api.cyclocity.fr/contracts/lyon/accounts/\(InvitationTests.accountId)"

    static func plan(_ id: String, _ offer: Int, locked: Bool = false) -> [String: Any] { ["id": id, "isLocked": locked, "periods": [["id": "p-\(id)", "offerId": offer]]] }
    static func trip(_ id: String, _ subscription: String?, bike: Int = 14210) -> [String: Any] {
        ["id": id, "status": "STARTED", "bikeNumber": bike, "subscriptionId": subscription as Any? ?? NSNull()]
    }
    static let accepted: Reply = .json(["executionId": 1, "type": "SHORT_TERM_SUBSCRIPTION_V2", "inError": false, "toResume": false])
    static let free: Reply = .json(["offerId": 579060, "initialPrice": 100, "finalPrice": 0])

    func json(_ value: Any) -> [JSON] { JSON.parse(try! JSONSerialization.data(withJSONObject: value))!.array! }

    func cyclocity(quote: Reply = InvitationTests.free, process: Reply = InvitationTests.accepted, ticketAfter: Int? = 0, route: @escaping @Sendable (Call) -> Reply? = { _ in nil }) -> MockServer {
        let account = "/accounts/\(Self.accountId)"
        let box = Counter()
        return MockServer { call, _ in
            let url = call.url
            if url.hasSuffix("/client_tokens") { return .json(["accessToken": "app"]) }
            if let reply = route(call) { return reply }
            if url.hasSuffix("/packages") { return quote }
            if url.hasSuffix("/processes") { box.start(); return process }
            if call.method == "POST" { return .json(["transactionState": "OK"]) }
            if url.hasSuffix("/accounts/person%40example.com/id") { return .json(Self.accountId) }
            if url.contains("\(account)/subscriptions?periods=CURRENT") {
                let listed = ticketAfter.map { box.readsSinceStart() > $0 } ?? false
                return .json([Self.plan("yearly", 1101252)] + (listed ? [Self.plan("invitation", 579060)] : []))
            }
            if url.contains("\(account)/subscriptions?periods=FUTURE") { return .json([]) }
            if url.hasSuffix("\(account)/trips/ongoing") { return .json([Self.trip("t-1", "yearly")]) }
            if url.contains("\(account)/trips?status=FINISHED") { return .json([]) }
            if url.hasSuffix("/rewards/configurations") { return .json([["name": "PROMOCODE", "enable": true, "reward": 50, "type": "VALUATION"]]) }
            if url.hasSuffix("\(account)/rewards") { return .json(["balance": 85]) }
            return .status(404)
        }
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var reads: Int?
        func start() { lock.withLock { reads = 0 } }
        func readsSinceStart() -> Int { lock.withLock { guard let count = reads else { return -1 }; reads = count + 1; return count + 1 } }
    }

    func api(_ server: MockServer) -> VelovAPI { VelovAPI(transport: server.transport, pause: noPause) }
    func writes(_ server: MockServer) -> [Call] { server.calls.filter { $0.method != "GET" && !$0.url.hasSuffix("/client_tokens") } }

    func testTheQuoteSendsTheCodeAndLetsOnlyAZeroPriceThrough() async throws {
        let server = MockServer { _, _ in Self.free }
        let outcome = try await Writes.quoteInvitation(auth, code: "INVITE-EXAMPLE", now: now, http: server.transport)
        XCTAssertNil(outcome)
        XCTAssertEqual(server.calls.map(\.url), ["https://api.cyclocity.fr/contracts/lyon/offers/579060/supplements/badges/22/packages"])
        XCTAssertEqual(server.calls[0].bodyText, #"{"supplements":[],"promocode":"INVITE-EXAMPLE","subscriptionStart":"2026-12-28T10:30:00","birthDate":null,"paymentMethod":"CB","deliveryType":null,"bikeModelId":null,"renewal":false}"#)
        for price in [["offerId": 579060, "finalPrice": 100], ["offerId": 75171, "finalPrice": 0]] {
            let refused = try await Writes.quoteInvitation(auth, code: "A", http: MockServer { _, _ in .json(price) }.transport)
            XCTAssertEqual(refused?.code, "local.invitation.price")
            XCTAssertEqual(refused?.isUncertain, false)
        }
    }

    func testARefusedCodeIsAClearRefusalAndAFailedQuoteIsNoVerdict() async throws {
        let refused = try await Writes.quoteInvitation(auth, code: "A", http: MockServer { _, _ in .json(["code": "promocodes.exception.invalid"], status: 400) }.transport)
        XCTAssertEqual(refused?.code, "local.invitation.code")
        XCTAssertEqual(refused?.allowsSameBike, true, "another bike would not help")
        for reply in [Reply.status(500), .json([:]), .json(["offerId": 579060]), .status(404), .failure(.timedOut), .json(["code": "account.unauthorized"], status: 401),
                      .json(["code": "role.not.allowed"], status: 403), .json(["code": "timeout"], status: 408), .json(["code": "too.many"], status: 429)] {
            do {
                _ = try await Writes.quoteInvitation(auth, code: "A", http: MockServer { _, _ in reply }.transport)
                XCTFail("\(reply)")
            } catch {}
        }
    }

    func testTheConversionIsOneProcessWithTheTypedValuesOfTheApp() async throws {
        let server = MockServer { _, _ in Self.accepted }
        let outcome = try await Writes.postInvitation(auth, code: "INVITE-EXAMPLE", now: now, http: server.transport)
        XCTAssertTrue(outcome.ok)
        XCTAssertEqual(server.calls.map(\.url), ["https://api.cyclocity.fr/contracts/lyon/accounts/account%2Ftest/processes"])
        for header in ["Content-Type", "Accept"] { XCTAssertEqual(server.calls[0].header(header), "application/vnd.processes.v2+json") }
        XCTAssertEqual(server.calls[0].bodyText, #"{"type":"SHORT_TERM_SUBSCRIPTION_V2","parameters":{"platform":"MOBILE","badgeType":"EXTERNAL","badgeId":"<[Format : java.lang.Long]>22","offerId":"<[Format : java.lang.Long]>579060","startDate":"<[Format : java.util.Date]>1798450200000","promocode":"INVITE-EXAMPLE","browserJavaEnabled":true,"browserTimeZone":-60,"browserColorDepth":32,"browserScreenWidth":390,"browserScreenHeight":844}}"#)
    }

    func testA200ConvertsOnlyWhenItsBodyProvesIt() async throws {
        let cases: [(Reply, String?, Bool)] = [
            (.json(["inError": true, "error": ["message": "promocode not valid"]]), "local.invitation.refused", false),
            (.json(["inError": false, "toResume": true]), "local.invitation.resume", false),
            (.json(["executionId": 1]), nil, true),
            (.status(200, body: "<html>"), nil, true),
            (.status(500), nil, true),
            (.failure(.networkConnectionLost), "network", true),
            (.json(["code": "processes.exception"], status: 400), "processes.exception", false)
        ]
        for (reply, code, uncertain) in cases {
            let server = MockServer { _, _ in reply }
            let outcome = try await Writes.postInvitation(auth, code: "A", http: server.transport)
            XCTAssertFalse(outcome.ok)
            XCTAssertEqual(outcome.code, code)
            XCTAssertEqual(outcome.isUncertain, uncertain, "\(reply)")
            XCTAssertNotNil(outcome.message)
            XCTAssertEqual(server.calls.count, 1, "never sent again")
        }
    }

    func testTheSecondBikeTakesThePlanWithoutATripAndTheInvitationLast() {
        let yearly = Self.plan("yearly", 1101252), invitation = Self.plan("invitation", 579060), single = Self.plan("single", 75171)
        XCTAssertEqual(mainPlan(json([invitation, yearly])), "yearly", "a first ride keeps the usual plan")
        XCTAssertEqual(mainPlan(json([invitation])), "invitation")
        XCTAssertNil(mainPlan(json([Self.plan("locked", 1101252, locked: true)])))
        func plan(_ current: [[String: Any]], _ ongoing: [String?], future: [[String: Any]] = [], finished: [String?] = []) -> SecondRidePlan {
            secondRide(current: json(current), future: json(future), ongoing: ongoing, finished: finished)
        }
        XCTAssertEqual(plan([yearly, invitation], ["yearly"]), .init(subscriptionId: "invitation", pending: false, ready: true, ticket: true))
        XCTAssertEqual(plan([yearly, invitation, single], ["yearly"]).subscriptionId, "single")
        XCTAssertEqual(plan([yearly], ["yearly"]), .init(subscriptionId: nil, pending: false, ready: false, ticket: false))
        XCTAssertEqual(plan([yearly, invitation], [nil]).subscriptionId, "invitation", "a trip without its plan runs on the usual one")
        XCTAssertEqual(plan([yearly, invitation], ["yearly"], finished: ["invitation", "yearly"]).subscriptionId, nil, "a used ticket never comes back")
        XCTAssertEqual(plan([yearly], ["yearly"], future: [invitation]), .init(subscriptionId: nil, pending: true, ready: true, ticket: true))
    }

    func testTheStatusReadsTheTripsThePlansAndThePrice() async throws {
        let status = try await api(cyclocity()).invitation(identity)
        XCTAssertEqual(status, InvitationStatus(riding: true, cost: 50, balance: 85))
        let closed = try await api(cyclocity { $0.url.contains("/rewards") ? .status(500) : nil }).invitation(identity)
        XCTAssertEqual(closed, InvitationStatus(riding: true, cost: nil, balance: nil))
        let idle = try await api(cyclocity { $0.url.hasSuffix("/trips/ongoing") ? .json([]) : nil }).invitation(identity)
        XCTAssertFalse(idle.riding)
    }

    func testTheCodeIsQuotedThenSpentOnceAndTheTicketIsTheProof() async throws {
        let server = cyclocity(ticketAfter: 2)
        let result = try await api(server).spendInvitation(identity, code: "INVITE-EXAMPLE")
        XCTAssertTrue(result.outcome.ok && result.converted)
        XCTAssertEqual(writes(server).map { $0.url.components(separatedBy: "/").last }, ["packages", "processes"])
        XCTAssertEqual(writes(server).map { $0.header("Identity") }, ["user-access", "user-access"])

        let lost = cyclocity(process: .failure(.networkConnectionLost))
        let found = try await api(lost).spendInvitation(identity, code: "A")
        XCTAssertTrue(found.converted, "the ticket is there: the lost answer was a yes")

        let missing = cyclocity(ticketAfter: nil)
        let unknown = try await api(missing).spendInvitation(identity, code: "A")
        XCTAssertFalse(unknown.outcome.ok || unknown.converted)
        XCTAssertTrue(unknown.outcome.isUncertain)
        XCTAssertEqual(writes(missing).count, 2)
    }

    func testNothingIsSpentWhenThePriceIsNotZeroOrATicketIsAlreadyThere() async throws {
        let paid = cyclocity(quote: .json(["offerId": 579060, "finalPrice": 100]))
        let refused = try await api(paid).spendInvitation(identity, code: "A")
        XCTAssertEqual(refused.outcome.code, "local.invitation.price")
        XCTAssertEqual(writes(paid).map { $0.url.hasSuffix("/packages") }, [true])

        let ready = cyclocity { $0.url.contains("/subscriptions?periods=CURRENT") ? .json([Self.plan("yearly", 1101252), Self.plan("invitation", 579060)]) : nil }
        let kept = try await api(ready).spendInvitation(identity, code: "A")
        XCTAssertTrue(kept.outcome.ok)
        XCTAssertFalse(kept.converted, "the code stays in reserve")
        XCTAssertTrue(writes(ready).isEmpty)

        let down = cyclocity(quote: .status(500))
        let unavailable = await attempt { try await self.api(down).spendInvitation(self.identity, code: "A").outcome }
        XCTAssertEqual(unavailable.code, "local.unavailable")
        XCTAssertFalse(unavailable.isUncertain)
    }

    func testTheSecondUnlockUsesTheTicketAndNeverTheBusyPlan() async throws {
        let ready = cyclocity { $0.url.contains("/subscriptions?periods=CURRENT") ? .json([Self.plan("invitation", 579060), Self.plan("yearly", 1101252)]) : nil }
        _ = try await api(ready).unlock(identity, stationNumber: 2002, standNumber: 12, bikeNumber: 20449, second: true)
        _ = try await api(ready).unlock(identity, stationNumber: 2002, standNumber: 12, bikeNumber: 20449)
        XCTAssertEqual(writes(ready).map(\.url), ["\(account)/subscriptions/invitation/trips", "\(account)/subscriptions/yearly/trips"])
        let none = cyclocity(ticketAfter: nil)
        let refused = try await api(none).unlock(identity, stationNumber: 2002, standNumber: 12, bikeNumber: 20449, second: true)
        XCTAssertEqual(refused.outcome.code, "local.invitation.none")
        let soon = cyclocity { $0.url.contains("/subscriptions?periods=FUTURE") ? .json([Self.plan("invitation", 579060)]) : nil }
        let pending = try await api(soon).unlock(identity, stationNumber: 2002, standNumber: 12, bikeNumber: 20449, second: true)
        XCTAssertEqual(pending.outcome.code, "local.invitation.pending")
        XCTAssertTrue(writes(none).isEmpty && writes(soon).isEmpty)
    }

    func testExtraTimeGoesToTheTripThatWasTouched() async throws {
        let server = cyclocity { call in
            if call.url.contains("/subscriptions?periods=CURRENT") { return .json([Self.plan("yearly", 1101252), Self.plan("invitation", 579060)]) }
            if call.url.hasSuffix("/rentbike") { return .json(true) }
            if call.url.hasSuffix("/trips/ongoing") { return .json([Self.trip("t-1", "yearly"), Self.trip("t-2", "invitation")]) }
            if call.url.hasSuffix("/stations/2002") { return .json(["id": "st", "number": 2002, "open": true, "availabilities": ["main": ["stands": 0]]]) }
            return nil
        }
        let second = try await api(server).requestExtraTime(identity, stationNumber: 2002, tripId: "t-2")
        XCTAssertTrue(second.ok)
        XCTAssertEqual(writes(server).map(\.url), ["\(account)/subscriptions/invitation/via"])
        let unknown = try await api(server).requestExtraTime(identity, stationNumber: 2002, tripId: "t-9")
        XCTAssertEqual(unknown.code, "local.via.trip")
        XCTAssertEqual(writes(server).count, 1)
    }

    func testTheOfferFollowsTheReserveThenThePoints() {
        let status = InvitationStatus(riding: true, cost: 50, balance: 120)
        let saved = [SavedPromo(code: "INVITE-EXAMPLE", createdAt: "2026-12-28T09:00:00Z")]
        XCTAssertNil(Pass(InvitationStatus(riding: false, cost: 50, balance: 120), codes: saved, unconfirmed: false), "a first ride never spends an invitation")
        XCTAssertEqual(Pass(InvitationStatus(riding: true, ready: true, ticket: true, cost: 50, balance: 120), codes: saved, unconfirmed: false), .ready(ticket: true))
        XCTAssertEqual(Pass(status, codes: saved, unconfirmed: true), .code("INVITE-EXAMPLE"))
        XCTAssertEqual(Pass(status, codes: [], unconfirmed: false), .points(50))
        XCTAssertEqual(Pass(InvitationStatus(riding: true, cost: 50, balance: 38), codes: [], unconfirmed: false), .short(12))
        XCTAssertEqual(Pass(status, codes: [], unconfirmed: true), .held, "an unconfirmed request is never paid twice")
        XCTAssertEqual(Pass(InvitationStatus(riding: true, cost: nil, balance: 120), codes: [], unconfirmed: false), .closed)
        XCTAssertEqual(Pass(status, codes: nil, unconfirmed: false), .closed, "an unreadable reserve never leads to a second payment")
        XCTAssertEqual([Pass.ready(ticket: true), .code("A"), .points(50), .short(1), .held, .closed].map(\.canConfirm), [true, true, true, false, false, false])
    }

    func testTheSentencesSayWhatTheSecondBikeUses() {
        XCTAssertEqual(Pass.code("A").note, "Vous avez déjà un trajet en cours\u{a0}: ce vélo utilisera votre invitation.")
        XCTAssertEqual(Pass.points(50).note, "Vous avez déjà un trajet en cours\u{a0}: ce vélo utilisera une invitation à 50\u{a0}points.")
        XCTAssertEqual(Pass.ready(ticket: false).note, "Vous avez déjà un trajet en cours\u{a0}: ce vélo sera votre second trajet.")
        XCTAssertEqual(Pass.short(12).stop, "Il vous manque 12\u{a0}points pour prendre un second vélo.")
        XCTAssertEqual(Pass.short(1).stop, "Il vous manque 1\u{a0}point pour prendre un second vélo.")
    }

    func testAUsedCodeLeavesTheReserveAndARefusedOneGoesLast() throws {
        let store = InMemoryPromoBacking()
        for code in ["A", "B"] { try PromoStore.save(store, key: "codes", code: code) }
        XCTAssertEqual(try PromoStore.postpone(store, key: "codes", code: "A").map(\.code), ["B", "A"])
        try PromoStore.remove(store, key: "codes", code: "B")
        XCTAssertEqual(try PromoStore.read(store, key: "codes").map(\.code), ["A"])
    }
}
