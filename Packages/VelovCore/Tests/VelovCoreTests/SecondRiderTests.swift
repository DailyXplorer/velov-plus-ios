import XCTest
@testable import VelovCore

@MainActor
final class SecondRiderTests: XCTestCase {
    final class Clock { var now = date("2026-12-28T09:30:00Z") }

    @MainActor
    final class Harness {
        let backing = InMemoryOperationBacking()
        let promos = InMemoryPromoBacking()
        let operations: Operations
        let clock = Clock()
        var status: Result<InvitationStatus, Error>? = .success(InvitationStatus(riding: true, cost: 50, balance: 120))
        var promo = PromoResult(outcome: Outcome(ok: true, httpStatus: 200), promoCode: "NEW")
        var ticket = InvitationResult(outcome: Outcome(ok: true, httpStatus: 200), converted: true)
        var sent: [String] = []
        var spent = 0
        let key = PromoStore.key(account: "person@example.com")

        init(codes: [String] = []) {
            let clock = clock
            operations = Operations(backing: backing, account: "person@example.com", now: { clock.now })
            for code in codes { _ = try! PromoStore.save(promos, key: key, code: code) }
        }

        var codes: [String] { try! PromoStore.read(promos, key: key).map(\.code) }

        func rider() async -> SecondRider {
            let rider = SecondRider(operations: operations, promos: promos, calls: .init(
                status: { [unowned self] in status },
                obtain: { [unowned self] in sent.append("points:\($0)"); return promo },
                convert: { [unowned self] in sent.append("ticket:\($0)"); return ticket },
                run: { [unowned self] key, meta, send in await operations.runOnce(key, meta: meta, send) },
                spent: { [unowned self] in spent += 1 }))!
            XCTAssertTrue(rider.loading)
            await rider.load()
            XCTAssertFalse(rider.loading)
            return rider
        }
    }

    let refused = Outcome.refusal("local.invitation.code", "Refusée")
    var lost: Outcome { noAnswer("Vélo’v ne répond pas.") }

    func testACodeInReserveIsConvertedThenLeavesTheReserve() async {
        let harness = Harness(codes: ["A", "B"])
        let rider = await harness.rider()
        XCTAssertEqual(rider.pass, .code("A"))
        let prepared = await rider.prepare(.code("A"))
        XCTAssertEqual(prepared, .ready)
        XCTAssertEqual(harness.sent, ["ticket:A"])
        XCTAssertEqual(harness.codes, ["B"])
        XCTAssertEqual(rider.pass, .ready(ticket: true), "a second try unlocks without another invitation")
        XCTAssertEqual(harness.spent, 0)
    }

    func testPointsBuyOneCodeThatIsSavedBeforeItIsConverted() async {
        let harness = Harness()
        let rider = await harness.rider()
        XCTAssertEqual(rider.pass, .points(50))
        harness.ticket = InvitationResult(outcome: .refusal("local.invitation.price", "Payant"), converted: false)
        let prepared = await rider.prepare(.points(50))
        XCTAssertEqual(prepared, .refused(harness.ticket.outcome))
        XCTAssertEqual(harness.sent, ["points:50", "ticket:NEW"])
        XCTAssertEqual(harness.codes, ["NEW"], "a refused code stays in reserve")
        XCTAssertEqual(harness.spent, 1)
        XCTAssertEqual(rider.pass, .code("NEW"), "the next try never pays again")
        harness.ticket = InvitationResult(outcome: Outcome(ok: true, httpStatus: 200), converted: true)
        let again = await rider.prepare(.points(50))
        XCTAssertEqual(again, .ready)
        XCTAssertEqual(harness.sent, ["points:50", "ticket:NEW", "ticket:NEW"])
    }

    func testNoPointIsSpentWhenTheReserveCannotBeWritten() async {
        let harness = Harness()
        let rider = await harness.rider()
        harness.promos.failWrites = true
        guard case .blocked(let message) = await rider.prepare(.points(50)) else { return XCTFail() }
        XCTAssertTrue(message.contains("n’ont pas été utilisés"))
        XCTAssertTrue(harness.sent.isEmpty)
    }

    func testAnUnconfirmedPurchaseOrConversionIsNeverSentTwice() async {
        let bought = Harness()
        let rider = await bought.rider()
        bought.promo = PromoResult(outcome: lost, promoCode: nil)
        let first = await rider.prepare(.points(50))
        XCTAssertEqual(first, .refused(lost))
        XCTAssertEqual(rider.pass, .held)
        XCTAssertTrue(rider.stops)
        let second = await rider.prepare(.points(50))
        XCTAssertEqual(second, .stopped)
        XCTAssertEqual(bought.sent, ["points:50"])

        let converted = Harness(codes: ["A"])
        let other = await converted.rider()
        converted.ticket = InvitationResult(outcome: lost, converted: false)
        _ = await other.prepare(.code("A"))
        XCTAssertEqual(other.unsure, lost)
        XCTAssertTrue(other.stops)
        let blocked = await other.prepare(.code("A"))
        XCTAssertEqual(blocked, .stopped)
        XCTAssertEqual(converted.sent, ["ticket:A"])
        XCTAssertEqual(converted.codes, ["A"])
    }

    func testTheTicketSettlesAnUnconfirmedConversionAndItsAbsenceFreesTheCodeAfterTwoMinutes() async {
        for ticket in [true, false] {
            let harness = Harness(codes: ["A"])
            harness.ticket = InvitationResult(outcome: lost, converted: false)
            _ = await harness.rider().prepare(.code("A"))
            let soon = await harness.rider()
            XCTAssertNotNil(soon.unsure, "the list may lag")
            harness.status = .success(InvitationStatus(riding: true, ready: ticket, ticket: ticket, cost: 50, balance: 120))
            harness.clock.now.addTimeInterval(Reconcile.historyLag)
            let later = await harness.rider()
            XCTAssertNil(later.unsure)
            XCTAssertEqual(later.pass, ticket ? .ready(ticket: true) : .code("A"))
            XCTAssertEqual(harness.codes, ticket ? [] : ["A"])
        }
    }

    func testARefusedCodeGoesLastAndAUsedOneIsNotSent() async throws {
        let harness = Harness(codes: ["A", "B"])
        let rider = await harness.rider()
        harness.ticket = InvitationResult(outcome: refused, converted: false)
        let answer = await rider.prepare(.code("A"))
        XCTAssertEqual(answer, .refused(refused))
        XCTAssertEqual(harness.codes, ["B", "A"])
        XCTAssertEqual(rider.pass, .code("B"))
        try PromoStore.remove(harness.promos, key: harness.key, code: "B")
        guard case .refused(let gone) = await rider.prepare(.code("B")) else { return XCTFail() }
        XCTAssertEqual(gone.code, "local.invitation.gone")
        XCTAssertEqual(harness.sent, ["ticket:A"])
        XCTAssertEqual(rider.pass, .code("A"))
    }

    func testACodeThatCouldNotBeSavedIsShownWhenItsConversionFails() async {
        let harness = Harness()
        let rider = await harness.rider()
        let promos = harness.promos
        harness.ticket = InvitationResult(outcome: refused, converted: false)
        let failing = SecondRider(operations: harness.operations, promos: promos, calls: .init(
            status: { harness.status }, obtain: { _ in promos.failWrites = true; return harness.promo }, convert: { _ in harness.ticket },
            run: { await harness.operations.runOnce($0, meta: $1, $2) }, spent: {}))!
        guard case .blocked(let message) = await failing.prepare(.points(50)) else { return XCTFail() }
        XCTAssertTrue(message.contains("Notez votre code NEW"))
        _ = rider
    }

    func testAFailedReadingStopsAndAReadyTicketSendsNothing() async {
        let harness = Harness(codes: ["A"])
        harness.status = .failure(VelovError(.unavailable, "x"))
        let rider = await harness.rider()
        XCTAssertTrue(rider.failed && rider.stops)
        XCTAssertNil(rider.pass)
        await rider.load()
        XCTAssertTrue(rider.failed && rider.stops, "the screen does not change while it is read again")
        harness.status = .success(InvitationStatus(riding: true, ready: true, cost: 50, balance: 120))
        await rider.load()
        XCTAssertEqual(rider.pass, .ready(ticket: false))
        let prepared = await rider.prepare(.ready(ticket: false))
        XCTAssertEqual(prepared, .ready)
        XCTAssertTrue(harness.sent.isEmpty)
        harness.status = .success(InvitationStatus(riding: false, cost: 50, balance: 120))
        await rider.load()
        XCTAssertNil(rider.pass, "the first trip is over: a normal unlock")
        XCTAssertFalse(rider.stops)
    }
}
