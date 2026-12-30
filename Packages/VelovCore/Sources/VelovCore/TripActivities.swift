import Foundation

public struct Ride: Equatable, Sendable {
    public var tripId: String?
    public var startedAt: Date
    public var endedAt: Date?
    public var station: String
    public var bikeNumber: Int?

    public init(tripId: String?, startedAt: Date, endedAt: Date? = nil, station: String, bikeNumber: Int?) {
        self.tripId = tripId; self.startedAt = startedAt; self.endedAt = endedAt
        self.station = station; self.bikeNumber = bikeNumber
    }

    public init(_ trip: Trip, now: Date) {
        self.init(tripId: trip.id, startedAt: trip.startedAt ?? now, station: trip.startStation ?? trip.startStationNumber.map { "Station \($0)" } ?? "Vélo’v",
                  bikeNumber: trip.bikeNumber)
    }
}

public struct RunningRide: Equatable, Sendable {
    public var id: String
    public var ride: Ride
    public init(id: String, ride: Ride) { self.id = id; self.ride = ride }
}

@MainActor
public protocol TripActivityHost: AnyObject {
    var rides: [RunningRide] { get }
    func start(_ ride: Ride, staleDate: Date)
    func update(_ id: String, _ ride: Ride, staleDate: Date)
    func end(_ id: String, _ ride: Ride, dismissAt: Date?)
    func endBookings()
}

@MainActor
public final class TripActivities {
    public static let staleAfter: TimeInterval = 4 * 3600
    public static let linger: TimeInterval = 5 * 60

    private let host: TripActivityHost
    private let now: () -> Date
    private var ended: Set<String> = []
    private var missingSince: [String: Date] = [:]

    public init(host: TripActivityHost, now: @escaping () -> Date = Date.init) {
        self.host = host
        self.now = now
    }

    public func launched() {
        for running in host.rides where now() >= running.ride.startedAt.addingTimeInterval(Self.staleAfter) {
            host.end(running.id, running.ride, dismissAt: nil)
        }
    }

    public var missing: [String] { host.rides.compactMap(\.ride.tripId).filter { missingSince[$0] != nil } }

    public func unlocked(_ ride: Ride) {
        let running = ride.tripId.flatMap { id in host.rides.first { $0.ride.tripId == id } }
        for earlier in host.rides where earlier.id != running?.id && waits(earlier.ride, for: ride.bikeNumber) { host.end(earlier.id, earlier.ride, dismissAt: nil) }
        show(ride, in: running, startKnown: true)
    }

    public func observed(_ ongoing: [Trip]?, past: [Trip] = []) {
        guard let ongoing else { return }
        var others = host.rides
        func take(_ matches: (Ride) -> Bool) -> RunningRide? {
            others.firstIndex { matches($0.ride) }.map { others.remove(at: $0) }
        }
        let trips = ongoing.filter { !ended.contains($0.id) }
        for (trip, known) in trips.map({ trip in (trip, take { $0.tripId == trip.id }) }) {
            show(Ride(trip, now: now()), in: known ?? take { waits($0, for: trip.bikeNumber) }, startKnown: trip.startedAt != nil)
        }
        settle(others, past)
    }

    public func finished(_ trip: Trip) {
        let endedAt = trip.endedAt ?? now()
        ended.insert(trip.id)
        for running in host.rides where running.ride.tripId == trip.id || (waits(running.ride, for: trip.bikeNumber) && endedAt > running.ride.startedAt) {
            close(running, endedAt: trip.endedAt)
        }
    }

    public func lost(_ tripId: String) {
        ended.insert(tripId)
        for running in host.rides where running.ride.tripId == tripId { close(running, endedAt: missingSince[tripId]) }
    }

    public func endAll() {
        for running in host.rides { host.end(running.id, running.ride, dismissAt: nil) }
    }

    private func waits(_ ride: Ride, for bike: Int?) -> Bool {
        ride.tripId == nil && (bike == nil || ride.bikeNumber == nil || ride.bikeNumber == bike)
    }

    private func show(_ ride: Ride, in running: RunningRide?, startKnown: Bool) {
        if let tripId = ride.tripId { missingSince[tripId] = nil }
        guard let running else {
            host.start(ride, staleDate: ride.startedAt.addingTimeInterval(Self.staleAfter))
            return host.endBookings()
        }
        var next = ride
        if !startKnown { next.startedAt = running.ride.startedAt }
        if next != running.ride { host.update(running.id, next, staleDate: next.startedAt.addingTimeInterval(Self.staleAfter)) }
    }

    private func settle(_ others: [RunningRide], _ past: [Trip]) {
        for running in others {
            if let end = end(of: running, in: past) {
                close(running, endedAt: end)
            } else if let tripId = running.ride.tripId {
                missingSince[tripId] = missingSince[tripId] ?? now()
            } else if now().timeIntervalSince(running.ride.startedAt) >= DockWatch.unlockGrace {
                close(running, endedAt: nil)
            }
        }
    }

    private func end(of running: RunningRide, in past: [Trip]) -> Date? {
        if let tripId = running.ride.tripId { return past.first { $0.id == tripId }?.endedAt }
        return past.first { $0.status == "FINISHED" && $0.endedAt != nil && riddenSince($0, bike: running.ride.bikeNumber ?? $0.bikeNumber, sentAt: running.ride.startedAt) }?.endedAt
    }

    private func close(_ running: RunningRide, endedAt: Date?) {
        var ride = running.ride
        ride.endedAt = max(endedAt ?? now(), ride.startedAt)
        host.end(running.id, ride, dismissAt: now().addingTimeInterval(Self.linger))
    }
}
