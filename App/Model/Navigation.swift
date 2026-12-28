import Foundation
import VelovCore

struct TripRoute: Hashable {
    let trip: Trip
    static func == (left: TripRoute, right: TripRoute) -> Bool { left.trip.id == right.trip.id }
    func hash(into hasher: inout Hasher) { hasher.combine(trip.id) }
}

enum Route: Hashable {
    case stats
    case trip(TripRoute)
    case bike(BikeRoute)
    case profile
    case contact(TripRoute?)
    case journal
}

struct ContactRequest: Equatable {
    let trip: TripRoute?
}

enum Leave: Equatable {
    case back(Page)
    case root(Page)
    case tab(Page)
}

enum ActiveSheet: Identifiable {
    case logout
    case unlock(Booking)
    case ended(Trip)
    case via(tripId: String)

    var id: String {
        switch self {
        case .logout: "logout"
        case .unlock(let booking): "unlock-\(booking.id)"
        case .ended(let trip): "ended-\(trip.id)"
        case .via(let tripId): "via-\(tripId)"
        }
    }
}
