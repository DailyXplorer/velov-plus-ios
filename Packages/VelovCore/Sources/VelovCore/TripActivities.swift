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

    public init(host: TripActivityHost, now: @escaping () -> Date = Date.init) {
        self.host = host
        self.now = now
    }

    public func launched() {
        for running in host.rides where now() >= running.ride.startedAt.addingTimeInterval(Self.staleAfter) {
            host.end(running.id, running.ride, dismissAt: nil)
        }
    }

    public func unlocked(_ ride: Ride) {
        let running = ride.tripId.flatMap { id in host.rides.first { $0.ride.tripId == id } }
        for earlier in host.rides where earlier.id != running?.id && waits(earlier.ride, for: ride.bikeNumber) { close(earlier, endedAt: nil) }
        show(ride, in: running, startKnown: true)
    }

    public func observed(_ ongoing: [Trip]?, latest: Trip? = nil) {
        guard let ongoing else { return }
        let trips = ongoing.filter { !ended.contains($0.id) }
        guard !trips.isEmpty else { return settle(latest) }
        var others = host.rides
        func take(_ matches: (Ride) -> Bool) -> RunningRide? {
            others.firstIndex { matches($0.ride) }.map { others.remove(at: $0) }
        }
        for (trip, known) in trips.map({ trip in (trip, take { $0.tripId == trip.id }) }) {
            show(Ride(trip, now: now()), in: known ?? take { waits($0, for: trip.bikeNumber) }, startKnown: trip.startedAt != nil)
        }
        for running in others where running.ride.tripId != nil || graceOver(running) { close(running, endedAt: nil) }
    }

    public func finished(_ trip: Trip) {
        let endedAt = trip.endedAt ?? now()
        ended.insert(trip.id)
        for running in host.rides where running.ride.tripId == trip.id || (waits(running.ride, for: trip.bikeNumber) && endedAt > running.ride.startedAt) {
            close(running, endedAt: trip.endedAt)
        }
    }

    public func endAll() {
        for running in host.rides { host.end(running.id, running.ride, dismissAt: nil) }
    }

    private func waits(_ ride: Ride, for bike: Int?) -> Bool {
        ride.tripId == nil && (bike == nil || ride.bikeNumber == nil || ride.bikeNumber == bike)
    }

    private func graceOver(_ running: RunningRide) -> Bool {
        now().timeIntervalSince(running.ride.startedAt) >= DockWatch.unlockGrace
    }

    private func show(_ ride: Ride, in running: RunningRide?, startKnown: Bool) {
        guard let running else {
            host.start(ride, staleDate: ride.startedAt.addingTimeInterval(Self.staleAfter))
            return host.endBookings()
        }
        var next = ride
        if !startKnown { next.startedAt = running.ride.startedAt }
        if next != running.ride { host.update(running.id, next, staleDate: next.startedAt.addingTimeInterval(Self.staleAfter)) }
    }

    private func settle(_ latest: Trip?) {
        for running in host.rides where graceOver(running) {
            close(running, endedAt: latest.flatMap { $0.id == running.ride.tripId ? $0.endedAt : nil })
        }
    }

    private func close(_ running: RunningRide, endedAt: Date?) {
        var ride = running.ride
        ride.endedAt = max(endedAt ?? now(), ride.startedAt)
        host.end(running.id, ride, dismissAt: now().addingTimeInterval(Self.linger))
    }
}
