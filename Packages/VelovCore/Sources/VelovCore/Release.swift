import Foundation

public struct Release: Equatable, Sendable {
    public static let seconds = 60

    public let stationName: String
    public let standNumber: Int
    public let bikeNumber: Int
    public let until: Date

    public init?(stationName: String, standNumber: Int, bikeNumber: Int, sentAt: Date, now: Date = Date()) {
        until = sentAt.addingTimeInterval(TimeInterval(Self.seconds))
        guard until > now else { return nil }
        self.stationName = stationName
        self.standNumber = standNumber
        self.bikeNumber = bikeNumber
    }

    public func secondsLeft(at date: Date) -> Int {
        min(Self.seconds, max(0, Int(until.timeIntervalSince(date).rounded())))
    }
}

extension Outcome {
    public var allowsSameBike: Bool { message == Messages.notApplied || code == "local.unavailable" }
}
