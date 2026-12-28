import Foundation

public struct Release: Equatable, Sendable {
    public static let seconds = 60

    public let stationName: String
    public let standNumber: Int
    public let bikeNumber: Int
    public let until: Date

    public init?(stationName: String, standNumber: Int, bikeNumber: Int, sentAt: Date, tripListed: Bool, now: Date = Date()) {
        until = sentAt.addingTimeInterval(TimeInterval(Self.seconds))
        guard until > now || !tripListed else { return nil }
        self.stationName = stationName
        self.standNumber = standNumber
        self.bikeNumber = bikeNumber
    }

    public func secondsLeft(at date: Date) -> Int {
        min(Self.seconds, max(0, Int(until.timeIntervalSince(date).rounded())))
    }
}

public enum Departure: Equatable, Sendable { case unseen, riding(Trip), over }

public func departure(ongoing: [Trip]?, bike: Int, sentAt: Date, limit: TimeInterval = Reconcile.departureLimit, now: () -> Date = Date.init,
                      read: @escaping @Sendable () async throws -> TripCheck) async -> Departure {
    if let trip = ongoing?.first(where: { $0.bikeNumber == bike }) { return .riding(trip) }
    guard now().timeIntervalSince(sentAt) >= TimeInterval(Release.seconds), let trips = await answer(within: limit, read) else { return .unseen }
    if let trip = trips.ongoing?.first(where: { $0.bikeNumber == bike }) { return .riding(trip) }
    guard let end = trips.latest?.endedAt, end >= sentAt, unlockCheck(trips, bike: bike, since: sentAt, now: now()) == .applied else { return .unseen }
    return .over
}

private func answer<T: Sendable>(within limit: TimeInterval, _ read: @escaping @Sendable () async throws -> T) async -> T? {
    let (answers, first) = AsyncStream.makeStream(of: T?.self, bufferingPolicy: .bufferingOldest(1))
    let reading = Task { first.yield(try? await read()) }
    let waiting = Task { try? await Task.sleep(for: .seconds(limit)); first.yield(nil) }
    defer { reading.cancel(); waiting.cancel(); first.finish() }
    for await answer in answers { return answer }
    return nil
}

private let notAboutTheBike: Set<String> = [
    "local.unavailable", "local.no.subscription", "bookings.exception.not.authorized",
    Messages.maxBikes, "trips.exception.invalid.customer.credit", "kiwi.exception.customer.rent.time.limit",
    "kiwi.exception.customer.insuffisant.right", "kiwi.exception.customer.paymentmode.not.valid"
]

extension Outcome {
    public var allowsSameBike: Bool {
        [Messages.notApplied, Messages.sessionRefused, Messages.sessionExpired].contains(message) || code.map { code in
            notAboutTheBike.contains(code) || ["local.invitation.", "local.promo.", "rewards."].contains(where: code.hasPrefix)
        } == true
    }
}
