import SwiftUI
import VelovCore

enum TripFilter: String, Hashable { case all, mechanical, electrical }

private let tripFilters: [SelectOption<TripFilter>] = [
    .init(value: .all, label: "Tous les vélos"), .init(value: .mechanical, label: "Vélos mécaniques"), .init(value: .electrical, label: "Vélos électriques")
]

private let noTrips = "Vous n’avez pas encore fait de trajet."

struct TripsPage: View {
    let data: Dashboard
    @Environment(AppModel.self) private var model
    @State private var filter = TripFilter.all
    @State private var limit = 10

    var body: some View {
        if let all = data.trips {
            let trips = all.filter { filter == .all || $0.bikeType.rawValue == filter.rawValue }
            let counted = countedTrips(trips).count
            VStack(alignment: .leading, spacing: 0) {
                StatsLink().padding(.bottom, Space.cards)
                TripsFilterLine {
                    SelectField(label: "Type de vélo", hideLabel: true, value: $filter, options: tripFilters)
                } count: {
                    Text(verbatim: "\(formatNumber(counted)) trajet\(counted > 1 ? "s" : "")")
                }
                .zIndex(1)
                .onChange(of: filter) { limit = 10 }
                TripsList(trips: Array(trips.prefix(limit)),
                          emptyText: filter == .all ? noTrips : "Vous n’avez fait aucun trajet avec ce type de vélo.")
                if trips.count > limit {
                    PillButton("Voir plus", variant: .secondary) { limit += 10 }.frame(maxWidth: .infinity).padding(.vertical, Space.actions)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                StatsLink()
                StateView("Vos trajets sont indisponibles pour le moment.", pending: model.refreshing) { Task { await model.manualRefresh() } }
            }
        }
    }
}

struct TripsFilterLine<Select: View, Count: View>: View {
    @ViewBuilder let select: () -> Select
    @ViewBuilder let count: () -> Count
    var body: some View {
        HStack {
            select()
            Spacer(minLength: Space.label)
            count().typo(.caps(.label)).foregroundStyle(Palette.inkSoft).lineLimit(1).fixedSize()
        }
        .padding(.bottom, Space.label)
    }
}

struct TripsSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StatsLink().skeleton(Radius.capsule).padding(.bottom, Space.cards)
            TripsFilterLine {
                SelectField(label: "Type de vélo", hideLabel: true, value: .constant(TripFilter.all), options: tripFilters).skeleton(Radius.capsule)
            } count: {
                Text(verbatim: "10 trajets").ghost()
            }
            GhostTrips(rows: 10)
            PillButton("Voir plus", variant: .secondary) {}.skeleton(Radius.capsule).frame(maxWidth: .infinity).padding(.vertical, Space.actions)
        }
        .accessibilityLabel("Chargement des trajets")
    }
}

private let ghostRoutes = [("Bellecour", "Part-Dieu Villette"), ("Hôtel de Ville", "Saxe-Gambetta"), ("Croix-Rousse", "Terreaux"), ("Perrache", "Jean Macé")]

struct GhostTrips: View {
    let rows: Int
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                let route = ghostRoutes[index % ghostRoutes.count]
                TripRowLayout(start: route.0, end: route.1, complete: true, date: "12 oct.", time: "08:42", duration: "14 min", price: "0,00 €", electrical: false, ghost: true)
                if index < rows - 1 { Hairline() }
            }
        }
    }
}

struct TripsList: View {
    let trips: [Trip]
    var emptyText = noTrips

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(trips.enumerated()), id: \.element.id) { index, trip in
                NavigationLink(value: Route.trip(TripRoute(trip: trip))) { TripRow(trip: trip) }
                    .buttonStyle(.row)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spokenTrip(trip))
                if index < trips.count - 1 { Hairline() }
            }
            if trips.isEmpty { StateView(emptyText) }
        }
    }
}

struct TripIcon: View {
    let electrical: Bool
    var size: CGFloat = 32
    var body: some View {
        Icon(electrical ? .lightning : .personSimpleBike, .light, size: electrical ? 18 : 20)
            .foregroundStyle(Palette.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(Palette.mist))
    }
}

struct TripRow: View {
    let trip: Trip
    var body: some View {
        let stops = TripStops(trip)
        TripRowLayout(start: stops.start, end: stops.end, complete: stops.complete,
                      date: formatDate(trip.startedAt), time: trip.startedAt.map { formatDate($0, .time) },
                      duration: trip.duration.map(formatMinutes) ?? "—", price: trip.price.map(formatPrice) ?? "—",
                      electrical: trip.bikeType == .electrical, ghost: false)
    }
}

struct TripRowLayout: View {
    let start: String
    let end: String
    let complete: Bool
    let date: String
    let time: String?
    let duration: String
    let price: String
    let electrical: Bool
    let ghost: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Space.cards) {
            if ghost { Color.clear.frame(width: 32, height: 32).skeleton(Radius.capsule) } else { TripIcon(electrical: electrical) }
            VStack(alignment: .leading, spacing: Space.label) {
                HStack(alignment: .firstTextBaseline, spacing: Space.cards) {
                    VStack(alignment: .leading, spacing: Space.pair) {
                        stop(start, arrival: false)
                        if complete { stop(end, arrival: true) } else {
                            Text(end).typo(.body(.small)).foregroundStyle(Palette.inkSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(price).typo(.body(.small)).foregroundStyle(Palette.ink).ghost(ghost).fixedSize()
                }
                HStack(spacing: Space.label) {
                    Text([date, time].compactMap { $0 }.joined(separator: ", ")).ghost(ghost)
                    Spacer(minLength: 0)
                    Text(duration).ghost(ghost).fixedSize()
                }
                .typo(.body(.small)).foregroundStyle(Palette.inkSoft).lineLimit(1)
            }
        }
        .padding(.vertical, Space.row)
        .contentShape(Rectangle())
    }

    private func stop(_ name: String, arrival: Bool) -> some View {
        HStack(spacing: Space.label) {
            if complete {
                Circle().strokeBorder(Palette.red, lineWidth: 1.5).background { if arrival { Circle().fill(Palette.red) } }
                    .frame(width: 8, height: 8).opacity(ghost ? 0 : 1)
            }
            Text(name).typo(.body(.base, medium: true)).foregroundStyle(Palette.ink).lineLimit(1).ghost(ghost)
        }
    }
}
