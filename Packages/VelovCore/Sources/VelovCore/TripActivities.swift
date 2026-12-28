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
        follow(ride, latest: nil, adoptPending: false, startKnown: true)
    }

    public func observed(_ ongoing: [Trip]?, latest: Trip? = nil) {
        guard let ongoing else { return }
        guard let trip = ongoing.first(where: { !ended.contains($0.id) }) else { return settle(latest) }
        follow(Ride(trip, now: now()), latest: latest, adoptPending: true, startKnown: trip.startedAt != nil)
    }

    public func finished(_ trip: Trip) {
        let endedAt = trip.endedAt ?? now()
        ended.insert(trip.id)
        for running in host.rides where running.ride.tripId == trip.id || (running.ride.tripId == nil && endedAt > running.ride.startedAt) {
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

    private func follow(_ ride: Ride, latest: Trip?, adoptPending: Bool, startKnown: Bool) {
        if let tripId = ride.tripId { missingSince[tripId] = nil }
        var kept: RunningRide?
        for running in host.rides {
            let same = ride.tripId != nil && running.ride.tripId == ride.tripId
            let pending = adoptPending && running.ride.tripId == nil
            if kept == nil && (same || pending) {
                kept = running
            } else if let end = end(of: running, in: latest) {
                close(running, endedAt: end)
            } else {
                host.end(running.id, running.ride, dismissAt: nil)
            }
        }
        guard let kept else {
            host.start(ride, staleDate: ride.startedAt.addingTimeInterval(Self.staleAfter))
            return host.endBookings()
        }
        var next = ride
        if !startKnown { next.startedAt = kept.ride.startedAt }
        if next != kept.ride { host.update(kept.id, next, staleDate: next.startedAt.addingTimeInterval(Self.staleAfter)) }
    }

    private func settle(_ latest: Trip?) {
        for running in host.rides {
            if let end = end(of: running, in: latest) {
                close(running, endedAt: end)
            } else if let tripId = running.ride.tripId {
                missingSince[tripId] = missingSince[tripId] ?? now()
            } else if now().timeIntervalSince(running.ride.startedAt) >= DockWatch.unlockGrace {
                close(running, endedAt: nil)
            }
        }
    }

    private func end(of running: RunningRide, in latest: Trip?) -> Date? {
        guard let latest, let end = latest.endedAt else { return nil }
        if let tripId = running.ride.tripId { return tripId == latest.id ? end : nil }
        guard let start = latest.startedAt, start >= running.ride.startedAt.addingTimeInterval(-Reconcile.dockWindow), end >= running.ride.startedAt,
              running.ride.bikeNumber == nil || running.ride.bikeNumber == latest.bikeNumber else { return nil }
        return end
    }

    private func close(_ running: RunningRide, endedAt: Date?) {
        var ride = running.ride
        ride.endedAt = max(endedAt ?? now(), ride.startedAt)
        host.end(running.id, ride, dismissAt: now().addingTimeInterval(Self.linger))
    }
}
