import Foundation

public enum StarRating {
    public static let labels: [Int: String] = [5: "Parfait", 4: "Bien", 3: "Moyen", 2: "Décevant", 1: "À réparer"]

    public static func vote(_ stars: Int) -> RateVote {
        stars >= 4 ? .recommend : .warn(stars <= 1 ? 30 : 60)
    }
}

public protocol TripEndStore: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: TripEndStore {}

private func dismissedKey(_ tripId: String) -> String { "velov:trip-ended:v1:\(tripId)" }

public func dismissTrip(_ store: TripEndStore, _ tripId: String) {
    store.set("1", forKey: dismissedKey(tripId))
}

public func wasDismissed(_ store: TripEndStore, _ tripId: String) -> Bool {
    store.string(forKey: dismissedKey(tripId)) != nil
}

public func deservesSheet(_ trip: Trip, store: TripEndStore) -> Bool {
    !countedTrips([trip]).isEmpty && !wasDismissed(store, trip.id)
}

public func latestFinished(_ trips: [Trip]) -> Trip? {
    var latest: Trip?
    for trip in trips where trip.status == "FINISHED" {
        guard let ended = trip.endedAt else { continue }
        if latest == nil || ended > latest!.endedAt! { latest = trip }
    }
    return latest
}

public func tripToGreet(_ trips: [Trip], store: TripEndStore, now: Date = Date()) -> Trip? {
    guard let latest = latestFinished(trips), canRate(latest, now: now), !wasDismissed(store, latest.id) else { return nil }
    return latest
}

public enum Greeting: Equatable, Sendable {
    case undecided, nothing
    case trip(Trip)
}

public func greeting(trips: [Trip]?, ongoing: [Trip]?, store: TripEndStore, now: Date = Date()) -> Greeting {
    guard let trips, let ongoing else { return .undecided }
    guard ongoing.isEmpty, let recent = tripToGreet(trips, store: store, now: now) else { return .nothing }
    return .trip(recent)
}

public struct TripCheck: Equatable, Sendable {
    public var ongoing: [Trip]?
    public var latest: Trip?
    public var recent: [Trip]
    public var historyRead: Bool
    public init(ongoing: [Trip]?, latest: Trip?, recent: [Trip]? = nil, historyRead: Bool = true) {
        self.ongoing = ongoing; self.latest = latest; self.recent = recent ?? latest.map { [$0] } ?? []; self.historyRead = historyRead
    }
}

public struct LateEnds: Equatable, Sendable {
    private var waiting: Set<String> = []
    public init() {}
    public mutating func wait(_ tripId: String) { waiting.insert(tripId) }
    public mutating func shown(in trips: [Trip]?) -> [Trip] {
        let found = (trips ?? []).filter { waiting.contains($0.id) }
        waiting.subtract(found.map(\.id))
        return found
    }
    public mutating func clear() { waiting = [] }
}

public struct EndedQueue: Equatable, Sendable {
    private var waiting: [Trip] = []
    public init() {}
    public mutating func add(_ trip: Trip) {
        if !waiting.contains(where: { $0.id == trip.id }) { waiting.append(trip) }
    }
    public mutating func remove(_ tripId: String) { waiting.removeAll { $0.id == tripId } }
    public mutating func next() -> Trip? { waiting.isEmpty ? nil : waiting.removeFirst() }
}

@MainActor
public final class DockWatch {
    public static let interval: TimeInterval = 20
    public static let cap: TimeInterval = 3 * 3600
    public static let unlockGrace: TimeInterval = 2 * 60
    public static let backoffCap: TimeInterval = 2 * 60

    public typealias Scheduler = @MainActor (TimeInterval, @escaping @MainActor () async -> Void) -> () -> Void

    private struct Followed {
        let id: String
        var missingSince: Date?
    }

    private struct Unlock {
        let bike: Int?
        let since: Date
        let askedAt: Date

        func ended(_ trip: Trip) -> Bool { trip.endedAt != nil && riddenSince(trip, bike: bike ?? trip.bikeNumber, sentAt: since) }
    }

    private let check: @MainActor () async throws -> TripCheck
    private let docked: @MainActor (String, Trip?) -> Void
    private let visible: @MainActor () -> Bool
    private let now: () -> Date
    private let schedule: Scheduler
    private var followed: [Followed] = []
    private var unlocks: [Unlock] = []
    private var unread: [Unlock] = []
    private var answeredAt = Date.distantPast
    private var listeningSince = Date.distantPast
    private var announced: Set<String> = []
    private var startedAt = Date.distantPast
    private var resting = false
    private var cancelTimer: (() -> Void)?
    private var inFlight = false
    private var generation = 0
    private var delay = DockWatch.interval
    private var nextCheckAt: Date?

    public init(check: @escaping @MainActor () async throws -> TripCheck, docked: @escaping @MainActor (String, Trip?) -> Void,
                visible: @escaping @MainActor () -> Bool, now: @escaping () -> Date = Date.init, schedule: Scheduler? = nil) {
        self.check = check
        self.docked = docked
        self.visible = visible
        self.now = now
        self.schedule = schedule ?? { delay, fire in
            let task = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if !Task.isCancelled { await fire() }
            }
            return { task.cancel() }
        }
    }

    public var active: Bool { pending && !resting }
    private var pending: Bool { !followed.isEmpty || !unlocks.isEmpty }

    public func follow(_ tripId: String?, bike: Int? = nil, sentAt: Date? = nil) {
        let fresh = tripId.flatMap { id in announced.contains(id) || followed.contains { $0.id == id } ? nil : id }
        let unlocked = tripId == nil || bike != nil
        guard fresh != nil || unlocked else {
            if resting { restart() }
            if cancelTimer == nil && !inFlight { plan() }
            return
        }
        if !pending { answeredAt = now() }
        if unlocked || !active { restart() }
        if let fresh { followed.append(Followed(id: fresh)) }
        if unlocked {
            let since = unlocks.first { $0.bike == bike }?.since ?? sentAt ?? now()
            unlocks.removeAll { $0.bike == bike }
            unlocks.append(Unlock(bike: bike, since: since, askedAt: now()))
        }
        generation += 1
        delay = Self.interval
        plan()
    }

    public func visibilityChanged() async {
        if visible() { restart() }
        guard pending, !inFlight else { return }
        cancel()
        guard visible() else { return }
        let wait = nextCheckAt.map { $0.timeIntervalSince(now()) } ?? 0
        if wait > 0 { plan(wait) } else { await tick() }
    }

    public func accountRead() {
        guard resting, pending else { return }
        restart()
        plan(0)
    }

    public func stop() {
        followed = []
        unlocks = []
        unread = []
        resting = false
        generation += 1
        delay = Self.interval
        nextCheckAt = nil
        cancel()
    }

    private func restart() {
        startedAt = now()
        resting = false
    }

    private func cancel() {
        cancelTimer?()
        cancelTimer = nil
    }

    private func plan(_ wait: TimeInterval? = nil) {
        cancel()
        guard active else { return }
        let wait = wait ?? delay
        nextCheckAt = now().addingTimeInterval(wait)
        if !inFlight { cancelTimer = schedule(wait) { [weak self] in await self?.tick() } }
    }

    private func tick() async {
        cancelTimer = nil
        guard active, !inFlight, visible() else { return }
        if now().timeIntervalSince(startedAt) >= Self.cap { resting = true; return }
        let sent = generation
        inFlight = true
        let answer = try? await check()
        inFlight = false
        guard sent == generation else {
            if cancelTimer == nil { plan(max(0, nextCheckAt?.timeIntervalSince(now()) ?? 0)) }
            return
        }
        guard let answer, let ongoing = answer.ongoing else {
            delay = min(delay * 2, Self.backoffCap)
            return plan()
        }
        delay = Self.interval
        let finished = (answer.recent + [answer.latest].compactMap { $0 }).filter { $0.status == "FINISHED" && $0.endedAt != nil }
        let ended = settle(ongoing, finished: finished, historyRead: answer.historyRead)
        if pending { plan() } else { stop() }
        for id in ended { docked(id, finished.first { $0.id == id } ?? answer.latest) }
    }

    private func settle(_ ongoing: [Trip], finished: [Trip], historyRead: Bool) -> [String] {
        var riding = ongoing.filter { !announced.contains($0.id) }.map { Followed(id: $0.id) }
        var ended: [String] = []
        for trip in followed where !riding.contains(where: { $0.id == trip.id }) {
            let since = trip.missingSince ?? now()
            if finished.contains(where: { $0.id == trip.id }) || now().timeIntervalSince(since) >= Reconcile.historyLag { ended.append(trip.id) } else { riding.append(Followed(id: trip.id, missingSince: since)) }
        }
        followed = riding
        if now().timeIntervalSince(answeredAt) > Self.unlockGrace { listeningSince = now() }
        answeredAt = now()
        let over = finished.filter { trip in !announced.contains(trip.id) && !ongoing.contains { $0.id == trip.id } }
        for trip in over where !ended.contains(trip.id) && (unread + unlocks).contains(where: { $0.ended(trip) }) { ended.append(trip.id) }
        unlocks.removeAll { sent in over.contains(where: sent.ended) }
        let expired = { [self] (sent: Unlock) in
            now().timeIntervalSince(sent.askedAt) >= Self.unlockGrace && now().timeIntervalSince(listeningSince) >= Reconcile.historyLag
        }
        unread = historyRead ? [] : unread + unlocks.filter(expired)
        unlocks.removeAll(where: expired)
        announced.formUnion(ended)
        return ended
    }
}
