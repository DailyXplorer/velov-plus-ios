import CryptoKit
import Foundation

public enum Check: Equatable, Sendable { case applied, unchanged, different, lapsed, unknown }

public enum Settled: Equatable, Sendable {
    case done
    case refused(Outcome)
    case uncertain(Outcome)
}

public enum Reconcile {
    public static let historyLag: TimeInterval = 2 * 60
    public static let dockWindow: TimeInterval = 2 * 60
    public static let startSlack: TimeInterval = 5 * 60
    public static let departureLimit: TimeInterval = 10
    public static let unlockPolls: [TimeInterval] = [2, 3, 5, 5, 5, 10, 10, 10, 10, 10]
}

public func settle(_ outcome: Outcome, at: Date, now: () -> Date = Date.init, check: () async throws -> Check) async -> Settled {
    if outcome.ok { return .done }
    if !outcome.isUncertain { return .refused(outcome) }
    let state = (try? await check()) ?? .unknown
    switch state {
    case .applied: return .done
    case .lapsed:
        var refused = outcome
        refused.message = Messages.bookingLapsed
        return .refused(refused)
    case .unchanged where now().timeIntervalSince(at) >= Reconcile.historyLag:
        var refused = outcome
        refused.message = Messages.notApplied
        return .refused(refused)
    case .different where now().timeIntervalSince(at) >= Reconcile.historyLag:
        var refused = outcome
        refused.message = Messages.profileDiffers
        return .refused(refused)
    case .unchanged, .different, .unknown: return .uncertain(outcome)
    }
}

public struct SettledPause: Equatable, Sendable {
    public static let length: TimeInterval = 0.8
    private var settledAt = Date.distantPast
    public init() {}
    public mutating func changed<Shown>(from before: Shown?, at now: Date) { if before != nil { settledAt = now } }
    public func holds(at now: Date) -> Bool { now.timeIntervalSince(settledAt) < Self.length }
}

public enum Intent {
    public static func wanted(_ value: Bool) -> [String: String] { ["wanted": value ? "true" : "false"] }
    public static func wanted(_ meta: [String: String]) -> Bool? { meta["wanted"].flatMap(Bool.init) }
}

public func riddenSince(_ trip: Trip, bike: Int?, sentAt: Date) -> Bool {
    guard trip.bikeNumber == bike, let start = trip.startedAt, start >= sentAt.addingTimeInterval(-Reconcile.startSlack) else { return false }
    return trip.endedAt.map { $0 >= sentAt } ?? true
}

public func finishedRide(_ check: TripCheck, bike: Int, sentAt: Date) -> Trip? {
    check.recent.first { riddenSince($0, bike: bike, sentAt: sentAt) && ($0.endedAt != nil || $0.status != "ERROR") }
}

public func unlockCheck(_ check: TripCheck, bike: Int, since: Date, sentAt: Date? = nil, now: Date, booking: String? = nil, bookings: [Booking]? = nil) -> Check {
    guard let ongoing = check.ongoing else { return .unknown }
    if ongoing.contains(where: { $0.bikeNumber == bike }) { return .applied }
    let sentAt = min(sentAt ?? since, since)
    if finishedRide(check, bike: bike, sentAt: sentAt) != nil { return .applied }
    let doubtful = check.recent.contains { riddenSince($0, bike: bike, sentAt: sentAt) || riddenSince($0, bike: nil, sentAt: sentAt) }
    guard ongoing.allSatisfy({ $0.bikeNumber != nil }), check.historyRead, !doubtful, now.timeIntervalSince(since) >= Reconcile.dockWindow else { return .unknown }
    if let booking, !(bookings ?? []).contains(where: { $0.id == booking }) { return .unknown }
    return .unchanged
}

public func bookingCheck(_ bookings: [Booking], bike: Int, sentAt: Date, now: Date) -> Check {
    if bookings.contains(where: { $0.bikeNumber == bike }) { return .applied }
    if bookings.contains(where: { $0.bikeNumber == nil }) { return .unknown }
    return now.timeIntervalSince(sentAt) >= TimeInterval(Rules.bookingMinutes * 60) ? .lapsed : .unchanged
}

public func bookingCheck(_ bookings: [Booking], bike: Int, sentAt: Date, now: Date, trips: () async throws -> TripCheck) async throws -> Check {
    let check = bookingCheck(bookings, bike: bike, sentAt: sentAt, now: now)
    guard check == .unchanged else { return check }
    let ridden = unlockCheck(try await trips(), bike: bike, since: sentAt, now: now)
    return ridden == .applied ? .lapsed : ridden
}

public func compare<T: Equatable>(_ actual: T?, _ wanted: T) -> Check {
    guard let actual else { return .unknown }
    return actual == wanted ? .applied : .unchanged
}

public func autoSpendCheck(_ data: Dashboard, _ wanted: Bool) -> Check {
    compare(data.rewards.autoSpend, wanted)
}

public func favoriteCheck(_ data: Dashboard, station: Int, wanted: Bool) -> Check {
    compare(data.profile.favorites.contains(station), wanted)
}

public func renewalCheck(_ data: Dashboard, subscriptionId: String, wanted: Bool) -> Check {
    guard let subscription = data.subscription.subscription, subscription.id == subscriptionId else { return .unknown }
    return compare(subscription.autoRenewal, wanted)
}

public func ratingCheck(_ data: Dashboard, tripId: String) -> Check {
    compare(data.trips?.first { $0.id == tripId }?.isRated, true)
}

private let french = Locale(identifier: "fr_FR")

private func lowered(_ fields: [[String]?]) -> [[String]?] {
    fields.map { $0?.map { $0.lowercased(with: french) } }
}

private func fields(_ profile: Profile, _ mask: [Bool]) -> [[String]?] {
    let all = [[profile.firstName], [profile.lastName], [profile.address ?? "", profile.addressComplement ?? ""], [profile.zipCode ?? ""],
               [profile.city ?? ""], [profile.country ?? ""], [profile.phoneNumber ?? ""]]
    return lowered(zip(all, mask).map { $1 ? $0 : nil })
}

private func digest(_ values: [[String]?]) -> String {
    SHA256.hash(data: (try? JSONEncoder().encode(values)) ?? Data()).map { String(format: "%02x", $0) }.joined()
}

private func wanted(_ body: ProfileBody) -> [[String]?] {
    let body = body.trimmedForSending
    return lowered([body.firstName.map { [$0] }, body.lastName.map { [$0] }, body.address.map { [$0.name, $0.complement] },
                    body.zipCode.map { [$0] }, body.city.map { [$0] }, body.country.map { [$0] }, body.phoneNumber.map { [$0] }])
}

private struct ProfileChange: Codable {
    var wanted: [[String]?]
}

private func hashedIntent(_ values: [[String]?]) -> [String: String] {
    ["fields": values.map { $0 == nil ? "0" : "1" }.joined(), "digest": digest(values)]
}

public func profileIntent(_ body: ProfileBody, before: Profile) -> [String: String] {
    let wanted = wanted(body)
    return hashedIntent(wanted).merging(["before": digest(fields(before, wanted.map { $0 != nil }))]) { $1 }
}

public func isProfileChange(_ intent: [String: String], _ body: ProfileBody) -> Bool {
    hashedIntent(wanted(body)).allSatisfy { intent[$0.key] == $0.value }
}

func scrubbedIntent(_ meta: [String: String]) -> [String: String] {
    guard let raw = meta["profile"] else { return meta }
    var meta = meta
    meta["profile"] = nil
    guard let change = try? JSONDecoder().decode(ProfileChange.self, from: Data(raw.utf8)) else { return meta }
    return meta.merging(hashedIntent(lowered(change.wanted))) { $1 }
}

public func profileCheck(_ intent: [String: String], after: Profile) -> Check {
    guard let mask = intent["fields"], let expected = intent["digest"] else { return .unchanged }
    let actual = digest(fields(after, mask.map { $0 == "1" }))
    if actual == expected { return .applied }
    return actual == intent["before"] ?? actual ? .unchanged : .different
}

public enum DebitCheck: Equatable, Sendable { case debited, notDebited, unknown }

public struct DebitBefore: Equatable, Sendable {
    public var at: Date
    public var cost: Int
    public var sentAt: Date
    public init(at: Date, cost: Int, sentAt: Date? = nil) { self.at = at; self.cost = cost; self.sentAt = min(sentAt ?? at, at) }
}

public func inviteDebit(_ before: DebitBefore, ledger: RewardLedger, now: Date) -> DebitCheck {
    let since = before.sentAt.addingTimeInterval(-5 * 60)
    let costs = ledger.movements.filter { $0.amount == -Double(before.cost) }
    let debited = costs.contains { movement in
        guard let date = movement.date else { return false }
        return (movement.dateOnly ? date.addingTimeInterval(86_399) : date) >= since
    }
    if debited { return .debited }
    guard ledger.complete, !costs.contains(where: { $0.date == nil }), now.timeIntervalSince(before.at) >= Reconcile.historyLag else { return .unknown }
    return .notDebited
}

public func isStale(_ loadedAt: Date?, now: Date = Date()) -> Bool {
    loadedAt.map { now.timeIntervalSince($0) > 60 } ?? false
}

public final class RefreshGate {
    public static let interval: TimeInterval = 5
    private let interval: TimeInterval
    private let now: () -> Date
    private var last: Date?

    public init(interval: TimeInterval = RefreshGate.interval, now: @escaping () -> Date = Date.init) {
        self.interval = interval
        self.now = now
    }

    public func allow(busy: Bool) -> Bool {
        if busy { return false }
        if let last, now().timeIntervalSince(last) < interval { return false }
        last = now()
        return true
    }
}

@MainActor
public final class SingleFlight {
    private let interval: TimeInterval
    private let now: () -> Date
    private var last: Date?
    private var running: Task<Void, Never>?

    public init(interval: TimeInterval = RefreshGate.interval, now: @escaping () -> Date = Date.init) {
        self.interval = interval
        self.now = now
    }

    public func run(force: Bool = false, _ work: @escaping @MainActor () async -> Void) async {
        while let running {
            await running.value
            if self.running == running { self.running = nil }
            if !force { return }
        }
        if !force, let last, now().timeIntervalSince(last) < interval { return }
        last = now()
        let task = Task { await work() }
        running = task
        await task.value
        if running == task { running = nil }
    }

    public func reset() {
        running = nil
        last = nil
    }
}
