import Foundation

public enum StationFilter: String, Hashable, Sendable { case all, favorites, available, electrical, stands }

private let french = Locale(identifier: "fr_FR")

extension Station {
    public func matches(_ filter: StationFilter, favorites: Set<Int>) -> Bool {
        switch filter {
        case .all: true
        case .favorites: favorites.contains(number)
        case .available: bikes > 0
        case .electrical: electrical > 0
        case .stands: stands > 0
        }
    }
}

public enum PinMetric: Equatable, Sendable {
    case bikes, electrical, stands

    public init(_ filter: StationFilter) {
        self = switch filter {
        case .electrical: .electrical
        case .stands: .stands
        case .all, .favorites, .available: .bikes
        }
    }

    public func count(_ station: Station) -> Int {
        switch self {
        case .bikes: station.bikes
        case .electrical: station.electrical
        case .stands: station.stands
        }
    }

    public func label(_ station: Station) -> String {
        let count = count(station)
        let noun = switch self {
        case .bikes: count > 1 ? "vélos" : "vélo"
        case .electrical: count > 1 ? "vélos électriques" : "vélo électrique"
        case .stands: count > 1 ? "places libres" : "place libre"
        }
        return "\(station.name), \(count)\u{a0}\(noun)"
    }
}

private let generic: Set<String> = ["gare", "station", "place", "rue", "metro", "quai", "avenue", "boulevard", "cours", "lyon", "velov", "de", "du", "des", "la", "le", "les", "l", "d"]
private let sameWord = ["st": "saint", "ste": "sainte"]

private func words(_ text: String) -> [String] {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: french)
        .replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
        .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
}

private func holds(_ terms: [String], in has: [String]) -> Bool {
    terms.allSatisfy { term in
        has.contains { word in [word, sameWord[word] ?? word].contains { $0.hasPrefix(term) || $0.hasPrefix(sameWord[term] ?? term) } }
    }
}

public func nameMatches(_ station: Station, _ query: String) -> Bool {
    holds(words(query).filter { !generic.contains($0) }, in: words(station.name))
}

public func searchStations(_ stations: [Station], _ query: String) -> [Station] {
    let wanted = words(query)
    guard !wanted.isEmpty else { return stations }
    let index = stations.map { (station: $0, has: words("\($0.name) \($0.address) \($0.number)")) }
    let match = { (terms: [String]) in index.filter { holds(terms, in: $0.has) }.map(\.station) }
    let exact = match(wanted)
    guard exact.isEmpty else { return exact }
    let useful = wanted.filter { !generic.contains($0) }
    return useful.isEmpty || useful.count == wanted.count ? [] : match(useful)
}

public func locateMessage(failure: String?, supplied: Bool) -> String? {
    failure ?? (supplied ? nil : "Aucune station ouverte ne correspond à ce filtre.")
}

public struct RankedStations: Equatable, Sendable {
    public var visible: [Station]
    public var found: [Station]
}

public struct StationRanking: Equatable, Sendable {
    public var stations: [Station]
    public var query: String
    public var filter: StationFilter
    public var favorites: Set<Int>
    public var here: GeoPoint?

    public init(stations: [Station], query: String, filter: StationFilter, favorites: Set<Int>, here: GeoPoint?) {
        self.stations = stations; self.query = query; self.filter = filter; self.favorites = favorites; self.here = here
    }

    public func ranked() -> RankedStations {
        let visible = sorted()
        return RankedStations(visible: visible, found: found(in: visible))
    }

    private func found(in visible: [Station]) -> [Station] {
        guard !query.isEmpty else { return [] }
        let rank = { (station: Station) in (favorites.contains(station.number) ? 0 : 4) + (station.open ? 0 : 2) + (nameMatches(station, query) ? 0 : 1) }
        return searchStations(visible, query).enumerated().map { (rank: rank($1), offset: $0, station: $1) }
            .sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }
            .map(\.station)
    }

    private func sorted() -> [Station] {
        stations
            .filter { $0.matches(filter, favorites: favorites) }
            .map { station in (station: station, favorite: favorites.contains(station.number), distance: here.map { haversine($0, station.point) }) }
            .sorted { left, right in
                if left.favorite != right.favorite { return left.favorite }
                if left.station.open != right.station.open { return left.station.open }
                if let leftDistance = left.distance, let rightDistance = right.distance { return leftDistance < rightDistance }
                return left.station.name.compare(right.station.name, locale: french) == .orderedAscending
            }
            .map(\.station)
    }
}
