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

private let notAboutTheBike: Set<String> = [
    "local.unavailable", "local.no.subscription", "bookings.exception.not.authorized",
    "trips.exception.invalid.customer.maxBikesRented", "trips.exception.invalid.customer.credit", "kiwi.exception.customer.rent.time.limit",
    "kiwi.exception.customer.insuffisant.right", "kiwi.exception.customer.paymentmode.not.valid"
]

extension Outcome {
    public var allowsSameBike: Bool {
        [Messages.notApplied, Messages.sessionRefused, Messages.sessionExpired].contains(message) || code.map(notAboutTheBike.contains) == true
    }
}
