import Foundation

public struct TripStops: Equatable, Sendable {
    public let start: String
    public let end: String
    public let complete: Bool

    public init(_ trip: Trip) {
        start = trip.startStation ?? "Trajet Vélo’v"
        complete = trip.startStation != nil && trip.endStation != nil
        end = complete ? trip.endStation ?? "" : trip.startStation == nil ? "Les stations ne sont pas connues" : "La station d’arrivée n’est pas connue"
    }
}

public func tripTimes(_ trip: Trip) -> String {
    guard let start = trip.startedAt else { return "Date indisponible" }
    let day = formatDate(start, .dayLongMonthYear), from = formatDate(start, .time)
    return trip.endedAt.map { "\(day), de \(from) à \(formatDate($0, .time))" } ?? "\(day), à \(from)"
}

public func tripPoints(_ trip: Trip) -> String? {
    let earned = Int(trip.pointsEarned), spent = Int(trip.pointsSpent)
    let points = { (count: Int) in "\(formatNumber(count))\u{a0}point\(count > 1 ? "s" : "")" }
    if earned > 0, spent > 0 { return "Vous avez gagné \(points(earned)) et dépensé \(points(spent))." }
    if earned > 0 { return "Vous avez gagné \(points(earned))." }
    return spent > 0 ? "Vous avez dépensé \(points(spent))." : nil
}

public func spokenTrip(_ trip: Trip) -> String {
    let stops = TripStops(trip)
    let route = stops.complete ? "Trajet de \(stops.start) à \(stops.end)" : trip.startStation == nil ? "\(stops.start). \(stops.end)" : "Trajet depuis \(stops.start). \(stops.end)"
    let type = trip.bikeType == .electrical ? "Vélo électrique" : trip.bikeType == .mechanical ? "Vélo mécanique" : nil
    let date = trip.startedAt.map { "\(formatDate($0)) à \(formatDate($0, .time))" } ?? "Date indisponible"
    return [route, type, date, trip.duration.map(formatMinutes), trip.price.map(formatPrice)].compactMap { $0 }.joined(separator: ". ")
}
